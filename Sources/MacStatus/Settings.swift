import Foundation
import Combine

enum MetricKind: String, CaseIterable, Codable, Identifiable {
    case cpuUsage, cpuTemp, gpuUsage, gpuTemp, memory, network, diskUsage, diskIO, battery
    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpuUsage: Str.cpuUsage
        case .cpuTemp: Str.cpuTemp
        case .gpuUsage: Str.gpuUsage
        case .gpuTemp: Str.gpuTemp
        case .memory: Str.memory
        case .network: Str.networkTraffic
        case .diskUsage: Str.diskUsage
        case .diskIO: Str.diskIO
        case .battery: Str.battery
        }
    }

    /// Default label as stored in the settings, independent of the language.
    var storedDefaultLabel: String {
        switch self {
        case .cpuUsage: "CPU"
        case .cpuTemp: "TEMP"
        case .gpuUsage: "GPU"
        case .gpuTemp: "GPU°"
        case .memory: "RAM"
        case .network: "NET"
        case .diskUsage: "SSD"
        case .diskIO: "I/O"
        case .battery: "AKKU"
        }
    }

    /// Default label in the current language. Only the battery's differs between languages.
    var defaultLabel: String { self == .battery ? Str.batteryLabel : storedDefaultLabel }

    var symbol: String {
        switch self {
        case .cpuUsage: "cpu"
        case .cpuTemp: "thermometer.medium"
        case .gpuUsage: "square.stack.3d.up"
        case .gpuTemp: "thermometer.high"
        case .memory: "memorychip"
        case .network: "network"
        case .diskUsage: "internaldrive"
        case .diskIO: "arrow.up.arrow.down.circle"
        case .battery: "battery.75percent"
        }
    }

    /// Value-format choices shown in settings (index stored in MetricConfig.option).
    var options: [String] {
        switch self {
        case .cpuTemp: [Str.coreAverage, Str.coreHottest]
        case .memory: [Str.usedPercent, Str.usedGB, Str.pressurePercent]
        case .network: [Str.downAndUp, Str.downOnly, Str.upOnly]
        case .diskUsage: [Str.diskPercent, Str.freeSpace]
        case .diskIO: [Str.readAndWrite, Str.combined]
        case .battery: [Str.percentAndTime, Str.timeOnly, Str.percentOnly]
        default: []
        }
    }
}

struct MetricConfig: Codable, Identifiable, Equatable {
    var kind: MetricKind
    var enabled: Bool
    var label: String
    var option: Int = 0
    var id: MetricKind { kind }

    init(kind: MetricKind, enabled: Bool, label: String, option: Int = 0) {
        self.kind = kind; self.enabled = enabled; self.label = label; self.option = option
    }

    /// Label to show: an untouched default follows the language, a custom one is kept as typed.
    var shownLabel: String {
        get { label == kind.storedDefaultLabel ? kind.defaultLabel : label }
        set { label = newValue == kind.defaultLabel ? kind.storedDefaultLabel : newValue }
    }

    private enum CodingKeys: String, CodingKey { case kind, enabled, label, option }

    /// Tolerant decoding: fields added in newer versions may be missing from saved settings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(MetricKind.self, forKey: .kind)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? kind.storedDefaultLabel
        option = try c.decodeIfPresent(Int.self, forKey: .option) ?? 0
    }
}

enum BarLayout: String, Codable, CaseIterable, Identifiable {
    case twoLine, oneLine
    var id: String { rawValue }
    var title: String { self == .twoLine ? Str.twoLine : Str.oneLine }
}

enum ContrastStyle: String, Codable, CaseIterable, Identifiable {
    case off, shadow, outline
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: Str.contrastOff
        case .shadow: Str.contrastShadow
        case .outline: Str.contrastOutline
        }
    }
}

