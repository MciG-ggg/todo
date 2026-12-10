import Foundation

struct Board: Decodable {
    var version: Int?
    var rev: Int
    var updatedAt: String?
    var sections: [BoardSection]
    var groups: [BoardGroup]
    var items: [BoardItem]
    var theme: BoardTheme.ThemeFields?
}

struct BoardSection: Decodable, Identifiable {
    var id: String
    var title: String
    var sub: String?
    var note: String?
    var hidden: Bool?
    var order: Int?
}

struct BoardGroup: Decodable, Identifiable {
    var id: String
    var section: String
    var title: String
    var note: String?
    var plain: Bool?
    var order: Int?
}

struct BoardItem: Decodable, Identifiable {
    var id: String
    var group: String
    var title: String
    var status: String
    var priority: String?
    var due: String?
    var note: String?
    var order: Int?
    var createdAt: String?
    var updatedAt: String?
    var doneAt: String?
    var waitingOn: String?
    var reason: String?
    var agent: BoardAgent?
    var repeatRule: BoardRepeat?
    var doneDates: [String]?

    enum CodingKeys: String, CodingKey {
        case id, group, title, status, priority, due, note, order
        case createdAt, updatedAt, doneAt, waitingOn, reason, agent, doneDates
        case repeatRule = "repeat"
    }
}

struct BoardAgent: Decodable {
    var place: String?
    var note: String?
    var since: String?
    var lastSeen: String?

    enum CodingKeys: String, CodingKey {
        case note, since, lastSeen
        case place = "where"
    }
}

struct BoardRepeat: Decodable {
    var days: [Int]
    var time: String?
}

struct RepeatState {
    var scheduled: Bool
    var doneToday: Bool
    var streak: Int
    var missed: [String]
    var label: String
    var unit: String
}

struct DueInfo {
    var date: Date
    var days: Int
    var hasTime: Bool
    var time: String?
    var isAoE: Bool

    var isOverdue: Bool { date < Date() }
    var isToday: Bool { days == 0 && !isOverdue }

    var badge: String {
        if isOverdue {
            if days < 0 { return "逾期 \(-days) 天" }
            return "已过期"
        }
        if days == 0 { return "今天" }
        if days == 1 { return "明天" }
        return "\(days) 天后"
    }

    var absolute: String {
        let calendar = BoardLogic.calendar
        let comps = calendar.dateComponents([.month, .day, .weekday], from: date)
        let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
        let weekday = weekdays[max(0, min(6, (comps.weekday ?? 1) - 1))]
        var text = "\(comps.month ?? 0)月\(comps.day ?? 0)日 周\(weekday)"
        if let time { text += " \(time)" }
        if isAoE { text += " AoE" }
        return text
    }
}

struct DisplaySection: Identifiable {
    var id: String
    var title: String
    var sub: String?
    var groups: [DisplayGroup]
}

struct DisplayGroup: Identifiable {
    var id: String
    var title: String
    var showTitle: Bool
    var items: [BoardItem]
    var openCount: Int
}

enum BoardLogic {
    static let openStatuses: Set<String> = ["todo", "doing", "agent", "waiting"]
    static let statusOrder = ["todo", "doing", "agent", "waiting", "done", "dropped"]
    static let priorityRank: [String: Int] = ["high": 0, "medium": 1, "low": 2]

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// The same names the web page uses (web/lib/model.js LABEL).
    static func statusLabel(_ status: String) -> String {
        switch status {
        case "todo": return "还没做"
        case "doing": return "我在做"
        case "agent": return "Agent 在做"
        case "waiting": return "等别人"
        case "done": return "做完了"
        case "dropped": return "不做了"
        default: return status
        }
    }

    /// The short names the web page shows on the pill (web/lib/model.js SHORT).
    static func shortLabel(_ status: String) -> String {
        switch status {
        case "todo": return "还没做"
        case "doing": return "在做"
        case "agent": return "Agent"
        case "waiting": return "等别人"
        case "done": return "完成"
        case "dropped": return "不做了"
        default: return status
        }
    }

    static func statusSymbol(_ status: String) -> String {
        switch status {
        case "todo": return "circle"
        case "doing": return "play.fill"
        case "agent": return "gearshape.2.fill"
        case "waiting": return "clock"
        case "done": return "checkmark"
        case "dropped": return "xmark"
        default: return "circle"
        }
    }

    static func sortedSections(_ board: Board) -> [BoardSection] {
        board.sections
            .filter { $0.hidden != true }
            .sorted { ($0.order ?? 0) < ($1.order ?? 0) }
    }

    static func groups(in board: Board, section: String) -> [BoardGroup] {
        board.groups
            .filter { $0.section == section }
            .sorted { ($0.order ?? 0) < ($1.order ?? 0) }
    }

