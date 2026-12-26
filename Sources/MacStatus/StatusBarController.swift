import AppKit
import QuartzCore

/// Owns the menu bar item: renders the compact readout and the detailed dropdown menu.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let item: NSStatusItem
    private let menu = NSMenu()
    private var snapshot = Snapshot()
    private var lastCells: [BarCell]?
    private var lastStyleKey = ""
    private var lastAppearanceName = ""
    private var lastRenderUptime: TimeInterval = 0
    private var occlusionObserver: NSObjectProtocol?
    private var rowViews: [String: InfoRowView] = [:]
    private var menuStructure: [String] = []
    private(set) var isMenuOpen = false

    var onOpenSettings: (() -> Void)?
    var onMenuOpenChanged: ((Bool) -> Void)?

    init(settings: Settings) {
        self.settings = settings
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.autosaveName = "MacStatusItem"
        item.behavior = []
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel("MacStatus rendszerinformációk")
            // No effectiveAppearance KVO: on macOS 27 it flips between the menu bar's appearance and the
            // app's own several times a second, which caused a redraw loop. The appearance is checked on
            // every regular refresh instead (see updateMenuBarDark).
        }
        // Redraw immediately when the menu bar becomes visible again.
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let win = self.item.button?.window, (note.object as? NSWindow) === win,
                  win.occlusionState.contains(.visible) else { return }
            self.renderBar(force: true)
        }
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        renderBar(force: true)
    }

    func update(_ s: Snapshot) {
        snapshot = s
        renderBar(force: false)
        if isMenuOpen { updateMenuValues() }
    }

    // MARK: - Menu bar readout

    /// Whether the menu bar is dark. Only the menu bar's own (vibrant) appearance is trusted; the button
    /// sometimes transiently reports the app appearance (e.g. DarkAqua), which is ignored.
    private var menuBarDark = true
    private func updateMenuBarDark(_ button: NSStatusBarButton) {
        let appearance = button.effectiveAppearance
        let name = appearance.name
        guard name == .vibrantDark || name == .vibrantLight ||
              name.rawValue.contains("Vibrant") else { return }
        let dark = BarRenderer.isDark(appearance)
        if dark != menuBarDark || lastAppearanceName.isEmpty {
            menuBarDark = dark
            lastAppearanceName = name.rawValue
            // Diagnostics only: `defaults read local.macstatus.MacStatus lastMenuBarAppearance`
            UserDefaults.standard.set("\(name.rawValue) dark=\(dark)", forKey: "lastMenuBarAppearance")
        }
    }

    func renderBar(force: Bool) {
        guard let button = item.button else { return }
        let cells = BarRenderer.cells(for: snapshot, settings: settings)
        updateMenuBarDark(button)
        // Dark/light is part of the key: a wallpaper change can flip the menu bar between light and dark.
        let styleKey = "\(settings.layout.rawValue)|\(settings.colorWarnings)|\(settings.networkBits)|\(settings.contrast.rawValue)|\(BarRenderer.strengthStep(settings.labelStrength))|\(menuBarDark)"
        if !force, cells == lastCells, styleKey == lastStyleKey { return }
        // Menu bar hidden (full-screen app, other Space): nothing to draw. Still render at least every
        // 30 s so a wrong visibility report can never freeze the readout.
        let now = ProcessInfo.processInfo.systemUptime
        if !force, let win = button.window, !win.occlusionState.contains(.visible), now - lastRenderUptime < 30 {
            return
        }
        lastRenderUptime = now
        lastCells = cells
        lastStyleKey = styleKey

        if cells.isEmpty {
            let img = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "MacStatus")
            img?.isTemplate = true
            button.image = img
            return
        }
        let height = max(18, NSStatusBar.system.thickness)
        // Pre-rendered bitmap: the system may redisplay the button often (translucent menu bar),
        // and a bitmap is just copied instead of re-running all text and shadow drawing.
        button.image = BarRenderer.image(cells: cells, layout: settings.layout,
                                         colors: settings.colorWarnings, labelStrength: settings.labelStrength,
                                         contrast: settings.contrast, height: height,
                                         appearance: NSAppearance(named: menuBarDark ? .darkAqua : .aqua) ?? button.effectiveAppearance,
                                         scale: button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }

    // MARK: - Dropdown menu

    private typealias Section = (title: String, rows: [(String, String)])

    private func sections(_ s: Snapshot) -> [Section] {
        let f = settings.fahrenheit, bits = settings.networkBits
        var out: [Section] = []

        var cpu: [(String, String)] = [
            ("Terheltség", Fmt.percent(s.cpuUsage)),
            ("Felhasználó / rendszer", "\(Fmt.percent(s.cpuUser)) / \(Fmt.percent(s.cpuSystem))"),
            ("Hőmérséklet (átlag)", Fmt.temp(s.cpuTempAvg, fahrenheit: f)),
            ("Hőmérséklet (max)", Fmt.temp(s.cpuTempMax, fahrenheit: f)),
        ]
        cpu.append(("Átlagterhelés", s.loadAverage.map { [$0.0, $0.1, $0.2].map { Fmt.number($0, decimals: 2) }.joined(separator: "  ") } ?? "–"))
        cpu.append(("Üzemidő", Fmt.uptime(s.uptime)))
        out.append(("Processzor", cpu))

        out.append(("Grafikus processzor", [
            ("Terheltség", Fmt.percent(s.gpuUsage)),
            ("Hőmérséklet", Fmt.temp(s.gpuTemp, fahrenheit: f)),
        ]))

        out.append(("Memória", [
            ("Használt", "\(Fmt.bytes(s.memUsed, binary: true)) / \(Fmt.bytes(s.memTotal, binary: true))  (\(Fmt.percent(s.memUsedPercent)))"),
            ("Alkalmazások", Fmt.bytes(s.memApp, binary: true)),
            ("Rögzített / tömörített", "\(Fmt.bytes(s.memWired, binary: true)) / \(Fmt.bytes(s.memCompressed, binary: true))"),
            ("Memórianyomás", {
                let name: String
                switch s.memPressureLevel { case 1: name = "Normál"; case 2: name = "Emelkedett"; case 4: name = "Kritikus"; default: name = "–" }
                return s.memPressure.map { "\(name)  (\(Fmt.percent($0)))" } ?? name
            }()),
            ("Swap", Fmt.bytes(s.swapUsed, binary: true)),
        ]))

        var net: [(String, String)] = [
            ("Letöltés", Fmt.rate(s.netIn, bits: bits)),
            ("Feltöltés", Fmt.rate(s.netOut, bits: bits)),
        ]
        net.append(("Interfész", s.netInterface.map { $0 + (s.netAddress.map { "  \($0)" } ?? "") } ?? "–"))
        net.append(("Összesen (indítás óta)", "↓ \(Fmt.bytes(s.netTotalIn))  ↑ \(Fmt.bytes(s.netTotalOut))"))
        out.append(("Hálózat", net))

        out.append(("Háttértár" + (s.diskName.map { " – \($0)" } ?? ""), [
            ("Foglalt", "\(Fmt.percent(s.diskUsedPercent))  (\(Fmt.bytes(s.diskTotal.flatMap { t in s.diskFree.map { t - min($0, t) } })) / \(Fmt.bytes(s.diskTotal)))"),
            ("Szabad", Fmt.bytes(s.diskFree)),
            ("Olvasás", Fmt.rate(s.diskRead, bits: false)),
            ("Írás", Fmt.rate(s.diskWrite, bits: false)),
            ("SSD hőmérséklet", Fmt.temp(s.ssdTemp, fahrenheit: f)),
        ]))

        if let b = s.battery {
            let state: String
            switch b.state {
            case .discharging: state = "Akkumulátorról"
            case .charging: state = "Töltődik"
            case .charged: state = "Feltöltve, hálózatról"
            case .acNotCharging: state = "Hálózatról, nem tölt"
            }
            let remaining: String
            switch b.state {
            case .discharging: remaining = Fmt.duration(minutes: b.minutesRemaining)
            case .charging: remaining = Fmt.duration(minutes: b.minutesRemaining) + " (teljes töltésig)"
            default: remaining = "–"
            }
            // Fixed set of rows so the open menu only updates values, never its layout.
            let rows: [(String, String)] = [
                ("Töltöttség", "\(b.percent)%"),
                ("Állapot", state),
                ("Hátralévő idő", remaining),
                ("Teljesítmény", b.watts.map { Fmt.number(abs($0), decimals: 1) + " W" + ($0 >= 0 ? " (fogyasztás)" : " (töltés)") } ?? "–"),
                ("Töltő", b.adapterWatts.map { "\($0) W" } ?? "–"),
                ("Akku állapota", b.healthPercent.map { "\($0)%" } ?? "–"),
                ("Ciklusszám", b.cycleCount.map { "\($0)" } ?? "–"),
                ("Akku hőmérséklet", Fmt.temp(b.temperature, fahrenheit: f)),
            ]
            out.append(("Akkumulátor", rows))
        }
        return out
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        onMenuOpenChanged?(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        onMenuOpenChanged?(false)
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        rowViews.removeAll()
        let secs = sections(snapshot)
        menuStructure = secs.flatMap { sec in [sec.title] + sec.rows.map { sec.title + "|" + $0.0 } }
        for (i, sec) in secs.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            menu.addItem(NSMenuItem.sectionHeader(title: sec.title))
            for (label, value) in sec.rows {
                let row = InfoRowView(label: label, value: value)
                let mi = NSMenuItem()
                mi.view = row
                menu.addItem(mi)
                rowViews[sec.title + "|" + label] = row
            }
        }
        menu.addItem(.separator())
        menu.addItem(makeItem("Tevékenységfigyelő megnyitása", #selector(openActivityMonitor), key: ""))
        menu.addItem(makeItem("Beállítások…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(makeItem("Kilépés a MacStatusból", #selector(quit), key: "q"))
    }

    private func updateMenuValues() {
        let secs = sections(snapshot)
        let structure = secs.flatMap { sec in [sec.title] + sec.rows.map { sec.title + "|" + $0.0 } }
        // If rows appeared/disappeared (e.g. details arrived), rebuild the menu in place.
        guard structure == menuStructure else { rebuildMenu(); return }
        for sec in secs {
            for (label, value) in sec.rows { rowViews[sec.title + "|" + label]?.setValue(value) }
        }
    }

    private func makeItem(_ title: String, _ action: Selector, key: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        return mi
    }

    @objc private func openSettings() { onOpenSettings?() }

    @objc private func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

/// A non-interactive "label ........ value" row inside the dropdown.
final class InfoRowView: NSView {
    private let labelField: NSTextField
    private let valueField: NSTextField

    init(label: String, value: String) {
        labelField = NSTextField(labelWithString: label)
        valueField = NSTextField(labelWithString: value)
        super.init(frame: NSRect(x: 0, y: 0, width: 330, height: 20))
        labelField.font = .menuFont(ofSize: 13)
        labelField.textColor = .labelColor
        valueField.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        valueField.textColor = .secondaryLabelColor
        valueField.alignment = .right
        valueField.lineBreakMode = .byTruncatingHead
        for f in [labelField, valueField] {
            f.translatesAutoresizingMaskIntoConstraints = false
            addSubview(f)
        }
        labelField.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            labelField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            labelField.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueField.leadingAnchor.constraint(greaterThanOrEqualTo: labelField.trailingAnchor, constant: 12),
            valueField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            valueField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setValue(_ v: String) {
        if valueField.stringValue != v { valueField.stringValue = v }
    }
}

extension StatusBarController {
    /// Test hook (`--open-menu`): pops the dropdown so it can be screenshotted.
    func openMenuForTesting() { item.button?.performClick(nil) }
}
