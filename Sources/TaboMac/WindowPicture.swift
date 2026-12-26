import AppKit
import ScreenCaptureKit
import TaboCore

/// Takes one picture of one window.
enum WindowPicture {
    struct Wanted: Sendable {
        let id: CGWindowID
        /// Minimized or hidden. For these, and for windows on other Spaces,
        /// macOS may return a blank picture, which counts as none.
        let isAway: Bool
        /// Only for live pictures, which start over when it changes.
        var size = CGSize.zero
    }

    /// One try, for `Diagnose`.
    struct Attempt: Sendable {
        enum Result: String { case used, blank, failed, timedOut, notListed }
        let method: String
        let result: Result
        var error: String?
        var width = 0, height = 0, ms = 0
    }

    /// The current picture of one window, also when it is not on screen.
    ///
    /// ScreenCaptureKit is asked first. It refuses some windows that do exist,
    /// above all full screen ones on another Space (error -3811), so every miss
    /// goes on to the window server.
    ///
    /// `sharp` is for pictures that are kept. Live ones are small and frequent.
    static func take(_ wanted: Wanted, _ window: SCWindow?, height: CGFloat, sharp: Bool = true,
                     log: ((Attempt) -> Void)? = nil) async -> CGImage? {
        func attempt(_ method: String, _ result: Attempt.Result, _ image: CGImage?, _ error: String?, _ start: Date) {
            log?(Attempt(method: method, result: result, error: error, width: image?.width ?? 0, height: image?.height ?? 0,
                         ms: Int(Date().timeIntervalSince(start) * 1000)))
        }
        var start = Date()
        if let window {
            let answer = await fromScreen(window, height: height)
            if let image = answer.image {
                // On screen, one flat colour is what the window really looks like.
                let isGood = (window.isOnScreen && !wanted.isAway) || isReal(image)
                attempt("screenCaptureKit", isGood ? .used : .blank, image, nil, start)
                if isGood { return image }
            } else {
                attempt("screenCaptureKit", answer.error == nil ? .timedOut : .failed, nil, answer.error, start)
            }
        } else {
            attempt("screenCaptureKit", .notListed, nil, nil, start)
        }
        if Task.isCancelled { return nil }
        start = Date()
        guard let image = fromWindowServer(wanted.id, sharp: sharp) else {
            attempt("windowServer", .failed, nil, nil, start)
            return nil
        }
        let isGood = isReal(image)
        let small = isGood ? scaled(image, height: height) : nil
        attempt("windowServer", isGood ? .used : .blank, image, nil, start)
        return small
    }

    /// Pictures of many windows, a few at a time, first ones first. Those that
    /// gave none are tried once more at the end.
    @MainActor
    static func takeAll(_ wanted: [Wanted], height: CGFloat, log: (@Sendable (CGWindowID, Attempt) -> Void)? = nil,
                        onImage: @escaping @MainActor (CGWindowID, CGImage) -> Void) async {
        var left = wanted
        for round in 0..<2 where !left.isEmpty {
            if round > 0 { try? await Task.sleep(nanoseconds: 250_000_000) }
            if Task.isCancelled { return }
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let windows = Dictionary((content?.windows ?? []).map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
            var missed: Set<CGWindowID> = []
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                var waiting = left[...]
                func addNext() {
                    guard !Task.isCancelled, let next = waiting.popFirst() else { return }
                    let window = windows[next.id]
                    group.addTask { (next.id, await take(next, window, height: height, log: log.map { log in { log(next.id, $0) } })) }
                }
                for _ in 0..<4 { addNext() }
                for await (id, image) in group {
                    if let image { if !Task.isCancelled { onImage(id, image) } } else { missed.insert(id) }
                    addNext()
                }
            }
            left = left.filter { missed.contains($0.id) }
        }
    }

    /// Works for most minimized windows and windows on other Spaces too. No
    /// image and no error means that macOS did not answer in time.
    static func fromScreen(_ window: SCWindow, height: CGFloat) async -> (image: CGImage?, error: String?) {
        let size = window.frame.size
        guard size.width > 1, size.height > 1 else { return (nil, "no size") }
        let config = SCStreamConfiguration()
        config.width = max(1, Int(size.width / size.height * height))
        config.height = max(1, Int(height))
        config.scalesToFit = true
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return await withCheckedContinuation { continuation in
            let once = Once()
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, error in
                if once.claim() { continuation.resume(returning: (image, image == nil ? code(error) : nil)) }
            }
            // One window that never answers must not hold up the others.
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                if once.claim() { continuation.resume(returning: (nil, nil)) }
            }
        }
    }

    private static func code(_ error: Error?) -> String {
        guard let error = error as NSError? else { return "no image" }
        return "\(error.domain) \(error.code)"
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var isTaken = false
        func claim() -> Bool { lock.withLock { defer { isTaken = true }; return !isTaken } }
    }

    /// The second way, for windows ScreenCaptureKit leaves out or shows blank.
    /// Not a public call. Nil if macOS drops it, refuses, or has nothing to show.
    static func fromWindowServer(_ id: CGWindowID, sharp: Bool = true) -> CGImage? {
        guard let calls else { return nil }
        let ignoreClip: UInt32 = 1 << 11, bestResolution: UInt32 = 1 << 8, onePixelPerPoint: UInt32 = 1 << 9
        var id = id
        let list = calls.capture(calls.connection(), &id, 1, ignoreClip | (sharp ? bestResolution : onePixelPerPoint))?.takeRetainedValue()
        guard let first = (list as? [AnyObject])?.first, CFGetTypeID(first) == CGImage.typeID else { return nil }
        return (first as! CGImage)
    }

    static func isReal(_ image: CGImage) -> Bool {
        guard let rgba = sample(image, PictureCheck.sampleWidth, PictureCheck.sampleHeight) else { return false }
        return PictureCheck.isReal(rgba: rgba, width: image.width, height: image.height)
    }

    /// A copy no taller than `height`, which also lets go of the window server's own memory.
    static func scaled(_ image: CGImage, height: CGFloat) -> CGImage? {
        let scale = min(1, height / CGFloat(max(1, image.height)))
        let width = max(1, Int(CGFloat(image.width) * scale)), height = max(1, Int(CGFloat(image.height) * scale))
        guard let context = context(width, height, nil) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func sample(_ image: CGImage, _ width: Int, _ height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = context(width, height, buffer.baseAddress) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? bytes : nil
    }

    private static func context(_ width: Int, _ height: Int, _ data: UnsafeMutableRawPointer?) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private typealias Connection = @convention(c) () -> Int32
    private typealias Capture = @convention(c) (Int32, UnsafeMutablePointer<UInt32>, Int32, UInt32) -> Unmanaged<CFArray>?
    private static let calls: (connection: Connection, capture: Capture)? = {
        let anyLibrary = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let connection = dlsym(anyLibrary, "CGSMainConnectionID"),
              let capture = dlsym(anyLibrary, "CGSHWCaptureWindowList") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(capture, to: Capture.self))
    }()
}
