import AppKit

// `--dump`: print a few detailed samples to stdout and exit (diagnostics, no UI).
if CommandLine.arguments.contains("--dump") {
    print("Login item status:", { switch LoginItem.status {
        case .enabled: "enabled"; case .requiresApproval: "requiresApproval"; case .notRegistered: "notRegistered"
        case .notFound: "notFound"; @unknown default: "unknown" } }())
    let m = SystemMonitor()
    var n = 0
    m.setDemand(.init(metrics: Set(MetricKind.allCases), detailed: true))
    m.onUpdate = { s in
        n += 1
        print("""
        #\(n) CPU \(Fmt.percent(s.cpuUsage)) temp avg \(Fmt.temp(s.cpuTempAvg, fahrenheit: false)) max \(Fmt.temp(s.cpuTempMax, fahrenheit: false)) | \
        GPU \(Fmt.percent(s.gpuUsage)) \(Fmt.temp(s.gpuTemp, fahrenheit: false)) | \
        MEM \(Fmt.bytes(s.memUsed, binary: true))/\(Fmt.bytes(s.memTotal, binary: true)) pressure \(Fmt.percent(s.memPressure)) swap \(Fmt.bytes(s.swapUsed, binary: true)) | \
        NET ↓\(Fmt.rate(s.netIn, bits: false)) ↑\(Fmt.rate(s.netOut, bits: false)) \(s.netInterface ?? "-") \(s.netAddress ?? "-") total \(s.netTotalIn ?? 0)/\(s.netTotalOut ?? 0) uptime \(Fmt.uptime(s.uptime)) | \
        DISK \(s.diskName ?? "-") \(Fmt.percent(s.diskUsedPercent)) free \(Fmt.bytes(s.diskFree)) R \(Fmt.rate(s.diskRead, bits: false)) W \(Fmt.rate(s.diskWrite, bits: false)) SSD \(Fmt.temp(s.ssdTemp, fahrenheit: false)) | \
        BAT \(s.battery.map { "\($0.percent)% \($0.state) \(Fmt.duration(minutes: $0.minutesRemaining)) \($0.watts.map { String(format: "%.1fW", $0) } ?? "-") cycles \($0.cycleCount ?? -1) health \($0.healthPercent ?? -1)% \($0.temperature ?? -1)C adapter \($0.adapterWatts ?? -1)W" } ?? "none")
        """)
        if n >= 3 { exit(0) }
    }
    DispatchQueue.main.async { m.start(interval: 1) }
    RunLoop.main.run()
}

if let i = CommandLine.arguments.firstIndex(of: "--render-preview"), i + 1 < CommandLine.arguments.count {
    _ = NSApplication.shared
    PreviewRenderer.run(dir: CommandLine.arguments[i + 1])
    exit(0)
}

if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run() ? 0 : 1) }

if CommandLine.arguments.contains("--bench") { Bench.run(); exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
