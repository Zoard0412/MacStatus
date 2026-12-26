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
