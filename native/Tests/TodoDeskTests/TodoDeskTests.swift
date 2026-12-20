import XCTest
@testable import TodoDesk

final class TodoDeskTests: XCTestCase {
    func testDragMovesTheWindowByThePointerOffset() {
        let visible = NSRect(x: 0, y: 0, width: 1470, height: 872)
        let size = NSSize(width: 336, height: 468)
        let anchor = NSPoint(x: 1000, y: 300)
        let origin = PanelDragView.origin(
            anchor: anchor,
            dragStart: NSPoint(x: 1100, y: 320),
            mouseLocation: NSPoint(x: 900, y: 200),
            windowSize: size,
            visible: visible
        )
        XCTAssertEqual(origin.x, 800, accuracy: 0.5)
        XCTAssertEqual(origin.y, 180, accuracy: 0.5)
    }

    func testDragKeepsTheWindowOnScreen() {
        let visible = NSRect(x: 0, y: 51, width: 1470, height: 872)
        let size = NSSize(width: 336, height: 468)
        let origin = PanelDragView.origin(
            anchor: NSPoint(x: 1000, y: 300),
            dragStart: NSPoint(x: 1000, y: 300),
            mouseLocation: NSPoint(x: 5000, y: 5000),
            windowSize: size,
            visible: visible
        )
        XCTAssertEqual(origin.x, visible.maxX - size.width, accuracy: 0.5)
        XCTAssertEqual(origin.y, visible.maxY - size.height, accuracy: 0.5)
    }

    func testDragCrossesOntoAnotherScreen() {
        let main = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let builtIn = NSRect(x: -1512, y: -80, width: 1512, height: 982)
        let size = NSSize(width: 336, height: 468)
        let origin = PanelDragView.origin(
            anchor: NSPoint(x: 24, y: 400),
            dragStart: NSPoint(x: 80, y: 700),
            mouseLocation: NSPoint(x: -220, y: 600),
            windowSize: size,
            visible: main,
            screens: [main, builtIn]
        )
        XCTAssertEqual(origin.x, -276, accuracy: 0.5)
        XCTAssertEqual(origin.y, 300, accuracy: 0.5)
    }

    func testDragLandsOnTheScreenUnderThePointer() {
        let main = NSRect(x: 0, y: 80, width: 1728, height: 1000)
        let builtIn = NSRect(x: -1512, y: -982, width: 1512, height: 982)
        let size = NSSize(width: 336, height: 468)
        let origin = PanelDragView.origin(
            anchor: NSPoint(x: 40, y: 80),
            dragStart: NSPoint(x: 100, y: 200),
            mouseLocation: NSPoint(x: -400, y: -20),
            windowSize: size,
            visible: main,
            screens: [main, builtIn]
        )
        XCTAssertEqual(origin.x, -460, accuracy: 0.5)
        XCTAssertEqual(origin.y, builtIn.maxY - size.height, accuracy: 0.5)
    }

    @MainActor
    func testDesktopLevelSitsUnderNormalWindowsOnEveryDisplay() {
        let level = DesktopPanelController.desktopLevel.rawValue
        let normal = Int(CGWindowLevelForKey(.normalWindow))
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        XCTAssertEqual(level, normal - 1)
        XCTAssertGreaterThan(level, icons)
        let behavior = DesktopPanelController.desktopBehavior
        XCTAssertTrue(behavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(behavior.contains(.stationary))
        XCTAssertFalse(behavior.contains(.fullScreenAuxiliary))
        XCTAssertFalse(behavior.contains(.canJoinAllApplications))
        XCTAssertFalse(DesktopPanelController.floatingBehavior.contains(.fullScreenAuxiliary))
    }

    func testFullScreenOnAnotherDisplayLeavesThePanelAlone() {
        let main = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let builtIn = NSRect(x: -1512, y: -982, width: 1512, height: 982)
        let fullscreen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        XCTAssertTrue(PanelVisibility.covers(screen: main, window: fullscreen, primaryHeight: main.height))
        XCTAssertFalse(PanelVisibility.covers(screen: builtIn, window: fullscreen, primaryHeight: main.height))
    }

    func testFullScreenOnThePanelDisplayCoversIt() {
        let main = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let builtIn = NSRect(x: -1512, y: -982, width: 1512, height: 982)
        let fullscreen = NSRect(x: builtIn.minX, y: main.height - builtIn.minY - builtIn.height, width: builtIn.width, height: builtIn.height)
        XCTAssertTrue(PanelVisibility.covers(screen: builtIn, window: fullscreen, primaryHeight: main.height))
        XCTAssertFalse(PanelVisibility.covers(screen: main, window: fullscreen, primaryHeight: main.height))
    }

    func testADesktopSizedWindowDoesNotCountAsFullScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let bounds: [String: Any] = ["X": 0.0, "Y": 0.0, "Width": 1728.0, "Height": 1117.0]
        let desktop: [String: Any] = [kCGWindowLayer as String: -2147483623, kCGWindowBounds as String: bounds]
        let app: [String: Any] = [kCGWindowLayer as String: 0, kCGWindowBounds as String: bounds]
        XCTAssertFalse(PanelVisibility.screenIsCovered(screen: screen, windows: [desktop], primaryHeight: screen.height))
        XCTAssertTrue(PanelVisibility.screenIsCovered(screen: screen, windows: [app], primaryHeight: screen.height))
    }

