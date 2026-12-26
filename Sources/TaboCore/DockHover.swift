import Foundation

/// Decides when the Dock panel opens and closes. It knows no clock and no
/// mouse: it is told what the pointer does, and when to look again.
public struct DockHover<Item: Equatable> {
    /// Resting on an icon this long opens the panel.
    public static var openDelay: TimeInterval { 0.3 }
    /// With a panel open, resting on another icon switches to that app. Not at
    /// once, because the way to the panel can cross a neighbouring icon.
    public static var switchDelay: TimeInterval { 0.18 }
    public static var closeDelay: TimeInterval { 0.3 }

    public enum Event {
        /// On the Dock icon of a running app.
        case icon(Item)
        /// On the open panel, or between it and its icon.
        case panel
        /// Anywhere else.
        case outside
        /// A click or a menu on the Dock icon. Its panel stays away until the
        /// pointer has left the icon.
        case iconPressed
        /// The switcher opened, a window was chosen, and so on.
        case dismissed
    }

    public enum Effect: Equatable {
        case open(Item)
        case close
    }

    enum State {
        case idle
        case waiting(Item, until: TimeInterval)
        case open(Item)
        case switching(from: Item, to: Item, until: TimeInterval)
        case leaving(Item, until: TimeInterval)
    }

    private(set) var state = State.idle
    private(set) var muted: Item?

    public init() {}

    /// When to call `tick`, if nothing else happens before.
    public var deadline: TimeInterval? {
        switch state {
        case .idle, .open: return nil
        case .waiting(_, let until), .switching(_, _, let until), .leaving(_, let until): return until
        }
    }

    /// False when nothing needs watching: the pointer is not near the Dock.
    public var isWatching: Bool {
        if case .idle = state { return muted != nil }
        return true
    }

    /// The app whose panel is open.
    public var shown: Item? {
        switch state {
        case .idle, .waiting: return nil
        case .open(let item), .switching(let item, _, _), .leaving(let item, _): return item
        }
    }

    public mutating func handle(_ event: Event, at now: TimeInterval) -> Effect? {
        switch event {
        case .icon(let item):
            if muted == item { return nil }
            muted = nil
            switch state {
            case .waiting(item, _), .open(item), .switching(_, item, _): break
            case .idle, .waiting: state = .waiting(item, until: now + Self.openDelay)
            case .open(let shown), .switching(let shown, _, _), .leaving(let shown, _):
                state = shown == item ? .open(item) : .switching(from: shown, to: item, until: now + Self.switchDelay)
            }
        case .panel:
            if let shown { state = .open(shown) }
        case .outside:
            muted = nil
            switch state {
            case .idle, .leaving: break
            case .waiting: state = .idle
            case .open(let shown), .switching(let shown, _, _): state = .leaving(shown, until: now + Self.closeDelay)
            }
        case .iconPressed:
            switch state {
            case .idle: return nil
            case .waiting(let item, _), .open(let item), .switching(_, let item, _), .leaving(let item, _): muted = item
            }
            return close()
        case .dismissed:
            return close()
        }
        return nil
    }

    /// Call at `deadline`.
    public mutating func tick(at now: TimeInterval) -> Effect? {
        guard let deadline, now >= deadline else { return nil }
        switch state {
        case .waiting(let item, _), .switching(_, let item, _):
            state = .open(item)
            return .open(item)
        case .leaving: return close()
        case .idle, .open: return nil
        }
    }

    private mutating func close() -> Effect? {
        let wasOpen = shown != nil
        state = .idle
        return wasOpen ? .close : nil
    }
}

extension DockHover.State: Equatable {}

/// How often to refresh the live picture of a window: several times a second
/// while it changes, less often while it does not.
public struct RefreshPace {
    public static let busy: TimeInterval = 0.2, quiet: TimeInterval = 1
    private var unchanged = 0
    public init() {}

    public mutating func taken(changed: Bool) { unchanged = changed ? 0 : unchanged + 1 }
    public var interval: TimeInterval { unchanged < 5 ? Self.busy : Self.quiet }
}
