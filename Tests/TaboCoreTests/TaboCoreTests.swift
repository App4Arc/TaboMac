import XCTest
@testable import TaboCore

final class KeyLogicTests: XCTestCase {
    func testQuickPressSwitches() {
        var k = KeyLogic()
        var r = k.handle(KeyInput(.down, KeyCode.tab, .option))
        XCTAssertEqual(r.action, .begin(backwards: false)); XCTAssertTrue(r.swallow)
        r = k.handle(KeyInput(.up, KeyCode.tab, .option))
        XCTAssertNil(r.action); XCTAssertTrue(r.swallow)
        r = k.handle(KeyInput(.flags))
        XCTAssertEqual(r.action, .commit); XCTAssertFalse(r.swallow)
        XCTAssertFalse(k.isActive)
    }

    func testShiftGoesBackAndDoesNotEndSession() {
        var k = KeyLogic()
        XCTAssertEqual(k.handle(KeyInput(.down, KeyCode.tab, [.option, .shift])).action, .begin(backwards: true))
        XCTAssertNil(k.handle(KeyInput(.flags, 0, .option)).action)
        XCTAssertEqual(k.handle(KeyInput(.down, KeyCode.tab, .option)).action, .step(backwards: false))
    }

    func testOtherShortcutsPassThrough() {
        var k = KeyLogic()
        for mods in [[], .command, .control, [.option, .command], [.option, .control]] as [Modifiers] {
            let r = k.handle(KeyInput(.down, KeyCode.tab, mods))
            XCTAssertNil(r.action); XCTAssertFalse(r.swallow)
        }
        XCTAssertFalse(k.handle(KeyInput(.down, KeyCode.w, .option)).swallow)
    }

    func testCommandTrigger() {
        var k = KeyLogic(triggers: [.command])
        XCTAssertEqual(k.handle(KeyInput(.down, KeyCode.tab, .command)).action, .begin(backwards: false))
        XCTAssertNil(k.handle(KeyInput(.flags, 0, [.command, .option])).action)
        XCTAssertEqual(k.handle(KeyInput(.flags, 0, .option)).action, .commit)
    }

    func testTabStillHeldAfterReleaseTypesNothing() {
        var k = KeyLogic()
        _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
        _ = k.handle(KeyInput(.flags))
        XCTAssertTrue(k.handle(KeyInput(.down, KeyCode.tab, [], isRepeat: true)).swallow)
        XCTAssertTrue(k.handle(KeyInput(.up, KeyCode.tab)).swallow)
        XCTAssertFalse(k.handle(KeyInput(.down, KeyCode.tab)).swallow)
    }

    func testEscapeCancelsAndReleaseDoesNothing() {
        var k = KeyLogic()
        _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
        XCTAssertEqual(k.handle(KeyInput(.down, KeyCode.escape, .option)).action, .cancel)
        XCTAssertNil(k.handle(KeyInput(.flags)).action)
    }

    func testKeysAreSwallowedWhileOpenAndHeldWClosesOnce() {
        var k = KeyLogic()
        _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
        XCTAssertTrue(k.handle(KeyInput(.down, 0, .option)).swallow)
        XCTAssertEqual(k.handle(KeyInput(.down, KeyCode.w, .option)).action, .closeWindow)
        XCTAssertNil(k.handle(KeyInput(.down, KeyCode.w, .option, isRepeat: true)).action)
    }

    func testOtherKeysDoNothingWhileOpen() {
        for key in [Int64(50), 10, 18, 83] {   // the key above Tab, and digits
            var k = KeyLogic()
            XCTAssertFalse(k.handle(KeyInput(.down, key, .option)).swallow)
            _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
            let r = k.handle(KeyInput(.down, key, .option))
            XCTAssertNil(r.action); XCTAssertTrue(r.swallow)
        }
    }

    func testMissedReleaseDoesNotEatTheNextKey() {
        var k = KeyLogic()
        _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
        let r = k.handle(KeyInput(.down, KeyCode.w))
        XCTAssertEqual(r.action, .commit); XCTAssertFalse(r.swallow)
    }
}

final class OrderTests: XCTestCase {
    func testMostRecentFirstThenScreenOrder() {
        var o = RecentOrder()
        o.touch(1); o.touch(2); o.touch(1)
        XCTAssertEqual(o.sort([5, 4, 3, 2, 1], fallback: [3, 4]), [1, 2, 3, 4, 5])
        o.keep(only: [2])
        XCTAssertEqual(o.ids, [2])
    }

    func testStartIndex() {
        XCTAssertEqual(RecentOrder.startIndex(count: 3, firstIsInUse: true, backwards: false), 1)
        XCTAssertEqual(RecentOrder.startIndex(count: 3, firstIsInUse: false, backwards: false), 0)
        XCTAssertEqual(RecentOrder.startIndex(count: 3, firstIsInUse: true, backwards: true), 2)
        XCTAssertEqual(RecentOrder.startIndex(count: 1, firstIsInUse: true, backwards: false), 0)
        XCTAssertEqual(RecentOrder.startIndex(count: 0, firstIsInUse: false, backwards: true), 0)
    }

    func testBackgroundTabs() {
        let a = CGRect(x: 0, y: 0, width: 800, height: 600), b = CGRect(x: 9, y: 9, width: 800, height: 600)
        let entries: [TabFilter.Entry] = [
            .init(id: 1, pid: 7, frame: a, listed: true),
            .init(id: 2, pid: 7, frame: a, listed: true),    // two stacked windows both stay
            .init(id: 3, pid: 7, frame: a, listed: false),   // background tab
            .init(id: 4, pid: 8, frame: a, listed: false),   // another app, other Space
            .init(id: 5, pid: 7, frame: b, listed: false),   // tab group on another Space
            .init(id: 6, pid: 7, frame: b, listed: false)
        ]
        XCTAssertEqual(TabFilter.backgroundTabs(entries, recent: [6, 1]), [3, 5])
    }

    func testFullScreenWindowsOfOneSizeAreNotTabs() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 809)
        let entries: [TabFilter.Entry] = [
            .init(id: 1, pid: 7, frame: screen, listed: true, onSpace: true),
            .init(id: 2, pid: 7, frame: screen, listed: false, onSpace: true),   // full screen on its own Space
            .init(id: 3, pid: 7, frame: screen, listed: false, onSpace: false)   // a real background tab
        ]
        XCTAssertEqual(TabFilter.backgroundTabs(entries, recent: [3]), [3])
    }
}

final class LayoutTests: XCTestCase {
    let m = CardLayout.Metrics(maxWidth: 1300, maxHeight: 720)

