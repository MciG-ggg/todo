import AppKit
import SwiftUI
import XCTest

@testable import TodoDesk

private enum StubReply {
    case hold
    case http(status: Int, headers: [String: String] = [:], body: Data = Data())
    case fail(URLError)
}

private final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) -> StubReply)?
    private static var log: [URLRequest] = []
    private static var held: [(StubURLProtocol, URLRequest)] = []

    static func install(_ handler: @escaping (URLRequest) -> StubReply) {
        lock.lock()
        self.handler = handler
        log = []
        held = []
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        log = []
        held = []
        lock.unlock()
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return log
    }

    static var heldCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return held.count
    }

    static func releaseHeld(_ reply: StubReply, where match: (URLRequest) -> Bool = { _ in true }) {
        lock.lock()
        let index = held.firstIndex { match($0.1) }
        let item = index.map { held.remove(at: $0) }
        lock.unlock()
        item?.0.respond(reply)
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.log.append(request)
        let handler = Self.handler
        Self.lock.unlock()

        let reply = handler?(request) ?? .http(status: 500, body: Data("no stub handler".utf8))
        if case .hold = reply {
            Self.lock.lock()
            Self.held.append((self, request))
            Self.lock.unlock()
        } else {
            respond(reply)
        }
    }

    override func stopLoading() {}

    private func respond(_ reply: StubReply) {
        switch reply {
        case .hold:
            return
        case .fail(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .http(let status, let headers, let body):
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

private final class LockedCounter {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private func boardJSON(
    rev: Int,
    sectionsJSON: String = "",
    groupsJSON: String = "",
    itemsJSON: String = "",
    readingListJSON: String? = nil
) -> Data {
    let extras = readingListJSON.map { ",\"extras\":{\"readingList\":\($0)}" } ?? ""
    return Data("{\"rev\":\(rev),\"sections\":[\(sectionsJSON)],\"groups\":[\(groupsJSON)],\"items\":[\(itemsJSON)]\(extras)}".utf8)
}

private func jsonHeaders() -> [String: String] {
    ["content-type": "application/json"]
}

@MainActor
private func waitUntil(_ timeout: TimeInterval = 2, _ predicate: @MainActor () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if predicate() { return }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTFail("condition was not met within \(timeout)s")
}

private func testPNGData() -> Data {
    let image = NSImage(size: NSSize(width: 2, height: 2))
    image.lockFocus()
    NSColor.systemBlue.setFill()
    NSRect(x: 0, y: 0, width: 2, height: 2).fill()
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        return Data()
    }
    return png
}

final class ReadingDecodeTests: XCTestCase {
    func testBoardWithoutExtrasOrWithNullOrNonArrayReadingListStillDecodes() throws {
        let noExtras = #"{"rev":1,"sections":[],"groups":[],"items":[]}"#
        XCTAssertNil(try JSONDecoder().decode(Board.self, from: Data(noExtras.utf8)).extras)

        for list in ["null", "{}", "\"bad\""] {
            let json = #"{"rev":1,"sections":[],"groups":[],"items":[],"extras":{"readingList":\#(list)}}"#
            let board = try JSONDecoder().decode(Board.self, from: Data(json.utf8))
            XCTAssertNil(board.extras?.readingList, "readingList=\(list) must not break Board decoding")
        }
    }

    func testBadReadingEntriesAreDroppedOneByOneWithoutFailingTheBoard() throws {
        let json = #"""
        {"rev":1,"sections":[],"groups":[],"items":[],"extras":{"readingList":[
          {"url":"https://example.com/ok","title":"好条目"},
          {"url":"https://example.com/missing-title"},
          {"title":"缺 url"},
          {"url":"https://example.com/null-title","title":null},
          {"url":"   ","title":"空白 url"},
          {"url":"https://example.com/blank-title","title":"   "},
          {"url":"https://example.com/ok2","title":"另一个好条目","cover":"/covers/a.jpg"}
        ]}}
        """#
        let board = try JSONDecoder().decode(Board.self, from: Data(json.utf8))
        let list = try XCTUnwrap(board.extras?.readingList)
        XCTAssertEqual(list.map(\.url), ["https://example.com/ok", "https://example.com/ok2"])
        XCTAssertEqual(list.map(\.title), ["好条目", "另一个好条目"])
    }
}

@MainActor
final class ReadingCoverStoreTests: XCTestCase {
    func testCoverStoreSendsAuthorizationAndLoadsImage() async throws {
        let png = testPNGData()
        StubURLProtocol.install { _ in
            .http(status: 200, headers: ["content-type": "image/png"], body: png)
        }
        defer { StubURLProtocol.reset() }
        let session = StubURLProtocol.makeSession()
        let base = URL(string: "http://127.0.0.1:4404")!
        let store = ReadingCoverStore(
            session: session,
            passwordProvider: { "secret-password" },
            boardURLProvider: { base }
        )
        store.load("/covers/a.png")
        try await waitUntil { store.image(for: "/covers/a.png") != nil }

        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:4404/covers/a.png")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-password")
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        XCTAssertNotNil(store.image(for: " /covers/a.png\n"), "image lookups must trim the same way load does")
    }

    func testCover401IsRememberedAndOnlyRetriedAfterExplicitRetry() async throws {
        let png = testPNGData()
        let attempts = LockedCounter()
        StubURLProtocol.install { _ in
            if attempts.next() == 1 { return .http(status: 401) }
            return .http(status: 200, headers: ["content-type": "image/png"], body: png)
        }
        defer { StubURLProtocol.reset() }
        let store = ReadingCoverStore(
            session: StubURLProtocol.makeSession(),
            passwordProvider: { "secret-password" },
            boardURLProvider: { URL(string: "http://127.0.0.1:4404")! }
        )
        let cover = "/covers/private.png"
        store.load(cover)
        try await waitUntil { !store.isLoadingForTest }
        XCTAssertNil(store.image(for: cover))
        XCTAssertTrue(store.failedCoversForTest.contains(cover))
        XCTAssertEqual(StubURLProtocol.requests.count, 1)

        store.load(cover)
        try await Task.sleep(nanoseconds: 60_000_000)
        XCTAssertEqual(StubURLProtocol.requests.count, 1, "a failed cover is not retried on every redraw")

        store.retryFailed()
        store.load(cover)
        try await waitUntil { store.image(for: cover) != nil }
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
    }

    func testCoverNetworkFailureIsRetriedAfterRetryFailed() async throws {
        let png = testPNGData()
        let attempts = LockedCounter()
        StubURLProtocol.install { _ in
            if attempts.next() == 1 { return .fail(URLError(.timedOut)) }
            return .http(status: 200, headers: ["content-type": "image/png"], body: png)
        }
        defer { StubURLProtocol.reset() }
        let store = ReadingCoverStore(
            session: StubURLProtocol.makeSession(),
            passwordProvider: { nil },
            boardURLProvider: { URL(string: "http://127.0.0.1:4404")! }
        )
        let cover = "/covers/retry.png"
        store.load(cover)
        try await waitUntil { !store.isLoadingForTest }
        XCTAssertNil(store.image(for: cover))
        XCTAssertFalse(store.failedCoversForTest.isEmpty)
        store.retryFailed()
        store.load(cover)
        try await waitUntil { store.image(for: cover) != nil }
    }

    func testCoverCacheIsBoundedAndSyncPrunesRemovedCovers() async throws {
        let png = testPNGData()
        StubURLProtocol.install { _ in
            .http(status: 200, headers: ["content-type": "image/png"], body: png)
        }
        defer { StubURLProtocol.reset() }
        let store = ReadingCoverStore(
            cacheLimit: 2,
            session: StubURLProtocol.makeSession(),
            passwordProvider: { nil },
            boardURLProvider: { URL(string: "http://127.0.0.1:4404")! }
        )
        for index in 1...3 {
            let cover = "/covers/\(index).png"
            store.load(cover)
            try await waitUntil { store.images.count > 0 && store.image(for: cover) != nil }
        }
        XCTAssertEqual(store.images.count, 2, "the cache respects its bound")
        XCTAssertNil(store.image(for: "/covers/1.png"))

        store.sync(with: [ReadingEntry(url: "https://example.com/2", title: "二", cover: "/covers/2.png")])
        XCTAssertNotNil(store.image(for: "/covers/2.png"))
        XCTAssertNil(store.image(for: "/covers/3.png"))
        XCTAssertEqual(store.images.count, 1)
    }

    func testOpeningCardUsesInjectedBrowserOpenerOnlyForHTTPURLs() {
        var opened: [URL] = []
        XCTAssertTrue(ReadingLink.open("https://example.com/a", using: { opened.append($0); return true }))
        XCTAssertEqual(opened.map(\.absoluteString), ["https://example.com/a"])
        XCTAssertFalse(ReadingLink.open("file:///tmp/a", using: { opened.append($0); return true }))
        XCTAssertEqual(opened.count, 1)
    }
}

final class TodoAPITimeoutTests: XCTestCase {
    @MainActor
    func testAddReadingUsesLongTimeoutAndMapsTimeoutSeparatelyFromBoardDown() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        StubURLProtocol.install { _ in
            .http(status: 200, headers: jsonHeaders(), body: boardJSON(rev: 1))
        }
        _ = try await TodoAPI.addReading(url: "https://example.com/a")
        let request = try XCTUnwrap(StubURLProtocol.requests.last)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/api/reading")
        XCTAssertGreaterThanOrEqual(request.timeoutInterval, 45, "addReading must outlast the server's 20s+20s fetch")

        StubURLProtocol.install { _ in .fail(URLError(.timedOut)) }
        do {
            _ = try await TodoAPI.addReading(url: "https://example.com/a")
            XCTFail("expected timeout")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("超时"), message)
            XCTAssertTrue(message.contains("抓取文章"), "only the reading add path explains the long fetch")
            XCTAssertFalse(message.contains("launchctl"), "a fetch timeout must not tell the user to restart the board")
        }

        StubURLProtocol.install { _ in .fail(URLError(.timedOut)) }
        do {
            _ = try await TodoAPI.fetch()
            XCTFail("expected timeout")
        } catch {
            let message = error.localizedDescription
            XCTAssertEqual(message, "看板响应超时（8 秒）")
            XCTAssertFalse(message.contains("抓取文章"), "a normal board request has a neutral timeout message")
        }

        StubURLProtocol.install { _ in .fail(URLError(.cannotConnectToHost)) }
        do {
            _ = try await TodoAPI.fetch()
            XCTFail("expected board-down error")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("看板没起"), message)
            XCTAssertTrue(message.contains("launchctl kickstart"), message)
        }
    }
}

@MainActor
final class AppStateReadingRaceTests: XCTestCase {
    func testQueuedRefreshDuringSuccessfulAddIsClearedAfterApplyingBoard() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        let initial = boardJSON(rev: 1)
        let updated = boardJSON(
            rev: 2,
            readingListJSON: #"[{"url":"https://example.com/a","title":"文章","cover":"/covers/a.jpg","source":"示例站"}]"#
        )
        let gets = LockedCounter()
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                _ = gets.next()
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading" {
                return .hold
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }
        let initialGets = gets.value

        let addTask = Task { await state.addReading(url: "https://example.com/a") }
        try await waitUntil { StubURLProtocol.heldCount > 0 && state.addingReading }
        state.refresh()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(gets.value, initialGets, "refresh must wait while addingReading is true")

        StubURLProtocol.releaseHeld(.http(status: 200, headers: jsonHeaders(), body: updated)) { request in
            request.httpMethod == "POST" && request.url?.path == "/api/reading"
        }
        let outcome = await addTask.value
        guard case .added = outcome else {
            XCTFail("expected .added, got \(outcome)")
            return
        }
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(state.addingReading)
        XCTAssertEqual(state.board?.rev, 2)
        XCTAssertEqual(gets.value, initialGets, "applying the POST response satisfies the queued refresh")
    }

    func testQueuedRefreshDuringFailedAddRunsAfterAddingReadingResets() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        let initial = boardJSON(rev: 1)
        let gets = LockedCounter()
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                _ = gets.next()
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading" {
                return .hold
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }
        let initialGets = gets.value

        let addTask = Task { await state.addReading(url: "https://example.com/a") }
        try await waitUntil { StubURLProtocol.heldCount > 0 && state.addingReading }
        state.refresh()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(gets.value, initialGets)

        StubURLProtocol.releaseHeld(.http(status: 502, headers: jsonHeaders(), body: Data(#"{"error":"抓取失败"}"#.utf8))) { request in
            request.httpMethod == "POST" && request.url?.path == "/api/reading"
        }
        let outcome = await addTask.value
        guard case .failed(let message) = outcome else {
            XCTFail("expected .failed, got \(outcome)")
            return
        }
        XCTAssertTrue(message.contains("抓取失败"), message)
        try await waitUntil {
            !state.addingReading && !state.isLoading && gets.value == initialGets + 1
        }
        XCTAssertEqual(gets.value, initialGets + 1, "a queued refresh must still run after a failed add")
    }

    func testAddReadingIgnoresRefreshDuringFetchAndStillSucceedsWhenGenerationMoves() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        let initial = boardJSON(
            rev: 1,
            groupsJSON: #"{"id":"g","section":"s","title":"卡"}"#,
            itemsJSON: #"{"id":"a","group":"g","title":"任务","status":"todo"}"#
        )
        let done = boardJSON(
            rev: 2,
            groupsJSON: #"{"id":"g","section":"s","title":"卡"}"#,
            itemsJSON: #"{"id":"a","group":"g","title":"任务","status":"done"}"#
        )
        let latest = boardJSON(
            rev: 3,
            groupsJSON: #"{"id":"g","section":"s","title":"卡"}"#,
            itemsJSON: #"{"id":"a","group":"g","title":"任务","status":"done"}"#,
            readingListJSON: #"[{"url":"https://example.com/a","title":"文章","cover":"/covers/a.jpg","source":"示例站"}]"#
        )
        let gets = LockedCounter()
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                return .http(status: 200, headers: jsonHeaders(), body: gets.next() == 1 ? initial : latest)
            }
            if request.httpMethod == "POST" && path == "/api/reading" {
                return .hold
            }
            if request.httpMethod == "PATCH" && path == "/api/items/a" {
                return .hold
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }
        let initialGets = gets.value
        let item = try XCTUnwrap(state.board?.items.first)

        let addTask = Task { await state.addReading(url: "https://example.com/a") }
        try await waitUntil { StubURLProtocol.heldCount > 0 && state.addingReading }

        state.refresh()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(gets.value, initialGets, "the 30s refresh must not run while a reading fetch is in flight")

        state.complete(item)
        try await waitUntil { StubURLProtocol.heldCount == 2 && state.completing.contains("a") }

        StubURLProtocol.releaseHeld(.http(status: 200, headers: jsonHeaders(), body: latest)) { request in
            request.httpMethod == "POST" && request.url?.path == "/api/reading"
        }
        let outcome = await addTask.value
        guard case .added(let entry) = outcome else {
            XCTFail("the server accepted the link; addReading must return .added, got \(outcome)")
            return
        }
        XCTAssertEqual(entry.url, "https://example.com/a")
        XCTAssertEqual(gets.value, initialGets, "the queued refresh waits for the other write to finish")

        StubURLProtocol.releaseHeld(.http(status: 200, headers: jsonHeaders(), body: done)) { request in
            request.httpMethod == "PATCH" && request.url?.path == "/api/items/a"
        }
        try await waitUntil { state.board?.rev == 3 && !state.isLoading && !state.addingReading }
        XCTAssertEqual(state.readingList.map(\.url), ["https://example.com/a"])
        XCTAssertNil(state.errorText)
        XCTAssertEqual(gets.value, initialGets + 1, "a generation mismatch triggers one refresh")
    }
}

@MainActor
final class AppStateReadingCloseTests: XCTestCase {
    func testCloseReadingMarksReadAndRemovesEntryFromUnreadList() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        let initial = boardJSON(
            rev: 1,
            readingListJSON: #"""
            [
              {"url":"https://example.com/a","title":"要读的文章","cover":"/covers/a.jpg","source":"示例站"},
              {"url":"https://example.com/read","title":"已经读完","readAt":"2026-12-16T01:02:03.000Z"}
            ]
            """#
        )
        let updated = boardJSON(
            rev: 2,
            readingListJSON: #"""
            [
              {"url":"https://example.com/a","title":"要读的文章","cover":"/covers/a.jpg","source":"示例站","readAt":"2026-12-17T01:02:03.000Z"},
              {"url":"https://example.com/read","title":"已经读完","readAt":"2026-12-16T01:02:03.000Z"}
            ]
            """#
        )
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading/done" {
                return .http(status: 200, headers: jsonHeaders(), body: updated)
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }
        XCTAssertEqual(state.readingList.map(\.url), ["https://example.com/a"], "read entries are filtered from the list")

        let ok = await state.closeReading(url: "https://example.com/a")
        XCTAssertTrue(ok)
        XCTAssertEqual(state.readingList, [])
        XCTAssertEqual(state.board?.rev, 2)
        XCTAssertEqual(state.actionNotice, "已读完：要读的文章")
        XCTAssertNil(state.errorText)

        let post = try XCTUnwrap(StubURLProtocol.requests.first {
            $0.httpMethod == "POST" && $0.url?.path == "/api/reading/done"
        })
        XCTAssertEqual(post.url?.path, "/api/reading/done")
    }

    func testCloseReadingShowsServerErrorAndKeepsUnreadEntry() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        let initial = boardJSON(
            rev: 1,
            readingListJSON: #"[{"url":"https://example.com/a","title":"要读的文章","cover":"/covers/a.jpg","source":"示例站"}]"#
        )
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading/done" {
                return .http(
                    status: 404,
                    headers: jsonHeaders(),
                    body: Data(#"{"error":"阅读清单里没有这条链接：https://example.com/missing"}"#.utf8)
                )
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }

        let ok = await state.closeReading(url: "https://example.com/missing")
        XCTAssertFalse(ok)
        XCTAssertEqual(state.errorText, "阅读清单里没有这条链接：https://example.com/missing")
        XCTAssertNil(state.actionNotice)
        XCTAssertEqual(state.readingList.map(\.url), ["https://example.com/a"])
    }
}

@MainActor
final class AppStateReadingBatchTests: XCTestCase {
    func testClipboardBatchAddsEveryLinkAndContinuesAfterFailure() async throws {
        let oldSession = TodoAPI.session
        let pasteboard = NSPasteboard.general
        let oldClipboard = pasteboard.string(forType: .string)
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
            pasteboard.clearContents()
            if let oldClipboard { pasteboard.setString(oldClipboard, forType: .string) }
        }
        let initial = boardJSON(rev: 1)
        let first = boardJSON(
            rev: 2,
            readingListJSON: #"[{"url":"https://example.com/a","title":"第一篇"}]"#
        )
        let last = boardJSON(
            rev: 3,
            readingListJSON: #"""
            [
              {"url":"https://example.com/c","title":"第三篇"},
              {"url":"https://example.com/a","title":"第一篇"}
            ]
            """#
        )
        let posts = LockedCounter()
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading" {
                switch posts.next() {
                case 1:
                    return .http(status: 200, headers: jsonHeaders(), body: first)
                case 2:
                    return .http(status: 502, headers: jsonHeaders(), body: Data(#"{"error":"抓取失败"}"#.utf8))
                default:
                    return .http(status: 200, headers: jsonHeaders(), body: last)
                }
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        pasteboard.clearContents()
        pasteboard.setString(
            "https://example.com/a\nhttps://example.com/b\nhttps://example.com/c",
            forType: .string
        )
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }

        let outcome = await state.addReadingFromClipboard()
        guard case .batch(let added, let failures) = outcome else {
            XCTFail("expected .batch, got \(outcome)")
            return
        }
        XCTAssertEqual(added.map(\.url), ["https://example.com/a", "https://example.com/c"])
        XCTAssertEqual(failures.map(\.url), ["https://example.com/b"])
        XCTAssertTrue(failures.first?.message.contains("抓取失败") == true)
        XCTAssertEqual(posts.value, 3, "a failed item must not stop the links after it")
        XCTAssertEqual(state.readingList.map(\.url), ["https://example.com/c", "https://example.com/a"])
        XCTAssertEqual(state.actionNotice, "成功 2 条，失败 1 条")
        XCTAssertTrue(state.errorText?.contains("成功 2 条，失败 1 条") == true)
        XCTAssertTrue(state.errorText?.contains("https://example.com/b") == true)
        XCTAssertFalse(state.addingReading)
    }

    func testClipboardBatchKeepsConcurrencyGuard() async throws {
        let oldSession = TodoAPI.session
        let pasteboard = NSPasteboard.general
        let oldClipboard = pasteboard.string(forType: .string)
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
            pasteboard.clearContents()
            if let oldClipboard { pasteboard.setString(oldClipboard, forType: .string) }
        }
        let initial = boardJSON(rev: 1)
        let first = boardJSON(
            rev: 2,
            readingListJSON: #"[{"url":"https://example.com/a","title":"第一篇"}]"#
        )
        let last = boardJSON(
            rev: 3,
            readingListJSON: #"""
            [
              {"url":"https://example.com/c","title":"第三篇"},
              {"url":"https://example.com/a","title":"第一篇"}
            ]
            """#
        )
        let posts = LockedCounter()
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading" {
                return posts.next() == 1
                    ? .hold
                    : .http(status: 200, headers: jsonHeaders(), body: last)
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/a\nhttps://example.com/c", forType: .string)
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }

        let batch = Task { await state.addReadingFromClipboard() }
        try await waitUntil { StubURLProtocol.heldCount == 1 && state.addingReading }
        let second = await state.addReadingFromClipboard()
        guard case .failed(let message) = second else {
            XCTFail("a second batch must be refused while one is running, got \(second)")
            return
        }
        XCTAssertTrue(message.contains("正在添加另一条链接"), message)
        XCTAssertEqual(posts.value, 1, "the refused call must not send another request")
        XCTAssertEqual(StubURLProtocol.heldCount, 1)

        StubURLProtocol.releaseHeld(.http(status: 200, headers: jsonHeaders(), body: first)) { request in
            request.httpMethod == "POST" && request.url?.path == "/api/reading"
        }
        let outcome = await batch.value
        guard case .batch(let added, let failures) = outcome else {
            XCTFail("expected .batch, got \(outcome)")
            return
        }
        XCTAssertEqual(added.map(\.url), ["https://example.com/a", "https://example.com/c"])
        XCTAssertTrue(failures.isEmpty)
        try await waitUntil { !state.addingReading }
        XCTAssertEqual(posts.value, 2)
    }
}

@MainActor
final class MenuReadingTests: XCTestCase {
    func testMenuBarClipboardActionReachesPostReadingAndPresentsOutcome() async throws {
        let oldSession = TodoAPI.session
        let pasteboard = NSPasteboard.general
        let oldClipboard = pasteboard.string(forType: .string)
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
            pasteboard.clearContents()
            if let oldClipboard { pasteboard.setString(oldClipboard, forType: .string) }
        }
        let initial = boardJSON(rev: 1)
        let updated = boardJSON(
            rev: 2,
            readingListJSON: #"[{"url":"https://example.com/a","title":"菜单加的文章","cover":"/covers/a.jpg","source":"示例站"}]"#
        )
        StubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET" && path == "/api/todo" {
                return .http(status: 200, headers: jsonHeaders(), body: initial)
            }
            if request.httpMethod == "POST" && path == "/api/reading" {
                return .http(status: 200, headers: jsonHeaders(), body: updated)
            }
            return .http(status: 500, body: Data("unexpected \(request.httpMethod ?? "") \(path)".utf8))
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        _ = NSApplication.shared
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board?.rev == 1 }
        let controller = MenuBarController(state: state)
        let expectation = expectation(description: "reading outcome presented")
        final class OutcomeBox { var value: AppState.ReadingOutcome? }
        let outcome = OutcomeBox()
        controller.readingOutcomeHandlerForTest = { result in
            outcome.value = result
            expectation.fulfill()
        }

        pasteboard.clearContents()
        pasteboard.setString("看看这篇 https://example.com/a", forType: .string)
        let menu = controller.menuForTest()
        let titles = menu.items.map(\.title)
        XCTAssertTrue(titles.contains("阅读清单…"), "right-click menu: \(titles)")
        XCTAssertTrue(titles.contains("从剪贴板添加链接…"), "right-click menu: \(titles)")
        XCTAssertNotNil(controller.statusButtonForTest?.image, "status item has an icon")
        let item = try XCTUnwrap(menu.items.first { $0.title == "从剪贴板添加链接…" })
        XCTAssertNotNil(item.action)
        XCTAssertTrue(item.target === controller)
        XCTAssertTrue(NSApplication.shared.sendAction(item.action!, to: item.target, from: item))
        await fulfillment(of: [expectation], timeout: 2)

        guard case .added(let entry)? = outcome.value else {
            XCTFail("the menu action did not present an added outcome")
            return
        }
        XCTAssertEqual(entry.url, "https://example.com/a")
        let post = try XCTUnwrap(StubURLProtocol.requests.first { $0.httpMethod == "POST" && $0.url?.path == "/api/reading" })
        XCTAssertEqual(post.url?.path, "/api/reading")
        XCTAssertEqual(state.readingList.map(\.url), ["https://example.com/a"])
    }

    func testWindowMenuHasReadingCommand3() throws {
        _ = NSApplication.shared
        let oldMenu = NSApplication.shared.mainMenu
        defer { NSApplication.shared.mainMenu = oldMenu }
        let delegate = AppDelegate()
        let menu = delegate.buildMainMenu()
        let windowMenu = try XCTUnwrap(menu.items.compactMap(\.submenu).first { submenu in
            submenu.items.contains { $0.title == "阅读清单" }
        })
        let item = try XCTUnwrap(windowMenu.items.first { $0.title == "阅读清单" })
        XCTAssertEqual(item.keyEquivalent, "3")
        let action = try XCTUnwrap(item.action)
        XCTAssertEqual(NSStringFromSelector(action), "showReadingPage")
        XCTAssertTrue(item.target == nil || item.target === delegate)
    }

    func testOffscreenMenuViewKeepsReadingSectionFooterAndTaskListInside560() async throws {
        let oldSession = TodoAPI.session
        defer {
            TodoAPI.session = oldSession
            StubURLProtocol.reset()
        }
        let items = (0..<12).map { index in
            #"{"id":"i\#(index)","group":"g","title":"任务 \#(index)","status":"doing","order":\#(index)}"#
        }.joined(separator: ",")
        let reading = [
            #"{"url":"https://example.com/a","title":"第一篇","cover":"/covers/a.jpg","source":"示例站"}"#,
            #"{"url":"https://example.com/b","title":"第二篇","cover":"/covers/b.jpg","source":"另一个站"}"#,
            #"{"url":"https://example.com/c","title":"第三篇","cover":"/covers/c.jpg","source":"第三个站"}"#,
        ].joined(separator: ",")
        let board = boardJSON(
            rev: 1,
            sectionsJSON: #"{"id":"s","title":"工作","order":1}"#,
            groupsJSON: #"{"id":"g","section":"s","title":"卡片","order":1}"#,
            itemsJSON: items,
            readingListJSON: "[\(reading)]"
        )
        StubURLProtocol.install { _ in
            .http(status: 200, headers: jsonHeaders(), body: board)
        }
        TodoAPI.session = StubURLProtocol.makeSession()
        _ = NSApplication.shared
        let state = AppState()
        try await waitUntil { !state.isLoading && state.board != nil }

        final class FrameBox: ObservableObject {
            @Published var frames: [String: CGRect] = [:]
        }
        struct Probe: View {
            @ObservedObject var state: AppState
            @ObservedObject var box: FrameBox
            var body: some View {
                MenuView(state: state).onPreferenceChange(MenuFramesKey.self) { box.frames = $0 }
            }
        }
        let box = FrameBox()
        let host = NSHostingView(rootView: Probe(state: state, box: box))
        host.frame = NSRect(x: 0, y: 0, width: 372, height: 560)
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 372, height: 560),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }

        try await waitUntil {
            box.frames["list"] != nil && box.frames["reading"] != nil && box.frames["footer"] != nil
        }
        host.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(box.frames["list"])
        let readingFrame = try XCTUnwrap(box.frames["reading"])
        let footer = try XCTUnwrap(box.frames["footer"])
        print("MENU frames: list=\(list) reading=\(readingFrame) footer=\(footer)")

        for (name, frame) in box.frames {
            XCTAssertGreaterThanOrEqual(frame.minY, -1, "\(name) above menu")
            XCTAssertLessThanOrEqual(frame.maxY, 561, "\(name) clipped below 560")
            XCTAssertLessThanOrEqual(frame.maxX, 373, "\(name) clipped right")
        }
        XCTAssertGreaterThan(list.height, 80, "the task list must keep usable height")
        XCTAssertLessThanOrEqual(list.maxY, readingFrame.minY + 1, "reading strip overlaps the task list")
        XCTAssertGreaterThanOrEqual(readingFrame.height, 20, "reading strip collapsed")
        XCTAssertLessThanOrEqual(readingFrame.maxY, footer.minY + 1, "reading strip overlaps footer")
        XCTAssertGreaterThanOrEqual(footer.height, 20, "footer collapsed")
        XCTAssertLessThanOrEqual(footer.maxY, 561, "footer clipped")

        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try png.write(to: URL(fileURLWithPath: "/tmp/tododesk-menu-full.png"))
                print("MENU snapshot: /tmp/tododesk-menu-full.png bytes=\(png.count)")
            }
        }
    }
}
