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
