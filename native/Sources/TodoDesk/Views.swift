import AppKit
import SwiftUI

extension BoardItem {
    var statusColor: Color {
        switch status {
        case "doing": return .blue
        case "agent": return .purple
        case "waiting": return .orange
        case "done": return .green
        case "dropped": return .secondary
        default: return .secondary
        }
    }

    var priorityColor: Color {
        switch priority {
        case "high": return .red
        case "medium": return .orange
        case "low": return .secondary
        default: return .clear
        }
    }

    var priorityDot: Bool {
        priority == "high" || priority == "medium"
    }
}

struct MenuView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            BoardHeader(state: state)
            FilterBar(state: state)
            Divider()
            if let error = state.errorText {
                ErrorBanner(text: error)
            }
            ZStack(alignment: .bottom) {
                BoardList(state: state)
                if let notice = state.actionNotice {
                    NoticeToast(text: notice)
                        .frame(maxWidth: 330)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(.easeInOut(duration: 0.18), value: state.actionNotice)
            Divider()
            MenuFooter(state: state)
        }
        .frame(width: 372, height: 560)
        .background(Color.clear)
        .overlay {
            if let menuItem = state.statusMenuItem {
                StatusMenuLayer(item: menuItem, state: state) {
                    state.closeStatusMenu()
                }
            }
        }
    }
}

struct DesktopPanelView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "checklist")
                        .font(.system(size: 13, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.boardTitle)
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(state.openCount) 项未完成 · 今天 \(state.todayCount)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    state.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("刷新")
                Button {
                    state.showDesktopPanel = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("收起贴片")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            FilterBar(state: state, compact: true)
            Divider()
            if let error = state.errorText {
                ErrorBanner(text: error)
            }
            ZStack(alignment: .bottom) {
                BoardList(state: state, compact: true)
                if let notice = state.actionNotice {
                    NoticeToast(text: notice)
                        .frame(maxWidth: 300)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(.easeInOut(duration: 0.18), value: state.actionNotice)
            Divider()
            HStack(spacing: 6) {
                Button {
                    state.openBoard()
                } label: {
                    Label("打开看板", systemImage: "safari")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.borderless)
                Spacer()
                Button {
                    state.togglePanelLevel()
                } label: {
                    Image(systemName: state.panelLevel == .floating ? "square.3.layers.3d.top.filled" : "square.3.layers.3d.bottom.filled")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help(state.panelLevel == .floating ? "当前悬浮层：点一下放回桌面层" : "当前桌面层：点一下改成悬浮层")
                Text(state.updatedLabel)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .overlay {
            if let menuItem = state.statusMenuItem {
                StatusMenuLayer(item: menuItem, state: state) {
                    state.closeStatusMenu()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 6)
    }
}

struct BoardHeader: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
                Image(systemName: "checklist")
                    .font(.system(size: 14, weight: .semibold))
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text(state.boardTitle)
                    .font(.system(size: 15, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if state.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        guard state.board != nil else { return "正在连接看板…" }
        return "\(state.openCount) 项未完成 · 今天 \(state.todayCount) · \(state.updatedLabel) · \(state.revLabel)"
    }
}

struct FilterBar: View {
    @ObservedObject var state: AppState
    var compact = false

    var body: some View {
        Picker("筛选", selection: Binding(
            get: { state.filter },
            set: { state.filter = $0 }
        )) {
            Text("今天 \(state.todayCount)").tag(BoardFilter.today)
            Text("全部 \(state.openCount)").tag(BoardFilter.all)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(compact ? .small : .regular)
        .padding(.horizontal, compact ? 12 : 14)
        .padding(.bottom, compact ? 8 : 10)
    }
}

struct ErrorBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}

struct BoardList: View {
    @ObservedObject var state: AppState
    var compact = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: compact ? 10 : 14) {
                if state.displaySections.isEmpty {
                    EmptyState(hasBoard: state.board != nil, filter: state.filter)
                } else {
                    ForEach(state.displaySections) { section in
                        sectionView(section)
                    }
                }
            }
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 9 : 12)
        }
        .coordinateSpace(name: "board")
    }

    private func sectionView(_ section: DisplaySection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(section.title)
                    .font(.system(size: 12, weight: .semibold))
                Text("\(section.groups.reduce(0) { $0 + $1.items.count })")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 0.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                Spacer()
            }
            ForEach(section.groups) { group in
                if group.showTitle {
                    Text(group.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }
                VStack(spacing: 5) {
                    ForEach(group.items) { item in
                        ItemRow(state: state, item: item, compact: compact)
                    }
                }
            }
        }
    }
}

struct EmptyState: View {
    let hasBoard: Bool
    let filter: BoardFilter

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: hasBoard ? "checkmark.circle" : "wifi.exclamationmark")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text(hasBoard ? (filter == .today ? "今天没有要处理的。" : "没有未完成的条目。") : "正在连接 127.0.0.1:4404")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
    }
}

struct ItemRow: View {
    @ObservedObject var state: AppState
    let item: BoardItem
    var compact = false
    @State private var hovering = false

