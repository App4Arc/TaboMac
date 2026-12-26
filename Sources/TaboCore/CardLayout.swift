import CoreGraphics
import Foundation

/// Places window cards in centred rows, like the Windows Alt+Tab screen.
/// Previews share one height. That height shrinks until everything fits.
public struct CardLayout: Equatable {
    /// Room above the preview for the app name and window title.
    public static let headerHeight: CGFloat = 48

    public struct Metrics {
        public var maxWidth: CGFloat
        public var maxHeight: CGFloat
        public var headerHeight: CGFloat = CardLayout.headerHeight
        public var inset: CGFloat = 8          // around the preview inside a card
        public var spacing: CGFloat = 12
        public var padding: CGFloat = 20       // around all the cards
        public static let tallestPreview: CGFloat = 190
        public var tallest: CGFloat = tallestPreview
        public var shortest: CGFloat = 96
        public var narrowestCard: CGFloat = 190
        public var narrowestGroup: CGFloat = 280
        public var cellGap: CGFloat = 6
        public var footer: CGFloat = 0         // for a line of text below the cards
        public var twoCellsBelow: CGFloat = 130   // preview height for 2 cells in a column, not 3
        public init(maxWidth: CGFloat, maxHeight: CGFloat) {
            self.maxWidth = maxWidth
            self.maxHeight = maxHeight
        }
    }

    /// One card per app: its last used window large, the others small beside it.
    /// All frames are in content coordinates (top-left origin).
    public struct Card: Equatable {
        public var frame: CGRect
        /// Positions of its windows in the whole list. The first is the large one.
        public var windows: Range<Int>
        public var large: CGRect
        /// Places for small previews. With more windows than cells, the last
        /// cell shows how many are left out.
        public var cells: [CGRect]

        /// Small windows shown at once.
        var visible: Int { windows.count - 1 > cells.count ? cells.count - 1 : windows.count - 1 }
    }

    public struct Tile: Equatable {
        public var window: Int
        public var frame: CGRect
    }

    public enum Hit: Equatable {
        case window(Int)
        /// The "+3" cell of a card.
        case more(card: Int)
    }

    public static let closeSize: CGFloat = 34
    public static let smallCloseSize: CGFloat = 20

    public private(set) var cards: [Card] = []
    public private(set) var rows: [Range<Int>] = []
    public private(set) var contentHeight: CGFloat = 0
    /// Size of the visible panel. Shorter than `contentHeight` when it scrolls.
    public private(set) var size: CGSize = .zero
    public private(set) var previewHeight: CGFloat = 0
    public private(set) var padding: CGFloat = 0
    public private(set) var footer: CGFloat = 0
    /// Height of the part that shows cards, above the footer.
    public var viewport: CGFloat { size.height - footer }

    public init() {}

    /// Each group holds the aspect ratios of one card's windows, large one first.
    public init(groups: [[CGFloat]], metrics m: Metrics) {
        padding = m.padding
        footer = m.footer
        let room = m.maxHeight - m.footer
        let groups = groups.filter { !$0.isEmpty }
        guard !groups.isEmpty else { return }
        var height = m.tallest
        while true {
            place(groups, height, m)
            if contentHeight <= room || height <= m.shortest { break }
            height = max(m.shortest, height - 6)
        }
        size.height = min(contentHeight, room) + m.footer
    }