    func testTheDockScreenSizedWindowDoesNotCountAsFullScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1470, height: 956)
        let bounds: [String: Any] = ["X": 0.0, "Y": 0.0, "Width": 1470.0, "Height": 956.0]
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        let dock: [String: Any] = [kCGWindowLayer as String: dockLevel, kCGWindowBounds as String: bounds]
        let invisible: [String: Any] = [
            kCGWindowLayer as String: 0,
            kCGWindowAlpha as String: 0.0,
            kCGWindowBounds as String: bounds
        ]
        XCTAssertFalse(PanelVisibility.screenIsCovered(screen: screen, windows: [dock, invisible], primaryHeight: screen.height))
    }

    func testResizeFollowsThePointerAndKeepsTheOrder() {
        let size = PanelResizeView.size(
            from: NSSize(width: 336, height: 468),
            dragStart: NSPoint(x: 500, y: 400),
            mouseLocation: NSPoint(x: 560, y: 440),
            minimum: NSSize(width: 280, height: 300),
            maximum: NSSize(width: 720, height: 1100)
        )
        XCTAssertEqual(size.width, 396, accuracy: 0.5)
        XCTAssertEqual(size.height, 508, accuracy: 0.5)
    }

    func testResizeStaysInsideTheLimits() {
        let tooSmall = PanelResizeView.size(
            from: NSSize(width: 336, height: 468),
            dragStart: NSPoint(x: 500, y: 400),
            mouseLocation: NSPoint(x: 100, y: 100),
            minimum: NSSize(width: 280, height: 300),
            maximum: NSSize(width: 720, height: 1100)
        )
        XCTAssertEqual(tooSmall.width, 280)
        XCTAssertEqual(tooSmall.height, 300)

        let tooBig = PanelResizeView.size(
            from: NSSize(width: 336, height: 468),
            dragStart: NSPoint(x: 500, y: 400),
            mouseLocation: NSPoint(x: 5000, y: 5000),
            minimum: NSSize(width: 280, height: 300),
            maximum: NSSize(width: 720, height: 1100)
        )
        XCTAssertEqual(tooBig.width, 720)
        XCTAssertEqual(tooBig.height, 1100)
    }

    func testDueInfoCountsTheDaysFromToday() {
        let calendar = BoardLogic.calendar
        let today = calendar.startOfDay(for: Date())
        let target = calendar.date(byAdding: .day, value: 3, to: today)!
        let info = BoardLogic.dueInfo(BoardLogic.ymd(target))
        XCTAssertNotNil(info)
        XCTAssertEqual(info?.days, 3)
        XCTAssertFalse(info?.isOverdue ?? true)
    }

    func testDueInfoReadsAnOverdueDate() {
        let calendar = BoardLogic.calendar
        let past = calendar.date(byAdding: .day, value: -5, to: Date())!
        let info = BoardLogic.dueInfo(BoardLogic.ymd(past))
        XCTAssertEqual(info?.days, -5)
        XCTAssertEqual(info?.isOverdue, true)
    }

    func testRepeatLabelFollowsTheBoardRules() {
        let everyDay = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        XCTAssertEqual(BoardLogic.repeatLabel(everyDay), "每天")
        let workdays = BoardRepeat(days: [1, 2, 3, 4, 5], time: "09:00")
        XCTAssertEqual(BoardLogic.repeatLabel(workdays), "工作日 09:00")
        let weekend = BoardRepeat(days: [0, 6], time: nil)
        XCTAssertEqual(BoardLogic.repeatLabel(weekend), "周末")
    }

    func testRecentModeKeepsOnlyTheLastFewDays() {
        var theme = BoardTheme()
        theme.closedMode = "recent"
        theme.recentDays = 3
        let now = Date()

        var fresh = BoardItem(id: "a", group: "g", title: "刚做完", status: "done")
        fresh.doneAt = now.iso8601
        var old = BoardItem(id: "b", group: "g", title: "很久前", status: "done")
        let oldDate = BoardLogic.calendar.date(byAdding: .day, value: -10, to: now)!
        old.doneAt = oldDate.iso8601

        let visible = BoardLogic.visibleClosed([fresh, old], theme: theme, now: now)
        XCTAssertEqual(visible.map(\.id), ["a"])
    }

    func testClosedModeNoneHidesEverything() {
        var theme = BoardTheme()
        theme.closedMode = "none"
        let item = BoardItem(id: "a", group: "g", title: "做完", status: "done")
        XCTAssertTrue(BoardLogic.visibleClosed([item], theme: theme).isEmpty)
    }

    func testClosedModeAllKeepsDroppedItemsToo() {
        var theme = BoardTheme()
        theme.closedMode = "all"
        let done = BoardItem(id: "a", group: "g", title: "做完", status: "done")
        let dropped = BoardItem(id: "b", group: "g", title: "不做", status: "dropped")
        XCTAssertEqual(BoardLogic.visibleClosed([done, dropped], theme: theme).count, 2)
    }

    func testLongNotesAreKeptOutOfTheCard() {
        XCTAssertFalse(BoardLogic.isDocNote("一句话的备注"))
        XCTAssertFalse(BoardLogic.isDocNote("普通的备注，第二行也是"))
        XCTAssertTrue(BoardLogic.isDocNote("| 列 | 表 |"))
        XCTAssertTrue(BoardLogic.isDocNote("- 第一条\n- 第二条"))
        XCTAssertTrue(BoardLogic.isDocNote("# 标题"))
        XCTAssertTrue(BoardLogic.isDocNote(String(repeating: "长", count: 201)))
    }

    func testAccentColorReadsTheHslTheBoardStores() {
        XCTAssertNotNil(BoardTheme.parseHSL("hsl(200 29% 45%)"))
        XCTAssertNotNil(BoardTheme.parseHSL("hsl(200, 29%, 45%)"))
        XCTAssertNil(BoardTheme.parseHSL("red"))
    }

    func testALightDoingPillDoesNotUseWhiteText() {
        XCTAssertEqual(BoardTheme.lightness("hsl(0 0% 98%)") ?? 0, 0.98, accuracy: 0.001)
        XCTAssertEqual(BoardTheme.lightness("hsl(200 29% 45%)") ?? 0, 0.45, accuracy: 0.001)
        var plain = BoardTheme()
        XCTAssertTrue(plain.accent.isEmpty)
        var light = BoardTheme()
        light.accent = "hsl(0 0% 92%)"
        XCTAssertGreaterThan(BoardTheme.lightness(light.accent) ?? 0, 0.62)
    }

    func testMotionIsSkippedWhenReducedMotionIsOn() {
        XCTAssertNil(BoardMotion.animation(reduced: true, duration: 0.16))
        XCTAssertNotNil(BoardMotion.animation(reduced: false, duration: 0.2))
    }

    func testALineIsDrawnOnlyWhenAnOpenItemIsClosed() {
        XCTAssertTrue(BoardLogic.shouldStrike(from: "todo", to: "done"))
        XCTAssertTrue(BoardLogic.shouldStrike(from: "doing", to: "dropped"))
        XCTAssertTrue(BoardLogic.shouldStrike(from: "agent", to: "done"))
        XCTAssertTrue(BoardLogic.shouldStrike(from: "waiting", to: "done"))
        XCTAssertFalse(BoardLogic.shouldStrike(from: "todo", to: "todo"), "a check-in does not change the status")
        XCTAssertFalse(BoardLogic.shouldStrike(from: "doing", to: "agent"))
        XCTAssertFalse(BoardLogic.shouldStrike(from: "done", to: "todo"))
        XCTAssertFalse(BoardLogic.shouldStrike(from: "done", to: "dropped"))
    }

    func testAJustFinishedItemStaysOnTheCardUntilTheLineIsDone() {
        var theme = BoardTheme()
        theme.closedMode = "none"
        let open = BoardItem(id: "a", group: "g", title: "还在", status: "todo", order: 1)
        let done = BoardItem(id: "b", group: "g", title: "刚做完", status: "done", order: 2)
        let board = Board(rev: 1, sections: [], groups: [], items: [open, done], places: [])
        XCTAssertEqual(BoardLogic.cardItems(in: board, group: "g", theme: theme).map(\.id), ["a"])
        XCTAssertEqual(BoardLogic.cardItems(in: board, group: "g", theme: theme, hold: ["b"]).map(\.id), ["a", "b"])
    }

    func testAJustFinishedItemIsNotListedTwice() throws {
        var theme = BoardTheme()
        theme.closedMode = "all"
        var open = BoardItem(id: "a", group: "g", title: "还在", status: "todo")
        open.project = "顶会投稿"
        var done = BoardItem(id: "b", group: "g", title: "刚做完", status: "done")
        done.project = "顶会投稿"
        done.doneAt = Date().iso8601
        var older = BoardItem(id: "c", group: "g", title: "更早", status: "done")
        older.project = "顶会投稿"
        older.doneAt = Date(timeIntervalSinceNow: -86_400 * 3).iso8601
        let shown = BoardLogic.projectItems([open, done, older], theme: theme, hold: ["b"])
        let doneIndex = try XCTUnwrap(shown.firstIndex { $0.id == "b" })
        let olderIndex = try XCTUnwrap(shown.firstIndex { $0.id == "c" })
        XCTAssertEqual(shown.map(\.id).filter { $0 == "b" }.count, 1)
        XCTAssertLessThan(doneIndex, olderIndex)
        let board = Board(rev: 1, sections: [], groups: [], items: [done], places: [])
        XCTAssertEqual(BoardLogic.recentDone(board, span: 7).days.first?.items.map(\.id), ["b"])
        XCTAssertTrue(BoardLogic.recentDone(board, span: 7, except: ["b"]).days.isEmpty)
    }

    func testANewItemOnTheTodayListGoesOnTheTodayCard() {
        let board = Board(
            rev: 1,
            sections: [
                BoardSection(id: "s-month", title: "本月", order: 1),
                BoardSection(id: "s-today", title: "今天", order: 2),
                BoardSection(id: "s-old", title: "今天的旧账", hidden: true, order: 0),
            ],
            groups: [
                BoardGroup(id: "g-month", section: "s-month", title: "本月", plain: true, order: 1),
                BoardGroup(id: "g-today", section: "s-today", title: "今天", plain: true, order: 1),
                BoardGroup(id: "g-work", section: "s-month", title: "Alma 接入", order: 2),
                BoardGroup(id: "g-old", section: "s-old", title: "今天的旧账", plain: true, order: 1),
            ],
            items: [],
            places: []
        )
        XCTAssertEqual(BoardLogic.defaultAddGroup(in: board, preferToday: true), "g-today")
        XCTAssertEqual(BoardLogic.defaultAddGroup(in: board, preferToday: false), "g-month")
        XCTAssertEqual(
            BoardLogic.cardChoices(in: board).map(\.title),
            ["本月", "本月 · Alma 接入", "今天"]
        )
    }

    func testANewItemInAProjectGoesOnTheCardThatChangedLast() {
        let board = Board(
            rev: 1,
            sections: [BoardSection(id: "s", title: "科研", order: 1)],
            groups: [
                BoardGroup(id: "g-paper", section: "s", title: "投稿", order: 1),
                BoardGroup(id: "g-code", section: "s", title: "实验", order: 2),
            ],
            items: [],
            places: []
        )
        var older = BoardItem(id: "a", group: "g-paper", title: "旧", status: "todo")
        older.updatedAt = "2026-01-01T00:00:00.000Z"
        var newer = BoardItem(id: "b", group: "g-code", title: "新", status: "todo")
        newer.updatedAt = "2026-02-01T00:00:00.000Z"
        var missing = BoardItem(id: "c", group: "gone", title: "没了", status: "todo")
        missing.updatedAt = "2026-03-01T00:00:00.000Z"
        XCTAssertEqual(BoardLogic.recentGroup(among: [older, newer, missing], in: board), "g-code")
        XCTAssertEqual(BoardLogic.recentGroup(among: [], in: board), "g-paper")
    }

    func testTheHeaderPictureStaysWhileItIsStillInView() {
        let page = CGSize(width: 900, height: 700)
        let visible = CGRect(x: 34, y: 120, width: 832, height: 220)
        XCTAssertTrue(HeroVisibility.visible(visible, in: page))
        let partlyOut = CGRect(x: 34, y: -80, width: 832, height: 220)
        XCTAssertTrue(HeroVisibility.visible(partlyOut, in: page))
        let gone = CGRect(x: 34, y: -400, width: 832, height: 220)
        XCTAssertFalse(HeroVisibility.visible(gone, in: page))
        XCTAssertTrue(HeroVisibility.visible(visible, in: .zero))
    }



    func testStatusNamesMatchTheWebPage() {
        XCTAssertEqual(BoardLogic.statusLabel("todo"), "还没做")
        XCTAssertEqual(BoardLogic.statusLabel("doing"), "我在做")
        XCTAssertEqual(BoardLogic.statusLabel("agent"), "Agent 在做")
        XCTAssertEqual(BoardLogic.statusLabel("waiting"), "等别人")
        XCTAssertEqual(BoardLogic.statusLabel("done"), "做完了")
        XCTAssertEqual(BoardLogic.statusLabel("dropped"), "不做了")
        XCTAssertEqual(BoardLogic.shortLabel("doing"), "在做")
        XCTAssertEqual(BoardLogic.shortLabel("done"), "完成")
    }

    func testStatusOrderIsTheWebPagesOrder() {
        XCTAssertEqual(
            BoardLogic.statusOrder,
            ["todo", "doing", "agent", "waiting", "done", "dropped"]
        )
    }

    func testOpenItemsAreTheFourTheWebPageCounts() {
        XCTAssertEqual(BoardLogic.openStatuses, ["todo", "doing", "agent", "waiting"])
    }

    func testARecurringItemHasNoDoneStatusInTheMenu() {
        let plain = BoardItem(id: "a", group: "g", title: "普通", status: "todo")
        XCTAssertTrue(StatusMenuRules.statuses(for: plain).contains("done"))

        var recurring = BoardItem(id: "b", group: "g", title: "每天", status: "todo")
        recurring.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        XCTAssertFalse(StatusMenuRules.statuses(for: recurring).contains("done"))
        XCTAssertEqual(StatusMenuRules.statuses(for: recurring).count, 5)
    }

    func testCheckInOnlyForRecurringItemsThatAreDueToday() {
        let plain = BoardItem(id: "a", group: "g", title: "普通", status: "todo")
        XCTAssertFalse(StatusMenuRules.canCheckIn(plain))

        var recurring = BoardItem(id: "b", group: "g", title: "每天", status: "todo")
        recurring.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        XCTAssertTrue(StatusMenuRules.canCheckIn(recurring))
        XCTAssertEqual(StatusMenuRules.checkInLabel(recurring), "今天做完了")

        // Done for today: the line takes the check-in back.
        recurring.doneDates = [BoardLogic.ymd(Date())]
        XCTAssertEqual(StatusMenuRules.checkInLabel(recurring), "取消今天的打卡")

        // A closed item is not open, so there is nothing to check in.
        recurring.status = "done"
        XCTAssertFalse(StatusMenuRules.canCheckIn(recurring))
    }

    func testAgentWaitingAndDroppedAskBeforeChanging() {
        XCTAssertTrue(StatusMenuRules.asksBeforeChanging(to: "agent"))
        XCTAssertTrue(StatusMenuRules.asksBeforeChanging(to: "waiting"))
        XCTAssertTrue(StatusMenuRules.asksBeforeChanging(to: "dropped"))
        XCTAssertFalse(StatusMenuRules.asksBeforeChanging(to: "todo"))
        XCTAssertFalse(StatusMenuRules.asksBeforeChanging(to: "doing"))
        XCTAssertFalse(StatusMenuRules.asksBeforeChanging(to: "done"))
    }

    func testTheMenuOffersDueRepeatAndEditLikeTheWebPage() {
        let plain = BoardItem(id: "a", group: "g", title: "普通", status: "todo")
        XCTAssertTrue(StatusMenuRules.showsDue(plain))
        XCTAssertEqual(StatusMenuRules.dueLabel(plain), "设截止日期")
        XCTAssertEqual(StatusMenuRules.repeatLabel(plain), "设为重复")

        var dated = plain
        dated.due = "2026-12-13"
        XCTAssertEqual(StatusMenuRules.dueLabel(dated), "改截止日期")

        var recurring = plain
        recurring.repeatRule = BoardRepeat(days: [1, 2, 3, 4, 5], time: "09:00")
        XCTAssertFalse(StatusMenuRules.showsDue(recurring))
        XCTAssertEqual(StatusMenuRules.repeatLabel(recurring), "改重复")
    }

    func testTheMenuStaysInsideTheWindow() {
        let bounds = CGSize(width: 800, height: 500)
        let menu = CGSize(width: 300, height: 360)
        let below = MenuPlacement.origin(
            anchor: CGRect(x: 40, y: 80, width: 86, height: 26),
            menu: menu,
            bounds: bounds
        )
        XCTAssertEqual(below.x, 40, accuracy: 0.5)
        XCTAssertEqual(below.y, 112, accuracy: 0.5)

        let flipped = MenuPlacement.origin(
            anchor: CGRect(x: 40, y: 420, width: 86, height: 26),
            menu: menu,
            bounds: bounds
        )
        XCTAssertEqual(flipped.y, 54, accuracy: 0.5)

        let shifted = MenuPlacement.origin(
            anchor: CGRect(x: 700, y: 80, width: 86, height: 26),
            menu: menu,
            bounds: bounds
        )
        XCTAssertEqual(shifted.x, 492, accuracy: 0.5)

        let fallback = MenuPlacement.origin(anchor: .zero, menu: menu, bounds: bounds)
        XCTAssertGreaterThan(fallback.x, 0)
        XCTAssertGreaterThan(fallback.y, 0)
        XCTAssertLessThan(fallback.x + menu.width, bounds.width)
        XCTAssertLessThan(fallback.y + menu.height, bounds.height)
    }

    func testAnchorKeysKeepThePillAndTheAgentCardApart() {
        XCTAssertNotEqual(
            PillAnchorKey.key(.boardPill, "a"),
            PillAnchorKey.key(.boardAgent, "a")
        )
    }

    @MainActor
    func testPressingTodaySwitchesBetweenToDoAndDone() {
        let state = AppState()
        XCTAssertEqual(state.filter, .today)
        XCTAssertEqual(state.todayView, .open)
        state.pressToday()
        XCTAssertEqual(state.todayView, .done)
        state.pressToday()
        XCTAssertEqual(state.todayView, .open)
        state.pressAll()
        XCTAssertEqual(state.filter, .all)
        state.pressToday()
        XCTAssertEqual(state.filter, .today)
        XCTAssertEqual(state.todayView, .open)
    }

    func testFinishedTodayKeepsDoneItemsAndCheckIns() {
        var done = BoardItem(id: "a", group: "g", title: "刚做完", status: "done")
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        done.doneAt = formatter.string(from: Date())
        var old = BoardItem(id: "b", group: "g", title: "上周做完", status: "done")
        old.doneAt = "2020-01-01T00:00:00Z"
        var checked = BoardItem(id: "c", group: "g", title: "每天", status: "todo")
        checked.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        checked.doneDates = [BoardLogic.ymd(Date())]
        let board = Board(rev: 1, sections: [], groups: [], items: [done, old, checked], places: nil, theme: nil)
        let titles = BoardLogic.finishedToday(board).map(\.title)
        XCTAssertTrue(titles.contains("刚做完"))
        XCTAssertTrue(titles.contains("每天"))
        XCTAssertFalse(titles.contains("上周做完"))
    }

    func testTodayIncludesScheduledUncheckedCheckIns() {
        let now = Date()
        let today = BoardLogic.jscalendarWeekday(now)
        let otherDay = (today + 1) % 7
        let section = BoardSection(id: "s", title: "今天", order: 0)
        let group = BoardGroup(id: "g", section: "s", title: "今天", order: 0)
        var habit = BoardItem(id: "h", group: "g", title: "锻炼", status: "todo")
        habit.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        habit.createdAt = "2020-01-01T00:00:00Z"
        var doingHabit = BoardItem(id: "b", group: "g", title: "练贝斯", status: "doing")
        doingHabit.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        var checked = BoardItem(id: "c", group: "g", title: "已打卡", status: "todo")
        checked.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        checked.doneDates = [BoardLogic.ymd(now)]
        var checkedDoing = BoardItem(id: "cd", group: "g", title: "已打卡但在做", status: "doing")
        checkedDoing.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        checkedDoing.doneDates = [BoardLogic.ymd(now)]
        var offToday = BoardItem(id: "o", group: "g", title: "今天不打卡", status: "doing")
        offToday.repeatRule = BoardRepeat(days: [otherDay], time: nil)
        var due = BoardItem(id: "d", group: "g", title: "写报告", status: "todo")
        due.due = BoardLogic.ymd(now)
        let doing = BoardItem(id: "w", group: "g", title: "在做", status: "doing")
        let parked = BoardItem(id: "p", group: "g", title: "顺手", status: "todo")
        let board = Board(
            rev: 1,
            sections: [section],
            groups: [group],
            items: [habit, doingHabit, checked, checkedDoing, offToday, due, doing, parked],
            places: []
        )
        let titles = BoardLogic.todayItems(board, now: now).map(\.title)
        XCTAssertTrue(titles.contains("锻炼"))
        XCTAssertTrue(titles.contains("练贝斯"))
        XCTAssertFalse(titles.contains("已打卡"))
        XCTAssertFalse(titles.contains("已打卡但在做"), "a checked-in repeat item must not fall through to the other rules")
        XCTAssertFalse(titles.contains("今天不打卡"), "a repeat item not scheduled today must stay out")
        XCTAssertTrue(titles.contains("写报告"))
        XCTAssertTrue(titles.contains("在做"))
        XCTAssertTrue(titles.contains("顺手"))
        let finished = BoardLogic.finishedToday(board, now: now).map(\.title)
        XCTAssertTrue(finished.contains("已打卡"))
        XCTAssertTrue(finished.contains("已打卡但在做"))
    }

    func testAMissedDayStaysMissed() {
        var item = BoardItem(id: "a", group: "g", title: "每天", status: "todo")
        item.repeatRule = BoardRepeat(days: [0, 1, 2, 3, 4, 5, 6], time: nil)
        item.createdAt = "2020-01-01T00:00:00Z"
        let yesterday = BoardLogic.calendar.date(byAdding: .day, value: -1, to: Date())!
        XCTAssertEqual(BoardLogic.dayState(item, on: Date()), "today")
        XCTAssertEqual(BoardLogic.dayState(item, on: yesterday), "missed")
        item.doneDates = [BoardLogic.ymd(Date())]
        XCTAssertEqual(BoardLogic.dayState(item, on: Date()), "done")
    }

    func testDueValueMatchesTheWebPicker() {
        XCTAssertEqual(DueCalendar.value(day: "2026-12-13", time: "", aoe: false), "2026-12-13")
        XCTAssertEqual(DueCalendar.value(day: "2026-12-13", time: "9:30", aoe: false), "2026-12-13 09:30")
        XCTAssertEqual(DueCalendar.value(day: "2026-12-13", time: "23:59", aoe: true), "2026-12-13 23:59 AoE")
        XCTAssertEqual(DueCalendar.value(day: "2026-12-13", time: "soon", aoe: false), "2026-12-13")
        XCTAssertEqual(DueCalendar.describe("2026-12-13").hasPrefix("12月13日"), true)
        XCTAssertNil(DueCalendar.parse("待确认"))
    }

    func testAMonthStartsOnMonday() {
        let calendar = BoardLogic.calendar
        let december = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8))!
        let cells = DueCalendar.cells(of: december)
        XCTAssertEqual(calendar.component(.weekday, from: cells[0]), 2)
        XCTAssertEqual(calendar.component(.day, from: cells[0]), 30)
        XCTAssertTrue(cells.count.isMultiple(of: 7))
    }

    func testPlacesComeOutMostRecentlyUsedFirst() {
        var board = Board(rev: 1, sections: [], groups: [], items: [], places: [
            BoardPlace(name: "旧的", lastUsed: "2026-12-01T00:00:00Z", uses: 9, addedAt: nil),
            BoardPlace(name: "新的", lastUsed: "2026-12-10T00:00:00Z", uses: 1, addedAt: nil),
            BoardPlace(name: "air", lastUsed: "2026-12-10T00:00:00Z", uses: 4, addedAt: nil),
        ])
        XCTAssertEqual(BoardLogic.placeOptions(board), ["air", "新的", "旧的"])
        XCTAssertEqual(BoardLogic.placeOptions(board, typed: "的"), ["新的", "旧的"])
        board.places = []
        XCTAssertEqual(BoardLogic.placeOptions(board), [])
    }

    /// A closed NSWindow releases itself by default. The window controller keeps a strong
    /// reference to it, so it must not: otherwise the next menu bar click reads freed memory
    /// and crashes in objc_retain.
    @MainActor
    func testTheWindowIsNotReleasedWhenClosed() {
        let controller = DesktopWindowController()
        let state = AppState()
        controller.configure(state: state)
        controller.show(page: .board)
        let window = controller.windowForTest
        XCTAssertNotNil(window)
        XCTAssertFalse(window?.isReleasedWhenClosed ?? true)
    }

    func testCountModeDecidesWhatTheMenuBarShows() {
        XCTAssertEqual(CountMode.allCases.map(\.rawValue), ["today", "all"])
        XCTAssertEqual(CountMode.today.title, "今天")
        XCTAssertEqual(CountMode.all.title, "全部")
    }

    func testTheBoardViewHasBoardProjectsAndReading() {
        XCTAssertEqual(BoardView.allCases.map(\.title), ["看板", "项目", "阅读"])
    }
}

