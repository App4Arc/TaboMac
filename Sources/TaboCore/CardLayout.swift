import CoreGraphics
import Foundation

/// Places window cards in rows, one card per window and all of the same size.
/// The size shrinks until everything fits. If even the smallest does not, the
/// cards scroll. All frames are in content coordinates (top-left origin).
public struct CardLayout: Equatable {
    public struct Metrics {
        public var maxWidth: CGFloat
        public var maxHeight: CGFloat
        /// Room above the preview for the app name and window title.
        public var headerHeight: CGFloat = 48
        public var inset: CGFloat = 8          // around the preview inside a card
        public var spacing: CGFloat = 14
        public var padding: CGFloat = 20       // around all the cards
        public static let tallestPreview: CGFloat = 190
        public var tallest: CGFloat = tallestPreview
        public var shortest: CGFloat = 96
        /// Width of a preview for its height. Windows of other shapes are
        /// centred inside.
        public var aspect: CGFloat = 1.6
        public var maxColumns = Int.max
        /// How far the tint behind an app's cards reaches past them.
        public var trayMargin: CGFloat = 5
        public var footer: CGFloat = 0         // for a line of text below the cards
        public init(maxWidth: CGFloat, maxHeight: CGFloat) {
            self.maxWidth = maxWidth
            self.maxHeight = maxHeight
        }
    }

    public static let closeSize: CGFloat = 34

    public private(set) var cards: [CGRect] = []
    public private(set) var rows: [Range<Int>] = []
    /// Tints that tie the cards of one app together. An app that continues on
    /// the next row has one in each row.
    public private(set) var trays: [CGRect] = []
    public private(set) var contentHeight: CGFloat = 0
    /// Size of the visible panel. Shorter than `contentHeight` when it scrolls.
    public private(set) var size: CGSize = .zero
    public private(set) var previewSize: CGSize = .zero
    public private(set) var headerHeight: CGFloat = 0
    public private(set) var inset: CGFloat = 0
    public private(set) var padding: CGFloat = 0
    public private(set) var footer: CGFloat = 0
    /// Height of the part that shows cards, above the footer.
    public var viewport: CGFloat { size.height - footer }

    public init() {}

    /// `groups` holds how many windows each app has, in the order shown.
    public init(groups: [Int], metrics m: Metrics) {
        padding = m.padding
        footer = m.footer
        headerHeight = m.headerHeight
        inset = m.inset
        let count = groups.reduce(0, +)
        guard count > 0 else { return }

        let width = m.maxWidth - 2 * m.padding, room = m.maxHeight - m.footer
        var height = m.tallest
        var card = CGSize.zero, columns = 1, rowCount = 1
        while true {
            card = CGSize(width: min((height * m.aspect).rounded() + 2 * m.inset, width), height: m.headerHeight + height + m.inset)
            columns = max(1, min(count, m.maxColumns, Int((width + m.spacing) / (card.width + m.spacing))))
            rowCount = (count + columns - 1) / columns
            contentHeight = 2 * m.padding + CGFloat(rowCount) * (card.height + m.spacing) - m.spacing
            if contentHeight <= room || height <= m.shortest { break }
            height = max(m.shortest, height - 6)
        }
        // Spread the cards evenly, rather than leaving one alone in the last row.
        columns = (count + rowCount - 1) / rowCount
        previewSize = CGSize(width: card.width - 2 * m.inset, height: height)
        size = CGSize(width: 2 * m.padding + CGFloat(columns) * (card.width + m.spacing) - m.spacing,
                      height: min(contentHeight, room) + m.footer)

        cards = (0..<count).map { i in
            CGRect(x: m.padding + CGFloat(i % columns) * (card.width + m.spacing),
                   y: m.padding + CGFloat(i / columns) * (card.height + m.spacing), width: card.width, height: card.height)
        }
        rows = stride(from: 0, to: count, by: columns).map { $0..<min($0 + columns, count) }

        var first = 0
        for windows in groups {
            let group = first..<(first + windows)
            first += windows
            guard windows > 1 else { continue }
            for row in rows where row.overlaps(group) {
                let part = row.clamped(to: group)
                trays.append(cards[part.lowerBound].union(cards[part.upperBound - 1]).insetBy(dx: -m.trayMargin, dy: -m.trayMargin))
            }
        }
    }

    /// Where the picture goes, relative to its card.
    public var previewFrame: CGRect { CGRect(origin: CGPoint(x: inset, y: headerHeight), size: previewSize) }

    // MARK: Mouse

    /// Turns a point in the panel into content coordinates. Nil on the footer.
    public func contentPoint(_ point: CGPoint, scroll: CGFloat) -> CGPoint? {
        point.y < viewport ? CGPoint(x: point.x, y: point.y + scroll) : nil
    }

    /// The card at a point in content coordinates.
    public func index(at point: CGPoint) -> Int? { cards.firstIndex { $0.contains(point) } }

    /// The close button, in the top right corner of a card.
    public func closeButton(of index: Int) -> CGRect? {
        guard cards.indices.contains(index) else { return nil }
        let card = cards[index], side = min(Self.closeSize, headerHeight)
        return CGRect(x: card.maxX - side, y: card.minY, width: side, height: side)
    }

    // MARK: Moving around

    /// The next card in the order shown, going round.
    public func step(from index: Int, backwards: Bool) -> Int {
        guard cards.indices.contains(index) else { return 0 }
        return (index + (backwards ? cards.count - 1 : 1)) % cards.count
    }

    public func neighbor(of index: Int, _ direction: Direction) -> Int {
        guard cards.indices.contains(index) else { return 0 }
        switch direction {
        case .left: return step(from: index, backwards: true)
        case .right: return step(from: index, backwards: false)
        case .up, .down:
            guard rows.count > 1, let row = rows.firstIndex(where: { $0.contains(index) }) else { return index }
            let target = rows[(row + (direction == .down ? 1 : rows.count - 1)) % rows.count]
            return min(target.lowerBound + index - rows[row].lowerBound, target.upperBound - 1)
        }
    }

    /// The furthest the cards can scroll.
    public var furthestScroll: CGFloat { max(0, contentHeight - viewport) }

    /// Scroll position that keeps a card fully visible, moving as little as possible.
    public func scroll(toShow index: Int, from current: CGFloat) -> CGFloat {
        guard cards.indices.contains(index) else { return min(max(current, 0), furthestScroll) }
        let top = cards[index].minY - padding
        let bottom = cards[index].maxY + padding - viewport
        return min(max(min(max(current, bottom), top), 0), furthestScroll)
    }
}
