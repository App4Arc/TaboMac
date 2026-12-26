import AppKit
import ScreenCaptureKit
import TaboCore

/// Keeps the pictures of a few windows up to date while the Dock panel is
/// open: several times a second while a window changes, once a second while it
/// does not. Memory only.
@MainActor
final class LivePreviews {
    private var task: Task<Void, Never>?
    private var wanted: [WindowPicture.Wanted] = []

    /// Only the windows given last are kept up to date.
    func show(_ windows: [WindowPicture.Wanted], height: CGFloat, onImage: @escaping @MainActor (CGWindowID, CGImage) -> Void) {
        wanted = windows
        guard task == nil, !windows.isEmpty, Permissions.canCapture else { return }
        task = Task { [weak self] in await self?.run(height: height, onImage: onImage) }
    }

    func stop() {
        task?.cancel()
        task = nil
        wanted = []
    }

    private struct Track {
        var pace = RefreshPace()
        var due: TimeInterval = 0
        var look: [UInt8] = []
        /// ScreenCaptureKit refuses this window, so don't ask it every time.
        var isRefused = false
    }

    private func run(height: CGFloat, onImage: @MainActor (CGWindowID, CGImage) -> Void) async {
        var tracks: [CGWindowID: Track] = [:]
        var windows: [CGWindowID: SCWindow] = [:]
        var listed: TimeInterval = -.infinity
        while !Task.isCancelled {
            let now = ProcessInfo.processInfo.systemUptime
            if now - listed > 3 || wanted.contains(where: { windows[$0.id] == nil && tracks[$0.id] == nil }) {
                listed = now
                if let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) {
                    windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
                }
                for id in tracks.keys { tracks[id]?.isRefused = false }
            }
            let due = wanted.filter { (tracks[$0.id]?.due ?? 0) <= now }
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
                    if let image, !Task.isCancelled, changed || track.pace.interval == RefreshPace.quiet { onImage(id, image) }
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