    func testCardsAreEqualStayInsideAndNeverOverlap() {
        for width in [CGFloat(420), 1300] {
            for n in 1...60 {
                var m = CardLayout.Metrics(maxWidth: width, maxHeight: 720)
                m.footer = 28
                let l = CardLayout(groups: Array(repeating: 1, count: n), metrics: m)
                XCTAssertEqual(l.cards.count, n)
                XCTAssertEqual(Set(l.cards.map { "\($0.size)" }).count, 1)
                XCTAssertEqual(l.rows.flatMap { Array($0) }, Array(0..<n))
                XCTAssertLessThanOrEqual(l.size.width, width)
                XCTAssertLessThanOrEqual(l.size.height, 720)
                XCTAssertTrue(CGRect(origin: .zero, size: l.cards[0].size).contains(l.previewFrame))
                let bounds = CGRect(x: 0, y: 0, width: l.size.width, height: l.contentHeight)
                for (i, f) in l.cards.enumerated() {
                    XCTAssertTrue(bounds.contains(f))
                    for g in l.cards[(i + 1)...] { XCTAssertFalse(f.intersects(g)) }
                    let s = l.scroll(toShow: i, from: 0)
                    XCTAssertGreaterThanOrEqual(f.minY, s)
                    XCTAssertLessThanOrEqual(f.maxY, s + l.viewport)
                    XCTAssertEqual(l.index(at: CGPoint(x: f.midX, y: f.midY)), i)
                }
            }
        }
    }

    func testFewWindowsUseBigPreviewsAndManyShrinkThenScroll() {
        func layout(_ n: Int) -> CardLayout { CardLayout(groups: Array(repeating: 1, count: n), metrics: m) }
        XCTAssertEqual(layout(2).previewSize.height, m.tallest)
        XCTAssertLessThan(layout(20).previewSize.height, m.tallest)
        XCTAssertEqual(layout(20).furthestScroll, 0)
        XCTAssertEqual(layout(60).previewSize.height, m.shortest)
        XCTAssertGreaterThan(layout(60).furthestScroll, 0)
        XCTAssertEqual(CardLayout(groups: [], metrics: m).cards, [])
    }

    func testRowsAreEven() {
        // Three and two, not four and one.
        let l = CardLayout(groups: [1, 1, 1, 1, 1], metrics: .init(maxWidth: 1420, maxHeight: 900))
        XCTAssertEqual(l.rows, [0..<3, 3..<5])
    }

    func testTraysTieTheWindowsOfOneAppTogether() {
        for sizes in [[1, 3, 1], [2, 2, 2], [1, 9, 1, 4], [7]] {
            let l = CardLayout(groups: sizes, metrics: m)
            var first = 0, covered: Set<Int> = []
            for n in sizes {
                if n > 1 { covered.formUnion(first..<(first + n)) }
                first += n
            }
            for (i, card) in l.cards.enumerated() {
                XCTAssertEqual(l.trays.filter { $0.contains(card) }.count, covered.contains(i) ? 1 : 0)
                XCTAssertEqual(l.trays.filter { $0.intersects(card) }.count, covered.contains(i) ? 1 : 0)
            }
            for (i, a) in l.trays.enumerated() { for b in l.trays[(i + 1)...] { XCTAssertFalse(a.intersects(b)) } }
        }
        XCTAssertEqual(CardLayout(groups: [1, 1], metrics: m).trays, [])
    }

    func testTabAndArrows() {
        let l = CardLayout(groups: [3, 1, 2, 1], metrics: m)   // four and three
        XCTAssertEqual(l.rows, [0..<4, 4..<7])
        XCTAssertEqual((0..<7).map { l.step(from: $0, backwards: false) }, [1, 2, 3, 4, 5, 6, 0])
        XCTAssertEqual(l.step(from: 0, backwards: true), 6)
        XCTAssertEqual(l.neighbor(of: 6, .right), 0)
        XCTAssertEqual(l.neighbor(of: 0, .left), 6)
        XCTAssertEqual(l.neighbor(of: 1, .down), 5)
        XCTAssertEqual(l.neighbor(of: 5, .up), 1)
        XCTAssertEqual(l.neighbor(of: 5, .down), 1)
        XCTAssertEqual(l.neighbor(of: 3, .down), 6)   // nothing right below
        XCTAssertEqual(CardLayout().neighbor(of: 0, .down), 0)
    }

    func testFooterIsNeverACard() {
        var m = m
        m.footer = 28
        let l = CardLayout(groups: [2, 1], metrics: m)
        XCTAssertEqual(l.viewport, l.size.height - 28)
        XCTAssertNil(l.contentPoint(CGPoint(x: 50, y: l.viewport + 1), scroll: 0))
        XCTAssertEqual(l.contentPoint(CGPoint(x: 50, y: 30), scroll: 12), CGPoint(x: 50, y: 42))
    }
}

final class GroupTests: XCTestCase {
    private let recent = [(1, "Safari"), (2, "Mail"), (3, "Safari"), (4, "Notes"), (5, "Mail"), (6, "Safari")]

    func testAppsByLastUseThenTheirWindowsByLastUse() {
        XCTAssertEqual(AppGroups.arrange(recent, by: \.1).map { $0.map(\.0) }, [[1, 3, 6], [2, 5], [4]])
    }

    func testStartIsThePreviousWindowWhereverItIsShown() {
        let shown = [1, 3, 6, 2, 5, 4, -9]   // -9 is an app without a window
        let ids = recent.map(\.0)
        XCTAssertEqual(AppGroups.start(recent: ids, shown: shown, firstIsInUse: true, backwards: false), 3)
        XCTAssertEqual(AppGroups.start(recent: ids, shown: shown, firstIsInUse: false, backwards: false), 0)
        XCTAssertEqual(AppGroups.start(recent: ids, shown: shown, firstIsInUse: true, backwards: true), 5)
        XCTAssertEqual(AppGroups.start(recent: [], shown: [-9], firstIsInUse: false, backwards: true), 0)
        XCTAssertEqual(AppGroups.start(recent: [Int](), shown: [], firstIsInUse: true, backwards: false), 0)
    }

    func testSelectionAfterAWindowCloses() {
        func after(_ new: [(Int, String)], selected: Int) -> Int {
            let old = [(1, "A"), (2, "A"), (3, "A"), (4, "B")]
            return AppGroups.selection(after: old.map { (id: $0.0, app: $0.1) }, selected: selected,
                                       in: new.map { (id: $0.0, app: $0.1) })
        }
        XCTAssertEqual(after([(2, "A"), (3, "A"), (4, "B")], selected: 0), 0)
        XCTAssertEqual(after([(1, "A"), (2, "A"), (4, "B")], selected: 2), 1)   // stays with the app
        XCTAssertEqual(after([(2, "A"), (3, "A"), (4, "B")], selected: 3), 2)   // same window, new place
        XCTAssertEqual(after([(4, "B")], selected: 1), 0)
        XCTAssertEqual(after([], selected: 1), 0)
    }
}

final class DockHoverTests: XCTestCase {
    typealias Hover = DockHover<String>

    private func opened(_ app: String = "A") -> Hover {
        var h = Hover()
        _ = h.handle(.icon(app), at: 0)
        _ = h.tick(at: 1)
        return h
    }

    func testOpensOnlyAfterResting() {
        var h = Hover()
        XCTAssertFalse(h.isWatching)
        XCTAssertNil(h.handle(.icon("A"), at: 10))
        XCTAssertTrue(h.isWatching)
        XCTAssertEqual(h.deadline, 10.3)
        XCTAssertNil(h.handle(.icon("A"), at: 10.2))   // moving on the icon does not start over
        XCTAssertNil(h.tick(at: 10.2))
        XCTAssertEqual(h.tick(at: 10.3), .open("A"))
        XCTAssertNil(h.deadline)
    }