/// User preferences, persisted in UserDefaults. Main-thread only.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    @Published var metrics: [MetricConfig] { didSet { saveMetrics() } }
    @Published var language: Language {
        didSet { defaults.set(language.rawValue, forKey: "language"); Language.use(language) }
    }
    @Published var interval: Double { didSet { defaults.set(interval, forKey: "interval") } }
    @Published var layout: BarLayout { didSet { defaults.set(layout.rawValue, forKey: "layout") } }
    @Published var contrast: ContrastStyle { didSet { defaults.set(contrast.rawValue, forKey: "contrast") } }
    /// Label strength 0…1 in 5 steps (0.5 = original look): weight and contrast of the labels.
    @Published var labelStrength: Double { didSet { defaults.set(labelStrength, forKey: "labelStrength") } }
    @Published var colorWarnings: Bool { didSet { defaults.set(colorWarnings, forKey: "colorWarnings") } }
    @Published var fahrenheit: Bool { didSet { defaults.set(fahrenheit, forKey: "fahrenheit") } }
    @Published var networkBits: Bool { didSet { defaults.set(networkBits, forKey: "networkBits") } }
    @Published var tempWarn: Double { didSet { defaults.set(tempWarn, forKey: "tempWarn") } }
    @Published var usageWarn: Double { didSet { defaults.set(usageWarn, forKey: "usageWarn") } }

    var isFirstLaunch: Bool { !defaults.bool(forKey: "didFirstLaunch") }
    func markLaunched() { defaults.set(true, forKey: "didFirstLaunch") }
    /// Set when the first launch happened outside /Applications: the login item is registered once the app is there.
    var loginItemPending: Bool {
        get { defaults.bool(forKey: "loginItemPending") }
        set { defaults.set(newValue, forKey: "loginItemPending") }
    }

    static let defaultMetrics: [MetricConfig] = {
        let on: Set<MetricKind> = [.cpuUsage, .cpuTemp, .gpuUsage, .memory, .network, .diskUsage, .battery]
        return MetricKind.allCases.map { MetricConfig(kind: $0, enabled: on.contains($0), label: $0.storedDefaultLabel) }
    }()

    private init() {
        var loaded = Self.defaultMetrics
        if let data = defaults.data(forKey: "metrics"),
           let saved = try? JSONDecoder().decode([MetricConfig].self, from: data) {
            // Keep saved order; append metric kinds added in newer versions.
            var unique: [MetricConfig] = []
            for m in saved where !unique.contains(where: { $0.kind == m.kind }) { unique.append(m) }
            for d in Self.defaultMetrics where !unique.contains(where: { $0.kind == d.kind }) {
                var off = d; off.enabled = false; unique.append(off)
            }
            loaded = unique
        }
        metrics = loaded
        // `--language xx` overrides the saved choice for one run (diagnostics).
        let args = CommandLine.arguments
        let forced = args.firstIndex(of: "--language").flatMap { $0 + 1 < args.count ? Language(rawValue: args[$0 + 1]) : nil }
        language = forced ?? Language(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        interval = defaults.object(forKey: "interval") as? Double ?? 2
        layout = BarLayout(rawValue: defaults.string(forKey: "layout") ?? "") ?? .twoLine
        contrast = ContrastStyle(rawValue: defaults.string(forKey: "contrast") ?? "") ?? .shadow
        labelStrength = defaults.object(forKey: "labelStrength") as? Double ?? 0.5
        colorWarnings = defaults.object(forKey: "colorWarnings") as? Bool ?? true
        fahrenheit = defaults.bool(forKey: "fahrenheit")
        networkBits = defaults.bool(forKey: "networkBits")
        tempWarn = defaults.object(forKey: "tempWarn") as? Double ?? 85
        usageWarn = defaults.object(forKey: "usageWarn") as? Double ?? 90
        Language.use(language)
    }

    private func saveMetrics() {
        if let data = try? JSONEncoder().encode(metrics) { defaults.set(data, forKey: "metrics") }
    }

    func resetMetrics() { metrics = Self.defaultMetrics }

    var enabledKinds: Set<MetricKind> { Set(metrics.filter(\.enabled).map(\.kind)) }
}
