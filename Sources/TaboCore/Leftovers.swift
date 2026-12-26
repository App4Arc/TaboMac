import CoreGraphics
import Foundation

/// The bar macOS slides in at the top of a full screen window. It is a window
/// of its own, but nothing the user could switch to or close.
public enum FullScreenBar {
    /// Both frames count from the top, and both are on the same full screen Space.
    public static func isBar(_ frame: CGRect, of window: CGRect) -> Bool {
        abs(frame.minX - window.minX) <= 2 && abs(frame.width - window.width) <= 2
            && frame.minY <= window.minY + 2 && frame.maxY < window.midY && frame.height <= 260
    }
}

/// Remembers closed windows that their app keeps. That shows only while their
/// Space is the one on screen: they belong there, and still aren't drawn.
public struct Leftovers<ID: Hashable> {
    /// Long enough that it can't be a Space that is still sliding in.
    public static var settleTime: TimeInterval { 2 }
    private var since: [ID: TimeInterval] = [:]
    private var settled: Set<ID> = []
    public init() {}

    public mutating func sawUndrawn(_ id: ID, at now: TimeInterval) {
        let first = since[id] ?? now
        since[id] = first
        if now - first >= Self.settleTime { settled.insert(id) }
    }

    /// Drawn, or listed by its app: open after all.
    public mutating func sawOpen(_ id: ID) { since[id] = nil; settled.remove(id) }
    public func contains(_ id: ID) -> Bool { settled.contains(id) }

    public mutating func keep(only ids: Set<ID>) {
        since = since.filter { ids.contains($0.key) }
        settled.formIntersection(ids)
    }
}
