import AppKit
import TaboCore

@main
enum TaboMacMain {
    @MainActor
    static func main() {
        #if DEBUG
        if let path = Diagnose.outputPath { return Diagnose.run(writingTo: path) }
        if Pictures.folder != nil {
            Task { await Pictures.take() }
            return NSApplication.shared.run()
        }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar only, never in the Dock
        withExtendedLifetime(delegate) { app.run() }
    }
}

enum Credit {
    static let developer = "App4Arc"
    static let site = URL(string: "https://app4arc.com")!
    static let email = "mail@app4arc.com"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    /// Tells copies apart. It only ever goes up.
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }

    /// For the About window, with links that work.
    static var about: NSAttributedString {
        let middle = NSMutableParagraphStyle()
        middle.alignment = .center
        middle.lineSpacing = 3
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: middle]
        let text = NSMutableAttributedString(string: "Switch windows, the Windows way\nDeveloped by \(developer)\n", attributes: base)
        for (words, link) in [(site.host ?? "", site), (email, URL(string: "mailto:\(email)")!)] {
            if words == email { text.append(NSAttributedString(string: "  ·  ", attributes: base)) }
            text.append(NSAttributedString(string: words, attributes: base.merging([.link: link]) { $1 }))
        }
        return text
    }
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
    static let checksForUpdates = "checksForUpdates"
    /// The release macOS has shown its message for.
    static let toldAboutUpdate = "toldAboutUpdate"
    /// Opening at login was turned on once, or the user chose.
    static let loginDecided = "loginDecided"
    /// The disk image to eject after installing.
    static let ejectDisk = "ejectDisk"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            shortcut: Shortcut.command.rawValue,
            showMinimized: true,
            showHidden: true,
            showWindowless: true,
            showHints: true,
            dockPreviews: true,
            lastWindow: LastWindowChoice.quit.rawValue,
            musicControls: true,
            calendarEvents: true,
            checksForUpdates: true
        ])
    }
}
