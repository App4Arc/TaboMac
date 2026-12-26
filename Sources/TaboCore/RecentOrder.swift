import CoreGraphics
import Foundation

/// Remembers which windows were used most recently.
public struct RecentOrder {
    public private(set) var ids: [UInt32] = []
    public init() {}

    public mutating func touch(_ id: UInt32) {
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
    }

    public mutating func keep(only alive: Set<UInt32>) {
        ids.removeAll { !alive.contains($0) }
    }

    /// Windows we have seen in use come first, newest first. The rest follow
    /// in `fallback` order (front to back on screen), then as given.
    public func sort(_ windows: [UInt32], fallback: [UInt32]) -> [UInt32] {
        let recent = Self.ranks(ids), stacked = Self.ranks(fallback)
        return windows.enumerated().sorted { a, b in
            func key(_ e: (offset: Int, element: UInt32)) -> (Int, Int, Int) {
                (recent[e.element] ?? .max, stacked[e.element] ?? .max, e.offset)
            }
            return key(a) < key(b)
        }.map(\.element)
    }

    private static func ranks(_ list: [UInt32]) -> [UInt32: Int] {
        Dictionary(list.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
    }

    /// Which window is highlighted when the switcher opens. A quick press
    /// goes to the previous window, unless nothing in the list is in use now
    /// (for example the desktop is in front).
    public static func startIndex(count: Int, firstIsInUse: Bool, backwards: Bool) -> Int {
        guard count > 1 else { return 0 }
        if backwards { return count - 1 }
        return firstIsInUse ? 1 : 0
    }
}

/// Background tabs of a tabbed window look like separate windows to macOS.
public enum TabFilter {
    public struct Entry {
        public var id: UInt32
        public var pid: Int32
        public var frame: CGRect
        /// The app itself lists this window right now.
        public var listed: Bool
        /// It is open on some Space. Background tabs never are, so this tells
        /// two full screen windows of the same size from two tabs.
        public var onSpace: Bool
        public init(id: UInt32, pid: Int32, frame: CGRect, listed: Bool, onSpace: Bool = false) {
            self.id = id; self.pid = pid; self.frame = frame; self.listed = listed; self.onSpace = onSpace
        }
    }

    /// Ids of remembered windows that are really background tabs: the app no
    /// longer lists them, and another of its windows has the same frame.
    /// `recent` decides which tab stands for a group on another Space.
    public static func backgroundTabs(_ entries: [Entry], recent: [UInt32]) -> Set<UInt32> {
        var result: Set<UInt32> = []
        let order = RecentOrder.rank(recent)
        let unlisted = entries.filter { !$0.listed && !$0.onSpace }
            .sorted { (order[$0.id] ?? .max, $0.id) < (order[$1.id] ?? .max, $1.id) }
        var kept = entries.filter { $0.listed || $0.onSpace }
        for entry in unlisted {
            if kept.contains(where: { $0.pid == entry.pid && $0.frame == entry.frame }) {
                result.insert(entry.id)
            } else {
                kept.append(entry)
            }
        }
        return result
    }
}

extension RecentOrder {
    static func rank(_ list: [UInt32]) -> [UInt32: Int] { ranks(list) }
}
