// Presses Command + Tab the way a keyboard does, and checks that a tap like
// TaboMac's gets it before the Mac's own app switcher. Needs Accessibility,
// which GitHub's machines have.  swift Tests/command-tab.swift
import AppKit

var heard = 0
let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                            eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue, callback: { _, _, event, _ in
    guard event.getIntegerValueField(.keyboardEventKeycode) == 48, event.flags.contains(.maskCommand) else { return Unmanaged.passUnretained(event) }
    heard += 1
    return nil
}, userInfo: nil)
guard let tap else { print("No permission to listen to the keyboard here, so this was not tested."); exit(0) }
CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
let before = NSWorkspace.shared.frontmostApplication?.processIdentifier
func press(_ key: CGKeyCode, _ down: Bool, _ flags: CGEventFlags) {
    let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: key, keyDown: down)!
    event.flags = flags
    event.post(tap: .cghidEventTap)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
}
for _ in 0..<3 {
    press(55, true, .maskCommand); press(48, true, .maskCommand); press(48, false, .maskCommand); press(55, false, [])
}
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
let stayed = before == NSWorkspace.shared.frontmostApplication?.processIdentifier
print("Heard \(heard) of 3. The app in front \(stayed ? "stayed" : "changed").")
exit(heard == 3 && stayed ? 0 : 1)
