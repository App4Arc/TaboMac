import AppKit
import SwiftUI
import TaboCore

/// A floating window that never takes focus from the app you are in.
final class FloatingPanel: NSPanel {
    init(surface: PanelSurface) {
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

/// Blurred background plus mouse handling. The contents are drawn by SwiftUI,
/// but all mouse events land here, because the panel is never the active window.
class PanelSurface: NSVisualEffectView {
    init(_ view: some View, radius: CGFloat) {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    /// The pointer with a top-left origin.
    func point(of event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)
    }
}

final class SwitcherSurface: PanelSurface {
    var onHover: ((Int) -> Void)?
    var onClick: ((Int, _ onCloseButton: Bool) -> Void)?
    private let model: SwitcherModel

    init(model: SwitcherModel) {
        self.model = model
        super.init(SwitcherView(model: model), radius: 18)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseMoved(with event: NSEvent) {
        // Ignore the pointer simply being where the panel appeared.
        guard event.deltaX != 0 || event.deltaY != 0, let point = content(event),
              let index = model.layout.index(at: point) else { return }
        onHover?(index)
    }

    override func mouseUp(with event: NSEvent) {
        guard let point = content(event), let index = model.layout.index(at: point) else { return }
        onClick?(index, index == model.selected && model.layout.closeButton(of: index)?.contains(point) == true)
    }

    /// The pointer in content coordinates. Nil below the cards.
    private func content(_ event: NSEvent) -> CGPoint? {
        model.layout.contentPoint(point(of: event), scroll: model.scroll)
    }
}
