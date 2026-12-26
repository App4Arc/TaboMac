import AppKit

/// Takes small pictures of windows while the switcher is open. They live in
/// memory only. They are dropped as soon as the window is gone, and all of them
/// soon after the last panel closed.
@MainActor
final class Previews {
    private(set) var images: [WindowItem.ID: CGImage] = [:]
    private var task: Task<Void, Never>?
    private var forgetting: DispatchWorkItem?
    /// Long enough that opening the switcher again shows pictures at once.
    static let kept: TimeInterval = 30

    func capture(_ items: [WindowItem], pixelHeight: CGFloat, onImage: @escaping @MainActor (WindowItem.ID, CGImage) -> Void) {
        task?.cancel()
        // Checking first means opening the switcher never triggers a permission prompt.
        guard Permissions.canCapture else { return }
        let wanted = items.compactMap { item in item.pictured.map { WindowPicture.Wanted(id: $0, isAway: item.isAway) } }
        let cards = Dictionary(items.compactMap { item in item.pictured.map { ($0, item.id) } }, uniquingKeysWith: { a, _ in a })
        task = Task {
            // Without a new picture the last one stays, or else the app icon.
            await WindowPicture.takeAll(wanted, height: pixelHeight) { [self] id, image in
                guard let card = cards[id] else { return }
                images[card] = image
                onImage(card, image)
            }
        }
    }

    /// Keeps a picture taken elsewhere, unless there is a better one already.
    func offer(_ image: CGImage, for id: WindowItem.ID) {
        if let old = images[id], old.height > image.height { return }
        images[id] = image
    }

    func cancel() { task?.cancel() }

    /// Call when a panel closes. Opening one again before the time is up starts over.
    func forgetSoon() {
        forgetting?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.removeAll() } }
        forgetting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.kept, execute: work)
    }

    /// Call when a panel opens.
    func keepAll() { forgetting?.cancel() }

    func keep(only ids: Set<WindowItem.ID>) { images = images.filter { ids.contains($0.key) } }

    func removeAll() { images = [:] }
}
