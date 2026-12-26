#if DEBUG
import AppKit
import ScreenCaptureKit

/// Debug builds only. In the app people install, any program could start it to
/// learn which windows are open, with the permissions given to TaboMac.
///
/// `TaboMac --diagnose <file>` scans once, writes counts as JSON and quits.
/// No window, no shortcut, no permission prompt, and never a window title.
/// It also says how each window's picture was taken: method, size, and why one
/// was turned down. The pictures themselves are not kept.
/// With `--window <number>` it instead tries to take a picture of that one
/// window and reports its size and sharpness. The picture itself is not kept.
@MainActor
enum Diagnose {
    static var outputPath: String? { argument("--diagnose") }

    private static func argument(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: name), flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
    }

    static func run(writingTo path: String) {
        var report: [String: Any] = [
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "",
            "access": "\(Permissions.access)",
            "screenRecording": Permissions.canCapture
        ]
        if let window = argument("--window").flatMap(CGWindowID.init) {
            if Permissions.canCapture { report["pictures"] = pictures(of: window) }
        } else if Permissions.access != .denied {
            let apps = WindowStore.runningApps()
            let result = WindowScanner().diagnose(apps)
            report["firstScanMs"] = result.scanMs
            report["otherSpacesSearchMs"] = result.searchMs
            report["apps"] = apps.map { app -> [String: Any] in
                var entry: [String: Any] = result.counts[app.pid] ?? [:]
                entry["app"] = NSRunningApplication(processIdentifier: app.pid)?.bundleIdentifier ?? "unknown"
                entry["hidden"] = app.isHidden
                return entry
            }
            if Permissions.canCapture { report["pictures"] = pictures(of: result.items) }
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path))
        } catch {
            FileHandle.standardError.write(Data("Could not write the report: \(error)\n".utf8))
            exit(1)
        }
    }

    /// Takes every picture the way the switcher does.
    private static func pictures(of items: [WindowItem]) -> [String: Any] {
        final class Log: @unchecked Sendable {
            private let lock = NSLock()
            private var attempts: [CGWindowID: [WindowPicture.Attempt]] = [:]
            func add(_ id: CGWindowID, _ attempt: WindowPicture.Attempt) { lock.withLock { attempts[id, default: []].append(attempt) } }
            func of(_ id: CGWindowID) -> [WindowPicture.Attempt] { lock.withLock { attempts[id] ?? [] } }
        }
        _ = NSApplication.shared   // screen capture stops the program without it
        let log = Log(), start = Date()
        var taken: [CGWindowID: Int] = [:]   // and after how many ms
        let done = wait(upTo: 20) {
            await WindowPicture.takeAll(items.compactMap { item in
                item.window.map { .init(id: $0, isAway: item.isMinimized || item.isHidden) }
            }, height: 380, log: { log.add($0, $1) }) { id, _ in taken[id] = Int(Date().timeIntervalSince(start) * 1000) }
        }
        let windows = items.compactMap { item -> [String: Any]? in
            guard let id = item.window else { return nil }
            var entry: [String: Any] = [
                "app": NSRunningApplication(processIdentifier: item.pid)?.bundleIdentifier ?? "unknown",
                "minimized": item.isMinimized, "hidden": item.isHidden, "hasPicture": taken[id] != nil,
                "attempts": log.of(id).map { a -> [String: Any] in
                    var attempt: [String: Any] = ["method": a.method, "result": a.result.rawValue, "ms": a.ms]
                    if a.width > 0 { attempt["width"] = a.width; attempt["height"] = a.height }
                    if let error = a.error { attempt["error"] = error }
                    return attempt
                }
            ]
            if let ms = taken[id] { entry["readyAfterMs"] = ms }
            return entry
        }
        return ["windows": windows, "count": windows.count, "withPicture": taken.count, "timedOut": !done]
    }

    /// Runs async work to its end from the main thread. False if it took too long.
    private static func wait(upTo seconds: TimeInterval, _ work: @escaping @MainActor () async -> Void) -> Bool {
        var done = false
        Task { await work(); done = true }
        let limit = Date().addingTimeInterval(seconds)
        while !done, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return done
    }

    private static func pictures(of id: CGWindowID) -> [String: Any] {
        var result: [String: Any] = [:]
        func add(_ name: String, _ image: CGImage?, since start: Date) {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            guard let image else { result[name] = ["ms": ms]; return }
            result[name] = ["ms": ms, "width": image.width, "height": image.height, "isReal": WindowPicture.isReal(image),
                            "sharpness": sharpness(image), "centre": centre(image)]
        }
        _ = NSApplication.shared   // screen capture stops the program without it
        let done = wait(upTo: 10) {
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let window = content?.windows.first { $0.windowID == id }
            result["listedByScreenCaptureKit"] = window != nil
            if let window {
                let start = Date()
                add("screenCaptureKit", await WindowPicture.fromScreen(window, height: 600).image, since: start)
            }
            let start = Date()
            add("windowServer", WindowPicture.fromWindowServer(id), since: start)
            let taken = Date()
            add("shownWhenMinimized", await WindowPicture.take(.init(id: id, isAway: true), window, height: 380), since: taken)
            let backup = Date()
            add("shownIfScreenCaptureKitFails", await WindowPicture.take(.init(id: id, isAway: true), nil, height: 380), since: backup)
        }
        if !done { result["timedOut"] = true }
        return result
    }

    /// Average difference between neighbouring pixels. Blurring lowers it.
    private static func sharpness(_ image: CGImage) -> Double {
        guard let p = WindowPicture.sample(image, image.width, image.height) else { return 0 }
        var sum = 0, count = 0
        for y in 0..<image.height {
            for x in 1..<max(2, image.width) where x < image.width {
                let at = (y * image.width + x) * 4
                sum += abs(Int(p[at]) - Int(p[at - 4]))
                count += 1
            }
        }
        return count == 0 ? 0 : (Double(sum) / Double(count) * 100).rounded() / 100
    }

    private static func centre(_ image: CGImage) -> [Int] {
        guard let p = WindowPicture.sample(image, image.width, image.height) else { return [] }
        let at = (image.height / 2 * image.width + image.width / 2) * 4
        return p[at..<(at + 3)].map(Int.init)
    }
}
#endif