    private mutating func place(_ groups: [[CGFloat]], _ height: CGFloat, _ m: Metrics) {
        previewHeight = height
        let room = m.maxWidth - 2 * m.padding
        let cardHeight = m.headerHeight + height + m.inset

        // Cards at the origin first, moved into their rows below.
        var start = 0
        let shapes = groups.map { group -> Card in
            defer { start += group.count }
            let a = group[0].isFinite && group[0] > 0 ? group[0] : 1.6
            let preview = height * min(max(a, 0.6), 2.2)
            let others = group.count - 1
            let perColumn = height < m.twoCellsBelow ? 2 : 3
            let cellHeight = ((height - CGFloat(perColumn - 1) * m.cellGap) / CGFloat(perColumn)).rounded(.down)
            let cellWidth = (cellHeight * 1.6).rounded()
            let columns = min((others + perColumn - 1) / perColumn, 2)
            let side = CGFloat(columns) * (cellWidth + m.cellGap)

            let narrowest = others > 0 ? m.narrowestGroup : m.narrowestCard
            let width = min(max(preview + side + 2 * m.inset, narrowest), room).rounded()
            let large = CGRect(x: m.inset, y: m.headerHeight, width: width - side - 2 * m.inset, height: height)
            let cells = (0..<min(others, columns * perColumn)).map { i in
                CGRect(x: large.maxX + m.cellGap + CGFloat(i / perColumn) * (cellWidth + m.cellGap),
                       y: m.headerHeight + CGFloat(i % perColumn) * (cellHeight + m.cellGap),
                       width: cellWidth, height: cellHeight)
            }
            return Card(frame: CGRect(x: 0, y: 0, width: width, height: cardHeight),
                        windows: start..<(start + group.count), large: large, cells: cells)
        }

        rows = []
        var first = 0, used: CGFloat = 0
        for (i, card) in shapes.enumerated() {
            let needed = i == first ? card.frame.width : used + m.spacing + card.frame.width
            if i > first && needed > room {
                rows.append(first..<i)
                first = i
                used = card.frame.width
            } else {
                used = needed
            }
        }
        rows.append(first..<shapes.count)

        func width(_ row: Range<Int>) -> CGFloat {
            shapes[row].map(\.frame.width).reduce(0, +) + CGFloat(row.count - 1) * m.spacing
        }
        let widest = rows.map(width).max() ?? 0
        size.width = widest + 2 * m.padding

        cards = []
        var y = m.padding
        for row in rows {
            var x = m.padding + ((widest - width(row)) / 2).rounded()
            for var card in shapes[row] {
                card.frame = card.frame.offsetBy(dx: x, dy: y)
                card.large = card.large.offsetBy(dx: x, dy: y)
                card.cells = card.cells.map { $0.offsetBy(dx: x, dy: y) }
                cards.append(card)
                x += card.frame.width + m.spacing
            }
            y += cardHeight + m.spacing
        }
        contentHeight = y - m.spacing + m.padding
    }

    // MARK: Windows inside a card

    public func card(ofWindow window: Int) -> Int? { cards.firstIndex { $0.windows.contains(window) } }

    /// The small previews on show. `first` is how many small windows have slid
    /// out of view before them.
    public func tiles(in card: Int, first: Int = 0) -> [Tile] {
        let c = cards[card]
        let first = clamp(first, c)
        return (0..<c.visible).map { Tile(window: c.windows.lowerBound + 1 + first + $0, frame: c.cells[$0]) }
    }

    /// The last cell, when some windows have no preview on show.
    public func more(in card: Int) -> (count: Int, frame: CGRect)? {
        let c = cards[card], left = c.windows.count - 1 - c.visible
        guard left > 0, let frame = c.cells.last else { return nil }
        return (left, frame)
    }

    /// The new `first` that shows a window, sliding as little as possible.
    public func slide(toShow window: Int, in card: Int, from first: Int) -> Int {
        let c = cards[card], offset = window - c.windows.lowerBound - 1
        let first = clamp(first, c)
        guard offset >= 0, window < c.windows.upperBound else { return first }
        return clamp(min(max(first, offset - c.visible + 1), offset), c)
    }

    /// The next window that has no preview on show, for a click on "+3".
    public func nextHidden(in card: Int, first: Int) -> Int {
        let c = cards[card], next = clamp(first, c) + c.visible
        return c.windows.lowerBound + 1 + (next < c.windows.count - 1 ? next : 0)
    }

    private func clamp(_ first: Int, _ c: Card) -> Int { min(max(first, 0), c.windows.count - 1 - c.visible) }

