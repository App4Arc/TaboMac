import AppKit
import TaboCore

/// Runs one switching session, from the first Tab until the key is released.
@MainActor
final class SwitcherController {
    private let store: WindowStore
    private let tap: KeyboardTap
    private let model = SwitcherModel()
    private let previews = Previews()
    private lazy var panel = SwitcherPanel(model: model)

    private var isActive = false
    private var showTimer: Timer?
    private var releaseTimer: Timer?
    /// A quick tap switches straight away, without flashing the panel.
    private let showDelay: TimeInterval = 0.1

    init(store: WindowStore, tap: KeyboardTap) {
        self.store = store
        self.tap = tap
        tap.onAction = { [weak self] in self?.perform($0) }
        store.onUpdate = { [weak self] in self?.storeUpdated() }
        panel.surface.onHover = { [weak self] index in self?.select(index) }
        panel.surface.onMore = { [weak self] card in
            guard let self, isActive else { return }
            select(model.layout.nextHidden(in: card, first: model.slide(card)))
        }
        panel.surface.onClick = { [weak self] index, close in
            guard let self, isActive else { return }
            select(index)
            if close, model.selectedItem?.window != nil {
                closeSelected()
            } else {
                self.tap.endSession()
                finish(switching: true)
            }
        }
    }

    func cancel() { if isActive { finish(switching: false) } }

    func forgetPreviews() { previews.removeAll() }

    private func perform(_ action: SwitcherAction) {
        if case .begin(let backwards) = action { return begin(backwards: backwards) }
        guard isActive else { return }
        switch action {
        case .begin: break
        case .step(let backwards): step(backwards ? -1 : 1)
        case .stepWindow(let backwards): select(model.layout.sibling(of: model.selected, backwards: backwards))
        case .move(let direction):
            select(model.layout.window(from: model.selected, direction))
        case .pickWindow(let number):
            guard let card = model.selectedCard, let window = model.layout.window(number: number, in: card) else { return }
            select(window)
        case .closeWindow: closeSelected()
        case .minimizeWindow: minimizeSelected()
        case .commit: finish(switching: true)
        case .cancel: finish(switching: false)
        }
    }

    private func begin(backwards: Bool) {
        if isActive { finish(switching: false) }
        isActive = true
        let recent = store.ordered
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        model.images = previews.images
        model.showsHints = UserDefaults.standard.bool(forKey: Prefs.showHints)
        model.isGrouped = UserDefaults.standard.bool(forKey: Prefs.groupByApp)
        model.slides = [:]
        model.items = arranged(recent)
        updateLayout()
        select(startIndex(recent, firstIsInUse: recent.first?.pid == front, backwards: backwards))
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
        panel.orderOut(nil)
        if switching, let item = model.selectedItem { store.bringForward(item) }
    }

    // MARK: Selection

    /// The previously used window, wherever its card put it. Cards of apps
    /// without a window come last and are never the first choice.
    private func startIndex(_ recent: [WindowItem], firstIsInUse: Bool, backwards: Bool) -> Int {
        let windows = recent.filter { $0.window != nil }
        if backwards {
            let cards = model.layout.cards.filter { model.items[$0.windows.lowerBound].window != nil }
            // Backwards begins at the last card, or at the last window of the only one.
            return (cards.count > 1 ? cards.last?.windows.lowerBound : cards.last?.windows.last) ?? 0
        }
        let start = RecentOrder.startIndex(count: windows.count, firstIsInUse: firstIsInUse, backwards: false)
        guard windows.indices.contains(start) else { return 0 }
        return model.items.firstIndex { $0.id == windows[start].id } ?? 0
    }

    private func step(_ by: Int) {
        let count = model.layout.cards.count
        guard count > 0, let card = model.selectedCard else { return }
        // With a single card there is nowhere else to go but its other windows.
        if count == 1 { return select(model.layout.sibling(of: model.selected, backwards: by < 0)) }
        select(card: (card + by + count) % count)
    }

    private func select(card: Int) {
        guard model.layout.cards.indices.contains(card) else { return }
        select(model.layout.cards[card].windows.lowerBound)
    }

    private func select(_ index: Int) {
        guard model.items.indices.contains(index) else { return }
        if model.selected != index { model.selected = index }
        reveal()
    }

    /// Scrolls to the selected card, and slides its small previews.
    private func reveal() {
        guard let card = model.selectedCard else { return }
        let slide = model.layout.slide(toShow: model.selected, in: card, from: model.slide(card))
        if model.slide(card) != slide { model.setSlide(slide, card) }
        let scroll = model.layout.scroll(toShow: card, from: model.scroll)
        if model.scroll != scroll { model.scroll = scroll }
    }

    private func closeSelected() {
        guard let item = model.selectedItem, item.window != nil else { return }
        // The card goes away once the window is really gone. An app may ask
        // about unsaved changes first.
        store.scanner.close(item)
        store.refreshSoon(after: 0.35)
    }

    private func minimizeSelected() {
        guard let item = model.selectedItem, item.window != nil else { return }
        store.scanner.setMinimized(item, !item.isMinimized)
        store.refreshSoon(after: 0.35)
    }

    // MARK: Contents

    /// New information while the switcher is open: cards keep their places,
    /// closed windows leave, and new ones join at the end of their app's card.
    private func storeUpdated() {
        let latest = store.ordered
        previews.keep(only: Set(latest.map(\.id)))
        guard isActive else { return }

        let byID = Dictionary(latest.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = Set(model.items.map(\.id))
        let all = model.items.compactMap { byID[$0.id] } + latest.filter { !shown.contains($0.id) }
        let merged = arranged(all.filter { $0.window != nil } + all.filter { $0.window == nil })
        guard merged != model.items else { return }

        let selected = AppGroups.selection(after: model.items.map { (id: $0.id, app: $0.pid) }, selected: model.selected,
                                           in: merged.map { (id: $0.id, app: $0.pid) })
        model.items = merged
        model.selected = selected
        updateLayout()
        if panel.isVisible {
            positionPanel()
            if merged.contains(where: { !shown.contains($0.id) }) { capture() }
        }
    }

    /// One group per card: an app's windows, or a single window when grouping is off.
    private func groups(_ items: [WindowItem]) -> [[WindowItem]] {
        model.isGrouped ? AppGroups.arrange(items, by: \.pid) : items.map { [$0] }
    }

    private func arranged(_ items: [WindowItem]) -> [WindowItem] { groups(items).flatMap { $0 } }

    private var screen: NSScreen? { NSScreen.main ?? NSScreen.screens.first }

    private func updateLayout() {
        for pid in Set(model.items.map(\.pid)) where model.icons[pid] == nil {
            model.icons[pid] = NSRunningApplication(processIdentifier: pid)?.icon
        }
        let area = screen?.visibleFrame.size ?? CGSize(width: 1280, height: 720)
        var metrics = CardLayout.Metrics(maxWidth: area.width * 0.88, maxHeight: area.height * 0.85)
        if model.showsHints { metrics.footer = KeyHints.height }
        model.layout = CardLayout(groups: groups(model.items).map { $0.map(\.aspect) }, metrics: metrics)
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
