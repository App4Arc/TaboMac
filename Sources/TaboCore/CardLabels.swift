import Foundation

/// The words on a card that tell its window apart from the others.
public enum CardLabels {
    /// Shown when a window has no name of its own.
    public static let untitled = "Window"

    /// The window title without a trailing app name, which the card already
    /// shows above it: "Inbox - Mail" becomes "Inbox". Never empty.
    public static func windowTitle(_ title: String, app: String) -> String {
        // The space in front stays findable even when nothing comes before it.
        var text = " " + title.trimmingCharacters(in: .whitespacesAndNewlines)
        let app = app.trimmingCharacters(in: .whitespacesAndNewlines)
        if !app.isEmpty {
            for dash in ["-", "–", "—"] {
                if let end = text.range(of: " \(dash) \(app)", options: [.caseInsensitive, .anchored, .backwards]) {
                    text = String(text[..<end.lowerBound])
                    break
                }
            }
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text.caseInsensitiveCompare(app) == .orderedSame ? untitled : text
    }

    public struct Position: Equatable, Sendable {
        public let number: Int
        public let count: Int
        public init(number: Int, count: Int) { self.number = number; self.count = count }
    }

    /// "1 of 3" for apps with several windows. Numbered by window id, so a
    /// window keeps its number when the recently used order changes.
    public static func positions(_ windows: [(id: UInt32, pid: Int32)]) -> [UInt32: Position] {
        var result: [UInt32: Position] = [:]
        for group in Dictionary(grouping: windows, by: \.pid).values where group.count > 1 {
            for (index, id) in group.map(\.id).sorted().enumerated() {
                result[id] = Position(number: index + 1, count: group.count)
            }
        }
        return result
    }
}
