import AppKit
@preconcurrency import UserNotifications
import TaboCore

/// Asks GitHub which TaboMac is the newest, and tells the user about a newer one.
/// Nothing about the user or this Mac is sent. Downloading and installing is up
/// to the user: the button opens the installer's address in the browser.
@MainActor
final class Updates: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Updates()
    enum Status { case idle, checking, upToDate, failed }

    @Published private(set) var found: Release?
    @Published private(set) var status = Status.idle

    private static let repository = "App4Arc/TaboMac"
    private static let latest = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    private var timer: Timer?
    private var lastCheck = Date.distantPast

    /// Now and every six hours. A Mac that slept through it checks after waking up.
    func start() {
        guard timer == nil else { return }
        if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
        let timer = Timer(timeInterval: 600, repeats: true) { _ in
            MainActor.assumeIsolated { Updates.shared.checkIfDue() }
        }
        timer.tolerance = 120
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkIfDue()
    }

    private func checkIfDue() {
        guard UserDefaults.standard.bool(forKey: Prefs.checksForUpdates),
              abs(lastCheck.timeIntervalSinceNow) > 6 * 3600 else { return }
        check()
    }

    func check() {
        guard status != .checking else { return }
        status = .checking
        Task {
            var request = URLRequest(url: Self.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("TaboMac", forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral)   // keeps nothing on disk
            defer { session.finishTasksAndInvalidate() }
            // Without internet it tries again ten minutes later.
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let release = Release(json: data, repository: Self.repository, file: "TaboMac.dmg") else {
                status = .failed
                return
            }
            lastCheck = Date()
            show(release)
        }
    }

    private func show(_ release: Release) {
        let isNew = release.isNewer(thanVersion: Credit.version, build: Credit.build)
        found = isNew ? release : nil
        status = isNew ? .idle : .upToDate
        guard isNew else { return }
        // macOS shows its message once for each release. The menu and the window keep showing it.
        let id = "\(release.version) \(release.build ?? "")"
        guard UserDefaults.standard.string(forKey: Prefs.toldAboutUpdate) != id else { return }
        UserDefaults.standard.set(id, forKey: Prefs.toldAboutUpdate)
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { isAllowed, _ in
            guard isAllowed else { return }
            let content = UNMutableNotificationContent()
            content.title = "A new version of TaboMac is ready"
            content.body = "Click to download it."
            center.add(UNNotificationRequest(identifier: "update", content: content, trigger: nil))
        }
    }

    func download() {
        if let found { NSWorkspace.shared.open(found.download) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        Task { @MainActor in
            let updates = Updates.shared
            if updates.found == nil { updates.check() } else { updates.download() }
        }
        done()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler show: @escaping (UNNotificationPresentationOptions) -> Void) {
        show([.banner, .list])
    }

    #if DEBUG
    /// For pictures of the interface.
    func pretend(_ release: Release) { found = release }
    #endif
}
