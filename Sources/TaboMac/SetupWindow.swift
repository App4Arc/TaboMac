import AppKit
import SwiftUI
import TaboCore

/// The setup assistant, shown when the app is opened from the disk image.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = SetupModel()

    func show() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SetupView.size),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = "Install TaboMac"
        let view = NSHostingView(rootView: SetupView(model: model))
        view.safeAreaRegions = []   // the page goes up behind the title bar
        window.contentView = view
        window.delegate = self
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Not in the middle of replacing the app.
    func windowShouldClose(_ sender: NSWindow) -> Bool { !model.isInstalling }
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}

@MainActor
final class SetupModel: ObservableObject {
    struct Job: Identifiable {
        let id: Int
        let title: String
        var state = SetupTaskState.pending
    }

    @Published private(set) var step = SetupStep.welcome
    @Published private(set) var isGoingBack = false
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var error: String?
    @Published private(set) var isInstalling = false
    @Published var place: Installer.Location
    @Published var opensAtLogin = true
    @Published var showsDock = UserDefaults.standard.bool(forKey: Prefs.dockPreviews)
    @Published var quitsWithLastWindow: Bool

    let plan: InstallPlan
    let installedVersion: String
    /// Not once the user has chosen. The app's own Settings has the true switch.
    let asksAboutLogin = !UserDefaults.standard.bool(forKey: Prefs.loginDecided)
    let canUseSystemFolder = Installer.Location.system.isWritable

    init() {
        plan = Installer.plan
        let installed = Installer.installed
        installedVersion = installed.map { "\($0.version.version) (\($0.version.build))" } ?? ""
        place = canUseSystemFolder ? installed?.place ?? .system : .user
        quitsWithLastWindow = Self.lastWindow != .closeOnly
    }

    private static var lastWindow: LastWindowChoice {
        LastWindowChoice(rawValue: UserDefaults.standard.string(forKey: Prefs.lastWindow) ?? "") ?? .quit
    }

    var progress: Double { SetupProgress.of(jobs.map(\.state)) }

    func go(to next: SetupStep) {
        isGoingBack = next.rawValue < step.rawValue
        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { step = next }
    }

    private func mark(_ job: Int, _ state: SetupTaskState) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { jobs[job].state = state }
    }

    /// Long enough to read each line.
    private func pause() async throws { try await Task.sleep(nanoseconds: 400_000_000) }

    func install() async {
        guard !isInstalling else { return }
        isInstalling = true
        defer { isInstalling = false }
        error = nil
        jobs = ["Copying TaboMac to \(place == .system ? "Applications" : "your Applications folder")", "Saving your choices", "Starting TaboMac"]
            .enumerated().map { Job(id: $0.offset, title: $0.element) }
        var job = 0
        do {
            mark(0, .running)
            try await pause()
            try await Installer.install(to: place)
            mark(0, .done)

            job = 1
            mark(1, .running)
            save()
            try await pause()
            mark(1, .done)

            job = 2
            mark(2, .running)
            try await Installer.start(place.app)
            try await pause()
            mark(2, .done)
            try await pause()
            go(to: .done)
        } catch {
            mark(job, .failed)
            withAnimation { self.error = error.localizedDescription }
        }
    }

    private func save() {
        let defaults = UserDefaults.standard
        // The installed copy turns it on at its first start. Only it can.
        if asksAboutLogin, !opensAtLogin { defaults.set(true, forKey: Prefs.loginDecided) }
        defaults.set(showsDock, forKey: Prefs.dockPreviews)
        if quitsWithLastWindow != (Self.lastWindow != .closeOnly) {
            defaults.set((quitsWithLastWindow ? LastWindowChoice.quit : .closeOnly).rawValue, forKey: Prefs.lastWindow)
        }
        if let disk = Installer.disk { defaults.set(disk, forKey: Prefs.ejectDisk) }
    }
}
