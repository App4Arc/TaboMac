import CoreGraphics

/// Where everything in the Dock panel is, for drawing and for the mouse.
/// Top-left origin.
public struct DockPanelLayout: Equatable {
    public struct Content: Equatable {
        /// `ask` is a line with a button that asks for the permission.
        public enum Extra: Equatable { case none, ask, shown }
        public var windows = 0
        public var music = Extra.none
        public var calendar = Extra.none
        public init(windows: Int = 0, music: Extra = .none, calendar: Extra = .none) {
            self.windows = windows; self.music = music; self.calendar = calendar
        }
        public var isEmpty: Bool { windows == 0 && music == .none && calendar == .none }
    }

    public struct Music: Equatable {
        public var row = CGRect.zero, artwork = CGRect.zero, text = CGRect.zero
        public var previous = CGRect.zero, playPause = CGRect.zero, next = CGRect.zero
    }

    public struct Day: Equatable {
        public var row = CGRect.zero, previous = CGRect.zero, title = CGRect.zero, next = CGRect.zero, today = CGRect.zero
        /// Always the same number, so that the arrows stay under the pointer
        /// while going from day to day.
        public var events: [CGRect] = []
    }

    public struct Ask: Equatable {
        public var text = CGRect.zero, button = CGRect.zero
    }

    public enum Target: Equatable {
        case window(Int), button(Int, WindowButton), snap(Int, Snap)
        case previousTrack, playPause, nextTrack, allowMusic
        case previousDay, nextDay, today, openCalendar, allowCalendar
    }

    public static let padding: CGFloat = 12, titleHeight: CGFloat = 18, gap: CGFloat = 10
    static let extraWidth: CGFloat = 300, askHeight: CGFloat = 40, eventHeight: CGFloat = 22

    public private(set) var size = CGSize.zero
    public private(set) var title = CGRect.zero
    public private(set) var music: Music?
    public private(set) var musicAsk: Ask?
    public private(set) var day: Day?
    public private(set) var calendarAsk: Ask?
    /// The visible part of the previews, and where they are inside it.
    public private(set) var windows = CGRect.zero
    public private(set) var cards = CardLayout()

    public init() {}

    public init(_ content: Content, side: DockSide, room: CGSize) {
        guard !content.isEmpty else { return }
        let p = Self.padding
        var extraHeight: CGFloat = 0
        if content.music != .none { extraHeight += (content.music == .ask ? Self.askHeight : 48) + Self.gap }
        if content.calendar != .none {
            extraHeight += (content.calendar == .ask ? Self.askHeight : 28 + CGFloat(EventList.rows) * Self.eventHeight) + Self.gap
        }
        let hasExtras = extraHeight > 0
        let above = p + Self.titleHeight + Self.gap + extraHeight

        if content.windows > 0 {
            // Tight against the panel's own padding, but the outline of a card needs a little room.
            var m = CardLayout.Metrics(maxWidth: room.width - 2 * (p - 4), maxHeight: room.height - above - (p - 4) + 4)
            m.headerHeight = 26
            m.inset = 6
            m.spacing = 6
            m.padding = 4
            m.tallest = 124
            m.shortest = 72
            // One column beside a Dock at the side, more only if it gets too long.
            m.maxColumns = side.isVertical ? 1 : .max
            repeat {
                cards = CardLayout(groups: [content.windows], metrics: m)
                if cards.furthestScroll == 0 || m.maxColumns >= content.windows { break }
                m.maxColumns += 1
            } while true
        }

        let inner = max(cards.size.width - 8, hasExtras ? min(Self.extraWidth, room.width - 2 * p) : 120)
        let width = inner + 2 * p
        var y = p
        title = CGRect(x: p, y: y, width: inner, height: Self.titleHeight)
        y = title.maxY + Self.gap

        func ask() -> Ask {
            defer { y += Self.askHeight + Self.gap }
            return Ask(text: CGRect(x: p + 8, y: y, width: inner - 88, height: Self.askHeight),
                       button: CGRect(x: p + inner - 72, y: y + 8, width: 64, height: Self.askHeight - 16))
        }
        switch content.music {
        case .none: break
        case .ask: musicAsk = ask()
        case .shown:
            let row = CGRect(x: p, y: y, width: inner, height: 48)
            func button(_ fromRight: CGFloat) -> CGRect {
                CGRect(x: row.maxX - 6 - fromRight * 32, y: row.minY + 8, width: 32, height: 32)
            }
            music = Music(row: row, artwork: CGRect(x: p + 6, y: y + 6, width: 36, height: 36),
                          text: CGRect(x: p + 50, y: y, width: inner - 50 - 108, height: 48),
                          previous: button(3), playPause: button(2), next: button(1))
            y = row.maxY + Self.gap
        }
        switch content.calendar {
        case .none: break
        case .ask: calendarAsk = ask()
        case .shown:
            let row = CGRect(x: p, y: y, width: inner, height: 28 + CGFloat(EventList.rows) * Self.eventHeight)
            day = Day(row: row, previous: CGRect(x: p + 2, y: y + 1, width: 26, height: 26),
                      title: CGRect(x: p + 28, y: y, width: 118, height: 28),
                      next: CGRect(x: p + 146, y: y + 1, width: 26, height: 26),
                      today: CGRect(x: row.maxX - 60, y: y + 3, width: 54, height: 22),
                      events: (0..<EventList.rows).map {
                          CGRect(x: p + 8, y: y + 28 + CGFloat($0) * Self.eventHeight, width: inner - 16, height: Self.eventHeight)
                      })
            y = row.maxY + Self.gap
        }
        if content.windows > 0 {
            windows = CGRect(x: ((width - cards.size.width) / 2).rounded(), y: y - 4, width: cards.size.width, height: cards.size.height)
            y = windows.maxY - 4 + p
        } else {
            y += p - Self.gap
        }
        size = CGSize(width: width, height: y)
    }

    /// The card at a point, for highlighting.
    public func card(at point: CGPoint, scroll: CGFloat) -> Int? {
        guard windows.contains(point) else { return nil }
        return cards.index(at: CGPoint(x: point.x - windows.minX, y: point.y - windows.minY + scroll))
    }

    /// `buttons` says which ones a card shows, and `strip` which card has its
    /// strip open.
    public func target(at point: CGPoint, scroll: CGFloat, strip: Int? = nil,
                       buttons: (Int) -> Set<WindowButton> = { _ in [] }) -> Target? {
        if let i = card(at: point, scroll: scroll) {
            let inside = CGPoint(x: point.x - windows.minX, y: point.y - windows.minY + scroll)
            switch cards.part(at: inside, of: i, buttons: buttons(i), isStripOpen: strip == i) {
            case .picture: return .window(i)
            case .button(let button): return .button(i, button)
            case .snap(let snap): return .snap(i, snap)
            }
        }
        if let music {
            if music.previous.contains(point) { return .previousTrack }
            if music.playPause.contains(point) { return .playPause }
            if music.next.contains(point) { return .nextTrack }
        }
        if musicAsk?.button.contains(point) == true { return .allowMusic }
        if let day {
            if day.previous.contains(point) { return .previousDay }
            if day.next.contains(point) { return .nextDay }
            if day.today.contains(point) { return .today }
            if day.events.contains(where: { $0.contains(point) }) { return .openCalendar }
        }
        if calendarAsk?.button.contains(point) == true { return .allowCalendar }
        return nil
    }
}