    static func items(in board: Board, group: String) -> [BoardItem] {
        board.items
            .filter { $0.group == group }
            .sorted {
                let left = priorityRank[$0.priority ?? ""] ?? 3
                let right = priorityRank[$1.priority ?? ""] ?? 3
                if left != right { return left < right }
                return ($0.order ?? 0) < ($1.order ?? 0)
            }
    }

    static func sectionViews(_ board: Board, itemIDs: Set<String>) -> [DisplaySection] {
        sortedSections(board).compactMap { section in
            let allGroups = groups(in: board, section: section.id)
            let groupViews = allGroups.compactMap { group -> DisplayGroup? in
                let visible = items(in: board, group: group.id).filter { itemIDs.contains($0.id) }
                guard !visible.isEmpty else { return nil }
                let showTitle = allGroups.count > 1 || group.title != section.title
                let openCount = visible.filter { openStatuses.contains($0.status) }.count
                return DisplayGroup(
                    id: group.id,
                    title: group.title,
                    showTitle: showTitle,
                    items: visible,
                    openCount: openCount
                )
            }
            guard !groupViews.isEmpty else { return nil }
            return DisplaySection(id: section.id, title: section.title, sub: section.sub, groups: groupViews)
        }
    }

    /// The items a card shows, the way the web page shows them: open items first (priority, then order),
    /// then the closed ones the board still keeps (theme.closedMode: none / recent / all).
    static func cardItems(in board: Board, group: String, theme: BoardTheme, now: Date = Date()) -> [BoardItem] {
        let all = items(in: board, group: group)
        let open = all.filter { openStatuses.contains($0.status) }
        let closed = visibleClosed(all, theme: theme, now: now)
        return open + closed
    }

    /// Which closed items a card keeps: none, only the last few days, or all of them.
    static func visibleClosed(_ items: [BoardItem], theme: BoardTheme, now: Date = Date()) -> [BoardItem] {
        let closed = items
            .filter { !openStatuses.contains($0.status) }
            .sorted { closedAt($0) > closedAt($1) }
        switch theme.closedMode {
        case "none":
            return []
        case "all":
            return closed
        default:
            let days = max(1, theme.recentDays)
            let cutoff = calendar.startOfDay(for: now)
                .addingTimeInterval(Double(-(days - 1)) * 86_400)
            return closed.filter { closedAt($0) >= cutoff.timeIntervalSince1970 }
        }
    }

    /// When an item was closed (done or dropped).
    static func closedAt(_ item: BoardItem) -> TimeInterval {
        if let doneAt = item.doneAt, let date = parseISO(doneAt) { return date.timeIntervalSince1970 }
        if let updated = item.updatedAt, let date = parseISO(updated) { return date.timeIntervalSince1970 }
        return 0
    }

    static func todayItems(_ board: Board, now: Date = Date()) -> [BoardItem] {
        let todaySectionIDs = Set(
            sortedSections(board)
                .filter { $0.title.contains("今天") || $0.title.contains("今日") }
                .map(\.id)
        )
        let sectionOfGroup = Dictionary(uniqueKeysWithValues: board.groups.map { ($0.id, $0.section) })
        return board.items.filter { item in
            guard openStatuses.contains(item.status) else { return false }
            if item.status == "doing" { return true }
            let repeatState = repeatState(item, now: now)
            // A check-in done for today leaves the "today" view even when older days are still missed;
            // the debt stays visible in the all view and on the web.
            if repeatState?.doneToday == true { return false }
            if let section = sectionOfGroup[item.group], todaySectionIDs.contains(section) { return true }
            if let due = dueInfo(item.due, now: now), due.days <= 0 { return true }
            if let repeatState {
                if repeatState.scheduled { return true }
                if !repeatState.missed.isEmpty { return true }
            }
            if item.status == "agent" && agentActive(item, now: now) { return true }
            return false
        }
    }

    static func agentActive(_ item: BoardItem, now: Date = Date()) -> Bool {
        guard item.status == "agent" else { return false }
        guard let state = repeatState(item, now: now) else { return true }
        return state.scheduled && !state.doneToday
    }

    static func jscalendarWeekday(_ date: Date) -> Int {
        calendar.component(.weekday, from: date) - 1
    }