/// Reading list: the board decodes extras.readingList, clipboard links are picked out, covers resolve on the board.
final class ReadingTests: XCTestCase {
    func testBoardDecodesTheReadingList() throws {
        let json = """
        {"rev":7,"sections":[],"groups":[],"items":[],"extras":{"readingList":[
          {"url":"https://example.com/a","title":"一篇文章","cover":"/covers/abc.jpg",
           "source":"示例站","addedAt":"2026-12-16T00:00:00.000Z","readAt":"2026-12-17T01:02:03.000Z"},
          {"url":"https://example.com/b","title":"还没读","cover":"","source":"示例站",
           "addedAt":"2026-12-16T00:00:00.000Z"}
        ]}}
        """
        let board = try JSONDecoder().decode(Board.self, from: Data(json.utf8))
        let list = try XCTUnwrap(board.extras?.readingList)
        XCTAssertEqual(list.count, 2)
        let entry = list[0]
        XCTAssertEqual(entry.id, "https://example.com/a")
        XCTAssertEqual(entry.title, "一篇文章")
        XCTAssertEqual(entry.cover, "/covers/abc.jpg")
        XCTAssertEqual(entry.source, "示例站")
        XCTAssertEqual(entry.addedAt, "2026-12-16T00:00:00.000Z")
        XCTAssertEqual(entry.readAt, "2026-12-17T01:02:03.000Z")
        XCTAssertTrue(entry.isRead)
        XCTAssertFalse(list[1].isRead)
    }

