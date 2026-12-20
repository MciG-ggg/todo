import AppKit
import Foundation
import ServiceManagement

enum BoardFilter: String, CaseIterable, Identifiable {
    case today
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今天"
        case .all: return "全部"
        }
    }
}

/// What the "今天" control is listing. Clicking it again switches from one to the other.
enum TodayView: String {
    case open
    case done
}

/// What the main window's title bar is showing: the board, the same items grouped by project, or the reading list.
enum BoardView: String, CaseIterable, Identifiable {
    case board
    case projects
    case reading

    var id: String { rawValue }

    var title: String {
        switch self {
        case .board: return "看板"
        case .projects: return "项目"
        case .reading: return "阅读"
        }
    }
}

/// The short list's filter. It is its own object so changing it redraws only that list,
/// not the board window, the calendar or the header animation.
@MainActor
final class ListFilter: ObservableObject {
    @Published var filter: BoardFilter = .today
    @Published var todayView: TodayView = .open
}

/// What the number next to the menu bar icon counts.
enum CountMode: String, CaseIterable, Identifiable {
    case today
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今天"
        case .all: return "全部"
        }
    }
}

/// Which control opened the status menu. The menu is drawn in that window, next to that control.
enum MenuSource: String {
    case boardPill
    case boardAgent
    case menuBar
    case panel
    case boardCalendar
}

