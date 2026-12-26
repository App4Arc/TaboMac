import AppKit
import TaboCore

/// Shows an app's windows when the pointer rests on its Dock icon.
@MainActor
final class DockPanelController {
    static let calendarID = "com.apple.iCal"

    private let store: WindowStore
    private let previews: Previews
    private let actions: WindowActions
    private let model = DockPanelModel()
    private lazy var surface = DockSurface(model: model)
    private lazy var panel = FloatingPanel(surface: surface)
    private let watcher = DockWatcher()
    private let live = LivePreviews()
    private let calendar = CalendarReader()

    private var hover = DockHover<URL>()
    /// The icon the Dock last reported, while the pointer is on it.
    private var icon: DockIcon?
    /// The icon the open panel belongs to.
    private var anchor: DockIcon?
    private var placement: DockPlacement?
    private var timer: Timer?
    private var monitor: Any?
    private var spaceToken: NSObjectProtocol?
    private var pager = DayPager()
    private var showsCalendar = false
    private var looksLeft = 3
    private var isAsking = false
    private var music: (app: MusicApp, access: MusicAccess.State)?
    private var musicTask: Task<Void, Never>?
    private var opening: Task<Void, Never>?

    /// True while the switcher is on screen.
    var isBlocked: () -> Bool = { false }

    init(store: WindowStore, previews: Previews, actions: WindowActions) {
        self.store = store
        self.previews = previews
        self.actions = actions
        watcher.onChange = { [weak self] in self?.dockReported($0) }
        surface.onMove = { [weak self] in self?.pointerMoved() }
        surface.onClick = { [weak self] in self?.click($0) }
    }

