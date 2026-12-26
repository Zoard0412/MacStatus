import Foundation

enum Fmt {
    private static let decimalSeparator = Locale.current.decimalSeparator ?? "."

    static func number(_ v: Double, decimals: Int) -> String {
        let s = String(format: "%.\(decimals)f", v)
        return decimalSeparator == "." ? s : s.replacingOccurrences(of: ".", with: decimalSeparator)
    }

    static func percent(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "–" }
        return "\(Int(v.rounded()))%"
    }

    static func tempValue(_ c: Double, fahrenheit: Bool) -> Double { fahrenheit ? c * 9 / 5 + 32 : c }

    /// Compact for the menu bar: "52°"
    static func tempShort(_ c: Double?, fahrenheit: Bool) -> String {
        guard let c, c.isFinite else { return "–" }
        return "\(Int(tempValue(c, fahrenheit: fahrenheit).rounded()))°"
    }

    /// For the menu: "52 °C"
    static func temp(_ c: Double?, fahrenheit: Bool) -> String {
        guard let c, c.isFinite else { return "–" }
        return "\(Int(tempValue(c, fahrenheit: fahrenheit).rounded())) °\(fahrenheit ? "F" : "C")"
    }

    /// Throughput, decimal units: "512 B/s", "1,2 MB/s", "34 KB/s"
    static func rate(_ bytesPerSec: Double?, bits: Bool, compact: Bool = false) -> String {
        guard let b = bytesPerSec, b.isFinite else { return "–" }
        var v = max(0, bits ? b * 8 : b)
        let units = bits ? ["b/s", "Kb/s", "Mb/s", "Gb/s", "Tb/s"] : ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
        var i = 0
        while v >= 999.5 && i < units.count - 1 { v /= 1000; i += 1 }
        let sep = compact ? "" : " "
        if i == 0 { return "\(Int(v.rounded()))\(sep)\(units[0])" }
        return "\(v < 9.95 ? number(v, decimals: 1) : String(Int(v.rounded())))\(sep)\(units[i])"
    }

    /// Byte amount. Memory uses binary units (like Activity Monitor), storage/network decimal (like Finder).
    static func bytes(_ n: UInt64?, binary: Bool = false, compact: Bool = false) -> String {
        guard let n else { return "–" }
        let base: Double = binary ? 1024 : 1000
        var v = Double(n)
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var i = 0
        while v >= base * 0.9995 && i < units.count - 1 { v /= base; i += 1 }
        let sep = compact ? "" : " "
        if i == 0 { return "\(n)\(sep)B" }
        return "\(v < 99.95 ? number(v, decimals: 1) : String(Int(v.rounded())))\(sep)\(units[i])"
    }

    /// "3:05"
    static func duration(minutes: Int?) -> String {
        guard let m = minutes, m >= 0 else { return "…" }
        return "\(m / 60):" + String(format: "%02d", m % 60)
    }

    /// "3 nap 4 óra" / "4 óra 12 perc"
    static func uptime(_ t: TimeInterval?) -> String {
        guard let t else { return "–" }
        let mins = Int(t / 60), days = mins / 1440, hours = (mins % 1440) / 60, m = mins % 60
        if days > 0 { return "\(days) nap \(hours) óra" }
        if hours > 0 { return "\(hours) óra \(m) perc" }
        return "\(m) perc"
    }
}