    func testPassingOverOpensNothing() {
        var h = Hover()
        _ = h.handle(.icon("A"), at: 0)
        _ = h.handle(.icon("B"), at: 0.2)
        XCTAssertNil(h.tick(at: 0.3))
        XCTAssertNil(h.handle(.outside, at: 0.4))
        XCTAssertNil(h.deadline)
        XCTAssertFalse(h.isWatching)
    }

    func testStaysOpenOnTheWayToThePanelAndClosesAfterBoth() {
        var h = opened()
        XCTAssertNil(h.handle(.panel, at: 2))
        XCTAssertNil(h.handle(.outside, at: 3))
        XCTAssertNil(h.tick(at: 3.1))
        XCTAssertNil(h.handle(.panel, at: 3.2))        // came back in time
        XCTAssertNil(h.tick(at: 4))
        XCTAssertEqual(h.shown, "A")
        _ = h.handle(.outside, at: 5)
        _ = h.handle(.outside, at: 5.2)                // moving on outside does not extend it
        XCTAssertEqual(h.tick(at: 5.3), .close)
        XCTAssertNil(h.shown)
        XCTAssertFalse(h.isWatching)
    }

    func testAnotherIconSwitchesButNotWhenOnlyCrossed() {
        var h = opened()
        _ = h.handle(.icon("B"), at: 2)
        XCTAssertEqual(h.shown, "A")
        _ = h.handle(.panel, at: 2.1)
        XCTAssertNil(h.tick(at: 3))
        _ = h.handle(.icon("B"), at: 4)
        XCTAssertEqual(h.tick(at: 4.2), .open("B"))
        _ = h.handle(.outside, at: 5)
        _ = h.handle(.icon("B"), at: 5.1)
        XCTAssertNil(h.tick(at: 6))
        XCTAssertEqual(h.shown, "B")
    }

    func testAPressedIconStaysQuietUntilThePointerLeaves() {
        var h = opened()
        XCTAssertEqual(h.handle(.iconPressed, at: 2), .close)
        XCTAssertNil(h.handle(.icon("A"), at: 2.1))
        XCTAssertNil(h.deadline)
        XCTAssertTrue(h.isWatching)                    // to notice the pointer leaving
        _ = h.handle(.outside, at: 3)
        XCTAssertFalse(h.isWatching)
        _ = h.handle(.icon("A"), at: 4)
        XCTAssertEqual(h.tick(at: 5), .open("A"))

        var early = Hover()                            // clicked before the panel came
        _ = early.handle(.icon("A"), at: 0)
        XCTAssertNil(early.handle(.iconPressed, at: 0.1))
        XCTAssertNil(early.tick(at: 1))
        _ = early.handle(.icon("B"), at: 2)
        XCTAssertEqual(early.tick(at: 3), .open("B"))
    }

    func testDismissedClosesAndForgets() {
        var h = opened()
        XCTAssertEqual(h.handle(.dismissed, at: 2), .close)
        XCTAssertNil(h.handle(.dismissed, at: 2))
        XCTAssertFalse(h.isWatching)
        _ = h.handle(.icon("A"), at: 3)
        XCTAssertEqual(h.tick(at: 4), .open("A"))
    }

    func testStillWindowsAreRefreshedLess() {
        var p = RefreshPace()
        XCTAssertEqual(p.interval, RefreshPace.busy)
        for _ in 0..<5 { p.taken(changed: false) }
        XCTAssertEqual(p.interval, RefreshPace.quiet)
        p.taken(changed: true)
        XCTAssertEqual(p.interval, RefreshPace.busy)
    }
}

final class DockPlacementTests: XCTestCase {
    /// On a second screen left of and below the first, so that nothing relies on zero.
    private let screen = CGRect(x: -1600, y: -300, width: 1600, height: 900)

    private func places() -> [DockPlacement] {
        [0.02, 0.5, 0.98].flatMap { at -> [DockPlacement] in
            let bottom = CGRect(x: screen.minX + 100, y: screen.minY + 4, width: 1400, height: 60)
            let left = CGRect(x: screen.minX + 4, y: screen.minY + 50, width: 60, height: 800)
            let right = left.offsetBy(dx: 1600 - 68, dy: 0)
            let area = screen.insetBy(dx: 0, dy: 12).offsetBy(dx: 0, dy: -12)
            func icon(_ d: CGRect) -> CGRect {
                d.width > d.height ? CGRect(x: d.minX + at * (d.width - 50), y: d.minY + 5, width: 50, height: 50)
                    : CGRect(x: d.minX + 5, y: d.minY + at * (d.height - 50), width: 50, height: 50)
            }
            return [bottom, left, right].map { .init(side: .of(dock: $0, on: screen), icon: icon($0), dock: $0, area: area) }
        }
    }

    func testSides() {
        XCTAssertEqual(places().prefix(3).map(\.side), [.bottom, .left, .right])
    }

    func testPanelStaysOnScreenAndOffTheDock() {
        for place in places() {
            for size in [CGSize(width: 320, height: 200), place.room, CGSize(width: 140, height: 700)] {
                let panel = place.panel(size)
                XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(panel))
                XCTAssertFalse(panel.intersects(place.dock))
                let bridge = place.bridge(to: panel)
                XCTAssertFalse(bridge.intersects(place.icon))
                XCTAssertFalse(bridge.intersects(panel))
                XCTAssertTrue(bridge.union(place.icon).union(panel).contains(CGPoint(x: panel.midX, y: panel.midY)))
            }
        }
    }

    func testPanelIsCentredOnTheIconWhereThereIsRoom() {
        let place = places()[3]
        XCTAssertLessThanOrEqual(abs(place.panel(CGSize(width: 300, height: 200)).midX - place.icon.midX), 1)
    }

    func testAMagnifiedIconIsNotCovered() {
        var place = places()[3]
        place.icon.size.height = 120
        XCTAssertFalse(place.panel(CGSize(width: 300, height: 200)).intersects(place.icon))
    }
}

final class DockPanelTests: XCTestCase {
    typealias Layout = DockPanelLayout

    func testEveryPartIsInsideAndIsClickedWhereItIsDrawn() {
        let extras: [Layout.Content.Extra] = [.none, .ask, .shown]
        for side in [DockSide.bottom, .left, .right] {
            for n in [0, 1, 2, 5, 14] {
                for music in extras {
                    for calendar in extras {
                        let room = CGSize(width: 1400, height: 800)
                        let l = Layout(.init(windows: n, music: music, calendar: calendar), side: side, room: room)
                        if n == 0, music == .none, calendar == .none { XCTAssertEqual(l.size, .zero); continue }
                        XCTAssertLessThanOrEqual(l.size.width, room.width)
                        XCTAssertLessThanOrEqual(l.size.height, room.height)
                        XCTAssertEqual(Set(l.cards.cards.map { "\($0.size)" }).count, min(n, 1))

                        var parts: [(CGRect, Layout.Target?)] = [(l.title, nil)]
                        for (i, c) in l.cards.cards.enumerated() where l.cards.furthestScroll == 0 {
                            parts.append((c.offsetBy(dx: l.windows.minX, dy: l.windows.minY), .window(i)))
                        }
                        if let m = l.music { parts += [(m.artwork, nil), (m.text, nil), (m.previous, .previousTrack), (m.playPause, .playPause), (m.next, .nextTrack)] }
                        if let a = l.musicAsk { parts += [(a.text, nil), (a.button, .allowMusic)] }
                        if let d = l.day {
                            parts += [(d.previous, .previousDay), (d.title, nil), (d.next, .nextDay), (d.today, .today)]
                            parts += d.events.map { ($0, .openCalendar) }
                        }
                        if let a = l.calendarAsk { parts += [(a.text, nil), (a.button, .allowCalendar)] }
                        for (i, part) in parts.enumerated() {
                            XCTAssertTrue(CGRect(origin: .zero, size: l.size).contains(part.0))
                            XCTAssertEqual(l.target(at: CGPoint(x: part.0.midX, y: part.0.midY), scroll: 0), part.1)
                            for other in parts[(i + 1)...] { XCTAssertFalse(part.0.intersects(other.0)) }
                        }
                    }
                }
            }
        }
    }

