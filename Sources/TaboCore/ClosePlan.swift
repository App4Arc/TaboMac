import Foundation

/// What to do when an app's last window is closed. The user's choice.
public enum LastWindowChoice: String, CaseIterable, Sendable { case quit, forceQuit, closeOnly }

/// What the red button does.
public enum ClosePlan: Equatable, Sendable {
    case nothing
    case closeWindow
    /// Close the window if there is one, then quit the app, and force it if it
    /// neither quits nor asks anything.
    case quit
    case forceQuit
    /// Close the window. There may or may not be others, so look again
    /// afterwards, and quit only once it is certain that none is left.
    case closeThenLook

    public struct Facts: Equatable, Sendable {
        /// False for the card of an app without windows.
        public var hasWindow: Bool
        /// Other windows of the app, wherever they are and whether shown or not.
        public var others: Int
        /// The app did not answer, or has something that may be a window.
        public var isUncertain: Bool
        /// Finder, the Dock and the like.
        public var isProtected: Bool
        public init(hasWindow: Bool, others: Int, isUncertain: Bool = false, isProtected: Bool = false) {
            self.hasWindow = hasWindow; self.others = others; self.isUncertain = isUncertain; self.isProtected = isProtected
        }
        public var isLast: Bool { others == 0 && !isUncertain }
    }

    public static func make(_ facts: Facts, choice: LastWindowChoice) -> ClosePlan {
        let otherwise: ClosePlan = facts.hasWindow ? .closeWindow : .nothing
        if facts.isUncertain, facts.others == 0, facts.hasWindow, !facts.isProtected, choice != .closeOnly { return .closeThenLook }
        guard facts.isLast, !facts.isProtected else { return otherwise }
        switch choice {
        case .quit: return .quit
        case .forceQuit: return .forceQuit
        // The button of a card without a window has nothing else to do.
        case .closeOnly: return facts.hasWindow ? .closeWindow : .quit
        }
    }

    /// Part of macOS itself, or TaboMac.
    public static func isProtected(bundleID: String?, path: String?, own: String?) -> Bool {
        if let bundleID, bundleID == own || ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow"].contains(bundleID) { return true }
        return path?.hasPrefix("/System/Library/") == true
    }
}

/// Follows an app that was asked to quit, and says what to do next.
public struct QuitWatch: Sendable {
    public static let closeLimit: TimeInterval = 1.5, quitLimit: TimeInterval = 4
    /// How long other windows get to go away after a close.
    public static let settleLimit: TimeInterval = 4

    public struct Look: Equatable, Sendable {
        public var isRunning: Bool
        /// The window that was closed still exists.
        public var isWindowOpen: Bool
        /// A sheet, a dialog or a modal window is up.
        public var hasDialog: Bool
        /// Other windows, or things that may be some.
        public var hasOthers: Bool
        /// The app does not answer at all.
        public var isFrozen: Bool
        public init(isRunning: Bool = true, isWindowOpen: Bool = false, hasDialog: Bool = false, hasOthers: Bool = false, isFrozen: Bool = false) {
            self.isRunning = isRunning; self.isWindowOpen = isWindowOpen; self.hasDialog = hasDialog
            self.hasOthers = hasOthers; self.isFrozen = isFrozen
        }
    }

    public enum Step: Equatable, Sendable {
        case wait, quit, force
        case done
        /// The app has something to ask, so the choice is the user's.
        case showUser
    }

    private let start: TimeInterval
    private var asked: TimeInterval?
    /// It was not clear that the closed window was the last one.
    private let wasUncertain: Bool
    private var looksWithoutWindows = 0

    public init(at now: TimeInterval, wasUncertain: Bool = false) {
        start = now
        self.wasUncertain = wasUncertain
    }

    public mutating func next(_ look: Look, at now: TimeInterval) -> Step {
        guard look.isRunning else { return .done }
        if look.hasDialog { return .showUser }
        guard let asked else {
            if look.isWindowOpen {
                looksWithoutWindows = 0
                if now - start < Self.closeLimit { return .wait }
                if !wasUncertain, !look.hasOthers { return begin(now) }
                return now - start < Self.settleLimit ? .wait : .done
            }
            // Closing can bring up another window, such as the next tab. And
            // parts of the closed one can stay until its animation is over.
            if look.hasOthers || look.isFrozen {
                looksWithoutWindows = 0
                return now - start < Self.settleLimit ? .wait : .done
            }
            looksWithoutWindows += 1
            return looksWithoutWindows >= (wasUncertain ? 3 : 1) ? begin(now) : .wait
        }
        guard now - asked >= Self.quitLimit else { return .wait }
        if look.isFrozen { return .force }
        // A window that stays, or a new one, may be asking something in a way we
        // can't recognize. Forcing would lose unsaved work without a word.
        return look.isWindowOpen || look.hasOthers ? .showUser : .force
    }

    private mutating func begin(_ now: TimeInterval) -> Step {
        asked = now
        return .quit
    }
}
