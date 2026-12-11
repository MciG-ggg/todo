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
}

enum TodoAPI {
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

    private static func perform(method: String, path: String, body: [String: Any]?) async throws -> Board {
        var url = TodoCredentials.boardURL()
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 8
        if let password = TodoCredentials.password() {
            request.setValue("Bearer \(password)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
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
