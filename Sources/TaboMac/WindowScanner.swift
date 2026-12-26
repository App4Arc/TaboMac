import AppKit
import ApplicationServices
import OSLog
import TaboCore

struct WindowItem: Identifiable, Equatable {
    /// Nil for the card of a running app that has no window.
    let window: CGWindowID?
    let pid: pid_t
    var appName: String
    var title: String
    var size: CGSize
    var isMinimized: Bool
    var isHidden: Bool
    /// For an app card: its largest window on another Space, which macOS let us
    /// see but not reach.
    var elsewhere: CGWindowID?
    /// When its process started, because process ids are used again.
    var launched: Date?
    var canResize = false
    var isElsewhere: Bool { elsewhere != nil }
    /// The window to take a picture of.
    var pictured: CGWindowID? { window ?? elsewhere }
    var isAway: Bool { isMinimized || isHidden }

    /// Apps without a window use negative numbers, so they never clash with windows.
    var id: Int64 { window.map(Int64.init) ?? -Int64(pid) }
}

struct AppRef: Sendable {
    let pid: pid_t
    let name: String
    let isHidden: Bool
    let launched: Date?
}

/// Reads the window list from other apps. Everything here runs on its own
/// queue, so a slow or frozen app never blocks the keyboard or the screen.
final class WindowScanner: @unchecked Sendable {
    struct Result: Sendable {
        var items: [WindowItem]
        /// Window ids on the current Space, front to back.
        var stacking: [CGWindowID]
        /// Running apps with no window to offer.
        var windowless: [AppRef]
        /// For those of them that do have a window somewhere, just out of
        /// reach: the largest one.
        var elsewhere: [pid_t: (id: CGWindowID, size: CGSize)]
    }

    /// Called on the main thread.
    var onFocus: (@MainActor (CGWindowID) -> Void)?
    var onChange: (@MainActor () -> Void)?

    private struct Entry {
        let element: AXUIElement
        var item: WindowItem
        var presence: Presence
    }

    private let queue = DispatchQueue(label: "com.tabomac.scanner", qos: .userInitiated)
    /// Separate, so switching never waits for a scan to finish.
    private let actions = DispatchQueue(label: "com.tabomac.actions", qos: .userInteractive)
    private var switches = 0   // used on `actions` only
    private let lock = NSLock()
    private var elements: [CGWindowID: AXUIElement] = [:]   // guarded by `lock`
    // Used on `queue` only.
    private var known: [CGWindowID: Entry] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var search = AwaySearch()
    /// Things that look like windows from outside but are not, such as toolbars.
    private var rejected: Set<CGWindowID> = []
    private var leftovers = Leftovers<CGWindowID>()
    private let sizing = DispatchQueue(label: "com.tabomac.sizing", qos: .userInteractive)
    private var snapped: [CGWindowID: SnapPlan.Memory] = [:]   // used on `sizing` only
    private var counts: [pid_t: [String: Int]] = [:]   // of the last scan, for `diagnose`
    /// Counts only, never titles.
    private let log = Logger(subsystem: "com.tabomac.app", category: "windows")

    func scan(_ apps: [AppRef], recent: [CGWindowID], lastSpaceChange: TimeInterval?,
              done: @escaping @MainActor (Result) -> Void) {
        queue.async { [self] in
            let result = scanNow(apps, recent: recent, lastSpaceChange: lastSpaceChange)
            DispatchQueue.main.async { done(result) }
            // After reporting, so what is already known never waits for this.
            if findAway(apps, lastSpaceChange: lastSpaceChange) { DispatchQueue.main.async { self.onChange?() } }
        }
    }