    func testButtonsOfACard() {
        let l = Layout(.init(windows: 2), side: .bottom, room: CGSize(width: 1400, height: 800))
        let card = l.cards.cards[1].offsetBy(dx: l.windows.minX, dy: l.windows.minY)
        func at(_ r: CGRect) -> CGPoint { CGPoint(x: card.minX + r.midX, y: card.minY + r.midY) }
        let green = at(l.cards.frame(of: .resize)), half = at(l.cards.frame(of: .rightHalf))
        XCTAssertEqual(l.target(at: green, scroll: 0) { _ in [.resize] }, .button(1, .resize))
        XCTAssertEqual(l.target(at: green, scroll: 0), .window(1))              // not shown
        XCTAssertEqual(l.target(at: half, scroll: 0, strip: 1), .snap(1, .rightHalf))
        XCTAssertEqual(l.target(at: half, scroll: 0, strip: 0), .window(1))     // open on the other card
    }

    func testWindowsStackBesideADockAtTheSide() {
        let room = CGSize(width: 1400, height: 800)
        XCTAssertEqual(Layout(.init(windows: 4), side: .left, room: room).cards.rows.count, 4)
        XCTAssertEqual(Layout(.init(windows: 4), side: .bottom, room: room).cards.rows.count, 1)
        XCTAssertLessThan(Layout(.init(windows: 20), side: .left, room: room).cards.rows.count, 20)
    }
}

final class DayTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testGoingFromDayToDay() {
        var p = DayPager()
        let now = date(2026, 12, 31, 15)
        XCTAssertEqual(p.interval(now: now, calendar: calendar), DateInterval(start: date(2026, 12, 31), end: date(2027, 1, 1)))
        XCTAssertEqual(p.title(now: now, calendar: calendar), "Today")
        p.next()
        XCTAssertFalse(p.isToday)
        XCTAssertEqual(p.interval(now: now, calendar: calendar).start, date(2027, 1, 1))
        XCTAssertEqual(p.title(now: now, calendar: calendar), "Tomorrow")
        p.next()
        XCTAssertTrue(p.title(now: now, calendar: calendar, locale: Locale(identifier: "en_US")).contains("2027"))
        p.today(); p.previous()
        XCTAssertEqual(p.title(now: now, calendar: calendar), "Yesterday")
        p.previous()
        XCTAssertEqual(p.interval(now: now, calendar: calendar).start, date(2026, 12, 29))
        XCTAssertFalse(p.title(now: now, calendar: calendar, locale: Locale(identifier: "en_US")).contains("2026"))
        p.today()
        XCTAssertTrue(p.isToday)
    }

    func testDaysOfOtherLengths() {
        // Clocks change on 28 March and 31 October 2027 in Berlin.
        let p = DayPager()
        XCTAssertEqual(p.interval(now: date(2027, 3, 28, 12), calendar: calendar).duration, 23 * 3600)
        XCTAssertEqual(p.interval(now: date(2027, 10, 31, 12), calendar: calendar).duration, 25 * 3600)
    }

    func testRowsAndMore() {
        XCTAssertEqual([0, 5, 6, 7, 20].map { EventList.shown(of: $0).events }, [0, 5, 6, 5, 5])
        XCTAssertEqual([0, 5, 6, 7, 20].map { EventList.shown(of: $0).more }, [0, 0, 0, 2, 15])
    }

    func testTimesOnTheDayShown() {
        let day = DateInterval(start: date(2026, 5, 4), end: date(2026, 5, 5))
        func time(_ a: Date, _ b: Date, _ all: Bool = false) -> EventList.Time { EventList.time(start: a, end: b, isAllDay: all, on: day) }
        XCTAssertEqual(time(date(2026, 5, 4, 9), date(2026, 5, 4, 10)), .from(date(2026, 5, 4, 9)))
        XCTAssertEqual(time(date(2026, 5, 3, 22), date(2026, 5, 4, 1)), .until(date(2026, 5, 4, 1)))
        XCTAssertEqual(time(date(2026, 5, 3, 22), date(2026, 5, 6, 1)), .allDay)
        XCTAssertEqual(time(date(2026, 5, 4), date(2026, 5, 5), true), .allDay)
        XCTAssertEqual(time(date(2026, 5, 4, 23), date(2026, 5, 5, 2)), .from(date(2026, 5, 4, 23)))
    }
}

final class PictureTests: XCTestCase {
    private func flat(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) -> [UInt8] {
        Array(repeating: [r, g, b, a], count: PictureCheck.sampleWidth * PictureCheck.sampleHeight).flatMap { $0 }
    }

    func testBlankPicturesAreRejected() {
        for blank in [flat(0, 0, 0), flat(128, 128, 128), flat(255, 255, 255), flat(0, 0, 0, 0)] {
            XCTAssertFalse(PictureCheck.isReal(rgba: blank, width: 800, height: 500))
        }
        XCTAssertFalse(PictureCheck.isReal(rgba: [], width: 800, height: 500))
    }

    func testRealPicturesPassUnlessTiny() {
        var page = flat(255, 255, 255)   // an empty page under a light title bar
        for pixel in 0..<PictureCheck.sampleWidth * 2 { for c in 0..<3 { page[pixel * 4 + c] = 236 } }
        XCTAssertTrue(PictureCheck.isReal(rgba: page, width: 800, height: 500))
        XCTAssertFalse(PictureCheck.isReal(rgba: page, width: 20, height: 12))
    }

    func testMostlyClearIsRejected() {
        var frame = flat(0, 0, 0, 0)
        for pixel in 0..<100 { frame[pixel * 4] = 200; frame[pixel * 4 + 3] = 255 }
        XCTAssertFalse(PictureCheck.isReal(rgba: frame, width: 800, height: 500))
    }
}

final class PresenceTests: XCTestCase {
    func testClosedWindowGoesAway() {
        var p = Presence(listedAt: 100)
        XCTAssertFalse(p.missing(at: 101, lastSpaceChange: nil))
        XCTAssertFalse(p.missing(at: 102, lastSpaceChange: 50))
        // A Space change much later must not bring it back.
        XCTAssertFalse(p.missing(at: 200, lastSpaceChange: 199))
    }

