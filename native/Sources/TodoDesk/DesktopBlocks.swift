import SwiftUI

/// A titled block in the same place the web page puts one: the title on the left, the card on the right.
struct SideBlock<Content: View>: View {
    let title: String
    let theme: BoardTheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        if theme.stacked {
            VStack(alignment: .leading, spacing: 12) {
                heading
                content()
            }
        } else {
            HStack(alignment: .top, spacing: 28) {
                heading.frame(width: 150, alignment: .leading)
                content().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var heading: some View {
        Text(title)
            .font(.system(size: 20, weight: .bold))
    }
}

/// The check-in table: one row per recurring item, one cell per day of the week.
struct CheckInBlock: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme
    @State private var offset = 0

    private var items: [BoardItem] {
        guard let board = state.board else { return [] }
        return board.items.filter { item in
            item.repeatRule != nil && BoardLogic.openStatuses.contains(item.status)
        }
    }

    var body: some View {
        if !items.isEmpty {
            SideBlock(title: "打卡", theme: theme) {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    dayHeader
                    ForEach(items) { item in
                        CheckInRow(item: item, days: days, state: state)
                    }
                }
                .animation(BoardMotion.list, value: offset)
                .padding(theme.compact ? 13 : 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }
        }
    }

    private var days: [Date] { BoardLogic.week(offset: offset) }

    private var header: some View {
        HStack(spacing: 8) {
            Text(range)
                .font(.system(size: 13, weight: .semibold))
            Button { withAnimation(BoardMotion.list) { offset -= 1 } } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.plain)
            Button("本周") { withAnimation(BoardMotion.list) { offset = 0 } }
                .buttonStyle(.plain)
                .font(.system(size: 12))
            Button { withAnimation(BoardMotion.list) { offset += 1 } } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.plain)
            Spacer()
            Text(summary)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// Weekday and date above each column, so a check is not just an anonymous box.
    private var dayHeader: some View {
        HStack(spacing: 6) {
            Color.clear.frame(width: 168, height: 1)
            ForEach(days, id: \.timeIntervalSince1970) { day in
                let today = BoardLogic.calendar.isDateInToday(day)
                VStack(spacing: 0) {
                    Text(Self.weekdayName(day))
                    Text("\(BoardLogic.calendar.component(.day, from: day))")
                        .monospacedDigit()
                }
                .font(.system(size: 11, weight: today ? .bold : .regular))
                .foregroundStyle(today ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private static func weekdayName(_ date: Date) -> String {
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        let index = BoardLogic.calendar.component(.weekday, from: date) - 1
        return names[max(0, min(6, index))]
    }

    private var range: String {
        guard let first = days.first, let last = days.last else { return "" }
        let calendar = BoardLogic.calendar
        let a = calendar.dateComponents([.month, .day], from: first)
        let b = calendar.dateComponents([.month, .day], from: last)
        return "\(a.month ?? 0)月\(a.day ?? 0)日 – \(b.month ?? 0)月\(b.day ?? 0)日"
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
        return missed > 0 ? "\(week)打了 \(got)/\(total) · 逾期 \(missed)" : "\(week)打了 \(got)/\(total)"
    }
}

struct CheckInRow: View {
    let item: BoardItem
    let days: [Date]
    @ObservedObject var state: AppState

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                if let label = BoardLogic.repeatState(item)?.label {
                    Text(label)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 168, alignment: .leading)
            ForEach(days, id: \.timeIntervalSince1970) { day in
                CheckInCell(item: item, day: day, state: state)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct CheckInCell: View {
    let item: BoardItem
    let day: Date
    @ObservedObject var state: AppState

    private var kind: String { BoardLogic.dayState(item, on: day) }

    var body: some View {
        Button(action: tap) {
            ZStack {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(foreground)
            }
            .frame(width: 26, height: 26)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(ring, lineWidth: kind == "today" ? 1.5 : 0))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .disabled(kind != "today" && kind != "done")
        .animation(BoardMotion.quick, value: kind)
        .help(help)
    }

    private func tap() {
        let key = BoardLogic.ymd(day)
        if kind == "today" {
            state.checkIn(item, date: key, done: true)
        } else if kind == "done" {
            state.checkIn(item, date: key, done: false)
        }
    }

    private var symbol: String {
        switch kind {
        case "done": return "checkmark"
        case "missed": return "xmark"
        case "rest", "before": return "minus"
        default: return "circle"
        }
    }

    private var foreground: Color {
        switch kind {
        case "done": return .primary
        case "missed": return .red
        case "today": return .primary
        default: return .secondary.opacity(0.7)
        }
    }

    private var fill: Color {
        if kind == "done" { return Color.primary.opacity(0.10) }
        if kind == "missed" { return Color.red.opacity(0.12) }
        return Color.primary.opacity(0.04)
    }

    private var ring: Color {
        kind == "today" ? Color.primary.opacity(0.75) : Color.clear
    }

    private var help: String {
        switch kind {
        case "done": return "取消这天的打卡"
        case "today": return "打卡"
        case "missed": return "过期没打卡，补不回来了"
        case "future": return "还没到"
        case "before": return "开始打卡之前"
        default: return "这天不用做"
        }
    }
}

/// The month calendar: due items sit on their day, and overdue open items are listed under it.
struct CalendarBlock: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme
    @State private var month = Date()

    var body: some View {
        SideBlock(title: "日历", theme: theme) {
            VStack(alignment: .leading, spacing: 10) {
                header
                VStack(spacing: 1) {
                    HStack(spacing: 1) {
                        ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { name in
                            Text(name)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(Color(nsColor: .controlBackgroundColor))
                        }
                    }
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        HStack(alignment: .top, spacing: 1) {
                            ForEach(week, id: \.timeIntervalSince1970) { day in
                                dayCell(day)
                            }
                        }
                    }
                }
                .background(Color.primary.opacity(0.12))
                .id(monthTitle)
                .transition(.opacity)
                if !overdue.isEmpty {
                    Text("已经过了截止")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.red)
                    ForEach(overdue, id: \.item.id) { entry in
                        chip(entry.item, overdue: true)
                    }
                }
            }
            .padding(theme.compact ? 13 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
    }

    private var dated: [(item: BoardItem, info: DueInfo)] {
        guard let board = state.board else { return [] }
        return board.items.compactMap { item in
            guard let info = BoardLogic.dueInfo(item.due) else { return nil }
            let open = BoardLogic.openStatuses.contains(item.status)
            let shown = open || (item.status == "done" && state.boardTheme.closedMode != "none")
            guard shown else { return nil }
            return (item, info)
        }
    }

    private var overdue: [(item: BoardItem, info: DueInfo)] {
        dated.filter { BoardLogic.openStatuses.contains($0.item.status) && $0.info.isOverdue }
    }

    private var monthCount: Int {
        dated.filter { entry in
            BoardLogic.openStatuses.contains(entry.item.status) && inMonth(entry.info.date)
        }.count
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(monthTitle)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            Button("今天") { withAnimation(BoardMotion.list) { month = Date() } }
                .buttonStyle(.plain)
                .font(.system(size: 12))
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 12)
            Text(monthSummary)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(height: 28)
    }

    private var monthTitle: String {
        let parts = BoardLogic.calendar.dateComponents([.year, .month], from: month)
        return String(format: "%d年%d月", parts.year ?? 0, parts.month ?? 0)
    }

    private var monthSummary: String {
        monthCount > 0 ? "这个月有 \(monthCount) 件到期" : "这个月没有到期的事"
    }

    private var weeks: [[Date]] {
        let cells = DueCalendar.cells(of: month)
        return stride(from: 0, to: cells.count, by: 7).map { start in
            Array(cells[start..<min(start + 7, cells.count)])
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let key = BoardLogic.ymd(day)
        let inThis = inMonth(day)
        let isToday = BoardLogic.calendar.isDateInToday(day)
        let entries = dated.filter { BoardLogic.ymd($0.info.date) == key }
        return VStack(alignment: .leading, spacing: 3) {
            Text(String(BoardLogic.calendar.component(.day, from: day)))
                .font(.system(size: 11, weight: isToday ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color(nsColor: .windowBackgroundColor) : (inThis ? Color.primary : Color.secondary))
                .frame(width: 22, height: 22)
                .background(Circle().fill(isToday ? Color.primary : Color.clear))
            ForEach(entries.prefix(3), id: \.item.id) { entry in
                chip(entry.item, overdue: entry.info.isOverdue)
            }
            if entries.count > 3 {
                Text("还有 \(entries.count - 3) 件")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(5)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
        .background(inThis ? Color(nsColor: .controlBackgroundColor) : Color.primary.opacity(0.04))
    }

    private func chip(_ item: BoardItem, overdue: Bool) -> some View {
        let closed = !BoardLogic.openStatuses.contains(item.status)
        let warn = overdue && !closed
        return Button {
            state.openStatusMenu(for: item, from: .boardCalendar)
        } label: {
            StrikeTitle(
                text: item.title,
                font: .system(size: 10),
                color: warn ? Color.red : ((closed && !state.isStriking(item.id)) ? Color.secondary : Color.primary),
                lineLimit: 1,
                expands: false,
                struck: closed,
                drawing: state.isStriking(item.id)
            )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(warn ? Color.red.opacity(0.16) : Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .background(
            AnchorProbe(
                active: state.statusMenuItem?.id == item.id && state.statusMenuSource == .boardCalendar,
                token: PillAnchorKey.key(.boardCalendar, item.id)
            )
        )
    }

    private func shift(_ delta: Int) {
        withAnimation(BoardMotion.list) {
            month = BoardLogic.calendar.date(byAdding: .month, value: delta, to: month) ?? month
        }
    }

    private func inMonth(_ date: Date) -> Bool {
        BoardLogic.calendar.isDate(date, equalTo: month, toGranularity: .month)
    }
}

/// "最近做完": done items listed by day. Check-ins stay in the check-in table.
struct RecentDoneBlock: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme
    @State private var span = 7

    var body: some View {
        let result = BoardLogic.recentDone(state.board ?? emptyBoard, span: span, except: state.strikingIDs)
        SideBlock(title: "最近做完", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                if result.days.isEmpty {
                    Text("这几天还没有做完的事。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                ForEach(result.days, id: \.key) { day in
                    Text("\(day.label)  \(day.items.count) 件")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(day.items) { item in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text(item.title)
                                .font(.system(size: 13))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(state.board.map { BoardLogic.cardLabel($0, groupID: item.group) } ?? "")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(BoardLogic.clock(item))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            state.openStatusMenu(for: item, from: .boardPill)
                        }
                    }
                }
                HStack(spacing: 12) {
                    if result.hasMore {
                        Button("再往前一周") { span += 7 }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                    }
                    if span > 7 {
                        Button("收起") { span = 7 }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(theme.compact ? 13 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
    }

    private var emptyBoard: Board {
        Board(rev: 0, sections: [], groups: [], items: [])
    }
}
