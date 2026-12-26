import CoreGraphics

/// The buttons on a window's card, in the order the Mac has them.
public enum WindowButton: Int, CaseIterable, Sendable {
    case close, minimize, resize

    /// Which ones make sense. A card without a window can only quit its app,
    /// and not even that while the app has a window out of our reach.
    public static func shown(hasWindow: Bool, isElsewhere: Bool, isMinimized: Bool, isHidden: Bool) -> Set<WindowButton> {
        if !hasWindow { return isElsewhere ? [] : [.close] }
        if isHidden { return [.close] }
        return isMinimized ? [.close, .minimize] : [.close, .minimize, .resize]
    }
}

/// The places a window can be sent to.
public enum Snap: Int, CaseIterable, Sendable { case leftHalf, rightHalf, fill }

/// What part of a card a point is on.
public enum CardPart: Equatable, Sendable {
    case picture
    case button(WindowButton)
    /// In the strip that opens below the green button.
    case snap(Snap)
}

extension CardLayout {
    public static let buttonSize: CGFloat = 22
    static let buttonMargin: CGFloat = 4
    public static let snapSize = CGSize(width: 30, height: 24)

    /// The buttons lie over the top left of the picture, so that nothing moves
    /// when they appear. All frames are relative to the card.
    public func frame(of button: WindowButton) -> CGRect {
        CGRect(x: previewFrame.minX + Self.buttonMargin + CGFloat(button.rawValue) * Self.buttonSize,
               y: previewFrame.minY + Self.buttonMargin, width: Self.buttonSize, height: Self.buttonSize)
    }

    /// Right below the buttons, without a gap that the pointer could fall into.
    public func frame(of snap: Snap) -> CGRect {
        CGRect(x: previewFrame.minX + Self.buttonMargin + CGFloat(snap.rawValue) * Self.snapSize.width,
               y: frame(of: .close).maxY, width: Self.snapSize.width, height: Self.snapSize.height)
    }

    /// `point` is in content coordinates and on the card.
    public func part(at point: CGPoint, of index: Int, buttons: Set<WindowButton>, isStripOpen: Bool) -> CardPart {
        guard cards.indices.contains(index) else { return .picture }
        let p = CGPoint(x: point.x - cards[index].minX, y: point.y - cards[index].minY)
        if let button = WindowButton.allCases.first(where: { buttons.contains($0) && frame(of: $0).contains(p) }) { return .button(button) }
        if isStripOpen, let snap = Snap.allCases.first(where: { frame(of: $0).contains(p) }) { return .snap(snap) }
        return .picture
    }
}

/// Works out where a window goes. Any coordinates, as long as they are the same
/// for all. Accessibility counts from the top, but that makes no difference.
public struct SnapPlan: Equatable, Sendable {
    /// What is remembered about a window that was moved.
    public struct Memory: Equatable, Sendable {
        public var original: CGRect
        /// Where it really ended up, which a minimum size can change.
        public var applied: CGRect
        public var snap: Snap
        public init(original: CGRect, applied: CGRect, snap: Snap) {
            self.original = original; self.applied = applied; self.snap = snap
        }
    }

    public var frame: CGRect
    /// Nil when the window goes back to where it was.
    public var original: CGRect?

    /// Filling a second time goes back, unless the user moved the window since.
    public init(_ snap: Snap, current: CGRect, area: CGRect, memory: Memory?) {
        let unmoved = memory.flatMap { Self.isSame($0.applied, current) ? $0 : nil }
        if snap == .fill, let unmoved, unmoved.snap == .fill {
            frame = unmoved.original
            original = nil
            return
        }
        original = unmoved?.original ?? current
        let half = (area.width / 2).rounded(.down)
        switch snap {
        case .fill: frame = area
        case .leftHalf: frame = CGRect(x: area.minX, y: area.minY, width: half, height: area.height)
        case .rightHalf: frame = CGRect(x: area.maxX - half, y: area.minY, width: half, height: area.height)
        }
    }

    /// Where to put a window that did not take the size it was given: still on
    /// the screen, and at the right edge for the right half.
    public static func settle(_ size: CGSize, for snap: Snap, in area: CGRect) -> CGPoint {
        CGPoint(x: snap == .rightHalf ? max(area.minX, area.maxX - size.width) : area.minX, y: area.minY)
    }

    static func isSame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4
    }

    /// The screen a window is on: the one that shows most of it.
    public static func screen(of window: CGRect, among screens: [CGRect]) -> Int? {
        func shared(_ i: Int) -> CGFloat { let r = screens[i].intersection(window); return r.isNull ? 0 : r.width * r.height }
        return screens.indices.max { shared($0) < shared($1) }
    }
}