    func testWindowOnAnotherSpaceStays() {
        var p = Presence(listedAt: 100)
        XCTAssertTrue(p.missing(at: 110, lastSpaceChange: 109))
        XCTAssertTrue(p.missing(at: 300, lastSpaceChange: 290))
    }

    func testWindowFoundOnAnotherSpaceStays() {
        var p = Presence(foundAwayAt: 100)
        XCTAssertTrue(p.missing(at: 101, lastSpaceChange: nil))
        XCTAssertTrue(p.missing(at: 500, lastSpaceChange: 300))
    }

    func testLateSpaceNotice() {
        var p = Presence(listedAt: 100)
        XCTAssertFalse(p.missing(at: 101, lastSpaceChange: nil))
        XCTAssertTrue(p.missing(at: 102, lastSpaceChange: 101.6))
    }
}

final class AwayTests: XCTestCase {
    func testSearchIsRepeatedOnlyLaterOrAfterASpaceChange() {
        var s = AwaySearch()
        XCTAssertTrue(s.isDue(1, now: 100, lastSpaceChange: nil))
        XCTAssertFalse(s.wasSearched(1))
        s.mark([1], at: 100)
        XCTAssertTrue(s.wasSearched(1))
        XCTAssertFalse(s.isDue(1, now: 101, lastSpaceChange: nil))
        XCTAssertFalse(s.isDue(1, now: 101, lastSpaceChange: 99))
        XCTAssertTrue(s.isDue(1, now: 102, lastSpaceChange: 101))
        XCTAssertTrue(s.isDue(1, now: 130, lastSpaceChange: nil))
        s.keep(only: [2])
        XCTAssertFalse(s.wasSearched(1))
    }

    func testTokenLayout() {
        XCTAssertEqual(Array(RemoteToken.data(pid: 0x0102, number: 0x0304)),
                       [2, 1, 0, 0, 0, 0, 0, 0, 0x6f, 0x63, 0x6f, 0x63, 4, 3, 0, 0, 0, 0, 0, 0])
    }

    func testAppsWithoutWindows() {
        XCTAssertEqual(WindowlessApps.pids(running: [4, 3, 2, 1], withWindows: [3], unsure: [1]), [4, 2])
    }

    func testAppCardsAreNeverTheFirstChoice() {
        // One window and any number of app cards: only the window counts.
        XCTAssertEqual(RecentOrder.startIndex(count: 1, firstIsInUse: true, backwards: false), 0)
        XCTAssertEqual(RecentOrder.startIndex(count: 1, firstIsInUse: true, backwards: true), 0)
    }
}

final class CardLabelTests: XCTestCase {
    func testTrailingAppNameIsDropped() {
        for title in ["Inbox - Mail", "Inbox – Mail", "Inbox — Mail", "Inbox - MAIL", " Inbox - Mail "] {
            XCTAssertEqual(CardLabels.windowTitle(title, app: "Mail"), "Inbox")
        }
        XCTAssertEqual(CardLabels.windowTitle("a - b - Mail", app: "Mail"), "a - b")
    }

    func testOtherTitlesStay() {
        for title in ["Inbox", "Mail - Inbox", "Inbox-Mail", "Inbox - Mailbox", "Mail rules"] {
            XCTAssertEqual(CardLabels.windowTitle(title, app: "Mail"), title)
        }
        XCTAssertEqual(CardLabels.windowTitle("Notes - ", app: ""), "Notes -")
    }

    func testNeverEmpty() {
        for title in ["", "  ", "Mail", "mail", " - Mail", "Mail - Mail"] {
            XCTAssertEqual(CardLabels.windowTitle(title, app: "Mail"), "Window")
        }
        XCTAssertEqual(CardLabels.windowTitle("", app: ""), "Window")
    }

    func testPositionsFollowTheOrderShown() {
        let p = CardLabels.positions([(id: 30, pid: 1), (id: 10, pid: 1), (id: 20, pid: 1), (id: 5, pid: 2)])
        XCTAssertEqual(p[30], .init(number: 1, count: 3))
        XCTAssertEqual(p[10], .init(number: 2, count: 3))
        XCTAssertEqual(p[20], .init(number: 3, count: 3))
        XCTAssertNil(p[5])
    }
}

final class WindowButtonTests: XCTestCase {
    func testButtonsAreInsideThePictureBigEnoughAndApart() {
        for (shortest, header, inset) in [(CGFloat(96), CGFloat(48), CGFloat(8)), (72, 26, 6)] {
            var m = CardLayout.Metrics(maxWidth: 700, maxHeight: 300)   // the smallest cards there are
            m.shortest = shortest; m.headerHeight = header; m.inset = inset
            let l = CardLayout(groups: [40], metrics: m)
            XCTAssertEqual(l.previewSize.height, shortest)
            let frames = WindowButton.allCases.map { l.frame(of: $0) } + Snap.allCases.map { l.frame(of: $0) }
            for (i, f) in frames.enumerated() {
                XCTAssertTrue(l.previewFrame.contains(f))
                XCTAssertGreaterThanOrEqual(min(f.width, f.height), 20)
                for g in frames[(i + 1)...] { XCTAssertFalse(f.insetBy(dx: 0.1, dy: 0.1).intersects(g)) }
            }
            // From the green button straight down is the strip.
            let green = l.frame(of: .resize), at = CGPoint(x: green.midX, y: green.maxY + 0.5)
            XCTAssertTrue(Snap.allCases.contains { l.frame(of: $0).contains(at) })
        }
    }

    func testWhichButtonsAreShown() {
        func shown(_ window: Bool = true, elsewhere: Bool = false, minimized: Bool = false, hidden: Bool = false) -> Set<WindowButton> {
            WindowButton.shown(hasWindow: window, isElsewhere: elsewhere, isMinimized: minimized, isHidden: hidden)
        }
        XCTAssertEqual(shown(), [.close, .minimize, .resize])
        XCTAssertEqual(shown(minimized: true), [.close, .minimize])
        XCTAssertEqual(shown(hidden: true), [.close])
        XCTAssertEqual(shown(false), [.close])
        XCTAssertEqual(shown(false, elsewhere: true), [])
    }

    func testKeys() {
        var k = KeyLogic()
        XCTAssertFalse(k.handle(KeyInput(.down, KeyCode.f, .option)).swallow)
        _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
        XCTAssertEqual(k.handle(KeyInput(.down, KeyCode.f, .option)).action, .resizeWindow)
        XCTAssertNil(k.handle(KeyInput(.down, KeyCode.f, .option, isRepeat: true)).action)
        XCTAssertTrue(k.isActive)
    }
}

final class SnapTests: XCTestCase {
    private let area = CGRect(x: -1601, y: 25, width: 1601, height: 875)
    private let start = CGRect(x: -1200, y: 100, width: 700, height: 500)

    private func moved(_ snap: Snap, _ from: CGRect, _ memory: SnapPlan.Memory?) -> (CGRect, SnapPlan.Memory?) {
        let p = SnapPlan(snap, current: from, area: area, memory: memory)
        return (p.frame, p.original.map { .init(original: $0, applied: p.frame, snap: snap) })
    }

