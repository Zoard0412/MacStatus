import Foundation
import Darwin
import IOKit
import IOKit.ps
import SystemConfiguration
import CSensors

// All collectors are used from a single serial queue (SystemMonitor.queue); none of them is thread-safe on its own.

// MARK: - CPU

final class CPUCollector {
    private let host = mach_host_self()
    private var previous: host_cpu_load_info?
    private var previousTime: TimeInterval = 0
    private var last: (total: Double, user: Double, system: Double)?

    func sample() -> (total: Double, user: Double, system: Double)? {
        // Too soon after the previous sample (menu just opened): the tick counters are too coarse for that.
        let now = ProcessInfo.processInfo.systemUptime
        if previous != nil, let last, now - previousTime < 0.4 { return last }

        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        defer { previous = info; previousTime = now }
        guard let prev = previous else { return nil }

        // Tick counters are UInt32 and may wrap; &- handles that.
        let user = Double(info.cpu_ticks.0 &- prev.cpu_ticks.0)   // CPU_STATE_USER
        let sys  = Double(info.cpu_ticks.1 &- prev.cpu_ticks.1)   // CPU_STATE_SYSTEM
        let idle = Double(info.cpu_ticks.2 &- prev.cpu_ticks.2)   // CPU_STATE_IDLE
        let nice = Double(info.cpu_ticks.3 &- prev.cpu_ticks.3)   // CPU_STATE_NICE
        let total = user + sys + idle + nice
        guard total > 0 else { return nil }
        let result = ((user + sys + nice) / total * 100, (user + nice) / total * 100, sys / total * 100)
        last = result
        return result
    }

    func reset() { previous = nil; last = nil }

    static func loadAverage() -> (Double, Double, Double)? {
        var l = [Double](repeating: 0, count: 3)
        guard getloadavg(&l, 3) == 3 else { return nil }
        return (l[0], l[1], l[2])
    }
}

// MARK: - System

enum SystemInfo {
    /// Time since boot including sleep, like the `uptime` command (ProcessInfo.systemUptime stops during sleep).
    static func uptime() -> TimeInterval? {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0, boot.tv_sec > 0 else { return nil }
        return max(0, Date().timeIntervalSince1970 - Double(boot.tv_sec))
    }
}

// MARK: - Temperatures

final class TemperatureCollector {
    private var cpuKeys: [String] = []
    private var gpuKeys: [String] = []
    private var hidDie: [Int32] = []
    private var hidSSD: Int32?
    private var smcAvailable = false

