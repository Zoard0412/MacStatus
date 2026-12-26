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
            button.setAccessibilityLabel(Str.accessibility)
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

    func languageChanged() { item.button?.setAccessibilityLabel(Str.accessibility) }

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

    typealias Section = (title: String, rows: [(String, String)])

    static func sections(_ s: Snapshot, settings: Settings) -> [Section] {
        let f = settings.fahrenheit, bits = settings.networkBits
        var out: [Section] = []

        var cpu: [(String, String)] = [
            (Str.load, Fmt.percent(s.cpuUsage)),
            (Str.userSystem, "\(Fmt.percent(s.cpuUser)) / \(Fmt.percent(s.cpuSystem))"),
            (Str.tempAverage, Fmt.temp(s.cpuTempAvg, fahrenheit: f)),
            (Str.tempMax, Fmt.temp(s.cpuTempMax, fahrenheit: f)),
        ]
        cpu.append((Str.loadAverage, s.loadAverage.map { [$0.0, $0.1, $0.2].map { Fmt.number($0, decimals: 2) }.joined(separator: "  ") } ?? "–"))
        cpu.append((Str.uptime, Fmt.uptime(s.uptime)))
        out.append((Str.processor, cpu))

        out.append((Str.graphics, [
            (Str.load, Fmt.percent(s.gpuUsage)),
            (Str.temperature, Fmt.temp(s.gpuTemp, fahrenheit: f)),
        ]))

        out.append((Str.memory, [
            (Str.used, "\(Fmt.bytes(s.memUsed, binary: true)) / \(Fmt.bytes(s.memTotal, binary: true))  (\(Fmt.percent(s.memUsedPercent)))"),
            (Str.apps, Fmt.bytes(s.memApp, binary: true)),
            (Str.wiredCompressed, "\(Fmt.bytes(s.memWired, binary: true)) / \(Fmt.bytes(s.memCompressed, binary: true))"),
            (Str.memoryPressure, {
                let name: String
                switch s.memPressureLevel { case 1: name = Str.pressureNormal; case 2: name = Str.pressureWarning; case 4: name = Str.pressureCritical; default: name = "–" }
                return s.memPressure.map { "\(name)  (\(Fmt.percent($0)))" } ?? name
            }()),
            (Str.swap, Fmt.bytes(s.swapUsed, binary: true)),
        ]))

        var net: [(String, String)] = [
            (Str.download, Fmt.rate(s.netIn, bits: bits)),
            (Str.upload, Fmt.rate(s.netOut, bits: bits)),
        ]
        net.append((Str.interface, s.netInterface.map { $0 + (s.netAddress.map { "  \($0)" } ?? "") } ?? "–"))
        net.append((Str.totalSinceBoot, "↓ \(Fmt.bytes(s.netTotalIn))  ↑ \(Fmt.bytes(s.netTotalOut))"))
        out.append((Str.network, net))

        out.append((Str.storage + (s.diskName.map { " – \($0)" } ?? ""), [
            (Str.diskUsed, "\(Fmt.percent(s.diskUsedPercent))  (\(Fmt.bytes(s.diskTotal.flatMap { t in s.diskFree.map { t - min($0, t) } })) / \(Fmt.bytes(s.diskTotal)))"),
            (Str.diskFree, Fmt.bytes(s.diskFree)),
            (Str.read, Fmt.rate(s.diskRead, bits: false)),
            (Str.write, Fmt.rate(s.diskWrite, bits: false)),
            (Str.ssdTemperature, Fmt.temp(s.ssdTemp, fahrenheit: f)),
        ]))

        if let b = s.battery {
            let state: String
            switch b.state {
            case .discharging: state = Str.onBattery
            case .charging: state = Str.charging
            case .charged: state = Str.charged
            case .acNotCharging: state = Str.notCharging
            }
            let remaining: String
            switch b.state {
            case .discharging: remaining = Fmt.duration(minutes: b.minutesRemaining)
            case .charging: remaining = Fmt.duration(minutes: b.minutesRemaining) + " " + Str.untilFull
            default: remaining = "–"
            }
            // Fixed set of rows so the open menu only updates values, never its layout.
            let rows: [(String, String)] = [
                (Str.chargeLevel, "\(b.percent)%"),
                (Str.state, state),
                (Str.timeRemaining, remaining),
                (Str.power, b.watts.map { Fmt.number(abs($0), decimals: 1) + " W" + " " + ($0 >= 0 ? Str.drawing : Str.chargingPower) } ?? "–"),
                (Str.charger, b.adapterWatts.map { "\($0) W" } ?? "–"),
                (Str.batteryHealth, b.healthPercent.map { "\($0)%" } ?? "–"),
                (Str.cycles, b.cycleCount.map { "\($0)" } ?? "–"),
                (Str.batteryTemperature, Fmt.temp(b.temperature, fahrenheit: f)),
            ]
            out.append((Str.battery, rows))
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
        let secs = Self.sections(snapshot, settings: settings)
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
        menu.addItem(makeItem(Str.openActivityMonitor, #selector(openActivityMonitor), key: ""))
        menu.addItem(makeItem(Str.settingsMenu, #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(makeItem(Str.quitApp, #selector(quit), key: "q"))
    }

    private func updateMenuValues() {
        let secs = Self.sections(snapshot, settings: settings)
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
    static let width: CGFloat = 340
    private let labelField: NSTextField
    private let valueField: NSTextField

    /// Width the row needs to show both texts in full.
    var neededWidth: CGFloat { labelField.intrinsicContentSize.width + valueField.intrinsicContentSize.width + 40 }

    init(label: String, value: String) {
        labelField = NSTextField(labelWithString: label)
        valueField = NSTextField(labelWithString: value)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 20))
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