    func testFillAndBack() {
        let (full, memory) = moved(.fill, start, nil)
        XCTAssertEqual(full, area)
        let (back, none) = moved(.fill, full.offsetBy(dx: 1, dy: 1), memory)   // apps round a little
        XCTAssertEqual(back, start)
        XCTAssertNil(none)
    }

    func testHalvesThenFillStillRemembersTheStart() {
        let (left, a) = moved(.leftHalf, start, nil)
        let (right, b) = moved(.rightHalf, left, a)
        XCTAssertEqual(left.minX, area.minX); XCTAssertEqual(right.maxX, area.maxX)
        XCTAssertFalse(left.intersects(right))
        let (full, c) = moved(.fill, right, b)
        XCTAssertEqual(full, area)
        XCTAssertEqual(moved(.fill, full, c).0, start)
    }

    func testAWindowTheUserMovedStartsOver() {
        let (_, memory) = moved(.fill, start, nil)
        let other = CGRect(x: -900, y: 200, width: 400, height: 300)
        let (full, again) = moved(.fill, other, memory)
        XCTAssertEqual(full, area)
        XCTAssertEqual(again?.original, other)
    }

    func testMinimumSizesStayOnTheScreen() {
        XCTAssertEqual(SnapPlan.settle(CGSize(width: 1000, height: 875), for: .rightHalf, in: area).x, area.maxX - 1000)
        XCTAssertEqual(SnapPlan.settle(CGSize(width: 1000, height: 875), for: .leftHalf, in: area).x, area.minX)
        XCTAssertEqual(SnapPlan.settle(CGSize(width: 2000, height: 900), for: .rightHalf, in: area).x, area.minX)
    }

    func testScreen() {
        let screens = [CGRect(x: 0, y: 0, width: 1470, height: 956), CGRect(x: -1600, y: 0, width: 1600, height: 900)]
        XCTAssertEqual(SnapPlan.screen(of: CGRect(x: -300, y: 10, width: 400, height: 300), among: screens), 1)
        XCTAssertEqual(SnapPlan.screen(of: CGRect(x: -100, y: 10, width: 400, height: 300), among: screens), 0)
        XCTAssertNil(SnapPlan.screen(of: start, among: []))
    }
}

final class CloseTests: XCTestCase {
    private func plan(window: Bool = true, others: Int = 0, uncertain: Bool = false, protected: Bool = false,
                      _ choice: LastWindowChoice = .quit) -> ClosePlan {
        ClosePlan.make(.init(hasWindow: window, others: others, isUncertain: uncertain, isProtected: protected), choice: choice)
    }

    func testOnlyTheLastWindowQuits() {
        XCTAssertEqual(plan(), .quit)
        XCTAssertEqual(plan(.forceQuit), .forceQuit)
        XCTAssertEqual(plan(.closeOnly), .closeWindow)
        for choice in LastWindowChoice.allCases {
            XCTAssertEqual(plan(others: 1, choice), .closeWindow)
            XCTAssertEqual(plan(others: 1, uncertain: true, choice), .closeWindow)
            XCTAssertEqual(plan(uncertain: true, choice), choice == .closeOnly ? .closeWindow : .closeThenLook)
            XCTAssertEqual(plan(uncertain: true, protected: true, choice), .closeWindow)
            XCTAssertEqual(plan(protected: true, choice), .closeWindow)
        }
    }

    func testAppsWithoutAWindow() {
        XCTAssertEqual(plan(window: false), .quit)
        XCTAssertEqual(plan(window: false, .forceQuit), .forceQuit)
        XCTAssertEqual(plan(window: false, .closeOnly), .quit)
        XCTAssertEqual(plan(window: false, uncertain: true, .forceQuit), .nothing)
        XCTAssertEqual(plan(window: false, protected: true, .forceQuit), .nothing)
    }

    func testSystemAppsAreProtected() {
        func protected(_ id: String?, _ path: String?) -> Bool { ClosePlan.isProtected(bundleID: id, path: path, own: "com.tabomac.app") }
        XCTAssertTrue(protected("com.apple.finder", "/System/Library/CoreServices/Finder.app"))
        XCTAssertTrue(protected("com.apple.dock", nil))
        XCTAssertTrue(protected("com.tabomac.app", "/Applications/TaboMac.app"))
        XCTAssertTrue(protected("com.apple.anything", "/System/Library/CoreServices/Something.app"))
        XCTAssertFalse(protected("com.apple.Notes", "/System/Applications/Notes.app"))
        XCTAssertFalse(protected(nil, "/Users/me/tool"))
    }

    private func run(_ looks: [(TimeInterval, QuitWatch.Look)]) -> [QuitWatch.Step] {
        var w = QuitWatch(at: 0)
        return looks.map { w.next($0.1, at: $0.0) }
    }

    func testAnAppThatQuits() {
        XCTAssertEqual(run([(0.2, .init(isWindowOpen: true)), (0.4, .init()), (0.6, .init()), (0.8, .init(isRunning: false))]),
                       [.wait, .quit, .wait, .done])
    }

    func testAnAppThatIgnoresQuitIsForcedAfterAWhile() {
        XCTAssertEqual(run([(0.2, .init()), (4.1, .init()), (4.3, .init())]), [.quit, .wait, .force])
    }

    func testADialogIsAlwaysLeftToTheUser() {
        XCTAssertEqual(run([(0.2, .init(isWindowOpen: true, hasDialog: true))]), [.showUser])
        XCTAssertEqual(run([(0.2, .init()), (0.5, .init(hasDialog: true))]), [.quit, .showUser])
        XCTAssertEqual(run([(0.2, .init()), (9, .init(hasDialog: true, isFrozen: true))]), [.quit, .showUser])
    }

    func testWhateverMayBeAskingIsNotForced() {
        XCTAssertEqual(run([(1, .init(isWindowOpen: true)), (1.6, .init(isWindowOpen: true)), (6, .init(isWindowOpen: true))]),
                       [.wait, .quit, .showUser])
        XCTAssertEqual(run([(0.2, .init()), (5, .init(hasOthers: true))]), [.quit, .showUser])
        XCTAssertEqual(run([(0.2, .init()), (5, .init(isWindowOpen: true, isFrozen: true))]), [.quit, .force])
    }

    func testAWindowThatTakesThePlaceKeepsTheApp() {
        XCTAssertEqual(run([(0.2, .init(hasOthers: true)), (4.1, .init(hasOthers: true))]), [.wait, .done])
    }

    func testPartsOfTheClosedWindowMayTakeAMoment() {
        XCTAssertEqual(run([(0.2, .init(hasOthers: true)), (1, .init(hasOthers: true)), (1.2, .init())]), [.wait, .wait, .quit])
    }

    private func unsure(_ looks: [(TimeInterval, QuitWatch.Look)]) -> [QuitWatch.Step] {
        var w = QuitWatch(at: 0, wasUncertain: true)
        return looks.map { w.next($0.1, at: $0.0) }
    }