    // Known SMC sensor keys per Apple Silicon generation (CPU core clusters / GPU clusters).
    private static let cpuKeyTable: [(String, [String])] = [
        ("M1", ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"]),
        ("M2", ["Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"]),
        ("M3", ["Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"]),
        ("M4", ["Te05", "Te0S", "Te09", "Te0H", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"]),
        ("Intel", ["TC0P", "TC0D", "TC0E", "TC0F"]),
    ]
    private static let gpuKeyTable: [(String, [String])] = [
        ("M1", ["Tg05", "Tg0D", "Tg0L", "Tg0T"]),
        ("M2", ["Tg0f", "Tg0j"]),
        ("M3", ["Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"]),
        ("M4", ["Tg0G", "Tg0H", "Tg1U", "Tg1k", "Tg0K", "Tg0L", "Tg0d", "Tg0e", "Tg0j", "Tg0k"]),
        ("Intel", ["TG0P", "TG0D"]),
    ]

    init() {
        smcAvailable = smc_open()
        let family = Self.chipFamily()
        if smcAvailable {
            cpuKeys = Self.pickKeys(Self.cpuKeyTable, family: family)
            gpuKeys = Self.pickKeys(Self.gpuKeyTable, family: family)
        }
        // HID sensors: die temperatures (fallback for CPU) and SSD.
        let count = hid_temp_open()
        var buf = [CChar](repeating: 0, count: 128)
        for i in 0..<count {
            guard hid_temp_name(Int32(i), &buf, Int32(buf.count)) else { continue }
            let name = String(cString: buf)
            if name.contains("tdie") { hidDie.append(Int32(i)) }
            else if name.hasPrefix("NAND") && hidSSD == nil { hidSSD = Int32(i) }
        }
        if cpuKeys.isEmpty && hidDie.isEmpty { hid_temp_close() }
    }

    deinit {
        smc_close()
        hid_temp_close()
    }

    /// "M1", "M2", ... parsed from the CPU brand string, or "Intel".
    private static func chipFamily() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        let brand = String(cString: buf)
        if brand.contains("Intel") { return "Intel" }
        if let r = brand.range(of: #"M\d+"#, options: .regularExpression) { return String(brand[r]) }
        return "M4"
    }

    /// Keys of the matching family that actually return plausible values; newer/unknown chips try every list.
    private static func pickKeys(_ table: [(String, [String])], family: String) -> [String] {
        func valid(_ keys: [String]) -> [String] {
            keys.filter { k in var v = 0.0; return smc_read_double(k, &v) && v > 5 && v < 150 }
        }
        if let entry = table.first(where: { $0.0 == family }) {
            let k = valid(entry.1)
            if !k.isEmpty { return k }
        }
        for entry in table.reversed() where entry.0 != family {
            let k = valid(entry.1)
            if !k.isEmpty { return k }
        }
        return []
    }

    private func readSMC(_ keys: [String]) -> (avg: Double, max: Double)? {
        var sum = 0.0, mx = -Double.infinity, n = 0
        for k in keys {
            var v = 0.0
            if smc_read_double(k, &v), v > 5, v < 150 { sum += v; mx = max(mx, v); n += 1 }
        }
        return n > 0 ? (sum / Double(n), mx) : nil
    }

    private func readHID(_ idx: [Int32]) -> (avg: Double, max: Double)? {
        var sum = 0.0, mx = -Double.infinity, n = 0
        for i in idx {
            let v = hid_temp_value(i)
            if v.isFinite, v > 5, v < 150 { sum += v; mx = max(mx, v); n += 1 }
        }
        return n > 0 ? (sum / Double(n), mx) : nil
    }

    // Each SMC read costs ~200 µs, so in the menu bar a rotating subset of keys is read per tick and
    // the average is taken over the cached latest values. Temperatures change slowly enough for this.
    private var cpuCache: [String: Double] = [:]
    private var cpuCursor = 0
    private static let keysPerTick = 3

    /// Drops cached core temperatures (after sleep) so the next reading covers every core again.
    func reset() { cpuCache.removeAll() }

    func cpu(full: Bool = false) -> (avg: Double, max: Double)? {
        if !cpuKeys.isEmpty {
            let count = full || cpuCache.isEmpty ? cpuKeys.count : min(Self.keysPerTick, cpuKeys.count)
            for _ in 0..<count {
                let k = cpuKeys[cpuCursor % cpuKeys.count]
                cpuCursor = (cpuCursor + 1) % cpuKeys.count
                var v = 0.0
                if smc_read_double(k, &v), v > 5, v < 150 { cpuCache[k] = v } else { cpuCache[k] = nil }
            }
            let vals = Array(cpuCache.values)
            if !vals.isEmpty { return (vals.reduce(0, +) / Double(vals.count), vals.max() ?? 0) }
        }
        return readHID(hidDie)
    }

    func gpu() -> Double? { gpuKeys.isEmpty ? nil : readSMC(gpuKeys)?.avg }

    func battery() -> Double? {
        guard smcAvailable else { return nil }
        return readSMC(["TB0T", "TB1T", "TB2T"])?.avg
    }

    func ssd() -> Double? {
        guard let i = hidSSD else { return nil }
        let v = hid_temp_value(i)
        return v.isFinite && v > 0 ? v : nil
    }
}

// MARK: - GPU

enum GPUCollector {
    /// Highest "Device Utilization %" across all accelerators.
    static func usage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var result: Double?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let prop = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let stats = prop as? [String: Any],
                  let util = (stats["Device Utilization %"] as? NSNumber)?.doubleValue else { continue }
            result = max(result ?? 0, min(util, 100))
        }
        return result
    }
}

// MARK: - Memory

final class MemoryCollector {
    private let host = mach_host_self()
    let total: UInt64 = ProcessInfo.processInfo.physicalMemory
    private let pageSize: UInt64 = {
        var size: vm_size_t = 0
        host_page_size(mach_host_self(), &size)
        return UInt64(size)
    }()

    struct Result { var used, app, wired, compressed: UInt64 }

    /// Matches Activity Monitor's "Memory Used" = App Memory + Wired + Compressed.
    func sample() -> Result? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = (internalPages > purgeable ? internalPages - purgeable : 0) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        return Result(used: min(app + wired + compressed, total), app: app, wired: wired, compressed: compressed)
    }

    static func pressure() -> Double? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_level", &level, &size, nil, 0) == 0 else { return nil }
        return Double(100 - max(0, min(100, level)))
    }

    /// Kernel pressure level: 1 = normal, 2 = warning, 4 = critical (same as Activity Monitor's graph colors).
    static func pressureLevel() -> Int? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return Int(level)
    }

    static func swapUsed() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return usage.xsu_used
    }
}

// MARK: - Network

final class NetworkCollector {
    private var rates = RateTracker<UInt32>()
    private var buffer = [net_counter_t](repeating: net_counter_t(), count: 64)

