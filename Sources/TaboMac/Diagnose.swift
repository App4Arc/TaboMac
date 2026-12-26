import AppKit
import ScreenCaptureKit

/// `TaboMac --diagnose <file>` scans once, writes counts as JSON and quits.
/// No window, no shortcut, no permission prompt, and never a window title.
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
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path))
        } catch {
            FileHandle.standardError.write(Data("Could not write the report: \(error)\n".utf8))
            exit(1)
        }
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
        var done = false
        Task {
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let window = content?.windows.first { $0.windowID == id }
            result["listedByScreenCaptureKit"] = window != nil
            if let window {
                let start = Date()
                add("screenCaptureKit", await WindowPicture.fromScreen(window, height: 600), since: start)
            }
            let start = Date()
            add("windowServer", WindowPicture.fromWindowServer(id), since: start)
            let taken = Date()
            add("shownWhenMinimized", await WindowPicture.take(id, window, isAway: true, height: 380), since: taken)
            let backup = Date()
            add("shownIfScreenCaptureKitFails", await WindowPicture.take(id, nil, isAway: true, height: 380), since: backup)
            done = true
        }
        let limit = Date().addingTimeInterval(10)
        while !done, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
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