    func testAnUncertainCloseQuitsOnlyWhenNothingIsLeftForAWhile() {
        XCTAssertEqual(unsure([(0.2, .init()), (0.4, .init()), (0.6, .init())]), [.wait, .wait, .quit])
        XCTAssertEqual(unsure([(0.2, .init()), (0.4, .init(hasOthers: true)), (0.6, .init()), (0.8, .init()), (1, .init())]),
                       [.wait, .wait, .wait, .wait, .quit])
        XCTAssertEqual(unsure([(1, .init(hasOthers: true)), (4.1, .init(hasOthers: true))]), [.wait, .done])
        XCTAssertEqual(unsure([(2, .init(isWindowOpen: true)), (4.1, .init(isWindowOpen: true))]), [.wait, .done])
        XCTAssertEqual(unsure([(2, .init(isFrozen: true)), (4.1, .init(isFrozen: true))]), [.wait, .done])
        XCTAssertEqual(unsure([(0.2, .init(hasDialog: true))]), [.showUser])
    }
}

final class BroughtBackTests: XCTestCase {
    func testAWindowBroughtBackOnAnotherSpaceIsNotClosed() {
        var p = Presence(listedAt: 10)
        p.broughtBack(isOnCurrentSpace: false)
        XCTAssertTrue(p.missing(at: 11, lastSpaceChange: nil))
        XCTAssertTrue(p.missing(at: 60, lastSpaceChange: nil))
    }

    func testOneOnThisSpaceThatIsMissingWasClosed() {
        var p = Presence(listedAt: 10)
        p.broughtBack(isOnCurrentSpace: true)
        XCTAssertFalse(p.missing(at: 11, lastSpaceChange: nil))
    }
}

final class SetupTests: XCTestCase {
    func testPlaces() {
        func place(_ path: String) -> LaunchPlace { LaunchPlace(path: path, home: "/Users/me") }
        XCTAssertEqual(place("/Applications/TaboMac.app"), .applications)
        XCTAssertEqual(place("/Users/me/Applications/TaboMac.app"), .applications)
        XCTAssertEqual(place("/Volumes/TaboMac/TaboMac.app"), .temporary)
        XCTAssertEqual(place("/private/var/folders/ab/T/AppTranslocation/1-2/d/TaboMac.app"), .temporary)
        XCTAssertEqual(place("/Users/me/Downloads/TaboMac.app"), .temporary)
        XCTAssertEqual(place("/Users/me/Code/TaboMac/build/TaboMac.app"), .other)
        XCTAssertEqual(place("/Users/other/Applications/TaboMac.app"), .other)
        // Dragged into Applications, the installer is still the installer.
        XCTAssertEqual(place("/Applications/Install TaboMac.app"), .temporary)
        XCTAssertEqual(place("/Users/me/Desktop/Install TaboMac.app"), .temporary)
        XCTAssertEqual(place("/Users/me/Install stuff/TaboMac.app"), .other)
    }

    func testSetupStepsGoBackOnlyBeforeInstalling() {
        XCTAssertEqual(SetupStep.allCases.map(\.title), ["Introduction", "Location & Options", "Installation", "Summary"])
        for step in SetupStep.allCases {
            for target in SetupStep.allCases {
                XCTAssertEqual(step.canJump(to: target), step == .options && target == .welcome)
            }
        }
    }

    func testSetupProgress() {
        XCTAssertEqual(SetupProgress.of([]), 0)
        XCTAssertEqual(SetupProgress.of([.running, .pending]), 0.25)
        XCTAssertEqual(SetupProgress.of([.done, .failed]), 0.5)
        XCTAssertEqual(SetupProgress.of([.done, .done]), 1)
    }

    func testOnlyTheDiskTheInstallerIsOnIsEjected() {
        XCTAssertEqual(InstallDisk.path(of: "/Volumes/TaboMac 1/Install TaboMac.app"), "/Volumes/TaboMac 1")
        XCTAssertNil(InstallDisk.path(of: "/Volumes/Backup/Apps/Install TaboMac.app"))     // not at the top: another kind of disk
        XCTAssertNil(InstallDisk.path(of: "/Users/me/Downloads/Install TaboMac.app"))
        XCTAssertNil(InstallDisk.path(of: "/Volumes/TaboMac"))
    }

    func testPlans() {
        func plan(_ v: String, _ b: String, over: (String, String)?) -> InstallPlan {
            InstallPlan(own: .init(version: v, build: b), installed: over.map { .init(version: $0.0, build: $0.1) })
        }
        XCTAssertEqual(plan("1.1.0", "10", over: nil), .install)
        XCTAssertEqual(plan("1.1.0", "10", over: ("1.1.0", "9")), .update)       // 10 is more than 9
        XCTAssertEqual(plan("1.1.0", "10", over: ("1.0.0", "6")), .update)
        XCTAssertEqual(plan("1.1.0", "10", over: ("1.1.0", "10")), .reinstall)
        XCTAssertEqual(plan("1.1.0", "10", over: ("1.1.0", "11")), .goBack)
        // Only the build counts, whatever the version is called.
        XCTAssertEqual(plan("1.9.0", "30", over: ("1.10.0", "2")), .update)
        for old in [("1.0.0", "6"), ("1.1.0", "14"), ("1.1.1", "15")] {
            XCTAssertEqual(plan("1.0.0", "16", over: old), .update)
            XCTAssertEqual(plan(old.0, old.1, over: ("1.0.0", "16")), .goBack)
        }
        XCTAssertEqual(plan("1.0.1", "17", over: ("1.0.0", "16")), .update)
    }

    func testOpeningAtLoginIsTurnedOnOnceAndOnlyFromApplications() {
        XCTAssertTrue(StartAtLogin.shouldTurnOn(wasDone: false, place: .applications, status: .off))
        XCTAssertFalse(StartAtLogin.shouldTurnOn(wasDone: true, place: .applications, status: .off))
        XCTAssertFalse(StartAtLogin.shouldTurnOn(wasDone: false, place: .applications, status: .on))
        XCTAssertFalse(StartAtLogin.shouldTurnOn(wasDone: false, place: .applications, status: .needsApproval))
        XCTAssertFalse(StartAtLogin.shouldTurnOn(wasDone: false, place: .temporary, status: .off))
        XCTAssertFalse(StartAtLogin.shouldTurnOn(wasDone: false, place: .other, status: .off))
    }
}

final class LeftoverTests: XCTestCase {
    func testTheBarOfAFullScreenWindow() {
        let window = CGRect(x: 0, y: 148, width: 1470, height: 808)          // measured in Brave
        XCTAssertTrue(FullScreenBar.isBar(CGRect(x: 0, y: 33, width: 1470, height: 151), of: window))
        XCTAssertFalse(FullScreenBar.isBar(CGRect(x: 0, y: 33, width: 735, height: 151), of: window))
        XCTAssertFalse(FullScreenBar.isBar(CGRect(x: 0, y: 33, width: 1470, height: 900), of: window))
        XCTAssertFalse(FullScreenBar.isBar(CGRect(x: 0, y: 500, width: 1470, height: 151), of: window))
        // The other half of a split view is a real window.
        let half = CGRect(x: 0, y: 33, width: 730, height: 923)
        XCTAssertFalse(FullScreenBar.isBar(CGRect(x: 740, y: 33, width: 730, height: 923), of: half))
        XCTAssertFalse(FullScreenBar.isBar(half, of: half))
    }

