import AppKit
import ScreenCaptureKit
import TaboCore

/// Takes one picture of one window.
enum WindowPicture {
    /// The current picture, also of a minimized or hidden window (`isAway`).
    /// For those macOS may return a blank one, which counts as none.
    static func take(_ id: CGWindowID, _ window: SCWindow?, isAway: Bool, height: CGFloat) async -> CGImage? {
        if let window, let image = await fromScreen(window, height: height), !isAway || isReal(image) { return image }
        guard isAway || window == nil, let image = fromWindowServer(id), isReal(image) else { return nil }
        return scaled(image, height: height)
    }

    /// Works for minimized windows and windows on other Spaces too.
    static func fromScreen(_ window: SCWindow, height: CGFloat) async -> CGImage? {
        let size = window.frame.size
        guard size.width > 1, size.height > 1 else { return nil }
        let config = SCStreamConfiguration()
        config.width = max(1, Int(size.width / size.height * height))
        config.height = max(1, Int(height))
        config.scalesToFit = true
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// The second way, for windows ScreenCaptureKit leaves out or shows blank.
    /// Not a public call. Nil if macOS drops it, refuses, or has nothing to show.
    static func fromWindowServer(_ id: CGWindowID) -> CGImage? {
        guard let calls else { return nil }
        let ignoreClip: UInt32 = 1 << 11, bestResolution: UInt32 = 1 << 8
        var id = id
        let list = calls.capture(calls.connection(), &id, 1, ignoreClip | bestResolution)?.takeRetainedValue()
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
