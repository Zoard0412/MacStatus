import Foundation

/// One sample of all system metrics. Optional fields are nil when unavailable or not sampled.
struct Snapshot: Equatable {
    // CPU
    var cpuUsage: Double?          // 0...100
    var cpuUser: Double?
    var cpuSystem: Double?
    var cpuTempAvg: Double?        // °C
    var cpuTempMax: Double?
    var loadAverage: (Double, Double, Double)?

    // GPU
    var gpuUsage: Double?
    var gpuTemp: Double?

    // Memory (bytes)
    var memTotal: UInt64 = 0
    var memUsed: UInt64?
    var memApp: UInt64?
    var memWired: UInt64?
    var memCompressed: UInt64?
    var memPressure: Double?       // 0...100 (100 − free percentage)
    var memPressureLevel: Int?     // 1 normal, 2 warning, 4 critical
    var swapUsed: UInt64?

    // Network (bytes/s, totals in bytes since boot)
    var netIn: Double?
    var netOut: Double?
    var netTotalIn: UInt64?
    var netTotalOut: UInt64?
    var netInterface: String?
    var netAddress: String?

    // Disk
    var diskName: String?
    var diskTotal: UInt64?
    var diskFree: UInt64?
    var diskRead: Double?          // bytes/s
    var diskWrite: Double?
    var ssdTemp: Double?

    // Battery
    var battery: BatteryInfo?

    var uptime: TimeInterval?

    var diskUsedPercent: Double? {
        guard let t = diskTotal, let f = diskFree, t > 0 else { return nil }
        return Double(t - min(f, t)) / Double(t) * 100
    }
    var memUsedPercent: Double? {
        guard let u = memUsed, memTotal > 0 else { return nil }
        return Double(u) / Double(memTotal) * 100
    }

    static func == (a: Snapshot, b: Snapshot) -> Bool {
        // Only used to skip redundant UI work; a cheap approximate comparison is enough.
        a.cpuUsage == b.cpuUsage && a.cpuTempAvg == b.cpuTempAvg && a.gpuUsage == b.gpuUsage &&
        a.memUsed == b.memUsed && a.netIn == b.netIn && a.netOut == b.netOut &&
        a.diskFree == b.diskFree && a.diskRead == b.diskRead && a.diskWrite == b.diskWrite &&
        a.battery == b.battery && a.gpuTemp == b.gpuTemp && a.memPressureLevel == b.memPressureLevel
    }
}

struct BatteryInfo: Equatable {
    enum State: Equatable { case discharging, charging, charged, acNotCharging }
    var percent: Int
    var state: State
    var minutesRemaining: Int?     // to empty when discharging, to full when charging; nil = calculating
    // Detail fields (only filled when the menu is open)
    var watts: Double?             // positive = drawing from battery, negative = charging
    var cycleCount: Int?
    var healthPercent: Int?
    var temperature: Double?
    var adapterWatts: Int?
}

extension Snapshot {
    /// Diagnostics: fills the detail fields with long but realistic values, to check that the dropdown fits.
    mutating func fillWidestDetails() {
        cpuUsage = 100; cpuUser = 88; cpuSystem = 88; cpuTempAvg = 100; cpuTempMax = 105
        loadAverage = (18.88, 18.88, 18.88); uptime = 88 * 86400 + 20 * 3600
        gpuUsage = 100; gpuTemp = 100
        memTotal = 64 << 30; memUsed = 48 << 30; memApp = 28 << 30; memWired = 18 << 30; memCompressed = 18 << 30
        memPressure = 88; memPressureLevel = 2; swapUsed = 18 << 30
        netIn = 888e6; netOut = 888e6; netTotalIn = 88_800_000_000; netTotalOut = 88_800_000_000
        netInterface = "en10"; netAddress = "192.168.188.188"
        diskName = "Macintosh HD"; diskTotal = 994_000_000_000; diskFree = 88_800_000_000
        diskRead = 888e6; diskWrite = 888e6; ssdTemp = 58
        battery = BatteryInfo(percent: 88, state: .acNotCharging, minutesRemaining: 1188, watts: 88.8, cycleCount: 1888,
                              healthPercent: 88, temperature: 38, adapterWatts: 140)
    }
}
