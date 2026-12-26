import Foundation

/// Cards that left because the user closed them. They stay away while the
/// window closes and its app quits, and come back only if either stays.
public struct ClosingCards: Sendable {
    /// How long the window list can lag behind after a close.
    public static let lag: TimeInterval = 1.5
    /// By card. Nil while the close is still going on.
    private var cards: [Int64: (pid: Int32, until: TimeInterval?)] = [:]
    /// Apps that are to quit, so that no card says they have no windows.
    private var apps: [Int32: TimeInterval?] = [:]
    public init() {}

    public func hides(_ card: Int64, pid: Int32, isWindow: Bool) -> Bool {
        cards[card] != nil || (!isWindow && apps[pid] != nil)
    }

    public mutating func begin(_ card: Int64, pid: Int32, app: Bool) {
        cards[card] = (pid, nil)
        if app { apps[pid] = .some(nil) }
    }

    /// `worked` is false if the window stays, for instance to ask about saving.
    public mutating func end(_ card: Int64, pid: Int32, worked: Bool, at now: TimeInterval) {
        guard worked else {
            cards[card] = nil
            apps[pid] = nil
            return
        }
        if cards[card] != nil { cards[card] = (pid, now + Self.lag) }
        if apps[pid] != nil { apps[pid] = .some(now + Self.lag) }
    }

    /// After each scan. A card that is still listed when the time is up is real.
    public mutating func scanned(cards listed: Set<Int64>, running: Set<Int32>, at now: TimeInterval) {
        cards = cards.filter { id, card in
            guard running.contains(card.pid) else { return false }
            guard let until = card.until else { return true }
            return listed.contains(id) && now < until
        }
        apps = apps.filter { pid, until in
            guard running.contains(pid) else { return false }
            return until.map { now < $0 } ?? true
        }
    }
}
