import AppKit
import ApplicationServices

/// The icon the pointer is on, and the Dock around it. AppKit coordinates.
struct DockIcon: Equatable {
    let app: URL
    let frame: CGRect
    /// The row of icons.
    let dock: CGRect
}

/// Tells which app icon in the Dock the pointer is on. The Dock itself reports
/// this through Accessibility, so nothing runs while the pointer is elsewhere.
@MainActor
final class DockWatcher {
    /// Nil when the pointer is on no app icon any more.
    var onChange: ((DockIcon?) -> Void)?

    private var dock: NSRunningApplication?
    private var observer: AXObserver?
    private var list: AXUIElement?
    /// The Dock can be slow to answer, for example while it restarts.
    private let queue = DispatchQueue(label: "com.tabomac.dock", qos: .userInitiated)
    private var asked = 0

    var isRunning: Bool { observer != nil && dock?.isTerminated == false }

    /// Does nothing if already watching. The Dock restarts now and then, so
    /// this is called again from time to time.
    func start() {
        guard !isRunning else { return }
        stop()
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        let element = AXUIElement.app(app.processIdentifier)
        guard let list = element.elements(kAXChildrenAttribute).first(where: { $0.string(kAXRoleAttribute) == kAXListRole })
        else { return }
        let callback: AXObserverCallback = { _, _, _, info in
            guard let info else { return }
            // Delivered on the main run loop.
            MainActor.assumeIsolated { Unmanaged<DockWatcher>.fromOpaque(info).takeUnretainedValue().look() }
        }
        var created: AXObserver?
        guard AXObserverCreate(app.processIdentifier, callback, &created) == .success, let observer = created,
              AXObserverAddNotification(observer, list, kAXSelectedChildrenChangedNotification as CFString,
                                        Unmanaged.passUnretained(self).toOpaque()) == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        self.list = list
        dock = app
    }

    func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        list = nil
        dock = nil
    }

    /// Asks the Dock now. An icon can still be moving when it is first reported.
    func look(_ done: (@MainActor (DockIcon?) -> Void)? = nil) {
        guard let list else { return done?(nil) ?? () }
        if done == nil { asked += 1 }
        let number = asked
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        queue.async {
            let icon = Self.icon(in: list, top: top)
            DispatchQueue.main.async { [weak self] in
                if let done { return done(icon) }
                // Only the newest answer counts.
                if let self, number == asked { onChange?(icon) }
            }
        }
    }

    private nonisolated static func icon(in list: AXUIElement, top: CGFloat) -> DockIcon? {
        guard let item = list.elements(kAXSelectedChildrenAttribute).first,
              item.string(kAXSubroleAttribute) == "AXApplicationDockItem",
              let url = item.value(kAXURLAttribute).value as? URL,
              let frame = item.frame, let dock = list.frame else { return nil }
        // Accessibility counts from the top of the first screen.
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
        return DockIcon(app: url.standardizedFileURL, frame: flip(frame), dock: flip(dock))
    }
}
