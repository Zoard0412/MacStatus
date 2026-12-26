import AppKit

/// Diagnostics: `MacStatus --selftest` checks the calculation logic and the live readings, exit code 1 on failure.
enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "OK  " : "HIBA") \(name)\(detail.isEmpty ? "" : "  [\(detail)]")")
            if !ok { failures += 1 }
        }

        // Rates
        var r = RateTracker<Int>()
        _ = r.update([1: (1000, 500)], now: 10)
        var v = r.update([1: (3000, 1500)], now: 12)
        check("sebesség számítás", v.a == 1000 && v.b == 500, "\(v.a) \(v.b)")
        v = r.update([1: (3001, 1500)], now: 12.05)
        check("túl rövid idő: előző érték marad", v.a == 1000 && v.b == 500, "\(v.a) \(v.b)")
        v = r.update([1: (5000, 1500), 2: (32_000_000_000, 9)], now: 14)
        check("új interfész nem okoz tüskét", v.a == 1000 && v.b == 0, "\(v.a) \(v.b)")
        _ = r.update([2: (32_000_000_000, 9)], now: 16)
        v = r.update([1: (5000, 1500), 2: (32_000_000_000, 9)], now: 18)
        check("visszatérő interfész nem okoz tüskét", v.a == 0 && v.b == 0, "\(v.a) \(v.b)")
        v = r.update([1: (10, 10), 2: (32_000_000_000, 9)], now: 20)
        check("nullázódó számláló nem ad negatívot", v.a == 0 && v.b == 0, "\(v.a) \(v.b)")

        // Formatting
        check("sebesség formátum", Fmt.rate(999, bits: false) == "999 B/s" && Fmt.rate(34_000, bits: false) == "34 KB/s"
              && Fmt.rate(125_000, bits: true, compact: true) == "\(Fmt.number(1, decimals: 1))Mb/s")
        check("hiányzó értékek", Fmt.percent(nil) == "–" && Fmt.percent(.nan) == "–" && Fmt.rate(.infinity, bits: false) == "–")
        check("időtartam", Fmt.duration(minutes: 185) == "3:05" && Fmt.duration(minutes: nil) == "…")

        // Settings written by older versions (missing and unknown fields) must still load.
        let old = #"[{"kind":"memory","enabled":false,"label":"RAM","useIcon":true},{"kind":"battery"}]"#
        let decoded = try? JSONDecoder().decode([MetricConfig].self, from: Data(old.utf8))
        check("régi beállítások betöltése", decoded?.count == 2 && decoded?[0].enabled == false && decoded?[1].label == "AKKU")

        // Languages
        check("nyelv: a rendszer nyelve", Language.match(["hu-HU", "en-US"]) == .hu && Language.match(["de-AT"]) == .de && Language.match(["fr-CA"]) == .fr)
        check("nyelv: nem támogatottnál angol", Language.match(["ja-JP"]) == .en && Language.match(["ja-JP", "es-MX"]) == .es)
        let before = Language.current
        for l in Language.allCases where l != .system {
            Language.use(l)
            var tooWide: [String] = []
            for state in [BatteryInfo.State.discharging, .charging, .charged, .acNotCharging] {
                var wide = Snapshot()
                wide.fillWidestDetails()
                wide.battery?.state = state
                for (label, value) in StatusBarController.sections(wide, settings: .shared).flatMap(\.rows)
                where InfoRowView(label: label, value: value).neededWidth > InfoRowView.width { tooWide.append("\(label): \(value)") }
            }
            check("nyelv: \(l.title), a menü sorai elférnek", tooWide.isEmpty, tooWide.joined(separator: "; "))
        }
        Language.use(.en)
        var batt = MetricConfig(kind: .battery, enabled: true, label: "AKKU")
        let shownDefault = batt.shownLabel
        batt.shownLabel = "SAJÁT"
        check("nyelv: alap felirat fordul, a saját megmarad", shownDefault == "BATT" && batt.shownLabel == "SAJÁT")
        Language.current = before

        // Live readings
        let monotonic = ProcessInfo.processInfo.systemUptime
        let up = SystemInfo.uptime() ?? -1
        check("üzemidő tartalmazza az alvást", up >= monotonic - 2, "\(Int(up / 60)) perc")
        let cpu = CPUCollector(), net = NetworkCollector(), disk = DiskCollector(), temps = TemperatureCollector()
        _ = cpu.sample(); _ = net.sample(); _ = disk.io()
        Thread.sleep(forTimeInterval: 1)
        let c = cpu.sample()
        check("CPU terheltség", c.map { (0...100).contains($0.total) } ?? false, Fmt.percent(c?.total))
        let c2 = cpu.sample()
        check("CPU: azonnali újramérés stabil", c2?.total == c?.total)
        check("CPU hőmérséklet", temps.cpu(full: true).map { (5...130).contains($0.avg) } ?? false, Fmt.temp(temps.cpu()?.avg, fahrenheit: false))
        // netstat is allowed to see the untruncated counters, so it is the reference for the totals.
        let netBefore = netstatTotal(), total = net.sample().map { $0.totalIn + $0.totalOut }, after = netstatTotal()
        if let netBefore, let after, let total {
            check("hálózati összforgalom egyezik a rendszerrel", total + 4096 >= netBefore && total <= after + 4096, Fmt.bytes(total))
        } else { check("hálózati összforgalom egyezik a rendszerrel", false) }
        check("lemezforgalom", disk.io() != nil)
        check("lemezkapacitás", disk.capacity().map { $0.free <= $0.total } ?? false)
        let m = MemoryCollector()
        check("memória", m.sample().map { $0.used > 0 && $0.used <= m.total } ?? false)

        print(failures == 0 ? "Minden ellenőrzés sikeres." : "\(failures) ellenőrzés hibás.")
        return failures == 0
    }

    /// Received + sent bytes of all "en…" interfaces according to `netstat -ibn`.
    private static func netstatTotal() -> UInt64? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        p.arguments = ["-ibn"]
        p.standardOutput = pipe
        guard (try? p.run()) != nil else { return nil }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        var sum: UInt64 = 0
        for line in text.split(separator: "\n") where line.hasPrefix("en") && line.contains("<Link#") {
            let f = line.split(separator: " ")   // … Ipkts Ierrs Ibytes Opkts Oerrs Obytes Coll
            guard f.count >= 7, let i = UInt64(f[f.count - 5]), let o = UInt64(f[f.count - 2]) else { return nil }
            sum += i + o
        }
        return sum
    }
}
