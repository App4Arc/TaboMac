import Foundation
import TaboCore

enum Shortcut: String, CaseIterable, Identifiable {
    case option, command, both

    var id: String { rawValue }

    static var current: Shortcut {
        Shortcut(rawValue: UserDefaults.standard.string(forKey: Prefs.shortcut) ?? "") ?? .option
    }

    var triggers: [Modifiers] {
        switch self {
        case .option: return [.option]
        case .command: return [.command]
        case .both: return [.option, .command]
        }
    }

    var label: String {
        switch self {
        case .option: return "⌥ Option + Tab"
        case .command: return "⌘ Command + Tab (replaces the Mac one)"
        case .both: return "Both"
        }
    }

    var keys: String {
        switch self {
        case .option, .both: return "⌥ Tab"
        case .command: return "⌘ Tab"
        }
    }
}