    func testBoardWithoutReadingListStillDecodes() throws {
        let json = #"{"rev":1,"sections":[],"groups":[],"items":[],"extras":{"yearGoals":["a"]}}"#
        let board = try JSONDecoder().decode(Board.self, from: Data(json.utf8))
        XCTAssertNil(board.extras?.readingList)
    }

    func testClipboardLinkExtraction() {
        XCTAssertEqual(
            ReadingLink.firstHTTPURL(in: "  https://mp.weixin.qq.com/s/abc \n"),
            "https://mp.weixin.qq.com/s/abc"
        )
        XCTAssertEqual(
            ReadingLink.firstHTTPURL(in: "看看这篇 https://example.com/post?a=1 不错"),
            "https://example.com/post?a=1"
        )
        XCTAssertNil(ReadingLink.firstHTTPURL(in: "剪贴板里没有链接"))
        XCTAssertNil(ReadingLink.firstHTTPURL(in: "ftp://example.com/x"))
        XCTAssertNil(ReadingLink.firstHTTPURL(in: "   "))
        XCTAssertEqual(
            ReadingLink.httpURLs(in: "https://example.com/a\nhttps://example.com/b"),
            ["https://example.com/a", "https://example.com/b"]
        )
        XCTAssertEqual(
            ReadingLink.httpURLs(in: "先看 https://example.com/a 再看 http://example.com/b"),
            ["https://example.com/a", "http://example.com/b"]
        )
        XCTAssertTrue(ReadingLink.httpURLs(in: "剪贴板里没有链接").isEmpty)
        XCTAssertTrue(ReadingLink.isHTTP("http://127.0.0.1:4404/covers/a.jpg"))
        XCTAssertFalse(ReadingLink.isHTTP("javascript:alert(1)"))
        XCTAssertFalse(ReadingLink.isHTTP("file:///tmp/a.html"))
    }