    /// Looks for windows on other Spaces that have not been visited since
    /// TaboMac started. True if it found any; the next scan then lists them.
    private func findAway(_ apps: [AppRef], lastSpaceChange: TimeInterval?) -> Bool {
        let all = Self.systemWindows([.optionAll, .excludeDesktopElements])
        let frames = Dictionary(all.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        search.keep(only: Set(frames.keys))
        rejected.formIntersection(frames.keys)
        leftovers.keep(only: Set(frames.keys))
        var foundAny = false

        for app in apps {
            let start = ProcessInfo.processInfo.systemUptime
            let wanted = Set(unlisted(of: app.pid, isHidden: app.isHidden, in: all).filter {
                search.isDue($0, now: start, lastSpaceChange: lastSpaceChange)
            })
            guard !wanted.isEmpty else { continue }
            search.mark(wanted, at: start)

            count("searchWanted", app.pid, wanted.count)
            var left = wanted
            for number in UInt64(0)..<1000 {
                if left.isEmpty || ProcessInfo.processInfo.systemUptime - start > 0.1 { break }
                guard let element = AXUIElement.numbered(number, in: app.pid) else { break }
                AXUIElementSetMessagingTimeout(element, 0.1)
                let role = element.value(kAXRoleAttribute)
                if role.error == .cannotComplete || role.error == .apiDisabled { break }   // frozen, or not allowed
                guard role.value as? String == kAXWindowRole, let id = element.windowID, left.contains(id) else { continue }
                guard let item = Self.read(element, id, app, frames[id]) else {
                    rejected.insert(id)
                    left.remove(id)
                    continue
                }
                AXUIElementSetMessagingTimeout(element, 0.4)
                known[id] = Entry(element: element, item: item, presence: Presence(foundAwayAt: start))
                left.remove(id)
                foundAny = true
            }
            log.notice("Other Spaces: found \(wanted.count - left.count, privacy: .public) of \(wanted.count, privacy: .public) possible windows of app \(app.pid, privacy: .public)")
        }
        return foundAny
    }

    /// Windows of an app that are open on some Space, but that the app did not
    /// tell us about. Some turn out not to be real windows, such as toolbars.
    private func unlisted(of pid: pid_t, isHidden: Bool, in all: [SystemWindow]) -> [CGWindowID] {
        let now = ProcessInfo.processInfo.systemUptime
        return all.filter { window in
            guard window.pid == pid, known[window.id] == nil, !rejected.contains(window.id), window.frame.width >= 100,
                  window.frame.height >= 100, Spaces.isOnAny(window.id) == true else { return false }
            if window.isOnScreen {
                leftovers.sawOpen(window.id)
            } else if !isHidden, Self.isLeftover(window) {
                leftovers.sawUndrawn(window.id, at: now)
                return false
            } else if leftovers.contains(window.id) {
                return false
            }
            return !isBar(window, in: all)
        }.map(\.id)
    }

    private func isBar(_ window: SystemWindow, in all: [SystemWindow]) -> Bool {
        guard let space = Spaces.fullScreen(of: window.id) else { return false }
        return all.contains {
            $0.pid == window.pid && $0.id != window.id && known[$0.id] != nil && FullScreenBar.isBar(window.frame, of: $0.frame)
                && Spaces.fullScreen(of: $0.id) == space
        }
    }

    /// For a window its app doesn't list, of an app that isn't hidden. If it
    /// belongs to the Space on show and still isn't drawn, it was closed, and
    /// the app merely keeps it. Windows made for every Space do that.
    private static func isLeftover(_ window: SystemWindow) -> Bool {
        !window.isOnScreen && Spaces.isOnCurrent(window.id) == true
    }

    private func scanNow(_ apps: [AppRef], recent: [CGWindowID], lastSpaceChange: TimeInterval?) -> Result {
        let now = ProcessInfo.processInfo.systemUptime
        let onScreen = Self.systemWindows([.optionOnScreenOnly, .excludeDesktopElements])
        let all = Self.systemWindows([.optionAll, .excludeDesktopElements])
        let frames = Dictionary(all.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })

        let drawn = Set(onScreen.map(\.id))

        var next: [CGWindowID: Entry] = [:]
        var listed: Set<CGWindowID> = []
        var closed: Set<CGWindowID> = []
        var unsure: Set<pid_t> = []
        counts = [:]

        for app in apps {
            let axApp = AXUIElement.app(app.pid)
            observe(app.pid, axApp)

            let answer = axApp.value(kAXWindowsAttribute)
            for window in answer.value as? [AXUIElement] ?? [] {
                AXUIElementSetMessagingTimeout(window, 0.4)
                count("listed", app.pid)
                guard let id = window.windowID else { count("skippedNoWindowNumber", app.pid); continue }
                guard let item = Self.read(window, id, app, frames[id]) else {
                    count("skippedNotAWindow", app.pid)
                    rejected.insert(id)
                    continue
                }
                rejected.remove(id)
                leftovers.sawOpen(id)
                next[id] = Entry(element: window, item: item, presence: Presence(listedAt: now))
                listed.insert(id)
            }

            // Apps only list windows on the current Space, so remember the ones
            // seen earlier for as long as macOS says they still exist.
            let noAnswer = answer.error == .cannotComplete   // frozen or very busy app
            if noAnswer || answer.error == .apiDisabled { unsure.insert(app.pid) }
            for (id, old) in known where old.item.pid == app.pid && next[id] == nil && frames[id] != nil {
                var entry = old
                if noAnswer {
                    listed.insert(id)
                } else {
                    let title = old.element.value(kAXTitleAttribute)
                    if title.error == .invalidUIElement { continue }
                    if let text = title.value as? String { entry.item.title = Limits.text(text) }
                    if let flag = old.element.value(kAXMinimizedAttribute).value as? Bool {
                        if entry.item.isMinimized, !flag, Spaces.isOnAny(id) == true {
                            entry.presence.broughtBack(isOnCurrentSpace: Spaces.isOnCurrent(id) != false)
                        }
                        entry.item.isMinimized = flag
                    }
                    // Still drawn: on its way to or from the Dock, not closed.
                    if !entry.presence.missing(at: now, lastSpaceChange: lastSpaceChange), !drawn.contains(id) { closed.insert(id) }
                    // On no Space at all: closed while we were elsewhere.
                    if !entry.item.isMinimized, !app.isHidden, Spaces.isOnAny(id) == false { closed.insert(id) }
                }
                if let size = frames[id]?.size { entry.item.size = size }
                entry.item.isHidden = app.isHidden
                next[id] = entry
            }
        }

        let running = Set(apps.map(\.pid))
        for (pid, observer) in observers where !running.contains(pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers[pid] = nil
        }

        for id in closed { if let pid = next[id]?.item.pid { count("skippedClosed", pid) } }
        known = next   // includes closed ones, in case a late Space notice brings them back
        lock.withLock { elements = next.mapValues(\.element) }

        let present = next.filter { !closed.contains($0.key) }
        let tabs = TabFilter.backgroundTabs(present.map { id, entry in
            .init(id: id, pid: entry.item.pid, frame: frames[id] ?? .null, listed: listed.contains(id),
                  onSpace: Spaces.isOnAny(id) == true)
        }, recent: recent)
        for id in tabs { if let pid = present[id]?.item.pid { count("skippedBackgroundTab", pid) } }
        let offered = present.filter { !tabs.contains($0.key) }
        for (id, entry) in offered {
            count("offered", entry.item.pid)
            if !listed.contains(id) { count("offeredFromOtherSpaces", entry.item.pid) }
            if entry.item.isMinimized { count("offeredMinimized", entry.item.pid) }
        }

        // Not yet if a window may still turn up on another Space.
        var elsewhere: [pid_t: (id: CGWindowID, size: CGSize)] = [:]
        for app in apps {
            let outOfReach = unlisted(of: app.pid, isHidden: app.isHidden, in: all)
            elsewhere[app.pid] = outOfReach.compactMap { id in frames[id].map { (id: id, size: $0.size) } }
                .max { $0.size.width * $0.size.height < $1.size.width * $1.size.height }
            if outOfReach.contains(where: { !search.wasSearched($0) }) { unsure.insert(app.pid) }
        }
        let windowless = Set(WindowlessApps.pids(running: apps.map(\.pid), withWindows: Set(offered.values.map(\.item.pid)),
                                                 unsure: unsure))
        return Result(items: offered.values.map(\.item).sorted { $0.id > $1.id }, stacking: onScreen.map(\.id),
                      windowless: apps.filter { windowless.contains($0.pid) }, elsewhere: elsewhere)
    }

