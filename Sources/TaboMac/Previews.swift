import AppKit
import ScreenCaptureKit

/// Takes small pictures of windows while the switcher is open. They live in
/// memory only and are dropped as soon as the window is gone.
@MainActor
final class Previews {
    private(set) var images: [WindowItem.ID: CGImage] = [:]
    private var task: Task<Void, Never>?

    func capture(_ items: [WindowItem], pixelHeight: CGFloat, onImage: @escaping @MainActor (WindowItem.ID, CGImage) -> Void) {
        task?.cancel()
        // Checking first means opening the switcher never triggers a permission prompt.
        guard Permissions.canCapture else { return }
        let wanted = items.compactMap { item in item.window.map { (id: $0, isAway: item.isMinimized || item.isHidden) } }
        task = Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            else { return }
            let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
            for start in stride(from: 0, to: wanted.count, by: 4) {
                await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                    for (id, isAway) in wanted[start..<min(start + 4, wanted.count)] {
                        let window = windows[id]
                        group.addTask { (id, await WindowPicture.take(id, window, isAway: isAway, height: pixelHeight)) }
                    }
                    for await (id, image) in group {
                        // Without a new picture the last one stays, or else the app icon.
                        guard let image, !Task.isCancelled else { continue }
                        images[Int64(id)] = image
                        onImage(Int64(id), image)
                    }
                }
                if Task.isCancelled { return }
            }
        }
    }

    func cancel() { task?.cancel() }

    func keep(only ids: Set<WindowItem.ID>) { images = images.filter { ids.contains($0.key) } }

    func removeAll() { images = [:] }
}
