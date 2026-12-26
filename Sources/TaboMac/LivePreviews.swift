import AppKit
import CoreMedia
import ScreenCaptureKit
import TaboCore
import VideoToolbox

/// Keeps the pictures of a few windows up to date while the Dock panel is
/// open. Memory only.
///
/// Each window gets a small stream, which costs less than taking pictures one
/// by one. Pictures that did not change are dropped. Windows that no stream
/// covers, such as full screen ones on another Space, are pictured
/// again and again instead: several times a second while they change, once a
/// second while they do not.
@MainActor
final class LivePreviews {
    typealias OnImage = @MainActor (CGWindowID, CGImage) -> Void

    private var task: Task<Void, Never>?
    private var wanted: [WindowPicture.Wanted] = []
    private var needsList = false
    private var streams: [CGWindowID: WindowStream] = [:]

    /// Only the windows given last are kept up to date.
    func show(_ windows: [WindowPicture.Wanted], height: CGFloat, onImage: @escaping OnImage) {
        // A stream keeps the shape it started with.
        for old in wanted where !windows.contains(where: { $0.id == old.id && $0.size == old.size }) {
            streams.removeValue(forKey: old.id)?.stop()
            needsList = true
        }
        wanted = windows
        guard task == nil, !windows.isEmpty, Permissions.canCapture else { return }
        task = Task { [weak self] in await self?.run(height: height, onImage: onImage) }
    }

    func stop() {
        task?.cancel()
        task = nil
        wanted = []
        for stream in streams.values { stream.stop() }
        streams = [:]
    }

    private struct Track {
        var pace = RefreshPace()
        var due: TimeInterval = 0
        var look: [UInt8] = []
        /// ScreenCaptureKit refuses this window, so don't ask it every time.
        var isRefused = false
    }

    private func run(height: CGFloat, onImage: @escaping OnImage) async {
        var tracks: [CGWindowID: Track] = [:]
        var windows: [CGWindowID: SCWindow] = [:]
        var listed: TimeInterval = -.infinity
        while !Task.isCancelled {
            let now = ProcessInfo.processInfo.systemUptime
            if now - listed > 3 || needsList || wanted.contains(where: { windows[$0.id] == nil && tracks[$0.id] == nil }) {
                listed = now
                needsList = false
                if let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) {
                    windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
                }
                if Task.isCancelled { return }
                for id in tracks.keys { tracks[id]?.isRefused = false }
                for one in wanted where streams[one.id] == nil {
                    guard let window = windows[one.id] else { continue }
                    streams[one.id] = WindowStream(window, height: height) { [weak self] image in
                        guard let self, streams[one.id] != nil else { return }
                        onImage(one.id, image)
                    }
                }
            }
            // The first picture is taken at once, before any stream has started.
            let due = wanted.filter { (tracks[$0.id]?.due ?? 0) <= now && streams[$0.id]?.isDelivering != true }
            await withTaskGroup(of: (CGWindowID, CGImage?, [UInt8], Bool).self) { group in
                var waiting = due[...]
                func addNext() {
                    guard !Task.isCancelled, let next = waiting.popFirst() else { return }
                    let window = tracks[next.id]?.isRefused == true ? nil : windows[next.id]
                    group.addTask {
                        var refused = window == nil
                        let image = await WindowPicture.take(next, window, height: height, sharp: false) {
                            if $0.method == "screenCaptureKit", $0.result != .used { refused = true }
                        }
                        let look = image.flatMap { WindowPicture.sample($0, PictureCheck.sampleWidth, PictureCheck.sampleHeight) }
                        return (next.id, image, look ?? [], refused)
                    }
                }
                for _ in 0..<4 { addNext() }
                for await (id, image, look, refused) in group {
                    var track = tracks[id] ?? Track()
                    let changed = image != nil && look != track.look
                    track.pace.taken(changed: changed)
                    track.isRefused = refused
                    track.due = now + track.pace.interval - 0.02
                    // At the slow pace every picture is shown, for changes too small to notice here.
                    if let image, !Task.isCancelled, changed || track.pace.interval == RefreshPace.quiet,
                       streams[id]?.isDelivering != true { onImage(id, image) }
                    if changed { track.look = look }
                    tracks[id] = track
                    addNext()
                }
            }
            let left = now + RefreshPace.busy - ProcessInfo.processInfo.systemUptime
            try? await Task.sleep(nanoseconds: UInt64(max(0.03, left) * 1_000_000_000))
        }
    }
}

/// A small stream of one window, five pictures a second at most.
@MainActor
private final class WindowStream {
    /// False until the first good picture, and again if macOS ends the stream.
    private(set) var isDelivering = false
    private var stream: SCStream?
    private let output: Output
    private let onImage: @MainActor (CGImage) -> Void

    init(_ window: SCWindow, height: CGFloat, onImage: @escaping @MainActor (CGImage) -> Void) {
        self.onImage = onImage
        output = Output()
        let size = window.frame.size
        guard size.width > 1, size.height > 1 else { return }
        let config = SCStreamConfiguration()
        config.width = max(1, Int(size.width / size.height * height))
        config.height = max(1, Int(height))
        config.scalesToFit = true
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.minimumFrameInterval = CMTime(seconds: RefreshPace.busy, preferredTimescale: 600)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: output)
        output.onImage = { [weak self] image in self?.received(image) }
        output.onEnd = { [weak self] in self?.isDelivering = false }
        do { try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: Output.queue) } catch { return }
        self.stream = stream
        stream.startCapture { _ in }   // without one, pictures are taken one by one
    }

    private func received(_ image: CGImage) {
        guard stream != nil else { return }
        isDelivering = true
        onImage(image)
    }

    func stop() {
        guard let stream else { return }
        self.stream = nil
        isDelivering = false
        stream.stopCapture { _ in withExtendedLifetime(stream) {} }
    }

    private final class Output: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
        static let queue = DispatchQueue(label: "com.tabomac.streams", qos: .userInitiated)
        var onImage: (@MainActor (CGImage) -> Void)?
        var onEnd: (@MainActor () -> Void)?
        // Used on `queue` only.
        private var lastLook: Int?
        private var hasStarted = false

        /// A fingerprint of all the pixels, without the unused ends of rows.
        private static func look(_ pixels: CVPixelBuffer) -> Int {
            CVPixelBufferLockBaseAddress(pixels, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
            var hasher = Hasher()
            if let base = CVPixelBufferGetBaseAddress(pixels) {
                let stride = CVPixelBufferGetBytesPerRow(pixels), width = min(stride, CVPixelBufferGetWidth(pixels) * 4)
                for row in 0..<CVPixelBufferGetHeight(pixels) {
                    hasher.combine(bytes: UnsafeRawBufferPointer(start: base + row * stride, count: width))
                }
            }
            return hasher.finalize()
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            // Only complete frames have a picture. Others say that nothing changed.
            guard type == .screen, let pixels = buffer.imageBuffer,
                  let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let status = info.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue else { return }
            // Unchanged windows send the same picture over and over.
            let look = Self.look(pixels)
            guard look != lastLook else { return }
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image)
            guard let image, hasStarted || WindowPicture.isReal(image) else { return }
            hasStarted = true
            lastLook = look
            DispatchQueue.main.async { [self] in onImage?(image) }
        }

        func stream(_ stream: SCStream, didStopWithError error: Error) {
            DispatchQueue.main.async { [self] in onEnd?() }
        }
    }
}
