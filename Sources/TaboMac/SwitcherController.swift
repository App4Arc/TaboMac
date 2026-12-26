import AppKit
import TaboCore

/// Runs one switching session, from the first Tab until the key is released.
@MainActor
final class SwitcherController {
    private let store: WindowStore
    private let tap: KeyboardTap
    private let model = SwitcherModel()
    private let previews: Previews
    private let actions: WindowActions
    private lazy var surface = SwitcherSurface(model: model)
    private lazy var panel = FloatingPanel(surface: surface)

    /// Called when the switcher starts, before it is on screen.
    var onBegin: (() -> Void)?
    private(set) var isActive = false
    private var showTimer: Timer?
    private var releaseTimer: Timer?
    /// A quick tap switches straight away, without flashing the panel.
    private let showDelay: TimeInterval = 0.1

    init(store: WindowStore, tap: KeyboardTap, previews: Previews, actions: WindowActions) {
        self.store = store
        self.tap = tap
        self.previews = previews
        self.actions = actions
        tap.onAction = { [weak self] in self?.perform($0) }
        surface.onHover = { [weak self] index in self?.select(index) }
        surface.onClick = { [weak self] index, part in
            guard let self, isActive else { return }
            select(index)
            guard let item = model.selectedItem else { return }
            switch part {
            case .button(let button): self.actions.press(button, item)
            case .snap(let snap): self.actions.snap(snap, item)
            case .picture:
                self.tap.endSession()
                finish(switching: true)
            }
        }
    }

    func cancel() { if isActive { finish(switching: false) } }

    private func perform(_ action: SwitcherAction) {
        if case .begin(let backwards) = action { return begin(backwards: backwards) }
        guard isActive else { return }
        switch action {
        case .begin: break
        case .step(let backwards): select(model.layout.step(from: model.selected, backwards: backwards))
        case .move(let direction): select(model.layout.neighbor(of: model.selected, direction))
        case .closeWindow: press(.close)
        case .minimizeWindow: press(.minimize)
        case .resizeWindow: press(.resize)
        case .commit: finish(switching: true)
        case .cancel: finish(switching: false)
        }
    }

    private func begin(backwards: Bool) {
        if isActive { finish(switching: false) }
        isActive = true
        onBegin?()
        let recent = store.ordered
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        previews.keepAll()
        model.images = previews.images
        model.showsHints = UserDefaults.standard.bool(forKey: Prefs.showHints)
        model.items = arranged(recent)
        updateLayout()
        select(AppGroups.start(recent: recent.filter { $0.window != nil }.map(\.id), shown: model.items.map(\.id),
                               firstIsInUse: recent.first?.pid == front, backwards: backwards))
        store.refresh()

        showTimer = schedule(showDelay, repeats: false) { [weak self] in self?.show() }
        releaseTimer = schedule(0.1, repeats: true) { [weak self] in
            guard let self, tap.missedRelease else { return }
            tap.endSession()
            finish(switching: true)
        }
    }

    private func schedule(_ interval: TimeInterval, repeats: Bool, _ body: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats) { _ in MainActor.assumeIsolated { body() } }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func show() {
        guard isActive else { return }
        positionPanel()
        panel.orderFrontRegardless()
        capture()
    }

    private func finish(switching: Bool) {
        isActive = false
        showTimer?.invalidate()
        releaseTimer?.invalidate()
        previews.cancel()
        previews.forgetSoon()
        panel.orderOut(nil)
        model.pointer.reset()
        if switching, let item = model.selectedItem { store.bringForward(item) }
        model.images = [:]
        model.items = []
    }

    // MARK: Selection

    private func select(_ index: Int) {
        guard model.items.indices.contains(index) else { return }
        if model.selected != index { model.selected = index }
        reveal()
    }

    /// Scrolls to the selected card.
    private func reveal() {
        let scroll = model.layout.scroll(toShow: model.selected, from: model.scroll)
        if model.scroll != scroll { model.scroll = scroll }
    }

    private func press(_ button: WindowButton) {
        if let item = model.selectedItem { actions.press(button, item) }
    }

    // MARK: Contents

    /// New information while the switcher is open: cards keep their places,
    /// closed windows leave, and new ones join their app's other cards.
    func storeUpdated() {
        let latest = store.ordered
        previews.keep(only: Set(latest.map(\.id)))
        guard isActive else { return }

        let byID = Dictionary(latest.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = Dictionary(model.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let all = model.items.compactMap { byID[$0.id] } + latest.filter { shown[$0.id] == nil }
        let merged = arranged(all.filter { $0.window != nil } + all.filter { $0.window == nil })
        guard merged != model.items else { return }

        let selected = AppGroups.selection(after: model.items.map { (id: $0.id, app: $0.pid) }, selected: model.selected,
                                           in: merged.map { (id: $0.id, app: $0.pid) })
        let isPointed = model.pointer.card == model.selected
        model.items = merged
        model.selected = selected
        updateLayout()
        if panel.isVisible {
            positionPanel()
            if isPointed { surface.followPointer() }
            // New windows, and those that look different now.
            if merged.contains(where: { shown[$0.id]?.size != $0.size || shown[$0.id]?.isAway != $0.isAway }) { capture() }
        }
    }

    /// Windows of one app side by side, apps in the order they were last used.
    private func arranged(_ items: [WindowItem]) -> [WindowItem] { AppGroups.arrange(items, by: \.pid).flatMap { $0 } }

    private var screen: NSScreen? { NSScreen.main ?? NSScreen.screens.first }

    private func updateLayout() {
        for pid in Set(model.items.map(\.pid)) where model.icons[pid] == nil {
            model.icons[pid] = NSRunningApplication(processIdentifier: pid)?.icon
        }
        let area = screen?.visibleFrame.size ?? CGSize(width: 1280, height: 720)
        var metrics = CardLayout.Metrics(maxWidth: area.width * 0.88, maxHeight: area.height * 0.85)
        if model.showsHints { metrics.footer = KeyHints.height }
        model.layout = CardLayout(groups: AppGroups.arrange(model.items, by: \.pid).map(\.count), metrics: metrics)
        reveal()
    }

    private func positionPanel() {
        guard let area = screen?.visibleFrame else { return }
        let size = model.items.isEmpty ? CGSize(width: 280, height: 110) : model.layout.size
        panel.setFrame(CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
                              width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    private func capture() {
        let scale = screen?.backingScaleFactor ?? 2
        // Always at the largest size a card can have, so that a picture kept from
        // a crowded switcher is never stretched on a big card later.
        previews.capture(model.items, pixelHeight: CardLayout.Metrics.tallestPreview * scale) { [weak self] id, image in
            guard let self, isActive else { return }
            model.images[id] = image
        }
    }
}
