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

#if DEBUG
/// Offscreen layout checks read the frames of the popover's fixed bottom sections in the "board" space.
struct MenuFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}
#endif

private extension View {
    @ViewBuilder
    func menuFrameProbe(_ name: String) -> some View {
#if DEBUG
        background(GeometryReader { geometry in
            Color.clear.preference(key: MenuFramesKey.self, value: [name: geometry.frame(in: .named("board"))])
        })
#else
        self
#endif
    }
}

struct MenuView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            BoardHeader(state: state)
            FilterBar(state: state, selection: state.listFilter)
            Divider()
            if let error = state.errorText {
                ErrorBanner(text: error)
            }
            AddItemRow(state: state, preferToday: state.listFilter.filter == .today)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            ZStack(alignment: .bottom) {
                BoardList(state: state, selection: state.listFilter, source: .menuBar, checkIn: true)
                if let notice = state.actionNotice {
                    NoticeToast(text: notice)
                        .frame(maxWidth: 330)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(.easeInOut(duration: 0.18), value: state.actionNotice)
            .menuFrameProbe("list")
            Divider()
            MenuReadingSection(state: state)
                .menuFrameProbe("reading")
            Divider()
            MenuFooter(state: state)
                .menuFrameProbe("footer")
        }
        .frame(width: 372, height: 560)
        .background(Color.clear)
        .coordinateSpace(name: "board")
        .overlayPreferenceValue(PillAnchorKey.self) { anchors in
            Group {
                if let menuItem = state.statusMenuItem, state.statusMenuSource == .menuBar {
                    let token = PillAnchorKey.key(.menuBar, menuItem.id)
                    StatusMenuLayer(item: menuItem, state: state, anchor: anchors[token] ?? .zero) {
                        state.closeStatusMenu()
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                }
            }
            .animation(BoardMotion.quick, value: state.statusMenuItem?.id)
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

            FilterBar(state: state, selection: state.listFilter, compact: true)
            Divider()
            if let error = state.errorText {
                ErrorBanner(text: error)
            }
            AddItemRow(state: state, compact: true, preferToday: state.listFilter.filter == .today)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
            ZStack(alignment: .bottom) {
                BoardList(state: state, selection: state.listFilter, compact: true, source: .panel)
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
        .coordinateSpace(name: "board")
        .overlayPreferenceValue(PillAnchorKey.self) { anchors in
            Group {
                if let menuItem = state.statusMenuItem, state.statusMenuSource == .panel {
                    let token = PillAnchorKey.key(.panel, menuItem.id)
                    StatusMenuLayer(item: menuItem, state: state, anchor: anchors[token] ?? .zero) {
                        state.closeStatusMenu()
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                }
            }
            .animation(BoardMotion.quick, value: state.statusMenuItem?.id)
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
    @ObservedObject var selection: ListFilter
    var compact = false

    var body: some View {
        HStack(spacing: 0) {
            filterButton(
                selection.todayView == .done ? "今天做完 \(state.todayDoneCount)" : "今天要做 \(state.todayCount)",
                on: selection.filter == .today
            ) {
                state.pressToday()
            }
            filterButton("全部 \(state.openCount)", on: selection.filter == .all) {
                state.pressAll()
            }
        }
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .animation(BoardMotion.quick, value: selection.filter)
        .animation(BoardMotion.quick, value: selection.todayView)
        .padding(.horizontal, compact ? 12 : 14)
        .padding(.bottom, compact ? 8 : 10)
    }

    private func filterButton(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 11 : 12, weight: on ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: compact ? 28 : 32)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(on ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                        .padding(2)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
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
    @ObservedObject var selection: ListFilter
    var compact = false
    var source: MenuSource = .menuBar
    /// The menu-bar popover keeps the weekly check-in here. The desktop sticker does not.
    var checkIn = false

    private var showCheckIn: Bool {
        checkIn && selection.filter == .today && !checkInItems.isEmpty
    }

    private var checkInItems: [BoardItem] {
        state.board?.items.filter { item in
            BoardLogic.openStatuses.contains(item.status) && !(item.repeatRule?.days ?? []).isEmpty
        } ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 10 : 14) {
                if showCheckIn {
                    MenuCheckIn(state: state, items: checkInItems)
                }
                if state.displaySections.isEmpty {
                    if showCheckIn {
                        Text(selection.todayView == .done ? "今天还没有做完的。" : "今天没有别的要处理的。")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    } else {
                        EmptyState(hasBoard: state.board != nil, filter: selection.filter, todayView: selection.todayView)
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: compact ? 10 : 14) {
                        ForEach(state.displaySections) { section in
                            sectionView(section)
                        }
                    }
                }
            }
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 9 : 12)
        }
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
                        ItemRow(state: state, item: item, compact: compact, source: source)
                    }
                }
            }
        }
    }
}