    func testCoverPathResolvesAgainstTheBoardAddress() {
        let base = URL(string: "http://127.0.0.1:4404")!
        XCTAssertEqual(
            ReadingLink.coverURL(for: "/covers/abc.jpg", base: base)?.absoluteString,
            "http://127.0.0.1:4404/covers/abc.jpg"
        )
        XCTAssertNil(ReadingLink.coverURL(for: "https://img.example.com/a.jpg", base: base))
        XCTAssertNil(ReadingLink.coverURL(for: "/covers/../secret.jpg", base: base))
        XCTAssertNil(ReadingLink.coverURL(for: "covers/abc.jpg", base: base))
        XCTAssertNil(ReadingLink.coverURL(for: "", base: base))
        XCTAssertNil(ReadingLink.coverURL(for: nil, base: base))
    }

    func testClipboardLinksAreDeduplicatedInOrder() {
        XCTAssertEqual(
            ReadingLink.httpURLs(in: "https://example.com/a https://example.com/b https://example.com/a\nhttps://example.com/c"),
            ["https://example.com/a", "https://example.com/b", "https://example.com/c"]
        )
    }

    func testDisplaySourceFallsBackToHostWithoutWWW() {
        let withSource = ReadingEntry(url: "https://www.example.com/post", title: "一", source: "示例站")
        XCTAssertEqual(ReadingLink.displaySource(for: withSource), "示例站")

        let blankSource = ReadingEntry(url: "https://www.example.com/post", title: "二", source: "  ")
        XCTAssertEqual(ReadingLink.displaySource(for: blankSource), "example.com")

        let noSource = ReadingEntry(url: "https://arxiv.org/abs/2501.00001", title: "三", source: nil)
        XCTAssertEqual(ReadingLink.displaySource(for: noSource), "arxiv.org")
    }