    private func count(_ what: String, _ pid: pid_t, _ by: Int = 1) { counts[pid, default: [:]][what, default: 0] += by }

    #if DEBUG
    /// One full round of scanning, as counts per app.
    func diagnose(_ apps: [AppRef]) -> (counts: [pid_t: [String: Int]], items: [WindowItem], scanMs: Int, searchMs: Int) {
        queue.sync {
            let start = ProcessInfo.processInfo.systemUptime
            _ = scanNow(apps, recent: [], lastSpaceChange: nil)
            let scanned = ProcessInfo.processInfo.systemUptime
            _ = findAway(apps, lastSpaceChange: nil)
            let searched = ProcessInfo.processInfo.systemUptime
            let searchCounts = counts
            let result = scanNow(apps, recent: [], lastSpaceChange: nil)
            let all = Self.systemWindows([.optionAll, .excludeDesktopElements])
            for app in apps { counts[app.pid, default: [:]]["stillUnlisted"] = unlisted(of: app.pid, isHidden: app.isHidden, in: all).count }
            for (pid, found) in searchCounts {
                for (what, n) in found where what.hasPrefix("search") { counts[pid, default: [:]][what] = n }
            }
            for app in result.windowless {
                counts[app.pid, default: [:]][result.elsewhere[app.pid] != nil ? "appCardElsewhere" : "appCard"] = 1
            }
            return (counts, result.items, Int((scanned - start) * 1000), Int((searched - scanned) * 1000))
        }
    }
    #endif

