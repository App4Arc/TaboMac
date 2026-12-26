import AppKit
import Security
import TaboCore

/// Puts the app into Applications when it is opened from the disk image, and
/// starts it there.
@MainActor
enum Installer {
    /// macOS can run an app from a hidden folder. What counts is where it really
    /// is, or the installed app would take itself for the installer.
    static let home = original(of: Bundle.main.bundleURL)
    static var place: LaunchPlace { LaunchPlace(path: home.path, home: NSHomeDirectory()) }
    enum Location: CaseIterable {
        case system, user
        var folder: URL {
            switch self {
            case .system: URL(fileURLWithPath: "/Applications", isDirectory: true)
            case .user: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
            }
        }
        var app: URL { folder.appendingPathComponent("TaboMac.app") }
        var isWritable: Bool { self == .user || FileManager.default.isWritableFile(atPath: folder.path) }
    }

    /// Where TaboMac is installed now, and which version. The newer one if there are two.
    static var installed: (place: Location, version: AppVersion)? {
        Location.allCases.compactMap { place in version(at: place.app).map { (place, $0) } }.max { $0.1 < $1.1 }
    }

    static var plan: InstallPlan { InstallPlan(own: own, installed: installed?.version) }

    private static var copies: [NSRunningApplication] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current && !$0.isTerminated }
    }

    private static func isInstaller(_ app: NSRunningApplication) -> Bool {
        app.bundleURL.map { LaunchPlace(path: original(of: $0).path, home: NSHomeDirectory()) } == .temporary
    }

    /// Running copies, without a setup assistant that is still open.
    private static var others: [NSRunningApplication] { copies.filter { !isInstaller($0) } }

    private static func quitOthers() { for app in others { app.terminate() } }

    private static var own: AppVersion { version(at: Bundle.main.bundleURL) ?? AppVersion(version: "0", build: "0") }
    private static var watch: NSKeyValueObservation?

    /// macOS sends no launch and quit notices for apps without a Dock icon,
    /// such as this one, but its list of running apps has them.
    private static func watchRunningApps(_ changed: @escaping @MainActor () -> Void) -> NSKeyValueObservation {
        NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { changed() } }
        }
    }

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
        if place == .other, let newest = installed, own < newest.version, isGenuine(newest.place.app) {
            Task {
                _ = try? await start(newest.place.app)
                NSApp.terminate(nil)
            }
            return true
        }
        quitOthers()
        // A copy of the same or a newer version takes over by itself.
        watch = watchRunningApps {
            for app in others {
                guard let url = app.bundleURL, let version = version(at: url),
                      CopyPlan(own: own, other: version, ownIsLater: false) == .keepOwn else { continue }
                app.terminate()
            }
        }
        return false
    }

    private static func info(at app: URL) -> NSDictionary? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    }

    /// Another app that happens to have the same file name. Never replaced or removed.
    private static func isForeign(_ app: URL) -> Bool {
        guard let id = info(at: app)?["CFBundleIdentifier"] as? String else { return false }
        return id != Bundle.main.bundleIdentifier
    }

    private static func version(at app: URL) -> AppVersion? {
        guard !isForeign(app), let info = info(at: app) else { return nil }
        return AppVersion(version: info["CFBundleShortVersionString"] as? String ?? "0", build: info["CFBundleVersion"] as? String ?? "0")
    }

    // MARK: Installing

    enum Problem: LocalizedError {
        case notWritable, damaged, otherApp, didNotStart(String)
        var errorDescription: String? {
            switch self {
            case .notWritable: return "Your account can't change that folder. Go back and choose \"Just me\"."
            case .didNotStart(let why):
                return "TaboMac is in Applications, but macOS could not start it (\(why)). Try again, or open it there yourself. If there was an older version, it is in the Trash."
            case .otherApp: return "A different app called TaboMac is in that folder. Move it away, or go back and choose the other folder."
            case .damaged: return "The copy did not pass its check, so nothing was changed. Please download TaboMac again."
            }
        }
    }

    /// The version that is there keeps working if anything fails.
    static func install(to place: Location) async throws {
        let files = FileManager.default, folder = place.folder, target = place.app
        if place == .user { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        guard files.isWritableFile(atPath: folder.path) else { throw Problem.notWritable }
        guard !isForeign(target) else { throw Problem.otherApp }
        let copy = folder.appendingPathComponent(".TaboMac-\(UUID().uuidString).app")
        defer { try? files.removeItem(at: copy) }
        try files.copyItem(at: home, to: copy)
        guard isGenuine(copy), isSameBuild(copy) else { throw Problem.damaged }

        let wasRunning = !others.isEmpty
        quitOthers()
        for _ in 0..<50 where !others.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        for app in others { app.forceTerminate() }

        do {
            var old: NSURL?
            if files.fileExists(atPath: target.path) { try files.trashItem(at: target, resultingItemURL: &old) }
            do {
                try files.moveItem(at: copy, to: target)
                // Again, in case another program changed it since the first check.
                guard isGenuine(target), isSameBuild(target) else {
                    try? files.removeItem(at: target)
                    throw Problem.damaged
                }
            } catch {
                if let old = old as URL? { try? files.moveItem(at: old, to: target) }
                throw error
            }
        } catch {
            if wasRunning { _ = try? await start(target) }
            throw error
        }
        clearDownloadMark(target)
        // Only one stays, or macOS might open the other one later.
        for old in Location.allCases where old != place && files.fileExists(atPath: old.app.path) && !isForeign(old.app) {
            try? files.trashItem(at: old.app, resultingItemURL: nil)
        }
    }

    /// Not one that is still held back while macOS asks about it.
    static var isRunning: Bool { others.contains { $0.isFinishedLaunching } }

    /// Whether macOS wants the user's OK before it opens this app: it came from
    /// the internet and is not notarized.
    static func needsApproval(_ app: URL) -> Bool {
        getxattr(app.path, "com.apple.quarantine", nil, 0, 0, 0) > 0
    }

    /// Starts the installed copy. False if macOS blocked it, which is the
    /// user's decision and not a fault.
    static func startInstalled(_ app: URL) async throws -> Bool {
        var problem: NSError?
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(nanoseconds: 700_000_000) }
            do { try await start(app); return true } catch { problem = error as NSError }
            if isRunning { return true }
            if needsApproval(app) { return false }
        }
        throw Problem.didNotStart(problem.map { "\($0.domain) \($0.code)" } ?? "no reason given")
    }

    static func start(_ app: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }

    /// Intact, and signed by whoever signed the app that is running.
    private static func isGenuine(_ app: URL) -> Bool {
        var me: SecCode?, myFile: SecStaticCode?, rule: SecRequirement?, file: SecStaticCode?
        guard !isForeign(app),
              SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &myFile) == errSecSuccess, let myFile,
              SecCodeCopyDesignatedRequirement(myFile, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCreateWithPath(app as CFURL, [], &file) == errSecSuccess, let file else { return false }
        return SecStaticCodeCheckValidity(file, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), rule) == errSecSuccess
    }

    /// Exactly the app that is running now, down to the last byte of its code.
    private static func isSameBuild(_ app: URL) -> Bool {
        func hash(_ app: URL) -> Data? {
            var file: SecStaticCode?, info: CFDictionary?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &file) == errSecSuccess, let file,
                  SecCodeCopySigningInformation(file, [], &info) == errSecSuccess else { return nil }
            return (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
        }
        guard let own = hash(home), let other = hash(app) else { return false }
        return own == other
    }

    /// macOS marks downloads, and the copy inherits the mark. The user has just
    /// allowed this very app by opening the installer. With the mark, macOS would
    /// block it again, and always run it from a hidden folder.
    ///
    /// Only for the installed copy, and only once it has passed every check.
    /// Links are not followed, and other marks stay.
    private static func clearDownloadMark(_ app: URL) {
        var paths = [app.path]
        if let inside = FileManager.default.enumerator(atPath: app.path) {
            for case let name as String in inside { paths.append(app.path + "/" + name) }
        }
        for path in paths { removexattr(path, "com.apple.quarantine", XATTR_NOFOLLOW) }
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

    // MARK: After installing

    /// The disk image this copy is on.
    static var disk: String? { InstallDisk.path(of: home.path) }

    private static var wait: NSKeyValueObservation?

    /// Once the setup assistant that started this copy is closed, or at once if
    /// there is none. `body` is told which.
    static func afterSetup(_ body: @escaping @MainActor (Bool) -> Void) {
        let disk = UserDefaults.standard.string(forKey: Prefs.ejectDisk)
        UserDefaults.standard.removeObject(forKey: Prefs.ejectDisk)
        guard copies.contains(where: isInstaller) else { return body(false) }
        wait = watchRunningApps {
            guard wait != nil, !copies.contains(where: isInstaller) else { return }
            wait = nil
            body(true)
            if let disk { eject(disk) }
        }
    }

    /// Never by force, and only a disk that has the installer on it.
    private static func eject(_ disk: String) {
        guard InstallDisk.path(of: disk + "/x") == disk, !home.path.hasPrefix(disk + "/"),
              version(at: URL(fileURLWithPath: disk + "/Install TaboMac.app")) != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            try? NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: disk))
        }
    }
}
