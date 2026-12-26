import Foundation

/// Samples metrics on a private serial queue at a fixed interval and delivers snapshots on the main queue.
/// Expensive readings (temperatures, GPU, battery, disk capacity, details) are only taken when something displays them.
final class SystemMonitor {
    struct Demand: Equatable {
        var metrics: Set<MetricKind> = []
        var detailed = false   // the dropdown menu is open → read everything
    }

    var onUpdate: ((Snapshot) -> Void)?

    private let queue = DispatchQueue(label: "macstatus.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var interval: TimeInterval = 2
    private var paused = false

    // Owned by `queue`.
    private var demand = Demand()
    private lazy var cpu = CPUCollector()
    private lazy var memory = MemoryCollector()
    private lazy var network = NetworkCollector()
    private lazy var disk = DiskCollector()
    private lazy var temps = TemperatureCollector()
    private var lastSnapshot = Snapshot()
    private var lastSlowRefresh: TimeInterval = 0
    private var slowCache = SlowValues()

    /// Rarely-changing values read at most every 5 s while the menu is open.
    private struct SlowValues {
        var netInterface: String?
        var netAddress: String?
    }

    func setDemand(_ d: Demand) {
        queue.async { self.demand = d }
    }

    func start(interval: TimeInterval) {
        dispatchPrecondition(condition: .onQueue(.main))
        self.interval = max(0.5, interval)
        guard !paused else { return }
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        // Generous leeway lets the OS coalesce wakeups → lower energy impact.
        t.schedule(deadline: .now(), repeating: self.interval, leeway: .milliseconds(Int(self.interval * 150)))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    func pause() {
        dispatchPrecondition(condition: .onQueue(.main))
        paused = true
        timer?.cancel()
        timer = nil
    }

    func resume() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard paused else { return }
        paused = false
        queue.async {
            // Throughput baselines from before sleep are meaningless.
            self.cpu.reset(); self.network.reset(); self.disk.reset(); self.temps.reset()
        }
        start(interval: interval)
    }

    /// Immediate out-of-band sample (e.g. when the menu opens).
    func refreshNow() {
        queue.async { [weak self] in self?.tick() }
    }

    private func tick() {
        let d = demand
        let all = d.detailed
        func need(_ k: MetricKind) -> Bool { all || d.metrics.contains(k) }

        var s = Snapshot()
        s.memTotal = memory.total

        // Cheap, delta-based counters are always sampled so their baselines stay fresh.
        if let c = cpu.sample() { s.cpuUsage = c.total; s.cpuUser = c.user; s.cpuSystem = c.system }
        if let m = memory.sample() {
            s.memUsed = m.used; s.memApp = m.app; s.memWired = m.wired; s.memCompressed = m.compressed
        }
        if let n = network.sample() {
            s.netIn = n.inRate; s.netOut = n.outRate; s.netTotalIn = n.totalIn; s.netTotalOut = n.totalOut
        }
        if let io = disk.io() { s.diskRead = io.read; s.diskWrite = io.write }

        // On-demand readings.
        if need(.cpuTemp), let t = temps.cpu(full: all) { s.cpuTempAvg = t.avg; s.cpuTempMax = t.max }
        if need(.gpuTemp) { s.gpuTemp = temps.gpu() }
        if need(.gpuUsage) { s.gpuUsage = GPUCollector.usage() }
        if need(.memory) {
            s.memPressure = MemoryCollector.pressure()
            s.memPressureLevel = MemoryCollector.pressureLevel()
        }
        if need(.diskUsage), let c = disk.capacity() { s.diskName = c.name; s.diskTotal = c.total; s.diskFree = c.free }
        if need(.battery) {
            s.battery = BatteryCollector.sample(detailed: all)
            if all, s.battery != nil, s.battery?.temperature == nil { s.battery?.temperature = temps.battery() }
        }

        if all {
            s.loadAverage = CPUCollector.loadAverage()
            s.swapUsed = MemoryCollector.swapUsed()
            s.ssdTemp = temps.ssd()
            s.uptime = SystemInfo.uptime()
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastSlowRefresh > 5 {
                let p = NetworkCollector.primaryInterface()
                slowCache.netInterface = p?.name
                slowCache.netAddress = p?.address
                lastSlowRefresh = now
            }
            s.netInterface = slowCache.netInterface
            s.netAddress = slowCache.netAddress
        }

        let force = all // the menu rows always want the newest detail values
        guard force || s != lastSnapshot else { return }
        lastSnapshot = s
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(s) }
    }
}