    func testLeftoversAreRememberedOnlyAfterAWhile() {
        var l = Leftovers<Int>()
        l.sawUndrawn(1, at: 10)
        XCTAssertFalse(l.contains(1))
        l.sawUndrawn(1, at: 12.5)
        XCTAssertTrue(l.contains(1))
        l.sawOpen(1)
        XCTAssertFalse(l.contains(1))
        l.sawUndrawn(1, at: 20)
        XCTAssertFalse(l.contains(1))
        l.sawUndrawn(2, at: 20); l.sawUndrawn(2, at: 23)
        l.keep(only: [1])
        XCTAssertFalse(l.contains(2))
    }
}

final class ClosingCardsTests: XCTestCase {
    func testAClosedCardLeavesAtOnceAndBringsNoEmptyOne() {
        var c = ClosingCards()
        c.begin(5, pid: 9, app: true)
        XCTAssertTrue(c.hides(5, pid: 9, isWindow: true))
        XCTAssertTrue(c.hides(-9, pid: 9, isWindow: false))
        XCTAssertFalse(c.hides(6, pid: 9, isWindow: true))          // another window of the app
        XCTAssertFalse(c.hides(-8, pid: 8, isWindow: false))
        c.scanned(cards: [5], running: [9], at: 100)                 // still going on
        XCTAssertTrue(c.hides(5, pid: 9, isWindow: true))
        c.scanned(cards: [], running: [8], at: 101)                  // it quit
        XCTAssertFalse(c.hides(-9, pid: 9, isWindow: false))
    }

    func testOnlyTheWindowLeavesIfTheAppIsNotToQuit() {
        var c = ClosingCards()
        c.begin(5, pid: 9, app: false)
        XCTAssertTrue(c.hides(5, pid: 9, isWindow: true))
        XCTAssertFalse(c.hides(-9, pid: 9, isWindow: false))
    }

    func testAWindowThatStaysComesBack() {
        var c = ClosingCards()
        c.begin(5, pid: 9, app: true)
        c.end(5, pid: 9, worked: false, at: 1)
        XCTAssertFalse(c.hides(5, pid: 9, isWindow: true))
        XCTAssertFalse(c.hides(-9, pid: 9, isWindow: false))
    }

    func testAListThatLagsBehindDoesNotBringItBack() {
        var c = ClosingCards()
        c.begin(5, pid: 9, app: true)
        c.end(5, pid: 9, worked: true, at: 10)
        c.scanned(cards: [5], running: [9], at: 11)
        XCTAssertTrue(c.hides(5, pid: 9, isWindow: true))
        c.scanned(cards: [5], running: [9], at: 11.6)                // listed after all this time: real
        XCTAssertFalse(c.hides(5, pid: 9, isWindow: true))
        XCTAssertFalse(c.hides(-9, pid: 9, isWindow: false))
    }

    func testAClosedWindowIsForgottenOnceItLeavesTheList() {
        var c = ClosingCards()
        c.begin(5, pid: 9, app: true)
        c.end(5, pid: 9, worked: true, at: 10)
        c.scanned(cards: [], running: [9], at: 10.5)                 // the id of a window can come back
        XCTAssertFalse(c.hides(5, pid: 9, isWindow: true))
        XCTAssertTrue(c.hides(-9, pid: 9, isWindow: false))
    }

    func testTheNewerCopyStays() {
        let old = AppVersion(version: "1.1.0", build: "9"), new = AppVersion(version: "1.1.0", build: "12")
        for later in [true, false] {
            XCTAssertEqual(CopyPlan(own: new, other: old, ownIsLater: later), .keepOwn)
            XCTAssertEqual(CopyPlan(own: old, other: new, ownIsLater: later), .keepOther)
        }
        let first = AppVersion(version: "1.0.0", build: "16"), test = AppVersion(version: "1.1.1", build: "15")
        XCTAssertEqual(CopyPlan(own: first, other: test, ownIsLater: false), .keepOwn)
        XCTAssertEqual(CopyPlan(own: test, other: first, ownIsLater: true), .keepOther)
        XCTAssertEqual(CopyPlan(own: new, other: new, ownIsLater: true), .keepOwn)
        XCTAssertEqual(CopyPlan(own: new, other: new, ownIsLater: false), .keepOther)
    }

    func testTitlesFromOtherAppsAreCut() {
        XCTAssertEqual(Limits.text("Inbox"), "Inbox")
        XCTAssertEqual(Limits.text("a\nb\r\nc\u{2028}d"), "a b c d")
        XCTAssertEqual(Limits.text(String(repeating: "👩‍👩‍👧", count: 100_000)).count, Limits.longestText)
    }

    func testPictureSizesStayUsable() {
        XCTAssertEqual(Limits.picture(of: CGSize(width: 1600, height: 1000), height: 500)?.width, 800)
        XCTAssertEqual(Limits.picture(of: CGSize(width: 1600, height: 1000), height: 500)?.height, 500)
        XCTAssertEqual(Limits.picture(of: CGSize(width: 1e300, height: 2), height: 500)?.width, 4096)
        XCTAssertEqual(Limits.picture(of: CGSize(width: 2, height: 1e300), height: 500)?.width, 1)
        for bad in [CGSize.zero, CGSize(width: -5, height: 10), CGSize(width: CGFloat.nan, height: 10), CGSize(width: 10, height: CGFloat.infinity)] {
            XCTAssertTrue(Limits.picture(of: bad, height: 500) == nil)
        }
    }

    func testFindsNewerReleases() {
        func release(_ tag: String, _ body: String, link: String = "https://github.com/App4Arc/TaboMac/releases/download/v1.0.0/TaboMac.dmg") -> Release? {
            let json: [String: Any] = ["tag_name": tag, "body": body, "assets": [["name": "TaboMac.dmg", "browser_download_url": link]]]
            return Release(json: try! JSONSerialization.data(withJSONObject: json), repository: "App4Arc/TaboMac", file: "TaboMac.dmg")
        }
        // The same version, published again.
        XCTAssertEqual(release("v1.0.0", "New.\r\n\r\nBuild 17")?.isNewer(thanVersion: "1.0.0", build: "16"), true)
        XCTAssertEqual(release("v1.0.0", "Build 17")?.isNewer(thanVersion: "1.0.0", build: "17"), false)
        XCTAssertEqual(release("v1.0.0", "Build 9")?.isNewer(thanVersion: "1.0.0", build: "17"), false)
        // Without a build, the version counts.
        XCTAssertEqual(release("v1.0.10", "Building 5")?.isNewer(thanVersion: "1.0.9", build: "17"), true)
        XCTAssertEqual(release("v1.0.0", "")?.isNewer(thanVersion: "1.0.0", build: "1"), false)
        // Never anything from elsewhere.
        XCTAssertNil(release("v1.0.1", "", link: "https://example.com/TaboMac.dmg"))
        XCTAssertNil(release("v1.0.1", "", link: "https://github.com/App4Arc/TaboMac.evil/releases/download/v1/TaboMac.dmg"))
        XCTAssertNil(release("latest", "Build 99"))
        XCTAssertNil(Release(json: Data("<html>".utf8), repository: "App4Arc/TaboMac", file: "TaboMac.dmg"))
    }
}
