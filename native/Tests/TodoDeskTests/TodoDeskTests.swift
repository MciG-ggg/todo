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
}
