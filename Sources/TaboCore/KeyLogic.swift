import Foundation

public enum KeyCode {
    /// The key above Tab on ISO keyboards.
    public static let section: Int64 = 10
    public static let w: Int64 = 13
    public static let returnKey: Int64 = 36
    public static let m: Int64 = 46
    public static let tab: Int64 = 48
    public static let space: Int64 = 49
    /// The ` key, above Tab on ANSI keyboards.
    public static let grave: Int64 = 50
    public static let delete: Int64 = 51
    public static let escape: Int64 = 53
    public static let left: Int64 = 123
    public static let right: Int64 = 124
    public static let down: Int64 = 125
    public static let up: Int64 = 126
    /// 1 to 9, in the top row and on the number pad. By place on the keyboard,
    /// so they also work where the top row needs Shift for digits.
    public static let digits: [Int64: Int] = [
        18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
        83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8, 92: 9
    ]
}

public struct Modifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let option = Modifiers(rawValue: 1)
    public static let command = Modifiers(rawValue: 2)
    public static let shift = Modifiers(rawValue: 4)
    public static let control = Modifiers(rawValue: 8)
}

public struct KeyInput {
    public enum Kind { case down, up, flags }
    public var kind: Kind
    public var keyCode: Int64
    public var modifiers: Modifiers
    public var isRepeat: Bool

    public init(_ kind: Kind, _ keyCode: Int64 = 0, _ modifiers: Modifiers = [], isRepeat: Bool = false) {
        self.kind = kind
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.isRepeat = isRepeat
    }
}

public enum Direction: Sendable { case left, right, up, down }

public enum SwitcherAction: Equatable {
    case begin(backwards: Bool)
    case step(backwards: Bool)
    /// To the next window of the same app.
    case stepWindow(backwards: Bool)
    /// To a window of the highlighted app by its number.
    case pickWindow(Int)
    case move(Direction)
    case closeWindow
    case minimizeWindow
    case commit
    case cancel
}

/// Turns raw key events into switcher actions, and decides which events the
/// app in front must never see.
public struct KeyLogic {
    /// Modifiers that open the switcher together with Tab.
    public var triggers: [Modifiers]
    /// The modifier being held while the switcher is open.
    public private(set) var holding: Modifiers?
    /// Keys whose press we swallowed. Their repeats and release are swallowed
    /// too, so the front app never gets half of a key press.
    private var swallowed: Set<Int64> = []

    public init(triggers: [Modifiers] = [.option]) { self.triggers = triggers }

    public var isActive: Bool { holding != nil }

    /// Closes the session from outside, such as after a mouse click.
    public mutating func end() { holding = nil }

    public mutating func reset() {
        holding = nil
        swallowed = []
    }

    public mutating func handle(_ input: KeyInput) -> (action: SwitcherAction?, swallow: Bool) {
        switch input.kind {
        case .flags:
            // Modifier changes always go through, or other apps would think
            // the key is still held.
            if let holding, !input.modifiers.contains(holding) {
                end()
                return (.commit, false)
            }
            return (nil, false)

        case .up:
            return (nil, swallowed.remove(input.keyCode) != nil)

        case .down:
            if let holding {
                // The release can be missed, for example while a password field
                // has secure input. Then this key belongs to the front app.
                guard input.modifiers.contains(holding) else {
                    end()
                    return (.commit, swallowed.contains(input.keyCode))
                }
                swallowed.insert(input.keyCode)
                return (activeAction(input), true)
            }
            if input.isRepeat, swallowed.contains(input.keyCode) { return (nil, true) }
            swallowed.remove(input.keyCode)

            let withoutShift = input.modifiers.subtracting(.shift)
            guard input.keyCode == KeyCode.tab, triggers.contains(withoutShift) else { return (nil, false) }
            holding = withoutShift
            swallowed.insert(input.keyCode)
            return (.begin(backwards: input.modifiers.contains(.shift)), true)
        }
    }

    private mutating func activeAction(_ input: KeyInput) -> SwitcherAction? {
        switch input.keyCode {
        case KeyCode.tab: return .step(backwards: input.modifiers.contains(.shift))
        case KeyCode.grave, KeyCode.section: return .stepWindow(backwards: input.modifiers.contains(.shift))
        case KeyCode.left: return .move(.left)
        case KeyCode.right: return .move(.right)
        case KeyCode.up: return .move(.up)
        case KeyCode.down: return .move(.down)
        case KeyCode.w, KeyCode.delete: return input.isRepeat ? nil : .closeWindow
        case KeyCode.m: return input.isRepeat ? nil : .minimizeWindow
        case KeyCode.returnKey, KeyCode.space:
            end()
            return .commit
        case KeyCode.escape:
            end()
            return .cancel
        default: return KeyCode.digits[input.keyCode].map { .pickWindow($0) }
        }
    }
}
