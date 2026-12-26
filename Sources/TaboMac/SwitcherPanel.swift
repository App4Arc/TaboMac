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
        // Not `.stationary`: when any app leaves full screen, macOS takes a hidden
        // stationary window off all other Spaces and never puts it back.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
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
    var onClick: ((Int, CardPart) -> Void)?
    private let model: SwitcherModel

    init(model: SwitcherModel) {
        self.model = model
        super.init(SwitcherView(model: model), radius: 18)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseMoved(with event: NSEvent) {
        // Ignore the pointer simply being where the panel appeared.
        guard event.deltaX != 0 || event.deltaY != 0 else { return }
        guard let point = content(event), let index = model.layout.index(at: point),
              model.items.indices.contains(index) else { return model.pointer.reset() }
        onHover?(index)
        model.pointer.move(to: index, part(at: point, of: index), canResize: model.items[index].canResize)
    }

    override func mouseExited(with event: NSEvent) { model.pointer.reset() }

    /// What the button went down on. Cards can move before it comes up again.
    private var pressed: (id: WindowItem.ID, part: CardPart)?
    private var justClosed = false

    private func hit(_ event: NSEvent) -> (index: Int, id: WindowItem.ID, part: CardPart)? {
        guard let point = content(event), let index = model.layout.index(at: point), model.items.indices.contains(index) else { return nil }
        // Buttons are on the highlighted card only.
        return (index, model.items[index].id, index == model.selected ? part(at: point, of: index) : .picture)
    }

    override func mouseDown(with event: NSEvent) { pressed = hit(event).map { ($0.id, $0.part) } }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        // By the second click of a double click, another card may be there.
        if event.clickCount > 1, justClosed { return }
        guard let hit = hit(event), let pressed, pressed.id == hit.id, pressed.part == hit.part else { return }
        justClosed = hit.part == .button(.close)
        onClick?(hit.index, hit.part)
    }

    /// After the cards moved under a pointer that did not.
    func followPointer() {
        guard let window else { return }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(p),
              let point = model.layout.contentPoint(CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y), scroll: model.scroll),
              let index = model.layout.index(at: point), model.items.indices.contains(index) else { return model.pointer.reset() }
        onHover?(index)
        model.pointer.move(to: index, part(at: point, of: index), canResize: model.items[index].canResize)
    }

    private func part(at point: CGPoint, of index: Int) -> CardPart {
        guard model.items.indices.contains(index) else { return .picture }
        return model.layout.part(at: point, of: index, buttons: WindowActions.shown(model.items[index]),
                                 isStripOpen: model.pointer.strip == index)
    }

    /// The pointer in content coordinates. Nil below the cards.
    private func content(_ event: NSEvent) -> CGPoint? {
        model.layout.contentPoint(point(of: event), scroll: model.scroll)
    }
}
