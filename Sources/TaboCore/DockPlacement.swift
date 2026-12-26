import CoreGraphics

/// Where the Dock is, and where its panel goes. All in screen coordinates with
/// the origin at the bottom left, as AppKit has them.
public enum DockSide: Equatable, Sendable {
    case bottom, left, right

    /// `dock` is the frame of the row of icons.
    public static func of(dock: CGRect, on screen: CGRect) -> DockSide {
        if dock.width >= dock.height { return .bottom }
        return dock.midX < screen.midX ? .left : .right
    }

    public var isVertical: Bool { self != .bottom }
}

public struct DockPlacement: Equatable {
    public var side: DockSide
    public var icon: CGRect
    /// The row of icons.
    public var dock: CGRect
    /// The part of the screen that is free to use.
    public var area: CGRect

    public static let gap: CGFloat = 10, margin: CGFloat = 8

    public init(side: DockSide, icon: CGRect, dock: CGRect, area: CGRect) {
        self.side = side; self.icon = icon; self.dock = dock; self.area = area
    }

    /// The edge the panel keeps clear of, so that it never covers an icon. A
    /// magnified icon reaches further out than the Dock itself.
    private var edge: CGFloat {
        switch side {
        case .bottom: return max(icon.maxY, dock.maxY, area.minY) + Self.gap
        case .left: return max(icon.maxX, dock.maxX, area.minX) + Self.gap
        case .right: return min(icon.minX, dock.minX, area.maxX) - Self.gap
        }
    }

    /// The largest a panel can be here.
    public var room: CGSize {
        let m = Self.margin
        switch side {
        case .bottom: return CGSize(width: area.width - 2 * m, height: max(0, area.maxY - m - edge))
        case .left: return CGSize(width: max(0, area.maxX - m - edge), height: area.height - 2 * m)
        case .right: return CGSize(width: max(0, edge - area.minX - m), height: area.height - 2 * m)
        }
    }

    /// Centred on the icon, but moved to stay on the screen.
    public func panel(_ size: CGSize) -> CGRect {
        func fit(_ middle: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            max(low + Self.margin, min(middle - length / 2, high - Self.margin - length)).rounded()
        }
        switch side {
        case .bottom: return CGRect(origin: CGPoint(x: fit(icon.midX, size.width, area.minX, area.maxX), y: edge.rounded(.up)), size: size)
        case .left: return CGRect(origin: CGPoint(x: edge.rounded(.up), y: fit(icon.midY, size.height, area.minY, area.maxY)), size: size)
        case .right: return CGRect(origin: CGPoint(x: (edge - size.width).rounded(.down), y: fit(icon.midY, size.height, area.minY, area.maxY)), size: size)
        }
    }

    /// The strip between the Dock and the panel, which the pointer crosses on
    /// its way.
    public func bridge(to panel: CGRect) -> CGRect {
        switch side {
        case .bottom: return CGRect(x: min(panel.minX, icon.minX), y: icon.maxY, width: max(panel.maxX, icon.maxX) - min(panel.minX, icon.minX),
                                    height: max(0, panel.minY - icon.maxY))
        case .left: return CGRect(x: icon.maxX, y: min(panel.minY, icon.minY), width: max(0, panel.minX - icon.maxX),
                                  height: max(panel.maxY, icon.maxY) - min(panel.minY, icon.minY))
        case .right: return CGRect(x: panel.maxX, y: min(panel.minY, icon.minY), width: max(0, icon.minX - panel.maxX),
                                   height: max(panel.maxY, icon.maxY) - min(panel.minY, icon.minY))
        }
    }
}
