import AppKit
import TaboCore

/// Listens to the keyboard system-wide, and hides the switcher's own key
/// presses from other apps. Nothing typed is ever stored.
@MainActor
final class KeyboardTap {
    var onAction: ((SwitcherAction) -> Void)?
    private(set) var logic = KeyLogic()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { port != nil }

    func start() -> Bool {
        if isRunning { return true }
        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = kinds.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }

        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            // The tap runs on the main run loop, so this is the main thread.
            let swallow = MainActor.assumeIsolated {
                Unmanaged<KeyboardTap>.fromOpaque(info).takeUnretainedValue().receive(type, event)
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }

        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        port = nil
        source = nil
        logic.reset()
    }

    func setTriggers(_ triggers: [Modifiers]) { logic.triggers = triggers }

    /// Ends the session after a mouse click.
    func endSession() { logic.end() }

    /// Safety net: true when the held key is no longer down, for the rare
    /// case where macOS did not deliver its release.
    var missedRelease: Bool {
        guard let holding = logic.holding else { return false }
        return !Self.modifiers(CGEventSource.flagsState(.combinedSessionState)).contains(holding)
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let kind: KeyInput.Kind
        switch type {
        case .keyDown: kind = .down
        case .keyUp: kind = .up
        case .flagsChanged: kind = .flags
        default:
            // macOS switches a tap off when it was slow to answer. Switch it back on.
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        let input = KeyInput(kind, event.getIntegerValueField(.keyboardEventKeycode),
                             Self.modifiers(event.flags),
                             isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        let result = logic.handle(input)
        if let action = result.action {
            // Answer macOS first, then do the work.
            DispatchQueue.main.async { [weak self] in self?.onAction?(action) }
        }
        return result.swallow
    }

    private static func modifiers(_ flags: CGEventFlags) -> Modifiers {
        var m: Modifiers = []
        if flags.contains(.maskAlternate) { m.insert(.option) }
        if flags.contains(.maskCommand) { m.insert(.command) }
        if flags.contains(.maskShift) { m.insert(.shift) }
        if flags.contains(.maskControl) { m.insert(.control) }
        return m
    }
}
