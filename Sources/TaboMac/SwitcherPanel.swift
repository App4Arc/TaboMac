import AppKit
import TaboCore
import SwiftUI

/// The floating window. It never takes focus from the app you are in.
final class SwitcherPanel: NSPanel {
    let surface: SwitcherSurface

    init(model: SwitcherModel) {
        surface = SwitcherSurface(model: model)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = surface
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Blurred background plus mouse handling. The cards are drawn by SwiftUI, but
/// all mouse events land here, because the panel is never the active window.
final class SwitcherSurface: NSVisualEffectView {
    var onHover: ((Int) -> Void)?
    var onClick: ((Int, _ onCloseButton: Bool) -> Void)?
    /// A click on the "+3" cell of a card.
    var onMore: ((_ card: Int) -> Void)?
    private let model: SwitcherModel

    init(model: SwitcherModel) {
        self.model = model
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        let host = NSHostingView(rootView: SwitcherView(model: model))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) {
        // Ignore the pointer simply being where the panel appeared.
        guard event.deltaX != 0 || event.deltaY != 0, let point = point(of: event), case .window(let index)? = hit(point) else { return }
        onHover?(index)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let point = point(of: event) else { return }
        switch hit(point) {
        case .window(let index)?:
            let close = model.layout.closeButton(of: index, first: model.slide)
            onClick?(index, index == model.selected && close?.contains(point) == true)
        case .more(let card)?: onMore?(card)
        case nil: break
        }
    }

    private func hit(_ point: CGPoint) -> CardLayout.Hit? {
        model.layout.hit(at: point, selected: model.selected, first: model.slide)
    }

    /// The pointer in content coordinates (top-left origin). Nil below the cards.
    private func point(of event: NSEvent) -> CGPoint? {
        let p = convert(event.locationInWindow, from: nil)
        return model.layout.contentPoint(CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y), scroll: model.scroll)
    }
}
