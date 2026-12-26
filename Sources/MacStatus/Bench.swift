import Foundation

/// Diagnostics: `MacStatus --bench` prints the average cost of each collector.
enum Bench {
    static func run() {
        func measure(_ name: String, _ n: Int = 50, _ body: () -> Void) {
            body()
            let t = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<n { body() }
            let us = Double(DispatchTime.now().uptimeNanoseconds - t) / Double(n) / 1000
            print(String(format: "%-14@ %8.1f µs", name as NSString, us))
        }
        let cpu = CPUCollector(), mem = MemoryCollector(), net = NetworkCollector(), disk = DiskCollector()
        let temps = TemperatureCollector()
        measure("cpu") { _ = cpu.sample() }
        measure("memory") { _ = mem.sample() }
        measure("pressure") { _ = MemoryCollector.pressure(); _ = MemoryCollector.pressureLevel() }
        measure("network") { _ = net.sample() }
        measure("diskIO") { _ = disk.io() }
        measure("diskCap") { _ = disk.capacity() }
        measure("gpu") { _ = GPUCollector.usage() }
        measure("cpuTemp") { _ = temps.cpu() }
        measure("cpuTempFull") { _ = temps.cpu(full: true) }
        measure("gpuTemp") { _ = temps.gpu() }
        measure("battery") { _ = BatteryCollector.sample(detailed: false) }
        measure("batteryDet", 10) { _ = BatteryCollector.sample(detailed: true) }
    }
}