    private var expanded: Bool { state.expanded.contains(item.id) }
    private var due: DueInfo? { BoardLogic.dueInfo(item.due) }
    private var repeatState: RepeatState? { BoardLogic.repeatState(item) }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            CompleteButton(state: state, item: item, compact: compact)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if item.priorityDot {
                        Circle()
                            .fill(item.priorityColor)
                            .frame(width: 5, height: 5)
                            .offset(y: -1)
                    }
                    Text(item.title)
                        .font(.system(size: compact ? 11.5 : 12.5, weight: item.priority == "high" ? .semibold : .regular))
                        .lineLimit(expanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 3)
                    if let due {
                        DueBadge(info: due)
                    }
                }

                HStack(spacing: 5) {
                    Text(BoardLogic.statusLabel(item.status))
                        .foregroundStyle(item.statusColor)
                    if let repeatState {
                        Text("↻ \(repeatState.label)")
                        if repeatState.scheduled {
                            Text(repeatState.doneToday ? "今天已完成" : "今天还没做")
                                .foregroundStyle(repeatState.doneToday ? .green : .orange)
                        }
                    }
                    if let agent = item.agent?.place, item.status == "agent" {
                        Text("⚙ \(agent)")
                    }
                    if let waiting = item.waitingOn, item.status == "waiting" {
                        Text("等 \(waiting)")
                    }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if expanded {
                    detail
                } else if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { state.toggleItem(item.id) }
            .help(expanded ? "收起详情" : "展开详情")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, compact ? 6 : 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.055 : 0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .onHover { hovering = $0 }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let note = item.note, !note.isEmpty {
                Text(note)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let due {
                Text("截止 \(due.absolute)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(due.isOverdue ? .red : .secondary)
            }
            if let agentDetail {
                Text(agentDetail)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let repeatDetail {
                Text(repeatDetail.text)
                    .font(.system(size: 9.5))
                    .foregroundStyle(repeatDetail.warning ? Color.red : Color.secondary)
            }
            if let reason = item.reason, !reason.isEmpty, item.status == "dropped" {
                Text("原因：\(reason)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 1)
    }

    private var agentDetail: String? {
        guard let agent = item.agent else { return nil }
        var parts: [String] = []
        if let place = agent.place, !place.isEmpty { parts.append("挂在 \(place)") }
        if let since = BoardLogic.ago(agent.since) { parts.append("已挂 \(since)") }
        if let seen = BoardLogic.ago(agent.lastSeen) { parts.append("上次看 \(seen)") }
        if let note = agent.note, !note.isEmpty { parts.append(note) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var repeatDetail: (text: String, warning: Bool)? {
        guard let repeatState else { return nil }
        var parts: [String] = ["连续 \(repeatState.streak) \(repeatState.unit)"]
        let warning = !repeatState.missed.isEmpty
        if warning {
            parts.append("近 30 天逾期 \(repeatState.missed.count) 次")
            parts.append(repeatState.missed.prefix(3).map { String($0.suffix(5)) }.joined(separator: "、"))
        }
        return (parts.joined(separator: " · "), warning)
    }
}

struct CompleteButton: View {
    @ObservedObject var state: AppState
    let item: BoardItem
    var compact = false
    @State private var hovering = false

    private var recurring: RepeatState? { BoardLogic.repeatState(item) }
    private var doneToday: Bool { recurring?.doneToday ?? false }
    private var busy: Bool { state.completing.contains(item.id) }

    private var canComplete: Bool {
        guard let recurring else { return true }
        return recurring.scheduled && !recurring.doneToday
    }

    private var help: String {
        if doneToday { return "今天已打卡" }
        if let recurring, !recurring.scheduled { return "今天不用打卡；逾期记录去网页看" }
        return item.repeatRule == nil ? "标记完成" : "打卡：今天做完了"
    }

    var body: some View {
        ZStack {
            if busy {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.72)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 12 : 13))
                    .foregroundStyle(color)
            }
        }
        .frame(width: 17, height: 18)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !busy else { return }
            state.openStatusMenu(for: item)
        }
        .onHover { hovering = $0 }
        .help("改状态")
        .accessibilityLabel(help)
    }

    private var symbol: String {
        if doneToday { return "checkmark.circle.fill" }
        if let recurring, !recurring.scheduled { return "circle.dashed" }
        return hovering ? "checkmark.circle.fill" : "circle"
    }

    private var color: Color {
        if doneToday { return .green }
        if let recurring, !recurring.scheduled { return Color.secondary.opacity(0.45) }
        return hovering ? .green : item.statusColor
    }
}

struct NoticeToast: View {
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(text)
                .lineLimit(1)
        }
        .font(.system(size: 10.5))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(.regularMaterial))
        .overlay(Capsule().strokeBorder(Color.green.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.10), radius: 6, x: 0, y: 2)
    }
}

struct DueBadge: View {
    let info: DueInfo

    private var color: Color {
        if info.isOverdue { return .red }
        if info.days <= 1 { return .orange }
        return .secondary
    }

    var body: some View {
        Text(info.badge)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.12)))
            .fixedSize()
    }
}

struct MenuFooter: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 6) {
            FooterButton(title: "看板", symbol: "safari") { state.openBoard() }
            FooterButton(title: "窗口", symbol: "macwindow") { state.windowController?.show(page: .board) }
            FooterButton(title: "设置", symbol: "gearshape") { state.windowController?.show(page: .settings) }
            FooterButton(
                title: state.showDesktopPanel ? "收贴片" : "贴片",
                symbol: "rectangle.on.rectangle"
            ) {
                state.showDesktopPanel.toggle()
            }
            FooterButton(title: "刷新", symbol: "arrow.clockwise") { state.refresh() }
            Spacer()
            Menu {
                Toggle("登录时启动", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
                Toggle("贴片悬浮在应用上层", isOn: Binding(
                    get: { state.panelLevel == .floating },
                    set: { state.setPanelLevel($0 ? .floating : .desktop) }
                ))
                Toggle("菜单栏数字算今天", isOn: Binding(
                    get: { state.countMode == .today },
                    set: { state.setCountMode($0 ? .today : .all) }
                ))
                Divider()
                Button("打开看板") { state.openBoard() }
                Button("退出 TodoDesk") { state.quit() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(state.loginError ?? "更多")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct FooterButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
        }
        .buttonStyle(.plain)
    }
}

