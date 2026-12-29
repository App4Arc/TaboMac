import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tap = KeyboardTap()
    private let store = WindowStore()
    private let status = PermissionStatus()
    private let extras = ExtrasStatus()
    private let previews = Previews()
    private lazy var actions = WindowActions(store: store)
    private lazy var switcher = SwitcherController(store: store, tap: tap, previews: previews, actions: actions)
    private lazy var dock = DockPanelController(store: store, previews: previews, actions: actions)
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var permissionTimer: Timer?
    private var setup: SetupWindow?
    private var updateWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        if Installer.place == .temporary {
            let setup = SetupWindow()
            self.setup = setup
            return setup.show()
        }
        if Installer.handOver() { return }
        let isFirstRun = LoginItem.shared.turnOnOnce()
        addMenuBarIcon()
        Updates.shared.start()
        switcher.onBegin = { [weak self] in self?.dock.dismiss() }
        dock.isBlocked = { [weak self] in self?.switcher.isActive ?? false }
        store.onUpdate = { [weak self] in
            self?.switcher.storeUpdated()
            self?.dock.storeUpdated()
        }
        tap.setTriggers(Shortcut.current.triggers)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: UserDefaults.didChangeNotification, object: nil)
        checkPermissions()
        // The first run shows that it works, and that it opens at login.
        // The setup assistant has said so already.
        Installer.afterSetup { [weak self] hadSetup in
            guard let self, !tap.isRunning || (isFirstRun && !hadSetup) else { return }
            openSettings()
        }

        // Permissions can change at any time, and macOS sends no notice.
        // Stopping the tap when access is taken away matters: a tap without
        // permission can make the whole keyboard feel stuck.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPermissions() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    /// Opening the app again shows Settings, since there is no Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    private func checkPermissions() {
        status.update()
        if status.access == .denied {
            if tap.isRunning {
                switcher.cancel()
                tap.stop()
                store.stop()
            }
        } else if !tap.isRunning, tap.start() {
            store.start()
        }
        dock.update(isAllowed: tap.isRunning)
        if !status.canCapture { previews.removeAll() }
        if settingsWindow?.isVisible == true {
            extras.update()
            LoginItem.shared.update()
        }
    }

    @objc private func settingsChanged() {
        DispatchQueue.main.async { [self] in 
            tap.setTriggers(Shortcut.current.triggers)
            dock.update(isAllowed: tap.isRunning)
        }
    }

    // MARK: Menu bar

    private func addMenuBarIcon() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "TaboMac")
        let menu = NSMenu()
        let update = menu.addItem(withTitle: "Download New Version…", action: #selector(downloadUpdate), keyEquivalent: "")
        update.target = self
        updateWatch = Updates.shared.$found.sink { found in
            MainActor.assumeIsolated { update.isHidden = found == nil }
        }
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "About TaboMac", action: #selector(openAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit TaboMac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func downloadUpdate() { Updates.shared.download() }

    @objc private func openAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: Credit.about])
    }

    @objc private func openSettings() {
        extras.update()
        LoginItem.shared.update()
        if settingsWindow == nil {
            let view = SettingsView(status: status, extras: extras, relaunch: { [weak self] in self?.relaunch() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "TaboMac"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    private func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Installer.home, configuration: config) { app, _ in
            guard app != nil else { return }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
