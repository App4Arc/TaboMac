import AppKit
import TaboCore

/// The current list of windows, most recently used first.
@MainActor
final class WindowStore {
    let scanner = WindowScanner()
    /// Called after every scan.
    var onUpdate: (() -> Void)?

    private var items: [WindowItem] = []
    private var stacking: [CGWindowID] = []
    private var windowless: [WindowItem] = []
    private var order = RecentOrder()
    private var closing = ClosingCards()
    private var tokens: [NSObjectProtocol] = []
    private var pending: DispatchWorkItem?
    private var lastSpaceChange: TimeInterval?

    func start() {
        guard tokens.isEmpty else { return }
        scanner.onFocus = { [weak self] id in self?.order.touch(id) }
        scanner.onChange = { [weak self] in self?.refreshSoon() }

        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in names {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = name == NSWorkspace.didActivateApplicationNotification ? app?.processIdentifier : nil
                MainActor.assumeIsolated {
                    if name == NSWorkspace.activeSpaceDidChangeNotification {
                        self?.lastSpaceChange = ProcessInfo.processInfo.systemUptime
                    }
                    if let pid { self?.scanner.reportFocus(of: pid) }
                    self?.refreshSoon()
                }
            })
        }
        refresh()
        if let front = NSWorkspace.shared.frontmostApplication { scanner.reportFocus(of: front.processIdentifier) }
    }

    func stop() {
        for token in tokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        tokens = []
        pending?.cancel()
    }

    /// Several changes often arrive together, so wait a moment and scan once.
    func refreshSoon(after delay: TimeInterval = 0.2) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    static func runningApps() -> [AppRef] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0 != .current }
            .map { AppRef(pid: $0.processIdentifier, name: $0.localizedName ?? "App", isHidden: $0.isHidden,
                          launched: $0.launchDate) }
    }

    func refresh() {
        scanner.scan(Self.runningApps(), recent: order.ids, lastSpaceChange: lastSpaceChange) { [weak self] result in
            guard let self else { return }
            items = result.items
            stacking = result.stacking
            order.keep(only: Set(result.items.compactMap(\.window)).union(result.stacking))
            // Finder always runs, so without windows there is nothing to show.
            let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
            closing.scanned(cards: Set(result.items.map(\.id)), running: Set(Self.runningApps().map(\.pid)),
                            at: ProcessInfo.processInfo.systemUptime)
            windowless = result.windowless.filter { $0.pid != finder || result.elsewhere[$0.pid] != nil }.map {
                let away = result.elsewhere[$0.pid]
                return WindowItem(window: nil, pid: $0.pid, appName: $0.name, title: "", size: away?.size ?? .zero,
                                  isMinimized: false, isHidden: $0.isHidden, elsewhere: away?.id, launched: $0.launched)
            }.sorted { ($0.appName.lowercased(), $0.pid) < ($1.appName.lowercased(), $1.pid) }
            onUpdate?()
        }
    }

    /// Takes a card away at once, before its window is gone.
    func beginClosing(_ item: WindowItem, app: Bool) {
        closing.begin(item.id, pid: item.pid, app: app)
        onUpdate?()
    }

    func endClosing(_ item: WindowItem, worked: Bool) {
        closing.end(item.id, pid: item.pid, worked: worked, at: ProcessInfo.processInfo.systemUptime)
        refresh()
        if worked { DispatchQueue.main.asyncAfter(deadline: .now() + ClosingCards.lag + 0.1) { [weak self] in self?.refresh() } }
    }

    private func isShown(_ item: WindowItem) -> Bool {
        !closing.hides(item.id, pid: item.pid, isWindow: item.window != nil)
    }

    /// Windows first, then running apps that have none.
    var ordered: [WindowItem] {
        let defaults = UserDefaults.standard
        let minimized = defaults.bool(forKey: Prefs.showMinimized)
        let hidden = defaults.bool(forKey: Prefs.showHidden)
        let visible = items.filter { isShown($0) && (minimized || !$0.isMinimized) && (hidden || !$0.isHidden) }
        let byID = Dictionary(visible.compactMap { item in item.window.map { ($0, item) } }, uniquingKeysWith: { a, _ in a })
        let windows = order.sort(visible.compactMap(\.window), fallback: stacking).compactMap { byID[$0] }
        return windows + (defaults.bool(forKey: Prefs.showWindowless) ? windowless.filter(isShown) : [])
    }

    /// Every window of some processes, also minimized and hidden ones, most
    /// recently used first. Including one that macOS lets us see but not reach.
    func windows(of pids: Set<pid_t>) -> [WindowItem] {
        let mine = items.filter { pids.contains($0.pid) && isShown($0) }
        let byID = Dictionary(mine.compactMap { item in item.window.map { ($0, item) } }, uniquingKeysWith: { a, _ in a })
        return order.sort(mine.compactMap(\.window), fallback: stacking).compactMap { byID[$0] }
            + windowless.filter { pids.contains($0.pid) && $0.isElsewhere && isShown($0) }
    }

    func bringForward(_ item: WindowItem) {
        if let window = item.window {
            order.touch(window)
            scanner.bringForward(item, from: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        } else {
            scanner.open(item)
        }
        refreshSoon()
    }
}
