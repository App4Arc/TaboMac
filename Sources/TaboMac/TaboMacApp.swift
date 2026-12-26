import AppKit

@main
enum TaboMacMain {
    @MainActor
    static func main() {
        if let path = Diagnose.outputPath { return Diagnose.run(writingTo: path) }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, never in the Dock
        withExtendedLifetime(delegate) { app.run() }
    }
}

enum Prefs {
    static let shortcut = "shortcut"
    static let showMinimized = "showMinimized"
    static let showHidden = "showHidden"
    static let showWindowless = "showWindowless"
    static let groupByApp = "groupByApp"
    static let showHints = "showHints"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            shortcut: Shortcut.option.rawValue,
            showMinimized: true,
            showHidden: true,
            showWindowless: true,
            groupByApp: true,
            showHints: true
        ])
    }
}