    func testReadingSortAndFilter() {
        let entries = [
            ReadingEntry(url: "https://b.example/1", title: "Beta", source: "Beta"),
            ReadingEntry(url: "https://a.example/2", title: "Alpha", source: "Alpha"),
            ReadingEntry(url: "https://a.example/3", title: "Gamma", source: "Alpha"),
        ]
        XCTAssertEqual(ReadingSort.sorted(entries, by: .newest).map(\.url), ["https://b.example/1", "https://a.example/2", "https://a.example/3"])
        XCTAssertEqual(ReadingSort.sorted(entries, by: .oldest).map(\.url), ["https://a.example/3", "https://a.example/2", "https://b.example/1"])
        XCTAssertEqual(ReadingSort.sorted(entries, by: .source).map(\.url), ["https://a.example/2", "https://a.example/3", "https://b.example/1"])
        XCTAssertEqual(ReadingSort.sorted(entries, by: .title).map(\.url), ["https://a.example/2", "https://b.example/1", "https://a.example/3"])

        XCTAssertEqual(ReadingSort.filtered(entries, query: "alpha").map(\.url), ["https://a.example/2", "https://a.example/3"])
        XCTAssertEqual(ReadingSort.filtered(entries, query: "b.example").map(\.url), ["https://b.example/1"])
        XCTAssertEqual(ReadingSort.filtered(entries, query: "   ").count, 3)
    }
}

