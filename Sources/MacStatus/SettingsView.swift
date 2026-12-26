import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Returns an error message, or nil on success.
    @discardableResult
    static func setEnabled(_ on: Bool) -> String? {
        do {
            if on {
                if status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if status != .notRegistered { try SMAppService.mainApp.unregister() }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @State private var loginStatus = LoginItem.status
    @State private var loginError: String?
    @State private var dragging: MetricKind?

    private let intervals: [Double] = [1, 2, 3, 5, 10]

    var body: some View {
        Form {
            Section("Általános") {
                Toggle("Indítás bejelentkezéskor", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: { on in
                        settings.loginItemPending = false   // an explicit choice wins over the first-launch default
                        loginError = LoginItem.setEnabled(on)
                        loginStatus = LoginItem.status
                    }))
                if loginStatus == .requiresApproval {
                    HStack {
                        Text("Engedélyezni kell a Rendszerbeállítások › Általános › Bejelentkezési elemek alatt.")
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("Megnyitás") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Picker("Frissítés", selection: $settings.interval) {
                    ForEach(intervals, id: \.self) { Text("\(Int($0)) másodpercenként").tag($0) }
                }
            }

            Section("Megjelenés") {
                Picker("Elrendezés", selection: $settings.layout) {
                    ForEach(BarLayout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Felirat erőssége") {
                    Slider(value: $settings.labelStrength, in: 0...1, step: 0.25) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Halvány").font(.caption)
                    } maximumValueLabel: {
                        Text("Erős").font(.caption)
                    }
                    .frame(maxWidth: 260)
                    .help("A feliratok (CPU, RAM…) vastagsága és kontrasztja a menüsorban. A középső állás az alapértelmezett.")
                }
                Picker("Olvashatóság", selection: $settings.contrast) {
                    ForEach(ContrastStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Ellentétes világosságú árnyék vagy körvonal a szöveg körül, hogy mintás háttér előtt is olvasható legyen.")
                Toggle("Hőmérséklet Fahrenheitben", isOn: $settings.fahrenheit)
            }

            Section {
                Toggle("Színes figyelmeztetés magas értékeknél", isOn: $settings.colorWarnings)
                if settings.colorWarnings {
                    LabeledContent("Terheltség határ") {
                        Stepper("\(Int(settings.usageWarn))%", value: $settings.usageWarn, in: 50...95, step: 5)
                    }
                    LabeledContent("Hőmérséklet határ") {
                        Stepper(Fmt.temp(settings.tempWarn, fahrenheit: settings.fahrenheit), value: $settings.tempWarn, in: 50...105, step: 5)
                    }
                }
            } header: {
                Text("Figyelmeztetések")
            } footer: {
                Text("A határ felett narancssárga, jóval felette piros lesz az érték a menüsorban.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach($settings.metrics) { $m in
                    MetricRow(config: $m, networkBits: m.kind == .network ? $settings.networkBits : nil)
                        .contentShape(Rectangle())
                        .onDrag {
                            dragging = m.kind
                            return NSItemProvider(object: m.kind.rawValue as NSString)
                        }
                        .onDrop(of: [.text], delegate: ReorderDropDelegate(target: m.kind, metrics: $settings.metrics, dragging: $dragging))
                        .contextMenu {
                            Button("Előre a sor elejére") { moveTo(m.kind, 0) }
                            Button("Egyet előre") { move(m.kind, by: -1) }
                            Button("Egyet hátra") { move(m.kind, by: 1) }
                            Button("A sor végére") { moveTo(m.kind, settings.metrics.count - 1) }
                        }
                }
            } header: {
                HStack {
                    Text("Menüsor elemei")
                    Spacer()
                    Button("Alapértelmezett") { settings.resetMetrics() }
                        .buttonStyle(.link).font(.caption)
                }
            } footer: {
                Text("A sorrendet a sorok megfogásával és húzásával állíthatod (vagy jobb klikk). A felirat a kétsoros nézetben az érték fölött jelenik meg. Kattints a menüsorra a részletes adatokért.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text("MacStatus \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Kilépés") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, idealWidth: 540, minHeight: 560, idealHeight: 720)
        .onAppear { loginStatus = LoginItem.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = LoginItem.status
        }
    }

    private func moveTo(_ kind: MetricKind, _ index: Int) {
        guard let i = settings.metrics.firstIndex(where: { $0.kind == kind }) else { return }
        let item = settings.metrics.remove(at: i)
        settings.metrics.insert(item, at: max(0, min(index, settings.metrics.count)))
    }

    private func move(_ kind: MetricKind, by delta: Int) {
        guard let i = settings.metrics.firstIndex(where: { $0.kind == kind }) else { return }
        let j = i + delta
        guard settings.metrics.indices.contains(j) else { return }
        settings.metrics.swapAt(i, j)
    }
}

/// Live reordering: while a row is dragged over another, the list rearranges immediately.
private struct ReorderDropDelegate: DropDelegate {
    let target: MetricKind
    @Binding var metrics: [MetricConfig]
    @Binding var dragging: MetricKind?

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target,
              let from = metrics.firstIndex(where: { $0.kind == d }),
              let to = metrics.firstIndex(where: { $0.kind == target }) else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            metrics.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }

    func dropExited(info: DropInfo) {}
}

private struct MetricRow: View {
    @Binding var config: MetricConfig
    var networkBits: Binding<Bool>? = nil
    @State private var hoveringGrip = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hoveringGrip ? .primary : .tertiary)
                .frame(width: 22, height: 28)
                .contentShape(Rectangle())
                .onHover { hoveringGrip = $0 }
                .modifier(GrabCursor())
                .help("Fogd meg és húzd a kívánt helyre")
            Toggle("", isOn: $config.enabled).labelsHidden()
            Image(systemName: config.kind.symbol)
                .frame(width: 20)
                .foregroundStyle(config.enabled ? .primary : .tertiary)
            VStack(alignment: .leading, spacing: 4) {
                Text(config.kind.title)
                    .foregroundStyle(config.enabled ? .primary : .secondary)
                if config.enabled && !config.kind.options.isEmpty {
                    Picker("", selection: $config.option) {
                        ForEach(Array(config.kind.options.enumerated()), id: \.offset) { Text($0.element).tag($0.offset) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
                if let networkBits {
                    // Unit for network speed (menu bar and dropdown).
                    Picker("Mértékegység", selection: networkBits) {
                        Text("Bájt (MB/s)").tag(false)
                        Text("Bit (Mb/s)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    .help("Hálózati sebesség bájtban (MB/s) vagy bitben (Mb/s)")
                }
            }
            Spacer()
            TextField("", text: Binding(
                get: { config.label },
                set: { config.label = String($0.uppercased().prefix(6)) }),
                prompt: Text(config.kind.defaultLabel))
                .labelsHidden()
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
                .frame(width: 64)
                .disabled(!config.enabled)
                .help("Felirat a menüsorban (max. 6 karakter)")
        }
        .padding(.vertical, 2)
    }
}

/// Open-hand cursor over the drag handle (system pointer style on macOS 15+).
private struct GrabCursor: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.pointerStyle(.grabIdle) } else { content }
    }
}