struct EmptyState: View {
    let hasBoard: Bool
    let filter: BoardFilter
    var todayView: TodayView = .open

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: hasBoard ? "checkmark.circle" : "wifi.exclamationmark")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
    }

    private var message: String {
        guard hasBoard else { return "正在连接 127.0.0.1:4404" }
        if filter == .all { return "没有未完成的条目。" }
        return todayView == .done ? "今天还没有做完的。" : "今天没有要处理的。"
    }
}

/// Weekly check-in for the menu-bar popover. Same rules as the web table: click today to check in,
/// click a finished day to undo, and a missed or future day cannot be filled in.
struct MenuCheckIn: View {
    @ObservedObject var state: AppState
    let items: [BoardItem]
    @State private var offset = 0

    private var days: [Date] { BoardLogic.week(offset: offset) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            dayHeader
            ForEach(items) { item in
                row(item)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("打卡")
                .font(.system(size: 12, weight: .semibold))
            Text(range)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button { withAnimation(BoardMotion.list) { offset -= 1 } } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help("上一周")
            Button("本周") { withAnimation(BoardMotion.list) { offset = 0 } }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: offset == 0 ? .semibold : .regular))
                .disabled(offset == 0)
            Button { withAnimation(BoardMotion.list) { offset += 1 } } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help("下一周")
            Spacer(minLength: 4)
            Text(summary)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var dayHeader: some View {
        HStack(spacing: 2) {
            Color.clear.frame(width: 86, height: 1)
            ForEach(days, id: \.timeIntervalSince1970) { day in
                let today = BoardLogic.calendar.isDateInToday(day)
                VStack(spacing: 0) {
                    Text(Self.weekdayName(day))
                    Text("\(BoardLogic.calendar.component(.day, from: day))")
                        .monospacedDigit()
                }
                .font(.system(size: 9, weight: today ? .bold : .regular))
                .foregroundStyle(today ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ item: BoardItem) -> some View {
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(.system(size: 11.5))
                    .lineLimit(1)
                if let note = caption(item) {
                    Text(note)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 86, alignment: .leading)
            ForEach(days, id: \.timeIntervalSince1970) { day in
                CheckInCell(item: item, day: day, state: state)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func caption(_ item: BoardItem) -> String? {
        guard let repeatState = BoardLogic.repeatState(item) else { return nil }
        if repeatState.streak > 0 { return "\(repeatState.label) · 连续 \(repeatState.streak)" }
        return repeatState.label
    }

    private static func weekdayName(_ date: Date) -> String {
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        let index = BoardLogic.calendar.component(.weekday, from: date) - 1
        return names[max(0, min(6, index))]
    }

    private var range: String {
        guard let first = days.first, let last = days.last else { return "" }
        let calendar = BoardLogic.calendar
        let start = calendar.dateComponents([.month, .day], from: first)
        let end = calendar.dateComponents([.month, .day], from: last)
        return "\(start.month ?? 0)月\(start.day ?? 0)日–\(end.month ?? 0)月\(end.day ?? 0)日"
    }

    private var summary: String {
        var total = 0
        var got = 0
        var missed = 0
        for item in items {
            for day in days {
                switch BoardLogic.dayState(item, on: day) {
                case "done": total += 1; got += 1
                case "today": total += 1
                case "missed": total += 1; missed += 1
                case "future": total += 1
                default: break
                }
            }
        }
        let week = offset == 0 ? "这周" : "那周"
        return missed > 0 ? "\(week) \(got)/\(total) · 逾期 \(missed)" : "\(week) \(got)/\(total)"
    }
}

struct ItemRow: View {
    @ObservedObject var state: AppState
    let item: BoardItem
    var compact = false
    var source: MenuSource = .menuBar
    @State private var hovering = false

    private var expanded: Bool { state.expanded.contains(item.id) }
    private var due: DueInfo? { BoardLogic.dueInfo(item.due) }
    private var repeatState: RepeatState? { BoardLogic.repeatState(item) }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            CompleteButton(state: state, item: item, compact: compact, source: source)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if item.priorityDot {
                        Circle()
                            .fill(item.priorityColor)
                            .frame(width: 5, height: 5)
                            .offset(y: -1)
                    }
                    StrikeTitle(
                        text: item.title,
                        font: .system(size: compact ? 11.5 : 12.5, weight: item.priority == "high" ? .semibold : .regular),
                        lineLimit: expanded ? nil : 2,
                        struck: item.status == "done" || item.status == "dropped",
                        drawing: state.isStriking(item.id)
                    )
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
                    if let count = item.comments?.count, count > 0 {
                        Text("💬 \(count)")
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
            if let comments = item.comments, !comments.isEmpty {
                ForEach(comments.suffix(3).reversed()) { comment in
                    Text("\(comment.actor)：\(comment.text)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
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
    var source: MenuSource = .menuBar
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
        .background(
            AnchorProbe(
                active: state.statusMenuItem?.id == item.id && state.statusMenuSource == source,
                token: PillAnchorKey.key(source, item.id)
            )
        )
        .onTapGesture {
            guard !busy else { return }
            state.openStatusMenu(for: item, from: source)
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