    /// Nil for things that are not real windows, such as palettes and popovers.
    private static func read(_ window: AXUIElement, _ id: CGWindowID, _ app: AppRef, _ frame: CGRect?) -> WindowItem? {
        let title = Limits.text(window.string(kAXTitleAttribute) ?? "")
        let minimized = window.bool(kAXMinimizedAttribute)
        let size = frame?.size ?? .zero
        switch window.string(kAXSubroleAttribute) {
        case kAXStandardWindowSubrole, kAXDialogSubrole: break
        // Some apps with home-made windows don't say what kind they are.
        case kAXUnknownSubrole, nil:
            guard !title.isEmpty, size.width >= 200, size.height >= 100 else { return nil }
        default: return nil
        }
        return WindowItem(window: id, pid: app.pid, appName: app.name, title: title, size: size,
                          isMinimized: minimized, isHidden: app.isHidden, launched: app.launched,
                          canResize: window.isSettable(kAXSizeAttribute) || window.bool("AXFullScreen"))
    }

    private typealias SystemWindow = (id: CGWindowID, pid: pid_t, frame: CGRect, isOnScreen: Bool)

    private static func systemWindows(_ options: CGWindowListOption) -> [SystemWindow] {
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return (id, pid, frame, info[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
    }

    // MARK: Focus tracking

    /// Asks an app which of its windows is in use, and reports it.
    func reportFocus(of pid: pid_t) {
        queue.async { [self] in
            if let id = AXUIElement.app(pid).element(kAXFocusedWindowAttribute)?.windowID { sendFocus(id) }
        }
    }

    private func sendFocus(_ id: CGWindowID) {
        DispatchQueue.main.async { [self] in onFocus?(id) }
    }

    private func observe(_ pid: pid_t, _ axApp: AXUIElement) {
        guard observers[pid] == nil else { return }
        let callback: AXObserverCallback = { _, _, notification, info in
            guard let info else { return }
            Unmanaged<WindowScanner>.fromOpaque(info).takeUnretainedValue().received(notification as String)
        }
        var created: AXObserver?
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        // An app that is still starting refuses this. The next scan tries again.
        guard AXObserverAddNotification(observer, axApp, kAXFocusedWindowChangedNotification as CFString, me) == .success
        else { return }
        AXObserverAddNotification(observer, axApp, kAXWindowCreatedNotification as CFString, me)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    /// Runs on the main thread, where the observers deliver.
    private func received(_ notification: String) {
        MainActor.assumeIsolated {
            if notification == kAXFocusedWindowChangedNotification,
               let front = NSWorkspace.shared.frontmostApplication {
                reportFocus(of: front.processIdentifier)
            }
            onChange?()
        }
    }

    // MARK: Acting on windows

    private func element(_ item: WindowItem) -> AXUIElement? {
        guard let id = item.window else { return nil }
        return lock.withLock { elements[id] }
    }

    /// `front` is the app in use before switching.
    func bringForward(_ item: WindowItem, from front: pid_t?) {
        actions.async { [self] in
            switches += 1
            let thisSwitch = switches
            guard let window = element(item) else { return }
            let axApp = AXUIElement.app(item.pid)
            if item.isHidden { axApp.set(kAXHiddenAttribute, false) }
            if item.isMinimized { window.set(kAXMinimizedAttribute, false) }
            window.set(kAXMainAttribute, true)
            window.perform(kAXRaiseAction)
            axApp.set(kAXFrontmostAttribute, true)
            // Activating can put the app's previous window on top, so raise again.
            window.perform(kAXRaiseAction)
            DispatchQueue.main.async { Self.ensureActive(item.pid, from: front) }

            // With windows on several Spaces, macOS can land on another window
            // of the same app. Ask once more, unless the user has moved on.
            actions.asyncAfter(deadline: .now() + 0.5) { [self] in
                guard switches == thisSwitch, axApp.bool(kAXFrontmostAttribute),
                      let focused = axApp.element(kAXFocusedWindowAttribute)?.windowID, focused != item.window else { return }
                window.set(kAXMainAttribute, true)
                window.perform(kAXRaiseAction)
                axApp.set(kAXFrontmostAttribute, true)
            }
        }
    }

    /// For an app with no window: the same as clicking it in the Dock.
    @MainActor
    func open(_ item: WindowItem) {
        guard let url = NSRunningApplication(processIdentifier: item.pid)?.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Second way to activate, for when macOS ignored the first.
    @MainActor
    private static func ensureActive(_ pid: pid_t, from front: pid_t?) {
        guard pid != front, let app = NSRunningApplication(processIdentifier: pid) else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { app.activate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // Only if nothing moved at all. The user may have switched again.
            guard let front, NSWorkspace.shared.frontmostApplication?.processIdentifier == front,
                  let url = app.bundleURL else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Everything that decides whether this is the app's last window. It looks
    /// again rather than trust the list on show, which can leave windows out.
    func facts(_ item: WindowItem) async -> ClosePlan.Facts {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let now = others(than: item)
                continuation.resume(returning: .init(hasWindow: item.window != nil, others: now.count,
                                                     isUncertain: now.isUncertain || now.isFrozen))
            }
        }
    }

    /// How an app is doing after its window was closed.
    func look(after item: WindowItem) async -> QuitWatch.Look {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let now = others(than: item)
                let dialog = now.windows.contains { window in
                    if window.bool("AXModal") { return true }
                    if window.elements(kAXChildrenAttribute).contains(where: { $0.string(kAXRoleAttribute) == kAXSheetRole }) { return true }
                    guard window.windowID != item.window else { return false }
                    return [kAXDialogSubrole, kAXSystemDialogSubrole].contains(window.string(kAXSubroleAttribute) ?? "")
                }
                continuation.resume(returning: .init(isWindowOpen: now.isOpen, hasDialog: dialog,
                                                     hasOthers: now.count > 0 || now.isUncertain, isFrozen: now.isFrozen))
            }
        }
    }

    private func others(than item: WindowItem) -> (windows: [AXUIElement], count: Int, isUncertain: Bool, isFrozen: Bool, isOpen: Bool) {
        let answer = AXUIElement.app(item.pid).value(kAXWindowsAttribute)
        let windows = answer.value as? [AXUIElement] ?? []
        let app = AppRef(pid: item.pid, name: item.appName, isHidden: item.isHidden, launched: item.launched)
        let all = Self.systemWindows([.optionAll, .excludeDesktopElements])
        let isHidden = NSRunningApplication(processIdentifier: item.pid)?.isHidden ?? true
        let leftovers = isHidden || answer.error != .success ? [] : Set(all.filter { $0.pid == item.pid && Self.isLeftover($0) }.map(\.id))
        let frames = Dictionary(all.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        var found: Set<CGWindowID> = []
        for window in windows {
            guard let id = window.windowID, id != item.window else { continue }
            if Self.read(window, id, app, frames[id]) != nil { found.insert(id) } else { rejected.insert(id) }
        }
        var isUncertain = answer.error == .apiDisabled
        for (id, entry) in known where entry.item.pid == item.pid && id != item.window && !found.contains(id) {
            guard let frame = frames[id] else { continue }
            if entry.item.isMinimized || (Spaces.isOnAny(id) != false && !leftovers.contains(id)) {
                found.insert(id)
            } else if let own = item.window.flatMap({ frames[$0] }), own == frame {
                isUncertain = true   // perhaps a tab behind it
            }
        }
        if unlisted(of: item.pid, isHidden: isHidden || answer.error != .success, in: all).contains(where: { $0 != item.window && !found.contains($0) }) { isUncertain = true }
        let isOpen = item.window.map { id in
            if windows.contains(where: { $0.windowID == id }) { return true }
            if let element = element(item), element.value(kAXRoleAttribute).error == .invalidUIElement { return false }
            return frames[id] != nil && Spaces.isOnAny(id) != false && !leftovers.contains(id)
        } ?? false
        return (windows, found.count, isUncertain, answer.error == .cannotComplete, isOpen)
    }

    /// Moves and sizes a window on its own screen. `screens` count from the top.
    func resize(_ item: WindowItem, _ snap: Snap, screens: [(frame: CGRect, free: CGRect)], done: @escaping @MainActor () -> Void) {
        sizing.async { [self] in
            defer { DispatchQueue.main.async { done() } }
            guard let id = item.window, let window = element(item) else { return }
            if window.bool("AXFullScreen") {
                window.set("AXFullScreen", false)
                // The window can only be moved once the animation is over.
                for _ in 0..<30 where window.bool("AXFullScreen") || !window.isSettable(kAXSizeAttribute) { usleep(100_000) }
                usleep(700_000)
            }
            guard window.isSettable(kAXSizeAttribute), let current = window.frame,
                  let screen = SnapPlan.screen(of: current, among: screens.map(\.frame)) else { return }
            let area = screens[screen].free
            let plan = SnapPlan(snap, current: current, area: area, memory: snapped[id])
            // Place first, or the old place can limit the size. The size can
            // move the window in turn, so place it again.
            window.set(kAXPositionAttribute, plan.frame.origin)
            window.set(kAXSizeAttribute, plan.frame.size)
            window.set(kAXPositionAttribute, plan.frame.origin)
            guard let original = plan.original else { snapped[id] = nil; return }
            usleep(50_000)
            if let size = window.frame?.size {
                let place = SnapPlan.settle(size, for: snap, in: area)
                if place != plan.frame.origin { window.set(kAXPositionAttribute, place) }
            }
            snapped[id] = window.frame.map { .init(original: original, applied: $0, snap: snap) }
            let alive = lock.withLock { Set(elements.keys) }
            snapped = snapped.filter { alive.contains($0.key) }
        }
    }

    func close(_ item: WindowItem) {
        actions.async { [self] in
            _ = element(item)?.element(kAXCloseButtonAttribute)?.perform(kAXPressAction)
        }
    }

    func setMinimized(_ item: WindowItem, _ flag: Bool) {
        actions.async { [self] in
            _ = element(item)?.set(kAXMinimizedAttribute, flag)
        }
    }
}
