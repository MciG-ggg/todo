import Foundation

struct Board: Decodable {
    var version: Int?
    var rev: Int
    var updatedAt: String?
    var sections: [BoardSection]
    var groups: [BoardGroup]
    var items: [BoardItem]
    var places: [BoardPlace]?
    var theme: BoardTheme.ThemeFields?
    var extras: BoardExtras?
}

/// The board's extras: the reading list lives here (extras.readingList).
struct BoardExtras: Decodable {
    var readingList: [ReadingEntry]?

    private enum CodingKeys: String, CodingKey {
        case readingList
    }

    private struct MaybeReading: Decodable {
        let value: ReadingEntry?

        init(from decoder: Decoder) throws {
            value = try? ReadingEntry(from: decoder)
        }
    }

    /// A bad reading list must not make the whole board undecodable: a non-array becomes nil, and bad entries
    /// (missing url/title, or blank after trimming) are dropped one by one, like core/board.mjs readingEntry().
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let items = try? container.decode([MaybeReading].self, forKey: .readingList) else {
            readingList = nil
            return
        }
        readingList = items.compactMap(\.value).filter { entry in
            !entry.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// One article in the reading list. ``cover`` is a path on the board (/covers/<name>), served by the board itself.
struct ReadingEntry: Decodable, Identifiable, Equatable {
    var url: String
    var title: String
    var cover: String?
    var source: String?
    var addedAt: String?
    var readAt: String?

    var id: String { url }
    var isRead: Bool { !(readAt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(
        url: String,
        title: String,
        cover: String? = nil,
        source: String? = nil,
        addedAt: String? = nil,
        readAt: String? = nil
    ) {
        self.url = url
        self.title = title
        self.cover = cover
        self.source = source
        self.addedAt = addedAt
        self.readAt = readAt
    }
}

struct BoardPlace: Decodable {
    var name: String
    var lastUsed: String?
    var uses: Int?
    var addedAt: String?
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
    var project: String?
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
    var comments: [BoardComment]?

    enum CodingKeys: String, CodingKey {
        case id, group, title, status, priority, due, note, order
        case project
        case createdAt, updatedAt, doneAt, waitingOn, reason, agent, doneDates, comments
        case repeatRule = "repeat"
    }
}

struct BoardComment: Decodable, Identifiable {
    var ts: String
    var actor: String
    var text: String

    var id: String { "\(ts)-\(actor)-\(text)" }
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

/// A project: the items that carry its name, from every card.
struct DisplayProject: Identifiable {
    var id: String
    var name: String
    var items: [BoardItem]
    var openCount: Int
    /// When the project changed last; projects with more work come first, then the ones that moved last.
    var lastChange: String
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

    /// A line is drawn across the title only when an open item is done or dropped.
    /// A check-in does not change the status, and reopening takes the line off.
    static func shouldStrike(from: String, to: String) -> Bool {
        openStatuses.contains(from) && !openStatuses.contains(to)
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

    /// Recently used places first, then the most used, then the name. Same order as web/lib/places.js.
    static func placesByRecency(_ board: Board) -> [BoardPlace] {
        (board.places ?? []).sorted { left, right in
            let leftWhen = left.lastUsed ?? left.addedAt ?? ""
            let rightWhen = right.lastUsed ?? right.addedAt ?? ""
            if leftWhen != rightWhen { return leftWhen > rightWhen }
            if (left.uses ?? 0) != (right.uses ?? 0) { return (left.uses ?? 0) > (right.uses ?? 0) }
            return left.name < right.name
        }
    }

    /// The places offered while handing an item to an agent. A typed fragment filters them.
    static func placeOptions(_ board: Board, typed: String = "", limit: Int = 6) -> [String] {
        let names = placesByRecency(board).map(\.name)
        let query = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [String]
        if query.isEmpty || names.contains(query) {
            matched = names
        } else {
            matched = names.filter { $0.localizedCaseInsensitiveContains(query) }
        }
        return Array(matched.prefix(limit))
    }

    /// The project of an item, if it has one. The project is only a name on the item: it stays in its card.
    static func projectName(_ item: BoardItem) -> String? {
        let name = (item.project ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// The projects as the project view shows them: the ones with the most unfinished work first, then the ones that
    /// changed last, then by name. The items of a project come from every card: the open ones first (priority, then the
    /// nearest deadline, then the most recent change), the closed ones after, newest first.
    static func projectViews(in board: Board, theme: BoardTheme, now: Date = Date(), hold: Set<String> = []) -> [DisplayProject] {
        var grouped: [String: [BoardItem]] = [:]
        for item in board.items {
            guard let name = projectName(item) else { continue }
            grouped[name, default: []].append(item)
        }
        return grouped.map { name, items in
            let shown = projectItems(items, theme: theme, now: now, hold: hold)
            return DisplayProject(
                id: name,
                name: name,
                items: shown,
                openCount: shown.filter { openStatuses.contains($0.status) || hold.contains($0.id) }.count,
                lastChange: items.map(changedAt).max() ?? ""
            )
        }
        .sorted {
            if $0.openCount != $1.openCount { return $0.openCount > $1.openCount }
            if $0.lastChange != $1.lastChange { return $0.lastChange > $1.lastChange }
            return $0.name < $1.name
        }
    }

    /// The items of a project, in the order the project view shows them: the open ones first (priority, then the nearest
    /// deadline, then the most recent change), the closed ones after, newest first.
    static func projectItems(_ items: [BoardItem], theme: BoardTheme, now: Date = Date(), hold: Set<String> = []) -> [BoardItem] {
        let open = items
            .filter { openStatuses.contains($0.status) || hold.contains($0.id) }
            .sorted {
                let left = priorityRank[$0.priority ?? ""] ?? 3
                let right = priorityRank[$1.priority ?? ""] ?? 3
                if left != right { return left < right }
                let leftDue = deadline($0, now: now)
                let rightDue = deadline($1, now: now)
                if leftDue != rightDue { return leftDue < rightDue }
                return changedAt($0) > changedAt($1)
            }
        let closed = visibleClosed(items, theme: theme, now: now).filter { !hold.contains($0.id) }
        return open + closed
    }

    /// The project names in the order the project view shows them.
    static func projectNames(in board: Board) -> [String] {
        projectViews(in: board, theme: BoardTheme()).map(\.name)
    }

    /// The project names offered while picking one: a typed fragment filters them.
    static func projectOptions(in board: Board, typed: String = "", limit: Int = 6) -> [String] {
        let names = projectNames(in: board)
        let query = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [String]
        if query.isEmpty || names.contains(query) {
            matched = names
        } else {
            matched = names.filter { $0.localizedCaseInsensitiveContains(query) }
        }
        return Array(matched.prefix(limit))
    }

    /// What a card is called: the section's name when the card stands for it, otherwise the card's own name.
    static func cardLabel(in board: Board, group: String) -> String? {
        guard let card = board.groups.first(where: { $0.id == group }) else { return nil }
        let section = board.sections.first { $0.id == card.section }
        if card.plain == true || card.title == section?.title { return section?.title }
        return card.title
    }

    /// Where an item can be put: "section · card", or just the section when the card stands for it.
    /// Hidden sections are left out, the same way the board leaves them out.
    static func cardChoices(in board: Board) -> [(id: String, title: String)] {
        sortedSections(board).flatMap { section in
            groups(in: board, section: section.id).map { group in
                let stands = group.plain == true || group.title == section.title
                let title = stands ? section.title : "\(section.title) · \(group.title)"
                return (group.id, title)
            }
        }
    }

    /// The card a new item lands on when it is not added from a particular card.
    /// The today list prefers a card in a section called 今天 or 今日, because that is what the list shows.
    static func defaultAddGroup(in board: Board, preferToday: Bool) -> String? {
        if preferToday {
            let today = sortedSections(board).first {
                $0.title.contains("今天") || $0.title.contains("今日")
            }
            if let today, let group = groups(in: board, section: today.id).first {
                return group.id
            }
        }
        return cardChoices(in: board).first?.id
    }

    /// The card a new item in a project lands on: the card of the item that changed last, if that card is still there.
    static func recentGroup(among items: [BoardItem], in board: Board) -> String? {
        let known = Set(cardChoices(in: board).map(\.id))
        let recent = items
            .filter { known.contains($0.group) }
            .max { ($0.updatedAt ?? "") < ($1.updatedAt ?? "") }
        return recent?.group ?? cardChoices(in: board).first?.id
    }

    /// When an item last changed.
    private static func changedAt(_ item: BoardItem) -> String {
        item.updatedAt ?? ""
    }

    /// When an item is due; an item without a deadline goes last.
    private static func deadline(_ item: BoardItem, now: Date) -> TimeInterval {
        guard let due = dueInfo(item.due, now: now) else { return .greatestFiniteMagnitude }
        return due.date.timeIntervalSince1970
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
    /// `hold` keeps an item that just closed in its old place until the line across the title has finished.
    static func cardItems(in board: Board, group: String, theme: BoardTheme, now: Date = Date(), hold: Set<String> = []) -> [BoardItem] {
        let all = items(in: board, group: group)
        let open = all.filter { openStatuses.contains($0.status) || hold.contains($0.id) }
        let closed = visibleClosed(all, theme: theme, now: now).filter { !hold.contains($0.id) }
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

    /// Open items for the "today" list. A recurring item appears only when it is scheduled
    /// today and not checked in for today; checked-in items show under finishedToday.
    static func todayItems(_ board: Board, now: Date = Date()) -> [BoardItem] {
        let todaySectionIDs = Set(
            sortedSections(board)
                .filter { $0.title.contains("今天") || $0.title.contains("今日") }
                .map(\.id)
        )
        let sectionOfGroup = Dictionary(uniqueKeysWithValues: board.groups.map { ($0.id, $0.section) })
        return board.items.filter { item in
            guard openStatuses.contains(item.status) else { return false }
            if let state = repeatState(item, now: now) {
                return state.scheduled && !state.doneToday
            }
            if item.status == "doing" { return true }
            if let section = sectionOfGroup[item.group], todaySectionIDs.contains(section) { return true }
            if let due = dueInfo(item.due, now: now), due.days <= 0 { return true }
            if item.status == "agent" && agentActive(item, now: now) { return true }
            return false
        }
    }

    /// Finished today: marked done today, or a recurring item checked in for today.
    static func finishedToday(_ board: Board, now: Date = Date()) -> [BoardItem] {
        let today = ymd(now)
        return board.items.filter { item in
            if item.status == "done" {
                let stamp = closedAt(item)
                guard stamp > 0 else { return false }
                return ymd(Date(timeIntervalSince1970: stamp)) == today
            }
            return repeatState(item, now: now)?.doneToday == true
        }
    }

    /// Seven days, Monday first. offset 0 is this week.
    static func week(offset: Int, now: Date = Date()) -> [Date] {
        let start = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: start)
        let back = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -back + offset * 7, to: start) ?? start
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    /// One cell of the check-in table. Same states as web/lib/repeat.js dayState.
    static func dayState(_ item: BoardItem, on date: Date, now: Date = Date()) -> String {
        guard repeatState(item, now: now) != nil, let rule = item.repeatRule else { return "rest" }
        let day = calendar.startOfDay(for: date)
        if !rule.days.contains(jscalendarWeekday(day)) { return "rest" }
        let key = ymd(day)
        if (item.doneDates ?? []).contains(key) { return "done" }
        if let start = startedOn(item), key < start { return "before" }
        if key > stateKey(item, now: now) { return "future" }
        if key < stateKey(item, now: now) { return "missed" }
        return "today"
    }

    /// The recurring item's "today", which can still be yesterday before its refresh time.
    static func stateKey(_ item: BoardItem, now: Date = Date()) -> String {
        guard let rule = item.repeatRule else { return ymd(now) }
        return ymd(repeatDay(rule, now: now))
    }

    /// What a card is called next to a done item: the section name when the card stands for it.
    static func cardLabel(_ board: Board, groupID: String) -> String {
        guard let group = board.groups.first(where: { $0.id == groupID }) else { return "" }
        let section = board.sections.first { $0.id == group.section }
        if group.plain == true || group.title == section?.title {
            return section?.title ?? group.title
        }
        return group.title
    }

    /// Done items of the last `span` days, newest day first. Check-ins are not included.
    static func recentDone(_ board: Board, span: Int, now: Date = Date(), except: Set<String> = []) -> (days: [(key: String, label: String, items: [BoardItem])], hasMore: Bool) {
        let done = board.items.filter { $0.status == "done" && !except.contains($0.id) && closedAt($0) > 0 }
        let start = calendar.startOfDay(for: now)
        var days: [(key: String, label: String, items: [BoardItem])] = []
        for back in 0..<max(span, 1) {
            guard let day = calendar.date(byAdding: .day, value: -back, to: start) else { continue }
            let key = ymd(day)
            let items = done
                .filter { ymd(Date(timeIntervalSince1970: closedAt($0))) == key }
                .sorted { closedAt($0) > closedAt($1) }
            guard !items.isEmpty else { continue }
            days.append((key, dayLabel(day, back: back), items))
        }
        let earliest = calendar.date(byAdding: .day, value: -(max(span, 1) - 1), to: start) ?? start
        let hasMore = done.contains { closedAt($0) < earliest.timeIntervalSince1970 }
        return (days, hasMore)
    }

    static func dayLabel(_ date: Date, back: Int) -> String {
        if back == 0 { return "今天" }
        if back == 1 { return "昨天" }
        let parts = calendar.dateComponents([.month, .day, .weekday], from: date)
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        let weekday = names[max(0, min(6, (parts.weekday ?? 1) - 1))]
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日 周\(weekday)"
    }

    static func clock(_ item: BoardItem) -> String {
        let stamp = closedAt(item)
        guard stamp > 0 else { return "" }
        let parts = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: stamp))
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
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