    /// Called again and again: the Dock may have restarted, or the setting changed.
    func update(isAllowed: Bool) {
        guard isAllowed, UserDefaults.standard.bool(forKey: Prefs.dockPreviews) else {
            if watcher.isRunning { watcher.stop() }
            if hover.isWatching { dismiss() }
            return
        }
        guard !watcher.isRunning else { return }
        watcher.start()
        if spaceToken == nil {
            spaceToken = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            }
        }
    }

    func dismiss() { feed(.dismissed) }

    // MARK: The pointer

    private func dockReported(_ reported: DockIcon?) {
        icon = reported.flatMap { isUsable($0) ? $0 : nil }
        pointerMoved()
        // A hidden Dock is still sliding in when it reports the first icon, and
        // reports it only once. So look again shortly, but not for ever.
        guard let reported, !isOn(reported), looksLeft > 0 else {
            looksLeft = 3
            return
        }
        looksLeft -= 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.watcher.look() }
    }

    /// Only running apps, and only for the pointer: the Dock can be used with
    /// the keyboard too, and files are dragged onto icons.
    private func isUsable(_ icon: DockIcon) -> Bool {
        NSEvent.pressedMouseButtons == 0 && !isBlocked() && isOn(icon) && !Self.apps(at: icon.app).isEmpty
    }

    /// With some room around the icon, which may still be growing or sliding in.
    private func isOn(_ icon: DockIcon) -> Bool {
        icon.frame.insetBy(dx: -icon.frame.width / 3, dy: -icon.frame.height / 3).contains(NSEvent.mouseLocation)
    }

    private func pointerMoved() {
        let at = NSEvent.mouseLocation
        if panel.isVisible, let anchor, let placement {
            if panel.frame.contains(at) { return feed(.panel) }
            // The way from the icon to the panel. Other icons are never part of it.
            if hover.shown == anchor.app, placement.bridge(to: panel.frame).contains(at), icon.map({ $0.app == anchor.app || !isOn($0) }) ?? true {
                return feed(.panel)
            }
        }
        guard let icon else { return feed(.outside) }
        if isOn(icon) { return feed(.icon(icon.app)) }
        // The icon itself may have moved: a hidden Dock slides, and icons grow
        // and make room. So ask before calling this outside.
        guard !isAsking else { return }
        isAsking = true
        watcher.look { [weak self] latest in
            guard let self else { return }
            isAsking = false
            self.icon = latest.flatMap { self.isUsable($0) ? $0 : nil }
            pointerMoved()
        }
    }

    private func pressed() {
        if let icon, isOn(icon) { feed(.iconPressed) } else { feed(.dismissed) }
    }

    private func feed(_ event: DockHover<URL>.Event) {
        perform(hover.handle(event, at: ProcessInfo.processInfo.systemUptime))
    }

    private func perform(_ effect: DockHover<URL>.Effect?) {
        switch effect {
        case .open(let app): open(app)
        case .close: close()
        case nil: break
        }
        timer?.invalidate()
        timer = nil
        if let deadline = hover.deadline {
            let timer = Timer(timeInterval: max(0.001, deadline - ProcessInfo.processInfo.systemUptime), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.perform(self.hover.tick(at: ProcessInfo.processInfo.systemUptime))
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        watchMouse(hover.isWatching)
    }

    /// Listens to the mouse only while it is on an icon or a panel is open.
    /// Events for the panel itself don't come this way.
    private func watchMouse(_ on: Bool) {
        if on, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                let isMove = event.type == .mouseMoved
                MainActor.assumeIsolated { if isMove { self?.pointerMoved() } else { self?.pressed() } }
            }
        } else if !on, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    // MARK: Opening and closing

    private static func apps(at url: URL) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.bundleURL?.standardizedFileURL == url && $0 != .current }
    }

    private func open(_ url: URL) {
        stopExtras()
        opening?.cancel()
        store.refresh()
        opening = Task { [weak self] in
            guard let self else { return }
            // Music's permission decides what the panel looks like.
            var music: (app: MusicApp, access: MusicAccess.State)?
            let bundleID = Self.apps(at: url).first?.bundleIdentifier ?? ""
            if UserDefaults.standard.bool(forKey: Prefs.musicControls), let app = MusicApp(rawValue: bundleID) {
                music = (app, await MusicAccess.check(app))
            }
            guard !Task.isCancelled, hover.shown == url else { return }
            // The icon may have moved since it was first reported.
            watcher.look { [weak self] latest in
                guard let self, hover.shown == url, let icon = (latest?.app == url ? latest : nil) ?? icon ?? anchor, icon.app == url
                else { return }
                if self.icon?.app == url { self.icon = icon }
                present(icon, music, bundleID)
            }
        }
    }

    private func present(_ icon: DockIcon, _ music: (app: MusicApp, access: MusicAccess.State)?, _ bundleID: String) {
        guard let app = Self.apps(at: icon.app).first else { return }
        anchor = icon
        self.music = music
        pager.today()
        model.appName = app.localizedName ?? ""
        model.icon = app.icon
        previews.keepAll()
        model.images = previews.images
        model.items = store.windows(of: pids)
        model.scroll = 0
        model.target = nil
        model.pointer.reset()
        model.playing = nil
        model.artwork = nil
        model.events = nil
        showsCalendar = bundleID == Self.calendarID && UserDefaults.standard.bool(forKey: Prefs.calendarEvents)
        arrange()
        startMusic()
        startCalendar()
    }

    private var pids: Set<pid_t> { Set(anchor.map { Self.apps(at: $0.app).map(\.processIdentifier) } ?? []) }

    /// Sizes and places the panel for what it shows now.
    private func arrange() {
        guard let anchor, hover.shown == anchor.app else { return }
        let middle = CGPoint(x: anchor.frame.midX, y: anchor.frame.midY)
        // While an automatically hidden Dock slides, its icons can be just off the screen.
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(middle) })
                ?? NSScreen.screens.first(where: { $0.frame.insetBy(dx: -100, dy: -100).contains(middle) }) else { return }

        var content = DockPanelLayout.Content(windows: model.items.count)
        if let music, music.access != .notRunning { content.music = music.access == .allowed ? .shown : .ask }
        model.musicDenied = music?.access == .denied
        if showsCalendar {
            let access = CalendarReader.access
            content.calendar = access == .allowed ? .shown : .ask
            model.calendarDenied = access == .denied
        }
        guard !content.isEmpty else {
            live.stop()
            panel.orderOut(nil)
            return
        }
        let placement = DockPlacement(side: .of(dock: anchor.dock, on: screen.frame), icon: anchor.frame, dock: anchor.dock,
                                      area: screen.visibleFrame)
        let layout = DockPanelLayout(content, side: placement.side, room: placement.room)
        self.placement = placement
        if model.layout != layout { model.layout = layout }
        model.scroll = min(model.scroll, layout.cards.furthestScroll)
        let frame = placement.panel(layout.size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        panel.invalidateShadow()
        surface.updateTarget()

        live.show(model.items.compactMap { item in item.pictured.map { .init(id: $0, isAway: item.isAway, size: item.size) } },
                  height: layout.cards.previewSize.height * screen.backingScaleFactor) { [weak self] id, image in
            guard let self, let card = self.card(of: id) else { return }
            model.images[card] = image
            previews.offer(image, for: card)
        }
    }

    private func card(of window: CGWindowID) -> WindowItem.ID? { model.items.first { $0.pictured == window }?.id }

    private func close() {
        opening?.cancel()
        stopExtras()
        live.stop()
        previews.forgetSoon()
        panel.orderOut(nil)
        anchor = nil
        placement = nil
        music = nil
        model.items = []
        model.images = [:]
    }

    private func stopExtras() {
        musicTask?.cancel()
        musicTask = nil
        calendar.close()
        model.playing = nil
        model.artwork = nil
        model.events = nil
    }

    /// Windows keep their places while the panel is open. New ones come last.
    func storeUpdated() {
        guard let anchor, hover.shown == anchor.app else { return }
        if pids.isEmpty { return dismiss() }   // the app quit
        let latest = store.windows(of: pids)
        let byID = Dictionary(latest.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = Set(model.items.map(\.id))
        let merged = model.items.compactMap { byID[$0.id] } + latest.filter { !shown.contains($0.id) }
        guard merged != model.items else { return }
        model.items = merged
        arrange()
    }

    // MARK: Clicks

    private func click(_ target: DockPanelLayout.Target) {
        switch target {
        case .window(let index):
            guard model.items.indices.contains(index) else { return }
            let item = model.items[index]
            dismiss()
            store.bringForward(item)
        case .button(let index, let button):
            if model.items.indices.contains(index) { actions.press(button, model.items[index]) }
        case .snap(let index, let snap):
            if model.items.indices.contains(index) { actions.snap(snap, model.items[index]) }
        case .previousTrack: send(.previous)
        case .playPause: send(.playPause)
        case .nextTrack: send(.next)
        case .allowMusic: allowMusic()
        case .previousDay: turn { $0.previous() }
        case .nextDay: turn { $0.next() }
        case .today: turn { $0.today() }
        case .openCalendar:
            let app = Self.apps(at: anchor?.app ?? URL(fileURLWithPath: "/")).first?.bundleURL
            dismiss()
            if let app { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
        case .allowCalendar:
            if CalendarReader.access == .denied { return Permissions.openCalendarSettings() }
            CalendarReader.ask { [weak self] in
                self?.arrange()
                self?.startCalendar()
            }
        }
    }

    // MARK: Music

    private func startMusic() {
        guard let music, music.access == .allowed else { return }
        musicTask?.cancel()
        musicTask = Task { [weak self] in
            var pictured: NowPlaying?
            while !Task.isCancelled {
                let answer = await ScriptRunner.shared.run(music.app.readScript)
                guard let self, !Task.isCancelled else { return }
                let playing = answer.flatMap(NowPlaying.init)
                if model.playing != playing { model.playing = playing }
                if playing?.track != pictured?.track || playing?.artist != pictured?.artist {
                    pictured = playing
                    model.artwork = nil
                    if playing != nil, let script = music.app.artworkScript {
                        let data = await ScriptRunner.shared.run(script)?.data
                        guard !Task.isCancelled else { return }
                        model.artwork = data.flatMap(Artwork.image)
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func send(_ command: MusicApp.Command) {
        guard let app = music?.app else { return }
        // Shown at once. The next answer corrects it if the app did not follow.
        if command == .playPause { model.playing?.isPlaying.toggle() }
        musicTask?.cancel()
        Task { [weak self] in
            _ = await ScriptRunner.shared.run(app.script(for: command))
            // The app needs a moment before it reports the new track.
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, self.music?.app == app, hover.shown != nil else { return }
            startMusic()
        }
    }

    private func allowMusic() {
        guard let music else { return }
        if music.access == .denied { return Permissions.openAutomationSettings() }
        Task { [weak self] in
            let access = await MusicAccess.check(music.app, ask: true)
            guard let self, self.music?.app == music.app, hover.shown != nil else { return }
            self.music?.access = access
            arrange()
            startMusic()
        }
    }

    // MARK: Calendar

    private func startCalendar() {
        guard showsCalendar, anchor != nil, CalendarReader.access == .allowed else { return }
        calendar.open { [weak self] in self?.readDay() }
        readDay()
    }

    private func turn(_ change: (inout DayPager) -> Void) {
        change(&pager)
        readDay()
    }

    private func readDay() {
        let now = Date()
        model.dayTitle = pager.title(now: now, calendar: .current)
        model.isToday = pager.isToday
        calendar.read(pager.interval(now: now, calendar: .current)) { [weak self] in self?.model.events = $0 }
    }
}

/// The panel's background and mouse handling.
final class DockSurface: PanelSurface {
    var onMove: (() -> Void)?
    var onClick: ((DockPanelLayout.Target) -> Void)?
    private let model: DockPanelModel

    init(model: DockPanelModel) {
        self.model = model
        super.init(DockPanelView(model: model), radius: 14)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseEntered(with event: NSEvent) { moved(event) }
    override func mouseMoved(with event: NSEvent) { moved(event) }
    override func mouseExited(with event: NSEvent) {
        model.target = nil
        model.pointer.reset()
        onMove?()
    }

    private func moved(_ event: NSEvent) {
        updateTarget()
        onMove?()
    }

    /// Also after the contents moved under a pointer that did not.
    func updateTarget() {
        guard let window else { return }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let target = bounds.contains(p) ? target(at: CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)) : nil
        switch target {
        case .window(let index): move(index, .picture)
        case .button(let index, let button): move(index, .button(button))
        case .snap(let index, let snap): move(index, .snap(snap))
        default: model.pointer.reset()
        }
        if model.target != target { model.target = target }
    }

    private func move(_ index: Int, _ part: CardPart) {
        model.pointer.move(to: index, part, canResize: model.items.indices.contains(index) && model.items[index].canResize)
    }

    private func target(at point: CGPoint) -> DockPanelLayout.Target? {
        model.layout.target(at: point, scroll: model.scroll, strip: model.pointer.strip) { [model] in
            model.items.indices.contains($0) ? WindowActions.shown(model.items[$0]) : []
        }
    }

    /// What the button went down on. Cards can move before it comes up again.
    private var pressed: (target: DockPanelLayout.Target, id: WindowItem.ID?)?
    private var justClosed = false

    private func hit(_ event: NSEvent) -> (target: DockPanelLayout.Target, id: WindowItem.ID?)? {
        guard let target = target(at: point(of: event)) else { return nil }
        switch target {
        case .window(let i), .button(let i, _), .snap(let i, _):
            return model.items.indices.contains(i) ? (target, model.items[i].id) : nil
        default: return (target, nil)
        }
    }

    override func mouseDown(with event: NSEvent) { pressed = hit(event) }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        // By the second click of a double click, another card may be there.
        if event.clickCount > 1, justClosed { return }
        guard let hit = hit(event), let pressed, pressed == hit, !(hit.target == .today && model.isToday) else { return }
        if case .button(_, .close) = hit.target { justClosed = true } else { justClosed = false }
        onClick?(hit.target)
    }

    override func scrollWheel(with event: NSEvent) {
        let furthest = model.layout.cards.furthestScroll
        guard furthest > 0 else { return }
        model.scroll = min(max(0, model.scroll - event.scrollingDeltaY), furthest)
        updateTarget()
    }
}
