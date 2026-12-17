import AppKit
import XCTest

@testable import TodoDesk

/// Against the running board on 127.0.0.1:4404. Skipped unless TODODESK_LIVE_TEST=1, so ordinary
/// `swift test` stays offline.
@MainActor
final class ReadingLiveTests: XCTestCase {
    private func requireLive() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["TODODESK_LIVE_TEST"] == "1",
            "set TODODESK_LIVE_TEST=1 to run against the board on 127.0.0.1:4404"
        )
    }

    func testLiveReadingListDecodesCoversAndRendersInTheDesktopView() async throws {
        try requireLive()
        _ = NSApplication.shared
        let board = try await TodoAPI.fetch()
        let list = try XCTUnwrap(board.extras?.readingList)
        XCTAssertFalse(list.isEmpty, "board.extras.readingList is empty")
        print("LIVE entries:", list.map { "\($0.title) [\($0.source ?? "")] \($0.cover ?? "")" })

        let state = AppState()
        var entries: [ReadingEntry] = []
        for _ in 0..<60 {
            entries = state.readingList
            if !entries.isEmpty { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(entries.map(\.url), list.filter { !$0.isRead }.map(\.url))

        let entry = try XCTUnwrap(entries.first { $0.cover?.isEmpty == false })
        let coverURL = try XCTUnwrap(ReadingLink.coverURL(for: entry.cover))
        state.readingCovers.load(entry.cover)
        for _ in 0..<60 {
            if state.readingCovers.image(for: entry.cover) != nil { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let image = try XCTUnwrap(state.readingCovers.image(for: entry.cover), "cover not downloaded")
        print("LIVE cover:", coverURL.absoluteString, "size=\(Int(image.size.width))x\(Int(image.size.height))")

        let windowController = DesktopWindowController()
        windowController.configure(state: state)
        state.windowController = windowController
        state.openReading()
        XCTAssertEqual(state.boardView, .reading)
        XCTAssertTrue(windowController.isVisible)
        try await Task.sleep(nanoseconds: 700_000_000)
        let window = try XCTUnwrap(windowController.windowForTest)
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        let rep: NSBitmapImageRep = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)
        let encoded = rep.representation(using: .png, properties: [:])
        let png: Data = try XCTUnwrap(encoded)
        try png.write(to: URL(fileURLWithPath: "/tmp/tododesk-reading.png"))
        windowController.toggle()
        print("LIVE snapshot: /tmp/tododesk-reading.png bytes=\(png.count)")

        let menuBar = MenuBarController(state: state)
        let titles = menuBar.menuForTest().items.map(\.title)
        XCTAssertTrue(titles.contains("阅读清单…"), "right-click menu: \(titles)")
        XCTAssertTrue(titles.contains("从剪贴板添加链接…"), "right-click menu: \(titles)")
        XCTAssertNotNil(menuBar.statusButtonForTest?.image, "status item has an icon")
        print("LIVE menu:", titles.joined(separator: " | "))

    }
}
