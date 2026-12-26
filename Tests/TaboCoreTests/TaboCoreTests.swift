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

    func testKeyAboveTabStepsThroughWindowsOnlyWhileOpen() {
        for key in [KeyCode.grave, KeyCode.section] {
            for mods in [.command, .option] as [Modifiers] {
                var k = KeyLogic(triggers: [.option, .command])
                XCTAssertFalse(k.handle(KeyInput(.down, key, mods)).swallow)
                XCTAssertFalse(k.handle(KeyInput(.up, key, mods)).swallow)
                _ = k.handle(KeyInput(.down, KeyCode.tab, mods))
                let r = k.handle(KeyInput(.down, key, mods))
                XCTAssertEqual(r.action, .stepWindow(backwards: false)); XCTAssertTrue(r.swallow)
                XCTAssertEqual(k.handle(KeyInput(.down, key, mods.union(.shift))).action, .stepWindow(backwards: true))
            }
        }
    }

    func testNumbersPickOnlyWhileOpen() {
        XCTAssertEqual(KeyCode.digits.count, 18)
        for (key, number) in KeyCode.digits {
            var k = KeyLogic()
            XCTAssertFalse(k.handle(KeyInput(.down, key, .option)).swallow)
            _ = k.handle(KeyInput(.down, KeyCode.tab, .option))
            let r = k.handle(KeyInput(.down, key, .option))
            XCTAssertEqual(r.action, .pickWindow(number)); XCTAssertTrue(r.swallow)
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

    func testCardsStayInsideAndNeverOverlap() {
        for n in 1...60 {
            let aspects = (0..<n).map { CGFloat([1.6, 0.5, 1.0, 3.5, 1.33, 0][$0 % 6]) }
            let l = CardLayout(groups: aspects.map { [$0] }, metrics: m)
            XCTAssertEqual(l.cards.count, n)
            XCTAssertEqual(l.rows.flatMap { Array($0) }, Array(0..<n))
            XCTAssertLessThanOrEqual(l.size.width, m.maxWidth)
            XCTAssertLessThanOrEqual(l.size.height, m.maxHeight)
            let bounds = CGRect(x: 0, y: 0, width: l.size.width, height: l.contentHeight)
            for (i, f) in l.cards.map(\.frame).enumerated() {
                XCTAssertTrue(bounds.contains(f))
                for g in l.cards[(i + 1)...].map(\.frame) { XCTAssertFalse(f.intersects(g)) }
                let s = l.scroll(toShow: i, from: 0)
                XCTAssertGreaterThanOrEqual(f.minY, s)
                XCTAssertLessThanOrEqual(f.maxY, s + l.size.height)
            }
        }
    }

    func testFewWindowsUseBigPreviewsAndManyShrink() {
        XCTAssertEqual(CardLayout(groups: [[1.6], [1.6]], metrics: m).previewHeight, m.tallest)
        XCTAssertLessThan(CardLayout(groups: Array(repeating: [1.6], count: 20), metrics: m).previewHeight, m.tallest)
    }

    func testArrows() {
        let l = CardLayout(groups: Array(repeating: [1.6], count: 7), metrics: m)
        XCTAssertGreaterThan(l.rows.count, 1)
        XCTAssertEqual(l.neighbor(of: 6, .right), 0)
        XCTAssertEqual(l.neighbor(of: 0, .left), 6)
        let below = l.neighbor(of: 0, .down)
        XCTAssertTrue(l.rows[1].contains(below))
        XCTAssertTrue(l.rows[0].contains(l.neighbor(of: below, .up)))
        XCTAssertEqual(CardLayout().neighbor(of: 0, .down), 0)
    }
}

final class GroupTests: XCTestCase {
    let m = CardLayout.Metrics(maxWidth: 1300, maxHeight: 720)

    func testLastUsedWindowLeadsItsApp() {
        let recent = [(1, "Safari"), (2, "Mail"), (3, "Safari"), (4, "Notes"), (5, "Mail"), (6, "Safari")]
        XCTAssertEqual(AppGroups.arrange(recent, by: \.1).map { $0.map(\.0) }, [[1, 3, 6], [2, 5], [4]])
    }

    func testSelectionAfterAWindowCloses() {
        func after(_ new: [(Int, String)], selected: Int) -> Int {
            let old = [(1, "A"), (2, "A"), (3, "A"), (4, "B")]
            return AppGroups.selection(after: old.map { (id: $0.0, app: $0.1) }, selected: selected,
                                       in: new.map { (id: $0.0, app: $0.1) })
        }
        XCTAssertEqual(after([(2, "A"), (3, "A"), (4, "B")], selected: 0), 0)   // the next one is promoted
        XCTAssertEqual(after([(1, "A"), (2, "A"), (4, "B")], selected: 2), 1)   // stays with the app
        XCTAssertEqual(after([(2, "A"), (3, "A"), (4, "B")], selected: 3), 2)   // same window, new place
        XCTAssertEqual(after([(4, "B")], selected: 1), 0)
        XCTAssertEqual(after([], selected: 1), 0)
    }

    func testCellsPerCard() {
        let l = CardLayout(groups: [1, 2, 4, 7, 8, 12].map { Array(repeating: 1.6, count: $0) },
                           metrics: .init(maxWidth: 3000, maxHeight: 2000))
        XCTAssertEqual(l.cards.map(\.cells.count), [0, 1, 3, 6, 6, 6])
        XCTAssertEqual((0..<6).map { l.tiles(in: $0).count }, [0, 1, 3, 6, 5, 5])
        XCTAssertEqual((0..<6).map { l.more(in: $0)?.count ?? 0 }, [0, 0, 0, 0, 2, 6])
        // Every card is as tall as one with a single window.
        XCTAssertEqual(Set(l.cards.map(\.frame.height)).count, 1)
    }

    func testEverythingFitsAndIsClickedWhereItIsDrawn() {
        for width in [CGFloat(700), 1300] {
            for n in 1...40 {
                let sizes = [n, 1, n % 5 + 1, 2, n % 9 + 1]
                let l = CardLayout(groups: sizes.map { Array(repeating: [1.6, 0.5, 3][$0 % 3], count: $0) },
                                   metrics: .init(maxWidth: width, maxHeight: 720))
                XCTAssertEqual(l.cards.flatMap { Array($0.windows) }, Array(0..<sizes.reduce(0, +)))
                XCTAssertLessThanOrEqual(l.size.width, width)
                for (i, c) in l.cards.enumerated() {
                    let places = [c.large] + c.cells
                    for (j, p) in places.enumerated() {
                        XCTAssertTrue(c.frame.contains(p))
                        for q in places[(j + 1)...] { XCTAssertFalse(p.intersects(q)) }
                        if j > 0 { XCTAssertGreaterThan(c.large.width * c.large.height, 2 * p.width * p.height) }
                    }
                    // Going through the windows shows each one, on its own spot.
                    var first = 0
                    for w in Array(c.windows) + c.windows.reversed() {
                        first = l.slide(toShow: w, in: i, from: first)
                        let isLarge = w == c.windows.lowerBound
                        let spot = isLarge ? c.large : l.tiles(in: i, first: first).first { $0.window == w }?.frame
                        XCTAssertNotNil(spot)
                        guard let spot else { continue }
                        let hit = l.hit(at: CGPoint(x: spot.midX, y: spot.midY), selected: 0, first: { _ in first })
                        XCTAssertEqual(hit, .window(w))
                        guard let close = l.closeButton(of: w, first: { _ in first }) else { XCTAssertTrue(false); continue }
                        XCTAssertTrue(c.frame.contains(close))
                        XCTAssertEqual(l.hit(at: CGPoint(x: close.midX, y: close.midY), selected: w, first: { _ in first }), .window(w))
                    }
                    if let more = l.more(in: i) {
                        let hit = l.hit(at: CGPoint(x: more.frame.midX, y: more.frame.midY), selected: 0, first: { _ in 0 })
                        XCTAssertEqual(hit, .more(card: i))
                        // Clicking "+3" again and again reaches every window.
                        var seen = Set(l.tiles(in: i).map(\.window)), at = 0
                        for _ in c.windows {
                            at = l.slide(toShow: l.nextHidden(in: i, first: at), in: i, from: at)
                            seen.formUnion(l.tiles(in: i, first: at).map(\.window))
                        }
                        XCTAssertEqual(seen.count, c.windows.count - 1)
                    }
                }
            }
        }
    }

    func testHeaderKeepsTheSelection() {
        let l = CardLayout(groups: [[1.6, 1.6, 1.6], [1.6]], metrics: m)
        let header = CGPoint(x: l.cards[0].frame.midX, y: l.cards[0].frame.minY + 10)
        XCTAssertEqual(l.hit(at: header, selected: 2, first: { _ in 0 }), .window(2))
        XCTAssertEqual(l.hit(at: header, selected: 3, first: { _ in 0 }), .window(0))
        XCTAssertNil(l.hit(at: .zero, selected: 0, first: { _ in 0 }))
    }

    func testDownGoesThroughTheAppThenToTheNextRow() {
        // Two rows: a card with three windows, then others.
        let l = CardLayout(groups: [[1.6, 1.6, 1.6]] + Array(repeating: [1.6], count: 5), metrics: m)
        XCTAssertGreaterThan(l.rows.count, 1)
        XCTAssertEqual(l.window(from: 0, .down), 1)
        XCTAssertEqual(l.window(from: 1, .down), 2)
        let below = l.window(from: 2, .down)
        XCTAssertTrue(l.rows[1].contains(l.card(ofWindow: below) ?? 0))
        XCTAssertEqual(l.window(from: 2, .up), 1)
        XCTAssertEqual(l.window(from: 2, .right), 3)
        // One row: stays on the last window.
        let one = CardLayout(groups: [[1.6, 1.6], [1.6]], metrics: m)
        XCTAssertEqual(one.window(from: 1, .down), 1)
        XCTAssertEqual(one.window(from: 0, .up), 0)
    }

    func testNumbersInACard() {
        let l = CardLayout(groups: [[1.6], [1.6, 1.6, 1.6]], metrics: m)
        XCTAssertEqual((1...3).map { l.window(number: $0, in: 1) }, [1, 2, 3])
        XCTAssertNil(l.window(number: 4, in: 1))
        XCTAssertNil(l.window(number: 0, in: 1))
        XCTAssertNil(l.window(number: 2, in: 0))
    }

    func testFooterIsNeverACardAndHidesNone() {
        for n in 1...40 {
            var m = m
            m.footer = 28
            let l = CardLayout(groups: Array(repeating: [1.6, 1.6], count: n), metrics: m)
            XCTAssertLessThanOrEqual(l.size.height, m.maxHeight)
            XCTAssertEqual(l.viewport, l.size.height - 28)
            XCTAssertNil(l.contentPoint(CGPoint(x: 50, y: l.viewport + 1), scroll: 0))
            XCTAssertEqual(l.contentPoint(CGPoint(x: 50, y: 30), scroll: 12), CGPoint(x: 50, y: 42))
            for (i, c) in l.cards.enumerated() {
                let s = l.scroll(toShow: i, from: 0)
                XCTAssertGreaterThanOrEqual(c.frame.minY, s)
                XCTAssertLessThanOrEqual(c.frame.maxY, s + l.viewport)
            }
        }
    }

    func testStepInsideACardGoesRound() {
        let l = CardLayout(groups: [[1.6], [1.6, 1.6, 1.6]], metrics: m)
        XCTAssertEqual([1, 2, 3].map { l.sibling(of: $0, backwards: false) }, [2, 3, 1])
        XCTAssertEqual([1, 2, 3].map { l.sibling(of: $0, backwards: true) }, [3, 1, 2])
        XCTAssertEqual(l.sibling(of: 0, backwards: false), 0)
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

    func testPositionsFollowWindowIdNotListOrder() {
        let p = CardLabels.positions([(id: 30, pid: 1), (id: 5, pid: 2), (id: 10, pid: 1), (id: 20, pid: 1)])
        XCTAssertEqual(p[10], .init(number: 1, count: 3))
        XCTAssertEqual(p[20], .init(number: 2, count: 3))
        XCTAssertEqual(p[30], .init(number: 3, count: 3))
        XCTAssertNil(p[5])
    }
}