private extension Date {
    var iso8601: String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: self)
    }
}

/// The crash in ~/Library/Logs/DiagnosticReports came from a Combine subscription that held the
/// publisher, which held AppState: the delayed callback then read a freed object. The observer
/// list has to break that cycle, and a controller that goes away has to leave nothing behind.
@MainActor
final class ObserverTests: XCTestCase {
    func testObserversRunWhenTheBoardChanges() {
        let state = AppState()
        var count = 0
        let token = state.addBoardObserver { count += 1 }
        state.notifyBoardObserversForTest()
        XCTAssertEqual(count, 1)
        token.cancel()
        state.notifyBoardObserversForTest()
        XCTAssertEqual(count, 1, "a cancelled observer must not run again")
    }

    func testCancelledObserverIsRemovedFromTheList() {
        let state = AppState()
        XCTAssertEqual(state.boardObserverCountForTest, 0)
        let token = state.addBoardObserver {}
        XCTAssertEqual(state.boardObserverCountForTest, 1)
        token.cancel()
        XCTAssertEqual(state.boardObserverCountForTest, 0)
    }
}

/// AppState must not own the controllers: they hold windows whose SwiftUI views hold AppState
/// again, and SwiftUI cannot tear that cycle down (it crashes in objc_retain).
@MainActor
final class OwnershipTests: XCTestCase {
    func testAppStateDoesNotOwnTheControllers() {
        let state = AppState()
        XCTAssertNil(state.windowController)
        XCTAssertNil(state.panelController)
    }