/// Where a just-closed item was showing, so the line is drawn in that list and not in one it was never in.
private struct StrikeHold {
    var today: Bool
    var all: Bool
    var agent: Bool
}

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var board: Board?
    @Published private(set) var errorText: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var addingReading = false
    @Published private(set) var closingReadings: Set<String> = []
    /// The article just marked read, while its 5-second undo is still on screen.
    @Published private(set) var readingUndo: ReadingUndo?
    private var readingUndoTask: Task<Void, Never>?
    private var undoingReading = false
    @Published private(set) var completing: Set<String> = []
    /// True while a new item is being sent, so a second Enter does not add it twice.
    @Published private(set) var isAdding = false
    /// Items whose title is drawing a line. The row stays until the line is finished.
    @Published private(set) var striking: Set<String> = []
    private var strikeHolds: [String: StrikeHold] = [:]
    private var strikeGeneration: [String: Int] = [:]
    private var strikeTasks: [String: Task<Void, Never>] = [:]
    @Published private(set) var actionNotice: String?
    /// Not published on AppState: the list observes this directly.
    let listFilter = ListFilter()
    @Published var page: DesktopPage = .board
    /// The window shows the board, the same items grouped by project, or the reading list.
    @Published var boardView: BoardView = .board
    /// Downloaded covers for the reading list, kept across redraws.
    let readingCovers = ReadingCoverStore()
    @Published private(set) var statusMenuItem: BoardItem?
    /// Which page the menu opens on. The status pill opens the menu; Edit opens the editor.
    @Published private(set) var statusMenuPage: StatusMenuPage = .menu
    /// Which control opened it, so the menu is drawn in that window and not in the others.
    @Published private(set) var statusMenuSource: MenuSource = .boardPill
    @Published var countMode: CountMode {
        didSet {
            UserDefaults.standard.set(countMode.rawValue, forKey: Self.countModeKey)
            notifySettingsObservers()
        }
    }
    @Published var expanded: Set<String> = []
    @Published var showDesktopPanel: Bool {
        didSet {
            UserDefaults.standard.set(showDesktopPanel, forKey: Self.panelKey)
            panelController?.setVisible(showDesktopPanel)
            notifySettingsObservers()
        }
    }
    @Published var launchAtLogin: Bool = false
    @Published private(set) var loginError: String?

    /// The controllers live outside AppState on purpose: they hold windows whose SwiftUI views
    /// hold AppState again, and AppState holding them would make a cycle that SwiftUI cannot
    /// tear down cleanly (it crashes in objc_retain while releasing the window).
    weak var panelController: DesktopPanelController?
    weak var windowController: DesktopWindowController?

    private static let panelKey = "TodoDesk.showDesktopPanel"
    private static let countModeKey = "TodoDesk.countMode"
    /// Told when the board changes. A plain list instead of a Combine subscription: a subscription
    /// holds the publisher, the publisher holds AppState, and the delayed callback then reads a
    /// freed object.
    private var boardObservers: [(id: Int, run: () -> Void)] = []
    /// Told when a setting that shows in the menu bar changes.
    private var settingsObservers: [(id: Int, run: () -> Void)] = []
    private var nextObserverID = 0
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var boardGeneration = 0
    private var refreshQueued = false

    var boardTitle: String { board?.theme?.title ?? "ToDo" }

    var boardTheme: BoardTheme { BoardTheme(board?.theme) }

    /// The sections as the desktop window shows them: every card, with the items the web page would
    /// keep in it (open ones first, then the closed ones theme.closedMode allows).
    var boardSections: [DisplaySection] {
        guard let board else { return [] }
        let theme = boardTheme
        return BoardLogic.sortedSections(board).compactMap { section in
            let allGroups = BoardLogic.groups(in: board, section: section.id)
            let groupViews = allGroups.compactMap { group -> DisplayGroup? in
                    let visible = BoardLogic.cardItems(in: board, group: group.id, theme: theme, hold: striking)
                guard !visible.isEmpty else { return nil }
                let showTitle = allGroups.count > 1 || group.title != section.title
                    let openCount = visible.filter { BoardLogic.openStatuses.contains($0.status) || striking.contains($0.id) }.count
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

    /// The items handed off to agents that are still running today, least recently checked first.
    var agentActiveItems: [BoardItem] {
        guard let board else { return [] }
        let active = board.items.filter { BoardLogic.agentActive($0) }
        let activeIDs = Set(active.map(\.id))
        let held = board.items.filter { item in
            striking.contains(item.id) && strikeHolds[item.id]?.agent == true && !activeIDs.contains(item.id)
        }
        return (active + held).sorted { ($0.agent?.lastSeen ?? "") < ($1.agent?.lastSeen ?? "") }
    }

    /// The projects, the way the web page's project view shows them.
    var projectViews: [DisplayProject] {
        guard let board else { return [] }
        return BoardLogic.projectViews(in: board, theme: boardTheme, hold: striking)
    }

    /// The items that have no project.
    var unassignedItems: [BoardItem] {
        guard let board else { return [] }
        let rest = board.items.filter { BoardLogic.projectName($0) == nil }
        return BoardLogic.projectItems(rest, theme: boardTheme, hold: striking)
    }

    func toggleProjects() {
        boardView = boardView == .projects ? .board : .projects
    }

    /// The unread articles, newest first.
    var readingList: [ReadingEntry] {
        (board?.extras?.readingList ?? []).filter { !$0.isRead }
    }

    struct ReadingFailure: Equatable {
        let url: String
        let message: String
    }

    /// A read article that can still be put back for a few seconds.
    struct ReadingUndo: Equatable {
        let url: String
        let title: String
    }

    enum ReadingOutcome {
        case added(ReadingEntry)
        case batch(added: [ReadingEntry], failures: [ReadingFailure])
        case failed(String)
    }

    /// Takes every http(s) link from the clipboard and adds them to the reading list.
    @discardableResult
    func addReadingFromClipboard() async -> ReadingOutcome {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        let links = ReadingLink.httpURLs(in: text)
        guard !links.isEmpty else {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = trimmed.isEmpty
                ? "剪贴板里没有文本或链接"
                : "剪贴板里没有 http(s) 链接：\(trimmed.prefix(80))"
            errorText = message
            actionNotice = nil
            return .failed(message)
        }
        if links.count == 1 { return await addReading(url: links[0]) }
        guard !addingReading else { return .failed("正在添加另一条链接") }
        addingReading = true
        boardGeneration += 1
        isLoading = false
        let generation = boardGeneration
        defer {
            addingReading = false
            if refreshQueued { refresh() }
        }

        var added: [ReadingEntry] = []
        var failures: [ReadingFailure] = []
        for link in links {
            switch await sendReading(url: link, title: nil, generation: generation) {
            case .added(let entry):
                added.append(entry)
            case .failed(let message):
                failures.append(ReadingFailure(url: link, message: message))
            case .batch:
                break
            }
        }

        let summary = "成功 \(added.count) 条，失败 \(failures.count) 条"
        if failures.isEmpty {
            errorText = nil
            actionNotice = summary
            clearNoticeLater()
        } else {
            if generation == boardGeneration {
                let details = failures.map { "\($0.url)：\($0.message)" }.joined(separator: "\n")
                errorText = "\(summary)\n\(details)"
            }
            actionNotice = added.isEmpty ? nil : summary
            if !added.isEmpty { clearNoticeLater() }
        }
        return .batch(added: added, failures: failures)
    }

    /// Sends one link to POST /api/reading. The board fetches the title, source and cover; the response is the new board.
    @discardableResult
    func addReading(url: String, title: String? = nil) async -> ReadingOutcome {
        let link = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ReadingLink.isHTTP(link) else {
            let message = "需要一个 http(s) 链接：\(link)"
            errorText = message
            actionNotice = nil
            return .failed(message)
        }
        guard !addingReading else { return .failed("正在添加另一条链接") }
        addingReading = true
        boardGeneration += 1
        isLoading = false
        let generation = boardGeneration
        defer {
            addingReading = false
            if refreshQueued { refresh() }
        }
        let outcome = await sendReading(url: link, title: title, generation: generation)
        switch outcome {
        case .added(let entry):
            if generation == boardGeneration { errorText = nil }
            actionNotice = "已加入阅读清单：\(entry.title)"
            clearNoticeLater()
        case .failed(let message):
            if generation == boardGeneration {
                errorText = message
                actionNotice = nil
            }
        case .batch:
            break
        }
        return outcome
    }

    private func sendReading(url link: String, title: String?, generation: Int) async -> ReadingOutcome {
        do {
            let board = try await TodoAPI.addReading(url: link, title: title)
            let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let entry = board.extras?.readingList?.first { $0.url == link }
                ?? board.extras?.readingList?.first
                ?? ReadingEntry(url: link, title: trimmedTitle.isEmpty ? link : trimmedTitle)
            let applies = generation == boardGeneration
            if applies {
                refreshQueued = false
                applyBoard(board)
                lastUpdated = Date()
                readingCovers.retryFailed()
                notifyBoardObservers()
            } else {
                refreshQueued = true
            }
            return .added(entry)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Marks one article read. It stays in the board data with readAt, but leaves the unread lists.
    @discardableResult
    func closeReading(url: String) async -> Bool {
        let link = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ReadingLink.isHTTP(link) else {
            let message = "需要一个 http(s) 链接：\(link)"
            errorText = message
            actionNotice = nil
            return false
        }
        guard !closingReadings.contains(link) else { return false }
        closingReadings.insert(link)
        boardGeneration += 1
        isLoading = false
        let generation = boardGeneration
        defer {
            closingReadings.remove(link)
            if refreshQueued && closingReadings.isEmpty { refresh() }
        }
        do {
            let board = try await TodoAPI.closeReading(url: link)
            let entry = board.extras?.readingList?.first { $0.url == link }
            if generation == boardGeneration {
                refreshQueued = false
                applyBoard(board)
                lastUpdated = Date()
                errorText = nil
                notifyBoardObservers()
            } else {
                refreshQueued = true
            }
            actionNotice = "已读完：\(entry?.title ?? link)"
            clearNoticeLater()
            readingUndoTask?.cancel()
            readingUndo = ReadingUndo(url: link, title: entry?.title ?? link)
            readingUndoTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                self?.readingUndo = nil
            }
            return true
        } catch {
            if generation == boardGeneration {
                errorText = error.localizedDescription
                actionNotice = nil
            }
            return false
        }
    }

    /// Puts the article just marked read back into the unread list.
    @discardableResult
    func undoCloseReading() async -> Bool {
        guard let undo = readingUndo, !undoingReading else { return false }
        undoingReading = true
        boardGeneration += 1
        isLoading = false
        let generation = boardGeneration
        defer {
            undoingReading = false
            if refreshQueued { refresh() }
        }
        do {
            let board = try await TodoAPI.unreadReading(url: undo.url)
            if generation == boardGeneration {
                refreshQueued = false
                applyBoard(board)
                lastUpdated = Date()
                errorText = nil
                notifyBoardObservers()
            } else {
                refreshQueued = true
            }
            readingUndoTask?.cancel()
            readingUndo = nil
            actionNotice = "已恢复未读：\(undo.title)"
            clearNoticeLater()
            return true
        } catch {
            if generation == boardGeneration {
                errorText = error.localizedDescription
                actionNotice = nil
            }
            return false
        }
    }

    /// Opens the main window on the reading list.
    func openReading() {
        boardView = .reading
        windowController?.show(page: .board)
    }

    /// Test hooks.
    func notifyBoardObserversForTest() {
        notifyBoardObservers()
    }

    var boardObserverCountForTest: Int {
        boardObservers.count
    }

    private func notifyBoardObservers() {
        for observer in boardObservers {
            observer.run()
        }
    }

    /// Registers a callback that runs whenever the board changes. The observer gets a token to
    /// remove itself with, so a controller that goes away does not stay in the list.
    func addBoardObserver(_ observer: @escaping () -> Void) -> ObserverToken {
        nextObserverID += 1
        let id = nextObserverID
        boardObservers.append((id: id, run: observer))
        return ObserverToken { [weak self] in
            self?.boardObservers.removeAll { $0.id == id }
        }
    }

    /// Registers a callback that runs whenever a menu bar setting changes.
    func addSettingsObserver(_ observer: @escaping () -> Void) -> ObserverToken {
        nextObserverID += 1
        let id = nextObserverID
        settingsObservers.append((id: id, run: observer))
        return ObserverToken { [weak self] in
            self?.settingsObservers.removeAll { $0.id == id }
        }
    }

    private func notifySettingsObservers() {
        for observer in settingsObservers {
            observer.run()
        }
    }

    /// Opens the status menu for an item, in the layer over the board.
    func openStatusMenu(for item: BoardItem, from source: MenuSource) {
        statusMenuPage = .menu
        statusMenuSource = source
        statusMenuItem = item
    }

    /// Opens the same menu already on the editor page.
    func openItemEditor(for item: BoardItem, from source: MenuSource) {
        statusMenuPage = .edit
        statusMenuSource = source
        statusMenuItem = item
    }

    func closeStatusMenu() {
        statusMenuItem = nil
        statusMenuPage = .menu
    }

    /// The copy of an item from the board held now. A menu can outlive the copy it opened with.
    func currentItem(_ item: BoardItem) -> BoardItem {
        board?.items.first { $0.id == item.id } ?? item
    }

    func groupTitle(for groupID: String) -> String? {
        board?.groups.first { $0.id == groupID }?.title
    }

    /// Where an item can be moved: "section · card", or just the section when the card stands for it.
    var cardChoices: [(id: String, title: String)] {
        guard let board else { return [] }
        return BoardLogic.cardChoices(in: board)
    }


    var openItems: [BoardItem] {
        board?.items.filter { BoardLogic.openStatuses.contains($0.status) } ?? []
    }

    var todayItems: [BoardItem] {
        guard let board else { return [] }
        return BoardLogic.todayItems(board, now: Date())
    }

    /// Done today, or checked in today. The "今天" control lists these when it is flipped.
    var todayDoneItems: [BoardItem] {
        guard let board else { return [] }
        return BoardLogic.finishedToday(board, now: Date())
    }

    var openCount: Int { openItems.count }
    var todayCount: Int { todayItems.count }
    var todayDoneCount: Int { todayDoneItems.count }

    /// The number next to the menu bar icon: today or all, whichever the user picked.
    var statusCount: Int {
        switch countMode {
        case .today: return todayCount
        case .all: return openCount
        }
    }

    /// The two numbers on the menu bar, for the chosen scope. The icon shows done, then still to do.
    var statusCounts: (undone: Int, done: Int) {
        switch countMode {
        case .today:
            return (todayCount, todayDoneCount)
        case .all:
            let done = board?.items.filter { $0.status == "done" }.count ?? 0
            return (openCount, done)
        }
    }

    var panelLevel: DesktopPanelController.Level {
        panelController?.level ?? .desktop
    }

    func togglePanelLevel() {
        panelController?.level = panelLevel == .floating ? .desktop : .floating
    }

    func setPanelLevel(_ level: DesktopPanelController.Level) {
        panelController?.level = level
    }

    func setCountMode(_ mode: CountMode) {
        countMode = mode
    }

    /// Clicking 今天: the first click shows today's list, and every click after that
    /// switches between 今天要做 and 今天做完.
    func pressToday() {
        if listFilter.filter == .today {
            listFilter.todayView = listFilter.todayView == .open ? .done : .open
        } else {
            listFilter.filter = .today
        }
    }

    func pressAll() {
        listFilter.filter = .all
    }

    var visibleItemIDs: Set<String> {
        switch listFilter.filter {
        case .today:
            let items = listFilter.todayView == .done ? todayDoneItems : todayItems
            return Set(items.map(\.id))
        case .all: return Set(openItems.map(\.id))
        }
    }

    /// The values the tests read. Writing them does not redraw the board window.
    var filter: BoardFilter {
        get { listFilter.filter }
        set { listFilter.filter = newValue }
    }

    var todayView: TodayView {
        get { listFilter.todayView }
        set { listFilter.todayView = newValue }
    }

    var displaySections: [DisplaySection] {
        guard let board else { return [] }
        return BoardLogic.sectionViews(board, itemIDs: visibleItemIDs.union(heldStrikeIDs))
    }

    /// The just-closed rows this short list was already showing.
    private var heldStrikeIDs: Set<String> {
        Set(striking.filter { id in
            guard let hold = strikeHolds[id] else { return false }
            switch listFilter.filter {
            case .today: return listFilter.todayView == .open && hold.today
            case .all: return hold.all
            }
        })
    }

    func isStriking(_ id: String) -> Bool {
        striking.contains(id)
    }

    var strikingIDs: Set<String> { striking }

    var updatedLabel: String {
        guard let lastUpdated else { return "还没连上" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "更新 \(formatter.string(from: lastUpdated))"
    }

    var revLabel: String {
        guard let board else { return "" }
        return "rev \(board.rev)"
    }

    init() {
        showDesktopPanel = (UserDefaults.standard.object(forKey: Self.panelKey) as? Bool) ?? true
        countMode = CountMode(rawValue: UserDefaults.standard.string(forKey: Self.countModeKey) ?? "") ?? .today
        launchAtLogin = SMAppService.mainApp.status == .enabled
        panelController?.configure(state: self)
        refresh()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit {
        timer?.invalidate()
        refreshTask?.cancel()
        noticeTask?.cancel()
        readingUndoTask?.cancel()
        for task in strikeTasks.values {
            task.cancel()
        }
    }

    func refresh() {
        if addingReading || undoingReading || !closingReadings.isEmpty {
            refreshQueued = true
            return
        }
        guard !isLoading, completing.isEmpty else {
            if !completing.isEmpty { refreshQueued = true }
            return
        }
        refreshQueued = false
        isLoading = true
        let generation = boardGeneration
        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let board = try await TodoAPI.fetch()
                guard generation == self.boardGeneration else { return }
                self.applyBoard(board)
                self.errorText = nil
                self.lastUpdated = Date()
                let stillThere = Set(board.items.map(\.id))
                self.expanded = self.expanded.intersection(stillThere)
                self.notifyBoardObservers()
            } catch {
                guard generation == self.boardGeneration else { return }
                self.errorText = error.localizedDescription
            }
            if generation == self.boardGeneration {
                self.isLoading = false
            }
        }
    }

    func complete(_ item: BoardItem) {
        guard !completing.contains(item.id) else { return }
        if item.repeatRule != nil {
            guard let state = BoardLogic.repeatState(item), state.scheduled, !state.doneToday else { return }
        }
        boardGeneration += 1
        isLoading = false
        completing.insert(item.id)
        Task { [weak self] in
            guard let self else { return }
            do {
                let board = try await TodoAPI.complete(item)
                self.applyBoard(board)
                self.lastUpdated = Date()
                self.errorText = nil
                self.expanded.remove(item.id)
                self.actionNotice = item.repeatRule == nil ? "已完成：\(item.title)" : "已打卡：\(item.title)"
                self.clearNoticeLater()
                self.notifyBoardObservers()
            } catch {
                self.errorText = error.localizedDescription
            }
            self.finishWrite(item.id)
        }
    }

    func setStatus(_ item: BoardItem, _ status: String) {
        change(item) { try await TodoAPI.setStatus(item, status) }
    }

    /// Changes the status and the field that goes with it: where the agent runs, who it waits on, why it was dropped.
    func setStatus(
        _ item: BoardItem,
        _ status: String,
        agentWhere: String? = nil,
        agentNote: String? = nil,
        waitingOn: String? = nil,
        reason: String? = nil
    ) {
        change(item) {
            try await TodoAPI.setStatus(item, status, agentWhere: agentWhere, agentNote: agentNote, waitingOn: waitingOn, reason: reason)
        }
    }

    /// Checks a recurring item in for today, or takes the check-in back.
    func toggleCheckIn(_ item: BoardItem, done: Bool) {
        change(item) { try await TodoAPI.checkIn(item, done: done) }
    }

    /// Checks a recurring item in on one day, or takes that day's check-in back.
    func checkIn(_ item: BoardItem, date: String, done: Bool) {
        change(item) { try await TodoAPI.checkIn(item, done: done, date: date) }
    }

    /// Writes the fields the editor changed. Empty strings clear a due date or a priority.
    func updateItem(_ item: BoardItem, fields: [String: Any]) {
        change(item) { try await TodoAPI.update(item, fields: fields) }
    }

    func moveItem(_ item: BoardItem, direction: String) {
        change(item) { try await TodoAPI.move(item, direction: direction) }
    }

    func addComment(_ item: BoardItem, text: String) {
        change(item) { try await TodoAPI.addComment(item, text: text) }
    }

    func deleteItem(_ item: BoardItem) {
        change(item) { try await TodoAPI.remove(item) }
    }

    /// Adds an item on a card. A project name is set only when one was given. Returns false when it was not added.
    @discardableResult
    func addItem(group: String, title: String, project: String? = nil) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = project?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, !group.isEmpty, !isAdding else { return false }
        isAdding = true
        defer { isAdding = false }
        boardGeneration += 1
        let generation = boardGeneration
        do {
            let board = try await TodoAPI.addItem(group: group, title: trimmed, project: named.isEmpty ? nil : named)
            guard generation == boardGeneration else { return false }
            applyBoard(board)
            lastUpdated = Date()
            errorText = nil
            actionNotice = "已添加：\(trimmed)"
            clearNoticeLater()
            notifyBoardObservers()
            return true
        } catch {
            guard generation == boardGeneration else { return false }
            errorText = error.localizedDescription
            return false
        }
    }

    /// One write: mark the item busy, send the change, put the fresh board back.
    private func change(_ item: BoardItem, _ send: @escaping () async throws -> Board) {
        guard !completing.contains(item.id) else { return }
        boardGeneration += 1
        isLoading = false
        completing.insert(item.id)
        Task { [weak self] in
            guard let self else { return }
            do {
                let board = try await send()
                self.applyBoard(board)
                self.lastUpdated = Date()
                self.errorText = nil
                self.notifyBoardObservers()
            } catch {
                self.errorText = error.localizedDescription
            }
            self.finishWrite(item.id)
        }
    }

    /// Notes that the agent item was looked at, so the board stops flagging it as stale.
    func markSeen(_ item: BoardItem) {
        guard !completing.contains(item.id) else { return }
        boardGeneration += 1
        isLoading = false
        completing.insert(item.id)
        Task { [weak self] in
            guard let self else { return }
            do {
                let board = try await TodoAPI.markSeen(item)
                self.applyBoard(board)
                self.lastUpdated = Date()
                self.errorText = nil
                self.notifyBoardObservers()
            } catch {
                self.errorText = error.localizedDescription
            }
            self.finishWrite(item.id)
        }
    }

    private func finishWrite(_ itemID: String) {
        completing.remove(itemID)
        if refreshQueued { refresh() }
    }

    private func clearNoticeLater() {
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.actionNotice = nil
        }
    }

    /// Puts a new board up. An item that just left the open states stays put long enough for the line to finish.
    private func applyBoard(_ board: Board) {
        noteStrikes(from: self.board, to: board)
        self.board = board
        readingCovers.sync(with: readingList)
    }

    private func noteStrikes(from old: Board?, to new: Board) {
        guard let old else { return }
        guard BoardMotion.animation(reduced: BoardMotion.reduceMotion, duration: BoardMotion.strikeDuration) != nil else { return }
        let before = Dictionary(old.items.map { ($0.id, $0.status) }, uniquingKeysWith: { current, _ in current })
        let today = Set(BoardLogic.todayItems(old).map(\.id))
        let open = Set(old.items.lazy.filter { BoardLogic.openStatuses.contains($0.status) }.map(\.id))
        for item in new.items {
            guard let status = before[item.id] else { continue }
            guard BoardLogic.shouldStrike(from: status, to: item.status) else { continue }
            beginStrike(item.id, today: today.contains(item.id), all: open.contains(item.id), agent: status == "agent")
        }
    }

    private func beginStrike(_ id: String, today: Bool, all: Bool, agent: Bool) {
        let generation = (strikeGeneration[id] ?? 0) + 1
        strikeGeneration[id] = generation
        strikeHolds[id] = StrikeHold(today: today, all: all, agent: agent)
        striking.insert(id)
        strikeTasks[id]?.cancel()
        strikeTasks[id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(BoardMotion.strikeHold * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            guard self.strikeGeneration[id] == generation else { return }
            self.striking.remove(id)
            self.strikeHolds[id] = nil
            self.strikeTasks[id] = nil
            self.strikeGeneration[id] = nil
        }
    }

    func openBoard() {
        NSWorkspace.shared.open(TodoCredentials.boardURL())
    }

    func toggleItem(_ id: String) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func quit() {
        NSApp.terminate(nil)
    }
}

/// A handle for an observer, so whoever registered it can take it out again.
struct ObserverToken {
    private let onCancel: () -> Void

    init(cancel: @escaping () -> Void) {
        self.onCancel = cancel
    }

    func cancel() {
        onCancel()
    }
}
