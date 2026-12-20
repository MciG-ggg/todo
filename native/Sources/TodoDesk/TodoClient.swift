import Foundation

enum TodoCredentials {
    static func boardURL() -> URL {
        let raw = ProcessInfo.processInfo.environment["TODO_URL"] ?? "http://127.0.0.1:4404"
        return URL(string: raw) ?? URL(string: "http://127.0.0.1:4404")!
    }

    static func password() -> String? {
        if let value = ProcessInfo.processInfo.environment["TODO_PASSWORD"], !value.isEmpty {
            return value
        }
        var paths: [String] = []
        if let path = ProcessInfo.processInfo.environment["TODO_PASSWORD_FILE"], !path.isEmpty {
            paths.append(path)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        paths.append("\(home)/.config/todo/password")
        paths.append("\(home)/.local/share/todo/password")
        for path in paths {
            guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    static func authorize(_ request: inout URLRequest, password: String? = TodoCredentials.password()) {
        guard let password, !password.isEmpty else { return }
        request.setValue("Bearer \(password)", forHTTPHeaderField: "Authorization")
    }
}

enum TodoAPI {
    /// The session the app uses; tests replace it with a URLProtocol-backed session.
    static var session: URLSession = .shared
    static let regularTimeout: TimeInterval = 8
    static let readingTimeout: TimeInterval = 60

    static func fetch() async throws -> Board {
        try await perform(method: "GET", path: "api/todo", body: nil)
    }

    static func complete(_ item: BoardItem) async throws -> Board {
        if item.repeatRule != nil {
            return try await perform(method: "POST", path: "api/items/\(item.id)/check", body: ["done": true])
        }
        return try await perform(method: "PATCH", path: "api/items/\(item.id)", body: ["status": "done"])
    }

    static func setStatus(_ item: BoardItem, _ status: String) async throws -> Board {
        if item.repeatRule != nil, status == "done" {
            return try await perform(method: "POST", path: "api/items/\(item.id)/check", body: ["done": true])
        }
        return try await perform(method: "PATCH", path: "api/items/\(item.id)", body: ["status": status])
    }

    /// Changes the status and the field that goes with it: where the agent runs, who it waits on, why it was dropped.
    static func setStatus(
        _ item: BoardItem,
        _ status: String,
        agentWhere: String? = nil,
        agentNote: String? = nil,
        waitingOn: String? = nil,
        reason: String? = nil
    ) async throws -> Board {
        var body: [String: Any] = ["status": status]
        if status == "agent" {
            body["agent"] = ["where": agentWhere ?? "", "note": agentNote ?? ""]
        }
        if status == "waiting" { body["waitingOn"] = waitingOn ?? "" }
        if status == "dropped" { body["reason"] = reason ?? "" }
        return try await perform(method: "PATCH", path: "api/items/\(item.id)", body: body)
    }

    /// Checks a recurring item in for today, or takes the check-in back.
    static func checkIn(_ item: BoardItem, done: Bool, date: String? = nil) async throws -> Board {
        var body: [String: Any] = ["done": done]
        if let date { body["date"] = date }
        return try await perform(method: "POST", path: "api/items/\(item.id)/check", body: body)
    }

    static func markSeen(_ item: BoardItem) async throws -> Board {
        return try await perform(method: "PATCH", path: "api/items/\(item.id)", body: ["seen": true])
    }

    /// Changes the fields the editor and the date and repeat menus write. An empty due date or
    /// priority clears it; a repeat with no days clears the rule.
    static func update(_ item: BoardItem, fields: [String: Any]) async throws -> Board {
        try await perform(method: "PATCH", path: "api/items/\(item.id)", body: fields)
    }

    /// Moves an item up or down among the open items of its card.
    static func move(_ item: BoardItem, direction: String) async throws -> Board {
        try await perform(
            method: "POST",
            path: "api/items/\(item.id)/move",
            body: ["dir": direction, "within": "open"]
        )
    }

    static func addComment(_ item: BoardItem, text: String) async throws -> Board {
        try await perform(method: "POST", path: "api/items/\(item.id)/comments", body: ["text": text])
    }

    static func remove(_ item: BoardItem) async throws -> Board {
        try await perform(method: "DELETE", path: "api/items/\(item.id)", body: nil)
    }

    /// Adds an item on a card. An empty project is left off, so the item is not filed under a blank name.
    static func addItem(group: String, title: String, project: String? = nil) async throws -> Board {
        var body: [String: Any] = ["group": group, "title": title]
        if let project, !project.isEmpty { body["project"] = project }
        return try await perform(method: "POST", path: "api/items", body: body)
    }

    /// Adds an article to the reading list. The board fetches the title, source and cover; a URL that is already in the
    /// list is replaced and moved to the top. A missing title is an error, a missing cover is not.
    static func addReading(url: String, title: String? = nil) async throws -> Board {
        var body: [String: Any] = ["url": url]
        if let title, !title.isEmpty { body["title"] = title }
        return try await perform(
            method: "POST",
            path: "api/reading",
            body: body,
            timeout: readingTimeout,
            timeoutHint: "可能还在抓取文章；请稍后刷新阅读清单"
        )
    }

    /// Marks an article as read. It stays in the board's data, with readAt, but leaves the unread reading list.
    static func closeReading(url: String) async throws -> Board {
        try await perform(method: "POST", path: "api/reading/done", body: ["url": url])
    }

    /// Puts a read article back into the unread list by clearing its readAt. Its place and other fields stay.
    static func unreadReading(url: String) async throws -> Board {
        try await perform(method: "POST", path: "api/reading/unread", body: ["url": url])
    }

    private static func perform(
        method: String,
        path: String,
        body: [String: Any]?,
        timeout: TimeInterval = regularTimeout,
        timeoutHint: String? = nil
    ) async throws -> Board {
        var url = TodoCredentials.boardURL()
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = timeout
        TodoCredentials.authorize(&request)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .timedOut:
                let base = "看板响应超时（\(Int(timeout)) 秒）"
                throw TodoError.message(timeoutHint.map { "\(base)，\($0)" } ?? base)
            case .cannotConnectToHost, .cannotFindHost, .notConnectedToInternet:
                let port = url.port ?? 4404
                throw TodoError.message(
                    "看板没起（\(url.host ?? "127.0.0.1"):\(port)）。启动：launchctl kickstart -k gui/\(getuid())/local.todo.board"
                )
            case .networkConnectionLost:
                throw TodoError.message("连接看板中断：\(error.localizedDescription)")
            default:
                throw TodoError.message("连不上看板：\(error.localizedDescription)")
            }
        } catch {
            throw TodoError.message("连不上看板：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw TodoError.message("看板没有返回 HTTP 响应")
        }
        if http.statusCode == 401 {
            throw TodoError.message("看板需要密码：把密码写到 ~/.config/todo/password")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(APIError.self, from: data))?.error
            throw TodoError.message(message ?? "看板返回 HTTP \(http.statusCode)")
        }
        do {
            return try JSONDecoder().decode(Board.self, from: data)
        } catch {
            throw TodoError.message("看板数据解析失败：\(error.localizedDescription)")
        }
    }

    private struct APIError: Decodable {
        var error: String?
    }
}

enum TodoError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}