    static func ymd(_ date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func repeatState(_ item: BoardItem, now: Date = Date()) -> RepeatState? {
        guard let rule = item.repeatRule, !rule.days.isEmpty else { return nil }
        let done = Set(item.doneDates ?? [])
        let day = repeatDay(rule, now: now)
        let key = ymd(day)
        let scheduled = rule.days.contains(jscalendarWeekday(day))
        let doneToday = done.contains(key)

        var cursor = calendar.startOfDay(for: day)
        if scheduled && !doneToday {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        var streak = 0
        for _ in 0..<400 {
            if rule.days.contains(jscalendarWeekday(cursor)) {
                if done.contains(ymd(cursor)) {
                    streak += 1
                } else {
                    break
                }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }

        let start = startedOn(item)
        var missed: [String] = []
        cursor = calendar.startOfDay(for: day)
        for _ in 0..<30 {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
            let dayKey = ymd(cursor)
            if rule.days.contains(jscalendarWeekday(cursor)),
               !done.contains(dayKey),
               start == nil || dayKey >= start! {
                missed.append(dayKey)
            }
        }

        return RepeatState(
            scheduled: scheduled,
            doneToday: doneToday,
            streak: streak,
            missed: missed,
            label: repeatLabel(rule),
            unit: rule.days.count == 7 ? "天" : "次"
        )
    }

    static func repeatDay(_ rule: BoardRepeat, now: Date) -> Date {
        guard let time = rule.time, !time.isEmpty else { return now }
        let parts = time.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return now }
        return now.addingTimeInterval(-Double(hour * 60 + minute) * 60)
    }

    static func startedOn(_ item: BoardItem) -> String? {
        var dates: [String] = []
        if let first = item.doneDates?.sorted().first { dates.append(first) }
        if let created = item.createdAt, created.count >= 10 { dates.append(String(created.prefix(10))) }
        return dates.sorted().last
    }

    static func repeatLabel(_ rule: BoardRepeat) -> String {
        let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
        let days = rule.days.sorted { (($0 + 6) % 7) < (($1 + 6) % 7) }
        let joined = days.map(String.init).joined(separator: ",")
        let base: String
        if days.count == 7 {
            base = "每天"
        } else if joined == "1,2,3,4,5" {
            base = "工作日"
        } else if joined == "6,0" {
            base = "周末"
        } else {
            base = "每周" + days.map { weekdays[max(0, min(6, $0))] }.joined()
        }
        if let time = rule.time, !time.isEmpty { return "\(base) \(time)" }
        return base
    }

    static func dueInfo(_ raw: String?, now: Date = Date()) -> DueInfo? {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let text = raw.trimmingCharacters(in: .whitespaces)
        let patterns = [
            #"^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{2}))?\s*(aoe)?$"#,
            #"^(\d{1,2})[-/.](\d{1,2})(?:\s+(\d{1,2}):(\d{2}))?\s*(aoe)?$"#,
            #"^(\d{1,2})月(\d{1,2})日?(?:\s*(\d{1,2}):(\d{2}))?\s*(aoe)?$"#,
        ]
        for (index, pattern) in patterns.enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            guard let match = regex.firstMatch(in: text, options: [], range: range) else { continue }

            func group(_ number: Int) -> String? {
                let matchRange = match.range(at: number)
                guard matchRange.location != NSNotFound, let swiftRange = Range(matchRange, in: text) else { return nil }
                return String(text[swiftRange])
            }

            let year = index == 0 ? Int(group(1) ?? "") : calendar.component(.year, from: now)
            let month = Int(group(index == 0 ? 2 : 1) ?? "")
            let dayOfMonth = Int(group(index == 0 ? 3 : 2) ?? "")
            let hour = Int(group(index == 0 ? 4 : 3) ?? "")
            let minute = Int(group(index == 0 ? 5 : 4) ?? "")
            let isAoE = group(index == 0 ? 6 : 5) != nil
            guard let year, let month, let dayOfMonth else { continue }

            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = dayOfMonth
            comps.hour = hour ?? 23
            comps.minute = minute ?? 59

            let date: Date?
            if isAoE {
                var utc = Calendar(identifier: .gregorian)
                utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
                comps.hour = (hour ?? 23) + 12
                date = utc.date(from: comps)
            } else {
                date = calendar.date(from: comps)
            }
            guard let date else { continue }

            let check = calendar.dateComponents([.year, .month, .day], from: date)
            guard check.year == year, check.month == month, check.day == dayOfMonth || isAoE else { continue }
            if let hour, (hour > 23 || (minute ?? 0) > 59) { continue }

            let today = calendar.startOfDay(for: now)
            let dueDay = calendar.startOfDay(for: date)
            let days = calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0
            let timeText = hour.map { String(format: "%02d:%02d", $0, minute ?? 0) }
            return DueInfo(date: date, days: days, hasTime: hour != nil, time: timeText, isAoE: isAoE)
        }
        return nil
    }

    static func ago(_ iso: String?) -> String? {
        guard let iso, let date = parseISO(iso) else { return nil }
        let seconds = Date().timeIntervalSince(date)
        if seconds < 0 { return "刚刚" }
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) 小时前" }
        return "\(Int(seconds / 86_400)) 天前"
    }

    static func parseISO(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    /// Whether a note is a long document: too long, or written as a table, list, heading or code block.
    /// The web page puts such notes in a drawer instead of on the card (web/lib/doc.js).
    static func isDocNote(_ note: String?) -> Bool {
        let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        if text.count > 200 { return true }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|") || trimmed.hasPrefix("#") || trimmed.hasPrefix("```") { return true }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") { return true }
            if let first = trimmed.first, first.isNumber, trimmed.dropFirst().hasPrefix(". ") { return true }
        }
        return false
    }
}
