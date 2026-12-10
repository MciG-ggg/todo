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

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var board: Board?
    @Published private(set) var errorText: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var completing: Set<String> = []
    @Published private(set) var actionNotice: String?
    @Published var filter: BoardFilter = .today
    @Published var page: DesktopPage = .board
    @Published private(set) var statusMenuItem: BoardItem?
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
                let visible = BoardLogic.cardItems(in: board, group: group.id, theme: theme)
                guard !visible.isEmpty else { return nil }
                let showTitle = allGroups.count > 1 || group.title != section.title
                let openCount = visible.filter { BoardLogic.openStatuses.contains($0.status) }.count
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
        return board.items
            .filter { BoardLogic.agentActive($0) }
            .sorted { ($0.agent?.lastSeen ?? "") < ($1.agent?.lastSeen ?? "") }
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
    func openStatusMenu(for item: BoardItem) {
        statusMenuItem = item
    }

    func closeStatusMenu() {
        statusMenuItem = nil
    }

    func groupTitle(for groupID: String) -> String? {
        board?.groups.first { $0.id == groupID }?.title
    }


    var openItems: [BoardItem] {
        board?.items.filter { BoardLogic.openStatuses.contains($0.status) } ?? []
    }

    var todayItems: [BoardItem] {
        guard let board else { return [] }
        return BoardLogic.todayItems(board, now: Date())
    }

    var openCount: Int { openItems.count }
    var todayCount: Int { todayItems.count }

    /// The number next to the menu bar icon: today or all, whichever the user picked.
    var statusCount: Int {
        switch countMode {
        case .today: return todayCount
        case .all: return openCount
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

    var visibleItemIDs: Set<String> {
        switch filter {
        case .today: return Set(todayItems.map(\.id))
        case .all: return Set(openItems.map(\.id))
        }
    }

    var displaySections: [DisplaySection] {
        guard let board else { return [] }
        return BoardLogic.sectionViews(board, itemIDs: visibleItemIDs)
    }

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
    }

    func refresh() {
        guard !isLoading, completing.isEmpty else { return }
        isLoading = true
        let generation = boardGeneration
        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let board = try await TodoAPI.fetch()
                guard generation == self.boardGeneration else { return }
                self.board = board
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
                self.board = board
                self.lastUpdated = Date()
                self.errorText = nil
                self.expanded.remove(item.id)
                self.actionNotice = item.repeatRule == nil ? "已完成：\(item.title)" : "已打卡：\(item.title)"
                self.clearNoticeLater()
                self.notifyBoardObservers()
            } catch {
                self.errorText = error.localizedDescription
            }
            self.completing.remove(item.id)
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
                self.board = board
                self.lastUpdated = Date()
                self.errorText = nil
                self.notifyBoardObservers()
            } catch {
                self.errorText = error.localizedDescription
            }
            self.completing.remove(item.id)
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
                self.board = board
                self.lastUpdated = Date()
                self.errorText = nil
                self.notifyBoardObservers()
            } catch {
                self.errorText = error.localizedDescription
            }
            self.completing.remove(item.id)
        }
    }

    private func clearNoticeLater() {
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.actionNotice = nil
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
