import AppKit
import ApplicationServices

/// The two macOS permissions the app needs. Those for music and calendar are
/// with `MusicAccess` and `CalendarReader`.
enum Permissions {
    enum Access { case denied, someApps, allApps }

    /// Needed to catch the shortcut, list windows and bring them forward.
    ///
    /// Since macOS 27.3 people can allow control of chosen apps only. The plain
    /// check then still says yes, so the all-apps check is asked as well.
    static var access: Access {
        guard AXIsProcessTrusted() else { return .denied }
        guard let (key, everyApp) = allAppsOption else { return .allApps }
        return AXIsProcessTrustedWithOptions([key: everyApp] as CFDictionary) ? .allApps : .someApps
    }

    /// Needed for the live previews only.
    static var canCapture: Bool { CGPreflightScreenCaptureAccess() }

    /// What System Settings calls the first permission on this macOS version.
    static var accessPaneName: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    static var accessHelp: String {
        if #available(macOS 27.3, *) {
            return "In the list, click +, add TaboMac, then choose Override System Protections. "
                + "Allowing only some apps hides the windows of all the others."
        }
        return "Turn on TaboMac in the list."
    }

    static func requestAccess() {
        // The literal value of kAXTrustedCheckOptionPrompt.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        open("Privacy_Accessibility")
    }

    static func requestCapture() {
        CGRequestScreenCaptureAccess()
        open("Privacy_ScreenCapture")
    }

    /// Where "Open Anyway" is.
    static func openSecuritySettings() { open("Security") }

    /// For when the user said no before. macOS asks only once.
    static func openAutomationSettings() { open("Privacy_Automation") }
    static func openCalendarSettings() { open("Privacy_Calendars") }

    private static func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// These constants are new in macOS 27.3, so they are looked up at run time.
    /// That keeps the app buildable with older versions of Xcode.
    private static let allAppsOption: (String, String)? = {
        guard let bundle = CFBundleGetBundleWithIdentifier("com.apple.ApplicationServices" as CFString),
              let key = constant("kAXTrustedCheckOptionTargetBundleIdentifier", in: bundle),
              let value = constant("kAXTrustedCheckTargetAllApplications", in: bundle) else { return nil }
        return (key, value)
    }()

    private static func constant(_ name: String, in bundle: CFBundle) -> String? {
        guard let address = CFBundleGetDataPointerForName(bundle, name as CFString) else { return nil }
        return address.assumingMemoryBound(to: CFString?.self).pointee as String?
    }
}
