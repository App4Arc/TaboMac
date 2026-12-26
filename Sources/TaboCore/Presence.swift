import Foundation

/// Tells a closed window from one that is only on another Space.
///
/// Apps list windows on the current Space only, and macOS can keep a closed
/// window around for a while. So when a window drops off its app's list, the
/// question is whether the Space changed at about that moment.
public struct Presence {
    public private(set) var lastListed: TimeInterval
    private var firstMissing: TimeInterval?
    private var isAway = false

    public init(listedAt time: TimeInterval) { lastListed = time }

    /// For a window first found on another Space, which its app never listed.
    public init(foundAwayAt time: TimeInterval) {
        lastListed = time
        isAway = true
    }

    /// Apps list minimized windows on every Space. One that is brought back on
    /// another Space drops off the list too, although no Space changed.
    public mutating func broughtBack(isOnCurrentSpace: Bool) {
        if !isOnCurrentSpace { isAway = true }
    }

    /// Call when a scan did not find the window. Returns true if it should
    /// still be offered, because it is on another Space.
    public mutating func missing(at now: TimeInterval, lastSpaceChange: TimeInterval?) -> Bool {
        let first = firstMissing ?? now
        firstMissing = first
        // The notice about a new Space can come a little before or after the
        // app's list changes.
        if let change = lastSpaceChange, change >= lastListed - 0.5, change <= first + 2 { isAway = true }
        return isAway
    }
}