    func testTheControllerDoesNotKeepTheStateAlive() {
        let controller = DesktopWindowController()
        weak var weakState: AppState?
        do {
            let state = AppState()
            weakState = state
            controller.configure(state: state)
            XCTAssertNotNil(weakState)
        }
        // The controller holds the state weakly, so the state is gone once this scope ends.
        XCTAssertNil(weakState)
    }
}

/// The project view: a project is a name on an item, so it holds the items from every card.
final class ProjectTests: XCTestCase {
    private func board() -> Board {
        var paper = BoardItem(id: "p1", group: "g-paper", title: "写方法", status: "todo", priority: "high")
        paper.project = "顶会投稿"
        var code = BoardItem(id: "p2", group: "g-code", title: "清理 checkpoint", status: "doing")
        code.project = "顶会投稿"
        var other = BoardItem(id: "p3", group: "g-read", title: "读一篇", status: "todo")
        other.project = "读论文"
        let none = BoardItem(id: "p4", group: "g-daily", title: "跑步", status: "todo")
        return Board(
            rev: 1,
            sections: [
                BoardSection(id: "s-research", title: "科研", order: 10),
                BoardSection(id: "s-life", title: "生活", order: 20),
            ],
            groups: [
                BoardGroup(id: "g-paper", section: "s-research", title: "投稿：会议论文", order: 10),
                BoardGroup(id: "g-code", section: "s-research", title: "实验与代码", order: 20),
                BoardGroup(id: "g-read", section: "s-research", title: "读论文", order: 30),
                BoardGroup(id: "g-daily", section: "s-life", title: "日常", order: 10),
            ],
            items: [paper, code, other, none],
            places: []
        )
    }

    func testAProjectHoldsTheItemsFromEveryCard() {
        let views = BoardLogic.projectViews(in: board(), theme: BoardTheme())
        XCTAssertEqual(views.map(\.name), ["顶会投稿", "读论文"])
        let paper = views.first { $0.name == "顶会投稿" }
        XCTAssertEqual(paper?.items.map(\.id), ["p1", "p2"], "the unfinished ones come first")
        XCTAssertEqual(paper?.openCount, 2)
    }

    func testTheProjectWithTheMostWorkComesFirst() {
        let views = BoardLogic.projectViews(in: board(), theme: BoardTheme())
        XCTAssertEqual(views.first?.name, "顶会投稿")
    }

    func testProjectNamesAreOfferedWhilePickingOne() {
        let b = board()
        XCTAssertEqual(BoardLogic.projectOptions(in: b), ["顶会投稿", "读论文"])
        XCTAssertEqual(BoardLogic.projectOptions(in: b, typed: "读"), ["读论文"])
        XCTAssertEqual(BoardLogic.projectOptions(in: b, typed: "没有"), [])
    }

    func testACardThatStandsForItsSectionIsCalledByTheSectionName() {
        let b = board()
        XCTAssertEqual(BoardLogic.cardLabel(in: b, group: "g-paper"), "投稿：会议论文")
        XCTAssertEqual(BoardLogic.cardLabel(in: b, group: "g-daily"), "日常")
        XCTAssertNil(BoardLogic.cardLabel(in: b, group: "没有"))
    }

    func testAnItemWithoutAProjectHasNoName() {
        XCTAssertNil(BoardLogic.projectName(BoardItem(id: "a", group: "g", title: "t", status: "todo")))
        XCTAssertNil(BoardLogic.projectName(BoardItem(id: "a", group: "g", title: "t", status: "todo", project: "  ")))
    }
}