    /// Byte counters per physical interface. Loopback, VPN tunnels, bridges and virtual machine networks are
    /// skipped so traffic isn't counted twice.
    private func counters() -> [UInt32: (a: UInt64, b: UInt64)]? {
        let n = Int(net_counters(&buffer, Int32(buffer.count)))
        guard n >= 0 else { return nil }
        var result: [UInt32: (a: UInt64, b: UInt64)] = [:]
        for c in buffer.prefix(n) { result[c.index] = (c.in_bytes, c.out_bytes) }
        return result
    }

    func sample() -> (inRate: Double, outRate: Double, totalIn: UInt64, totalOut: UInt64)? {
        guard let c = counters() else { return nil }
        let r = rates.update(c, now: ProcessInfo.processInfo.systemUptime)
        return (r.a, r.b, c.values.reduce(0) { $0 &+ $1.a }, c.values.reduce(0) { $0 &+ $1.b })
    }

    func reset() { rates.reset() }

    /// Primary interface name (e.g. "en0") and its IPv4 address.
    static func primaryInterface() -> (name: String, address: String?)? {
        guard let store = SCDynamicStoreCreate(nil, "MacStatus" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let name = global["PrimaryInterface"] as? String else { return nil }
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0, let first = ifaddr {
            var ptr: UnsafeMutablePointer<ifaddrs>? = first
            while let p = ptr {
                if let sa = p.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                   String(cString: p.pointee.ifa_name) == name {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        address = String(cString: host)
                        break
                    }
                }
                ptr = p.pointee.ifa_next
            }
            freeifaddrs(first)
        }
        return (name, address)
    }
}

// MARK: - Disk

final class DiskCollector {
    private var rates = RateTracker<UInt64>()
    private var capacityCache: (name: String?, total: UInt64, free: UInt64, time: TimeInterval)?

    /// Read/write throughput summed across all block storage drivers.
    func io() -> (read: Double, write: Double)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var counters: [UInt64: (a: UInt64, b: UInt64)] = [:]
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let prop = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let stats = prop as? [String: Any] else { continue }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS else { continue }
            counters[id] = ((stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0,
                            (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0)
        }
        let r = rates.update(counters, now: ProcessInfo.processInfo.systemUptime)
        return (r.a, r.b)
    }

    func reset() { rates.reset() }

    /// Capacity of the boot volume. "Available for important usage" includes purgeable space, like Finder.
    /// Cached for 30 s because the purgeable-space calculation is comparatively expensive.
    func capacity() -> (name: String?, total: UInt64, free: UInt64)? {
        let now = ProcessInfo.processInfo.systemUptime
        if let c = capacityCache, now - c.time < 30 { return (c.name, c.total, c.free) }
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                                       .volumeAvailableCapacityKey, .volumeLocalizedNameKey]),
              let total = v.volumeTotalCapacity, total > 0 else { return nil }
        let free = v.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
            ?? UInt64(max(0, v.volumeAvailableCapacity ?? 0))
        capacityCache = (v.volumeLocalizedName, UInt64(total), free, now)
        return (v.volumeLocalizedName, UInt64(total), free)
    }
}

// MARK: - Battery

enum BatteryCollector {
    static func sample(detailed: Bool) -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  desc[kIOPSIsPresentKey] as? Bool ?? true else { continue }

            let cur = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maxCap = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maxCap > 0 ? Int((Double(cur) / Double(maxCap) * 100).rounded()) : cur
            let onAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let charged = desc[kIOPSIsChargedKey] as? Bool ?? false

            var info = BatteryInfo(percent: percent, state: .discharging, minutesRemaining: nil)
            if onAC {
                if charging {
                    info.state = .charging
                    let t = desc[kIOPSTimeToFullChargeKey] as? Int ?? -1
                    info.minutesRemaining = t > 0 ? t : nil
                } else {
                    info.state = charged || percent >= 100 ? .charged : .acNotCharging
                }
            } else {
                let t = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
                info.minutesRemaining = t > 0 ? t : nil
            }

            if detailed {
                fillDetails(&info)
                if onAC, let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
                    info.adapterWatts = adapter[kIOPSPowerAdapterWattsKey] as? Int
                }
            }
            return info
        }
        return nil
    }

    private static func fillDetails(_ info: inout BatteryInfo) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        func prop(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        // Newer macOS versions move capacity values into the "BatteryData" dictionary.
        let data = prop("BatteryData") as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? {
            (prop(key) as? NSNumber)?.intValue ?? (data[key] as? NSNumber)?.intValue
        }
        info.cycleCount = int("CycleCount")
        if let t = int("Temperature") { info.temperature = Double(t) / 100 }
        if let design = int("DesignCapacity"), design > 0,
           let full = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity") {
            info.healthPercent = min(100, Int((Double(full) / Double(design) * 100).rounded()))
        }
        if let mv = int("Voltage"), let ma = int("InstantAmperage") ?? int("Amperage") {
            // Amperage is negative while discharging; report drawn power as positive.
            info.watts = -Double(mv) * Double(ma) / 1_000_000
        }
    }
}
