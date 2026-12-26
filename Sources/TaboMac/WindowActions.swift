import AppKit
import TaboCore

/// What the buttons on the cards do, the same for the switcher and the Dock panel.
@MainActor
final class WindowActions {
    private let store: WindowStore
    /// Apps being quit, so that a second click doesn't start over.
    private var quitting: Set<pid_t> = []

    var choice: () -> LastWindowChoice = {
        LastWindowChoice(rawValue: UserDefaults.standard.string(forKey: Prefs.lastWindow) ?? "") ?? .quit
    }

    init(store: WindowStore) { self.store = store }

    static func shown(_ item: WindowItem) -> Set<WindowButton> {
        // A running app with no window of its own may be part of macOS.
        if item.window == nil, isProtected(item) { return [] }
        return WindowButton.shown(hasWindow: item.window != nil, isElsewhere: item.isElsewhere,
                                  isMinimized: item.isMinimized, isHidden: item.isHidden)
    }

    func press(_ button: WindowButton, _ item: WindowItem) {
        guard Self.shown(item).contains(button) else { return }
        switch button {
        case .close: close(item)
        case .minimize:
            store.scanner.setMinimized(item, !item.isMinimized)
            refreshAfterAnimation()
        case .resize: snap(.fill, item)
        }
    }

    /// Soon, and again when any animation is over and the app's list is right.
    private func refreshAfterAnimation() {
        store.refreshSoon(after: 0.35)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [store] in store.refresh() }
    }

    // MARK: Size and place

    func snap(_ snap: Snap, _ item: WindowItem) {
        guard item.canResize, Self.shown(item).contains(.resize) else { return }
        // Accessibility counts from the top of the first screen.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
        let screens = NSScreen.screens.map { (frame: flip($0.frame), free: flip($0.visibleFrame)) }
        store.scanner.resize(item, snap, screens: screens) { [weak self] in self?.store.refresh() }
    }

    // MARK: Closing and quitting

    /// The process a card was made for. Process ids are used again, so the
    /// start time has to match as well.
    private static func app(of item: WindowItem) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: item.pid), !app.isTerminated, app != .current,
              app.launchDate == item.launched else { return nil }
        return app
    }

    private static func isProtected(_ item: WindowItem) -> Bool {
        guard let app = app(of: item) else { return true }
        return ClosePlan.isProtected(bundleID: app.bundleIdentifier, path: app.bundleURL?.path, own: Bundle.main.bundleIdentifier)
    }

    private func close(_ item: WindowItem) {
        guard !quitting.contains(item.pid), Self.app(of: item) != nil else { return }
        let mayQuit = !Self.isProtected(item) && (choice() != .closeOnly || item.window == nil)
        store.beginClosing(item, app: false)
        Task {
            var facts = await store.scanner.facts(item)
            guard let app = Self.app(of: item) else { return store.endClosing(item, worked: true) }
            facts.isProtected = Self.isProtected(item)
            switch ClosePlan.make(facts, choice: choice()) {
            case .nothing: store.endClosing(item, worked: false)
            case .closeWindow:
                store.scanner.close(item)
                store.endClosing(item, worked: await isGone(item))
            case .forceQuit:
                store.beginClosing(item, app: mayQuit)
                app.forceTerminate()
                store.endClosing(item, worked: true)
            case .quit, .closeThenLook:
                quitting.insert(item.pid)
                store.beginClosing(item, app: mayQuit)
                let worked = await quit(app, item, wasUncertain: facts.isUncertain)
                quitting.remove(item.pid)
                store.endClosing(item, worked: worked)
            }
        }
    }

    /// Whether a window went away. One that asks something first does not.
    private func isGone(_ item: WindowItem) async -> Bool {
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            let look = await store.scanner.look(after: item)
            if !look.isWindowOpen { return true }
            if look.hasDialog { return false }
        }
        return false
    }

    /// True if nothing of the card is left to show.
    private func quit(_ app: NSRunningApplication, _ item: WindowItem, wasUncertain: Bool) async -> Bool {
        if item.window != nil { store.scanner.close(item) }
        var watch = QuitWatch(at: ProcessInfo.processInfo.systemUptime, wasUncertain: wasUncertain)
        while true {
            try? await Task.sleep(nanoseconds: 100_000_000)
            var look = await store.scanner.look(after: item)
            // `app` stands for this one process, even if its id is used again.
            look.isRunning = !app.isTerminated
            switch watch.next(look, at: ProcessInfo.processInfo.systemUptime) {
            case .wait: break
            case .quit:
                if wasUncertain, choice() == .forceQuit { app.forceTerminate() } else { app.terminate() }
            case .force:
                app.forceTerminate()
                return true
            case .showUser:
                if item.window != nil, look.isWindowOpen { store.bringForward(item) } else { app.activate() }
                return false
            case .done: return app.isTerminated || !look.isWindowOpen
            }
        }
    }
}