    /// The next window of the same card, going round.
    public func sibling(of window: Int, backwards: Bool) -> Int {
        guard let card = card(ofWindow: window) else { return window }
        let w = cards[card].windows
        return w.lowerBound + (window - w.lowerBound + (backwards ? w.count - 1 : 1)) % w.count
    }

    /// Down and up first go through the windows of the card, then on to the
    /// card below or above.
    public func window(from window: Int, _ direction: Direction) -> Int {
        guard let card = card(ofWindow: window) else { return window }
        let w = cards[card].windows
        if direction == .down, window + 1 < w.upperBound { return window + 1 }
        if direction == .up, window > w.lowerBound { return window - 1 }
        let next = neighbor(of: card, direction)
        return next == card ? window : cards[next].windows.lowerBound
    }

    /// The window with a number in a card, where 1 is the large one.
    public func window(number: Int, in card: Int) -> Int? {
        guard cards.indices.contains(card), number >= 1, number <= cards[card].windows.count else { return nil }
        return cards[card].windows.lowerBound + number - 1
    }

    // MARK: Mouse

    /// Turns a point in the panel into content coordinates. Nil on the footer.
    public func contentPoint(_ point: CGPoint, scroll: CGFloat) -> CGPoint? {
        point.y < viewport ? CGPoint(x: point.x, y: point.y + scroll) : nil
    }

    /// What a point is on. The header and the gaps of a card stand for its
    /// selected window, or else its large one, so that crossing them never
    /// changes the selection.
    public func hit(at point: CGPoint, selected: Int, first: (Int) -> Int) -> Hit? {
        guard let card = index(at: point) else { return nil }
        let c = cards[card]
        if c.large.contains(point) { return .window(c.windows.lowerBound) }
        if let more = more(in: card), more.frame.contains(point) { return .more(card: card) }
        if let tile = tiles(in: card, first: first(card)).first(where: { $0.frame.contains(point) }) {
            return .window(tile.window)
        }
        return .window(c.windows.contains(selected) ? selected : c.windows.lowerBound)
    }

    /// The close button of a window: in the header of a card with one window,
    /// otherwise in the corner of the preview itself.
    public func closeButton(of window: Int, first: (Int) -> Int) -> CGRect? {
        guard let card = card(ofWindow: window) else { return nil }
        let c = cards[card]
        func corner(_ r: CGRect, _ size: CGFloat) -> CGRect {
            CGRect(x: r.maxX - size, y: r.minY, width: size, height: size)
        }
        if c.windows.count == 1 { return corner(c.frame, Self.closeSize) }
        if window == c.windows.lowerBound { return corner(c.large, Self.smallCloseSize) }
        return tiles(in: card, first: first(card)).first { $0.window == window }.map { corner($0.frame, Self.smallCloseSize) }
    }

    // MARK: Cards

    /// The card at a point in content coordinates (top-left origin).
    public func index(at point: CGPoint) -> Int? { cards.firstIndex { $0.frame.contains(point) } }

    public func neighbor(of index: Int, _ direction: Direction) -> Int {
        guard cards.indices.contains(index) else { return 0 }
        let count = cards.count
        switch direction {
        case .left: return (index + count - 1) % count
        case .right: return (index + 1) % count
        case .up, .down:
            guard rows.count > 1, let row = rows.firstIndex(where: { $0.contains(index) }) else { return index }
            let target = rows[(row + (direction == .down ? 1 : rows.count - 1)) % rows.count]
            let x = cards[index].frame.midX
            return target.min { abs(cards[$0].frame.midX - x) < abs(cards[$1].frame.midX - x) } ?? index
        }
    }

    /// Scroll position that keeps a card fully visible, moving as little as possible.
    public func scroll(toShow index: Int, from current: CGFloat) -> CGFloat {
        let furthest = max(0, contentHeight - viewport)
        guard cards.indices.contains(index) else { return min(max(current, 0), furthest) }
        let top = cards[index].frame.minY - padding
        let bottom = cards[index].frame.maxY + padding - viewport
        return min(max(min(max(current, bottom), top), 0), furthest)
    }
}
