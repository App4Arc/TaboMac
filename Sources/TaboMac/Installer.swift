import AppKit
import Security
import TaboCore

/// Puts the app into Applications when it is opened from the disk image, and
/// starts it there.
@MainActor
enum Installer {
    static var place: LaunchPlace { LaunchPlace(path: Bundle.main.bundlePath, home: NSHomeDirectory()) }
    static let folder = URL(fileURLWithPath: "/Applications")

    private static var others: [NSRunningApplication] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current && !$0.isTerminated }
    }

    static func quitOthers() { for app in others { app.terminate() } }

    private static var own: AppVersion { version(at: Bundle.main.bundleURL) ?? AppVersion(version: "0", build: "0") }
    private static var watch: NSObjectProtocol?

    /// Leaves one copy running, now and when another is opened later. True if
    /// this is not the one.
    static func handOver() -> Bool {
        for app in others {
            guard let url = app.bundleURL, let version = version(at: url) else { continue }
            if CopyPlan(own: own, other: version, ownIsLater: true) == .keepOther {
                NSApp.terminate(nil)
                return true
            }
        }
        // An old copy was opened, though a newer one is installed.
        let installed = folder.appendingPathComponent("TaboMac.app")
        if place == .other, let version = version(at: installed), own < version, isGenuine(installed) {
            Task {
                _ = try? await start(installed)
                NSApp.terminate(nil)
            }
            return true
        }
        quitOthers()
        watch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                // A copy of the same or a newer version takes over by itself.
                guard let app, app != .current, app.bundleIdentifier == Bundle.main.bundleIdentifier, let url = app.bundleURL,
                      LaunchPlace(path: url.path, home: NSHomeDirectory()) != .temporary, let version = version(at: url),
                      CopyPlan(own: own, other: version, ownIsLater: false) == .keepOwn else { return }
                app.terminate()
            }
        }
        return false
    }

    // MARK: Asking

    /// True if this copy is not to run, because it installs itself or quits.
    static func offer() -> Bool {
        guard place == .temporary else { return false }
        let target = folder.appendingPathComponent("TaboMac.app"), installed = version(at: target)
        let plan = InstallPlan(own: own, installed: installed)
        let alert = question(plan, installed)
        NSApp.activate(ignoringOtherApps: true)
        let choice = alert.runModal()
        // Going back is never the default button.
        guard choice == (plan == .goBack ? .alertSecondButtonReturn : .alertFirstButtonReturn) else {
            NSApp.terminate(nil)
            return true
        }
        Task {
            do { try await install(to: target) } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "TaboMac could not be installed"
                alert.informativeText = "\(error.localizedDescription)\n\n"
                    + (error as? Problem == .damaged ? "Please download TaboMac again."
                       : "You can drag TaboMac onto the Applications folder instead, and open it there.")
                alert.runModal()
            }
            NSApp.terminate(nil)
        }
        return true
    }

    static func question(_ plan: InstallPlan, _ installed: AppVersion?) -> NSAlert {
        let alert = NSAlert()
        let login = "It opens by itself when you log in. You can turn that off in its Settings."
        switch plan {
        case .install:
            alert.messageText = "Install TaboMac"
            alert.informativeText = "This copies TaboMac to your Applications folder and starts it. " + login
        case .update, .reinstall:
            alert.messageText = plan == .update ? "Update TaboMac" : "Install TaboMac again"
            alert.informativeText = "This replaces the TaboMac in your Applications folder and starts it. The replaced one goes to the Trash. " + login
        case .goBack:
            alert.messageText = "You already have a newer TaboMac"
            alert.informativeText = "Version \(installed?.version ?? "") (\(installed?.build ?? "")) is in your Applications folder. This one is older."
        }
        let buttons = switch plan {
        case .install, .reinstall: ["Install", "Not Now"]
        case .update: ["Update", "Not Now"]
        case .goBack: ["Keep the Newer One", "Replace It Anyway"]
        }
        for title in buttons { alert.addButton(withTitle: title) }
        return alert
    }

    private static func version(at app: URL) -> AppVersion? {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { return nil }
        return AppVersion(version: info["CFBundleShortVersionString"] as? String ?? "0", build: info["CFBundleVersion"] as? String ?? "0")
    }

    // MARK: Installing

    enum Problem: LocalizedError {
        case notWritable, damaged
        var errorDescription: String? {
            switch self {
            case .notWritable: return "Your account can't change the Applications folder."
            case .damaged: return "The copy did not pass its check. Nothing was changed."
            }
        }
    }

    /// The version that is there keeps working if anything fails.
    static func install(to target: URL) async throws {
        let files = FileManager.default, folder = target.deletingLastPathComponent()
        guard files.isWritableFile(atPath: folder.path) else { throw Problem.notWritable }
        let copy = folder.appendingPathComponent(".TaboMac-\(UUID().uuidString).app")
        defer { try? files.removeItem(at: copy) }
        try files.copyItem(at: original(of: Bundle.main.bundleURL), to: copy)
        guard isGenuine(copy) else { throw Problem.damaged }

        let wasRunning = !others.isEmpty
        quitOthers()
        for _ in 0..<50 where !others.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        for app in others { app.forceTerminate() }

        do {
            var old: NSURL?
            if files.fileExists(atPath: target.path) { try files.trashItem(at: target, resultingItemURL: &old) }
            do { try files.moveItem(at: copy, to: target) } catch {
                if let old = old as URL? { try? files.moveItem(at: old, to: target) }
                throw error
            }
        } catch {
            if wasRunning { _ = try? await start(target) }
            throw error
        }
        try await start(target)
    }

    private static func start(_ app: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }

    /// Intact, and signed by whoever signed the app that is running.
    private static func isGenuine(_ app: URL) -> Bool {
        var me: SecCode?, myFile: SecStaticCode?, rule: SecRequirement?, file: SecStaticCode?
        guard Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier,
              SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &myFile) == errSecSuccess, let myFile,
              SecCodeCopyDesignatedRequirement(myFile, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCreateWithPath(app as CFURL, [], &file) == errSecSuccess, let file else { return false }
        return SecStaticCodeCheckValidity(file, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), rule) == errSecSuccess
    }

    /// macOS runs some downloads from a hidden folder. This is where the app
    /// really is. The calls are looked up, as they are not in the public headers.
    private static func original(of app: URL) -> URL {
        typealias Find = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard app.path.contains("/AppTranslocation/"),
              let call = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecTranslocateCreateOriginalPathForURL"),
              let found = unsafeBitCast(call, to: Find.self)(app as CFURL, nil) else { return app }
        return found.takeRetainedValue() as URL
    }
}
