import Foundation

/// Decides when to look again for windows on other Spaces that an earlier
/// search did not find. Some never will be: they are not real windows.
public struct AwaySearch {
    public static let retryAfter: TimeInterval = 30
    private var searched: [UInt32: TimeInterval] = [:]

    public init() {}

    public func isDue(_ id: UInt32, now: TimeInterval, lastSpaceChange: TimeInterval?) -> Bool {
        guard let last = searched[id] else { return true }
        return now - last >= Self.retryAfter || (lastSpaceChange ?? -.infinity) > last
    }

    public func wasSearched(_ id: UInt32) -> Bool { searched[id] != nil }
    public mutating func mark(_ ids: Set<UInt32>, at now: TimeInterval) { for id in ids { searched[id] = now } }
    public mutating func keep(only alive: Set<UInt32>) { searched = searched.filter { alive.contains($0.key) } }
}

/// Names an element inside another app for `_AXUIElementCreateWithRemoteToken`:
/// process id, zero, a fixed mark, then the element's number.
public enum RemoteToken {
    public static func data(pid: Int32, number: UInt64) -> Data {
        var token = Data(capacity: 20)
        withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: number) { token.append(contentsOf: $0) }
        return token
    }
}

public enum WindowlessApps {
    /// Running apps that get a card of their own. `withWindows` counts windows
    /// the user chose not to see too. `unsure` apps did not answer, or may have
    /// a window we are still looking for.
    public static func pids(running: [Int32], withWindows: Set<Int32>, unsure: Set<Int32>) -> [Int32] {
        running.filter { !withWindows.contains($0) && !unsure.contains($0) }
    }
}
