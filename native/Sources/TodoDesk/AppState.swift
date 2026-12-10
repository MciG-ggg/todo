import AppKit
import Combine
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

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var board: Board?
    @Published private(set) var errorText: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var completing: Set<String> = []
    @Published private(set) var actionNotice: String?
    @Published var filter: BoardFilter = .today
    @Published var expanded: Set<String> = []
    @Published var showDesktopPanel: Bool {
        didSet {
            UserDefaults.standard.set(showDesktopPanel, forKey: Self.panelKey)
            panelController.setVisible(showDesktopPanel)
        }
    }
    @Published var launchAtLogin: Bool = false
    @Published private(set) var loginError: String?

    let panelController = DesktopPanelController()

    private static let panelKey = "TodoDesk.showDesktopPanel"
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var boardGeneration = 0

    var boardTitle: String { board?.theme?.title ?? "ToDo" }

    var openItems: [BoardItem] {
        board?.items.filter { BoardLogic.openStatuses.contains($0.status) } ?? []
    }

    var todayItems: [BoardItem] {
        guard let board else { return [] }
        return BoardLogic.todayItems(board, now: Date())
    }

    var openCount: Int { openItems.count }
    var todayCount: Int { todayItems.count }

    var panelLevel: DesktopPanelController.Level {
        panelController.level
    }

    func togglePanelLevel() {
        panelController.level = panelLevel == .floating ? .desktop : .floating
    }

    func setPanelLevel(_ level: DesktopPanelController.Level) {
        panelController.level = level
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
        launchAtLogin = SMAppService.mainApp.status == .enabled
        panelController.configure(state: self)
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
