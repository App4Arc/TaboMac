import ServiceManagement
import SwiftUI
import TaboCore

/// Keeps the permission rows in step with System Settings.
@MainActor
final class PermissionStatus: ObservableObject {
    @Published private(set) var access = Permissions.access
    @Published private(set) var canCapture = Permissions.canCapture

    func update() {
        let access = Permissions.access, canCapture = Permissions.canCapture
        if access != self.access { self.access = access }
        if canCapture != self.canCapture { self.canCapture = canCapture }
    }
}

/// The permissions for the extras in the Dock panel. Looked at only while
/// Settings is open.
@MainActor
final class ExtrasStatus: ObservableObject {
    @Published private(set) var calendar = CalendarReader.Access.notAsked
    /// Of the music apps that are running. macOS can't say for others.
    @Published private(set) var music: [MusicApp: MusicAccess.State] = [:]

    func update() {
        let calendar = CalendarReader.access
        if calendar != self.calendar { self.calendar = calendar }
        Task {
            var music: [MusicApp: MusicAccess.State] = [:]
            for app in MusicApp.allCases {
                let access = await MusicAccess.check(app)
                if access != .notRunning { music[app] = access }
            }
            if music != self.music { self.music = music }
        }
    }

    func allowCalendar() {
        if calendar == .denied { return Permissions.openCalendarSettings() }
        CalendarReader.ask { [weak self] in self?.update() }
    }

    func allow(_ app: MusicApp) {
        if music[app] == .denied { return Permissions.openAutomationSettings() }
        Task {
            _ = await MusicAccess.check(app, ask: true)
            update()
        }
    }
}

/// The "Open at login" switch. An object rather than `@State`, because in newer
/// SDKs `@State` is a macro that the Command Line Tools alone cannot build.
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()

    @Published private(set) var status = LoginItem.current
    @Published private(set) var error: String?
    var isOn: Bool { status == .on }

    func update() {
        if status != Self.current { status = Self.current }
    }

    private static var current: StartAtLogin.Status {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    /// The first time the app runs from Applications, and never again. True if
    /// this was that time.
    func turnOnOnce() -> Bool {
        guard StartAtLogin.shouldTurnOn(wasDone: UserDefaults.standard.bool(forKey: Prefs.loginDecided),
                                        place: Installer.place, status: Self.current) else { return false }
        set(true)
        return true
    }

    func set(_ on: Bool) {
        UserDefaults.standard.set(true, forKey: Prefs.loginDecided)   // even if macOS says no
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "macOS didn't allow this: \(error.localizedDescription)"
        }
        update()
    }
}

struct SettingsView: View {
    @ObservedObject var status: PermissionStatus
    @ObservedObject var extras: ExtrasStatus
    let relaunch: () -> Void

    @AppStorage(Prefs.shortcut) private var shortcut = Shortcut.option
    @AppStorage(Prefs.showMinimized) private var showMinimized = true
    @AppStorage(Prefs.showHidden) private var showHidden = true
    @AppStorage(Prefs.showWindowless) private var showWindowless = true
    @AppStorage(Prefs.lastWindow) private var lastWindow = LastWindowChoice.quit
    @AppStorage(Prefs.dockPreviews) private var dockPreviews = true
    @AppStorage(Prefs.musicControls) private var musicControls = true
    @AppStorage(Prefs.calendarEvents) private var calendarEvents = true
    @AppStorage(Prefs.showHints) private var showHints = true
    @ObservedObject private var login = LoginItem.shared

    var body: some View {
        Form {
            Section {
                PermissionRow(title: Permissions.accessPaneName,
                              detail: accessDetail, isOn: status.access == .allApps,
                              action: Permissions.requestAccess)
                PermissionRow(title: "Screen Recording",
                              detail: "Optional. Shows live previews instead of app icons. Previews stay in memory on this Mac.",
                              isOn: status.canCapture, action: Permissions.requestCapture)
                if !status.canCapture {
                    HStack {
                        Text("Turned it on and still see icons?").foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart TaboMac", action: relaunch)
                    }
                    .font(.callout)
                }
            } header: {
                Text("Permissions")
            }

            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
                if login.status == .needsApproval {
                    HStack {
                        Text("macOS has this turned off.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    .font(.callout)
                }
                if let error = login.error { Text(error).font(.callout).foregroundStyle(.red) }
            }

            Section("Switcher") {
                Picker("Shortcut", selection: $shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Include minimized windows", isOn: $showMinimized)
                Toggle("Include windows of hidden apps", isOn: $showHidden)
                Toggle("Include running apps with no window", isOn: $showWindowless)
                Toggle("Show key hints", isOn: $showHints)
            }

            Section("Closing") {
                Picker("When I close an app's last window", selection: $lastWindow) {
                    Text("Quit the app").tag(LastWindowChoice.quit)
                    Text("Force quit at once").tag(LastWindowChoice.forceQuit)
                    Text("Only close the window").tag(LastWindowChoice.closeOnly)
                }
                switch lastWindow {
                case .quit:
                    Text("If the app doesn't quit within a few seconds and asks nothing, it is forced to.")
                        .font(.callout).foregroundStyle(.secondary)
                case .forceQuit:
                    Text("Unsaved changes are lost, without a question.").font(.callout).foregroundStyle(.red)
                case .closeOnly: EmptyView()
                }
            }

            Section {
                Toggle("Show windows when pointing at an app in the Dock", isOn: $dockPreviews)
                Toggle("Music controls for Spotify and Apple Music", isOn: $musicControls).disabled(!dockPreviews)
                if dockPreviews, musicControls {
                    ForEach(MusicApp.allCases.filter { extras.music[$0] != nil && extras.music[$0] != .allowed }, id: \.self) { app in
                        PermissionRow(title: "Control \(app.name)", detail: "macOS asks once for each app.", isOn: false,
                                      action: { extras.allow(app) })
                    }
                }
                Toggle("Events for Calendar", isOn: $calendarEvents).disabled(!dockPreviews)
                if dockPreviews, calendarEvents, extras.calendar != .allowed {
                    PermissionRow(title: "Calendar access", detail: "Events are read only while they are shown, and never stored.",
                                  isOn: false, action: extras.allowCalendar)
                }
            } header: {
                Text("Dock")
            }

            Section("How to use it") {
                Tip(keys: shortcut.keys, text: "Tap once to go to the previous window")
                Tip(keys: "Hold", text: "Keep the first key down to see everything. Tab moves on, ⇧ Tab moves back")
                Tip(keys: "← ↑ ↓ →", text: "Move around. The mouse works too")
                Tip(keys: "W", text: "Close the highlighted window. The app quits with its last one")
                Tip(keys: "M", text: "Minimize it, or bring it back")
                Tip(keys: "F", text: "Fill the screen, or go back to the size before")
                Tip(keys: "Esc", text: "Stay where you are")
            }

            Section {} footer: {
                VStack(spacing: 2) {
                    Text("TaboMac \(Credit.version) (\(Credit.build))")
                    Link(Credit.text, destination: Credit.url).help(Credit.url.absoluteString)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 760)
    }

    private var accessDetail: String {
        switch status.access {
        case .allApps: return "Lets TaboMac catch the shortcut and switch windows."
        case .denied: return "Required. " + Permissions.accessHelp
        case .someApps: return "TaboMac can only see some of your apps. " + Permissions.accessHelp
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(isOn ? .green : .orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !isOn { Button("Allow…", action: action) }
        }
    }
}

private struct Tip: View {
    let keys: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(keys).fontWeight(.semibold).frame(width: 80, alignment: .leading)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
