import Foundation
import TaboCore

enum Shortcut: String, CaseIterable, Identifiable {
    case command, option, both

    var id: String { rawValue }

    static var current: Shortcut {
        Shortcut(rawValue: UserDefaults.standard.string(forKey: Prefs.shortcut) ?? "") ?? .command
    }

    var triggers: [Modifiers] {
        switch self {
        case .option: return [.option]
        case .command: return [.command]
        case .both: return [.command, .option]
        }
    }

    var label: String {
        switch self {
        case .option: return "⌥ Option + Tab"
        case .command: return "⌘ Command + Tab"
        case .both: return "Both"
        }
    }

    var keys: String {
        switch self {
        case .option: return "⌥ Tab"
        case .command, .both: return "⌘ Tab"
        }
    }
}
