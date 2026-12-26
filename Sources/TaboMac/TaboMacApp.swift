import AppKit
import TaboCore

@main
enum TaboMacMain {
    @MainActor
    static func main() {
        #if DEBUG
        if let path = Diagnose.outputPath { return Diagnose.run(writingTo: path) }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, never in the Dock
        withExtendedLifetime(delegate) { app.run() }
    }
}

enum Credit {
    static let text = "Developed by App4Arc"
    static let url = URL(string: "https://app4arc.mahmudulmashrafe.com")!
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    /// Tells copies apart. It only ever goes up.
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }
}

enum Prefs {
    static let shortcut = "shortcut"
    static let showMinimized = "showMinimized"
    static let showHidden = "showHidden"
    static let showWindowless = "showWindowless"
    static let showHints = "showHints"
    static let dockPreviews = "dockPreviews"
    static let lastWindow = "lastWindow"
    static let musicControls = "musicControls"
    static let calendarEvents = "calendarEvents"
    /// Opening at login was turned on once, or the user chose.
    static let loginDecided = "loginDecided"
    /// The disk image to eject after installing.
    static let ejectDisk = "ejectDisk"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            shortcut: Shortcut.option.rawValue,
            showMinimized: true,
            showHidden: true,
            showWindowless: true,
            showHints: true,
            dockPreviews: true,
            lastWindow: LastWindowChoice.quit.rawValue,
            musicControls: true,
            calendarEvents: true
        ])
    }
}
