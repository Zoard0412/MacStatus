import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings.shared
    private let monitor = SystemMonitor()
    private var statusBar: StatusBarController?
    private var settingsWindow: NSWindow?
    private var settingsCloseObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var currentInterval: Double = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bar = StatusBarController(settings: settings)
        statusBar = bar
        bar.onOpenSettings = { [weak self] in self?.showSettings() }
        bar.onMenuOpenChanged = { [weak self] open in
            guard let self else { return }
            self.updateDemand()
            if open { self.monitor.refreshNow() }
        }
        monitor.onUpdate = { [weak bar] s in bar?.update(s) }

        updateDemand()
        currentInterval = settings.interval
        monitor.start(interval: settings.interval)

        // React to settings changes (objectWillChange fires before the new value is stored → hop once).
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.applySettings() }
            .store(in: &cancellables)

        // No sampling while the system or the displays sleep.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.monitor.pause() }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.monitor.resume() }
        }

        if settings.isFirstLaunch {
            settings.markLaunched()
            settings.loginItemPending = true   // start with the system by default
            showSettings()
        }
        // Registering from Downloads or a disk image would leave a dead login item behind once the app is moved.
        if settings.loginItemPending, Bundle.main.bundlePath.contains("/Applications/") {
            settings.loginItemPending = false
            LoginItem.setEnabled(true)
        }

        if CommandLine.arguments.contains("--settings") { showSettings() }
        if CommandLine.arguments.contains("--settings-cycle") {   // diagnostics: open + close settings
            showSettings()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.settingsWindow?.performClose(nil) }
        }
        if CommandLine.arguments.contains("--open-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { bar.openMenuForTesting() }
        }
    }

    /// Launching the app again (Finder, Spotlight, Launchpad) while it runs opens the settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private func applySettings() {
        statusBar?.renderBar(force: true)
        statusBar?.languageChanged()
        settingsWindow?.title = Str.settingsTitle
        updateDemand()
        if settings.interval != currentInterval {
            currentInterval = settings.interval
            monitor.start(interval: settings.interval)
        }
    }

    private func updateDemand() {
        monitor.setDemand(.init(metrics: settings.enabledKinds, detailed: statusBar?.isMenuOpen ?? false))
    }

    private func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings))
            let w = NSWindow(contentViewController: host)
            w.title = Str.settingsTitle
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 560, height: 720))
            w.center()
            w.setFrameAutosaveName("MacStatusSettings")
            settingsWindow = w
            // Free the SwiftUI view hierarchy when the window closes (it is rebuilt on next open),
            // so the app goes back to its small background footprint.
            settingsCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                guard let self else { return }
                if let o = self.settingsCloseObserver { NotificationCenter.default.removeObserver(o) }
                self.settingsCloseObserver = nil
                DispatchQueue.main.async {
                    self.settingsWindow?.contentViewController = nil
                    self.settingsWindow = nil
                }
            }
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
