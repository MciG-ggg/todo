import SwiftUI

/// Which page of the status menu is showing. The pill opens the menu; Edit opens the editor.
enum StatusMenuPage {
    case menu
    case edit
}

/// The menu the status pill opens, the same one the web page shows: the six statuses with the current one
/// marked, a check-in at the top for recurring items, then the due date, the repeat rule and edit.
struct StatusMenu: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let close: () -> Void

    private enum Page: Equatable {
        case menu
        case ask(String)
        case due
        case repeatRule
        case edit
    }

    @State private var page: Page

    init(item: BoardItem, state: AppState, close: @escaping () -> Void, startOnEditor: Bool = false) {
        self.item = item
        self.state = state
        self.close = close
        _page = State(initialValue: startOnEditor ? .edit : .menu)
    }

    private var repeatState: RepeatState? { BoardLogic.repeatState(current) }
    private var canCheckIn: Bool { StatusMenuRules.canCheckIn(current) }
    private var current: BoardItem { state.currentItem(item) }

    var body: some View {
        Group {
            switch page {
            case .menu:
                menu
            case .ask(let status):
                AskView(item: current, state: state, status: status, close: close)
            case .due:
                DueEditor(item: current, state: state, close: close)
            case .repeatRule:
                RepeatEditor(item: current, state: state, close: close)
            case .edit:
                ItemEditor(item: current, state: state, close: close)
            }
        }
        .padding(6)
        .frame(width: pageWidth)
        .animation(BoardMotion.quick, value: page)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 4)
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            if canCheckIn {
                MenuRow(
                    symbol: "checkmark",
                    label: StatusMenuRules.checkInLabel(current),
                    state: state
                ) {
                    checkIn()
                }
                Divider().padding(.vertical, 4)
            }

            ForEach(StatusMenuRules.statuses(for: current), id: \.self) { status in
                MenuRow(
                    symbol: BoardLogic.statusSymbol(status),
                    label: BoardLogic.statusLabel(status),
                    current: current.status == status,
                    state: state
                ) {
                    pick(status)
                }
            }

            Divider().padding(.vertical, 4)

            if StatusMenuRules.showsDue(current) {
                MenuRow(symbol: "calendar", label: StatusMenuRules.dueLabel(current), state: state) {
                    page = .due
                }
            }
            MenuRow(symbol: "repeat", label: StatusMenuRules.repeatLabel(current), state: state) {
                page = .repeatRule
            }
            MenuRow(symbol: "pencil", label: "编辑", state: state) {
                page = .edit
            }
        }
    }

    private var pageWidth: CGFloat {
        switch page {
        case .menu: return 210
        case .ask: return 230
        case .due, .repeatRule: return 268
        case .edit: return 300
        }
    }

    private func pick(_ status: String) {
        if status == current.status {
            close()
            return
        }
        // Agent, waiting and dropped ask one more question before the change.
        if StatusMenuRules.asksBeforeChanging(to: status) {
            page = .ask(status)
            return
        }
        state.setStatus(current, status)
        close()
    }

    private func checkIn() {
        guard let repeatState else { return }
        state.toggleCheckIn(current, done: !repeatState.doneToday)
        close()
    }
}

/// One line of the menu: the icon, the label, and "当前" on the state that is already set.
struct MenuRow: View {
    let symbol: String
    let label: String
    var current = false
    @ObservedObject var state: AppState
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 15)
                Text(label)
                    .font(.system(size: 12.5))
                Spacer(minLength: 4)
                if current {
                    Text("当前")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 9)
            .frame(height: 27)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// The one question the web page asks before handing an item off, waiting on someone, or dropping it.
struct AskView: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let status: String
    let close: () -> Void

    @State private var value = ""
    @State private var note = ""

    private var question: String {
        switch status {
        case "agent": return "挂在哪？"
        case "waiting": return "在等谁、等什么？"
        default: return "为什么不做了？"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField(placeholder, text: $value)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .onSubmit(confirm)

            if status == "agent" {
                PlaceChips(board: state.board, typed: value) { picked in
                    value = picked
                    confirm()
                }
                TextField("它在做什么、回来要看什么", text: $note)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }

            HStack(spacing: 6) {
                Button("取消") { close() }
                Button("确定") { confirm() }
                    .keyboardShortcut(.defaultAction)
            }
            .font(.system(size: 12))
        }
        .padding(4)
        .onAppear {
            switch status {
            case "agent": value = item.agent?.place ?? ""; note = item.agent?.note ?? ""
            case "waiting": value = item.waitingOn ?? ""
            default: value = item.reason ?? ""
            }
        }
    }

    private var placeholder: String {
        switch status {
        case "agent": return state.board?.places?.isEmpty == false ? "其他地方" : "挂在哪"
        case "waiting": return "在等谁"
        default: return "原因"
        }
    }

    private func confirm() {
        switch status {
        case "agent":
            state.setStatus(item, "agent", agentWhere: value, agentNote: note)
        case "waiting":
            state.setStatus(item, "waiting", waitingOn: value)
        default:
            state.setStatus(item, "dropped", reason: value)
        }
        close()
    }
}

/// Recently used places. One click picks one.
struct PlaceChips: View {
    let board: Board?
    let typed: String
    let onPick: (String) -> Void

    var body: some View {
        let names = board.map { BoardLogic.placeOptions($0, typed: typed) } ?? []
        if !names.isEmpty {
            ChipFlow(names: names, selected: typed.trimmingCharacters(in: .whitespacesAndNewlines), onPick: onPick)
        }
    }
}

/// The projects offered while picking one for an item.
struct ProjectChips: View {
    let board: Board?
    let typed: String
    let onPick: (String) -> Void

    var body: some View {
        let names = board.map { BoardLogic.projectOptions(in: $0, typed: typed) } ?? []
        if !names.isEmpty {
            ChipFlow(names: names, selected: typed.trimmingCharacters(in: .whitespacesAndNewlines), onPick: onPick)
        }
    }
}

/// Chips that wrap onto the next line. SwiftUI has no flow layout on the macOS 14 this app targets.
struct ChipFlow: View {
    let names: [String]
    let selected: String
    let onPick: (String) -> Void

    var body: some View {
        ChipWrap(spacing: 5) {
            ForEach(names, id: \.self) { name in
                Button(name) { onPick(name) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(name == selected ? Color.primary.opacity(0.16) : Color.primary.opacity(0.07))
                    )
            }
        }
    }
}

struct ChipWrap: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? 220).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
        }
        return (CGSize(width: max(usedWidth, 0), height: y + rowHeight), frames)
    }
}

/// The date picker the web page opens from the menu: a month, quick picks, a time and AoE.
/// The choice is kept here and written once, on 完成, 待定 or 清除. Writing on every click would
/// race: the board has no revision check, so a slower earlier write can overwrite a later one.
struct DueEditor: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let close: () -> Void

    @State private var month = Date()
    @State private var selected: String?
    @State private var time = ""
    @State private var aoe = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(monthTitle)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(Array("一二三四五六日"), id: \.self) { day in
                    Text(String(day))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(Array(DueCalendar.cells(of: month).enumerated()), id: \.offset) { _, day in
                    dayButton(day)
                }
            }

            HStack(spacing: 4) {
                quick("今天") { pick(DueCalendar.offset(0)) }
                quick("明天") { pick(DueCalendar.offset(1)) }
                quick("下周一") { pick(DueCalendar.nextMonday()) }
                Spacer(minLength: 0)
                quick("待定") { commit("待确认") }
                quick("清除") { commit("") }
            }

            HStack(spacing: 6) {
                Text("时间")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("HH:MM", text: $time)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12).monospaced())
                    .frame(width: 78)
                    .onSubmit { commitSelection() }
                Spacer(minLength: 0)
                Button("AoE") {
                    aoe.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: aoe ? .semibold : .regular))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(aoe ? Color.primary.opacity(0.16) : Color.primary.opacity(0.07)))
            }

            HStack {
                Text(statusText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("完成") { commitSelection() }
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .padding(4)
        .onAppear(perform: load)
    }

    private var monthTitle: String {
        let parts = BoardLogic.calendar.dateComponents([.year, .month], from: month)
        return "\(parts.year ?? 0) 年 \(parts.month ?? 0) 月"
    }

    private var statusText: String {
        guard let selected else { return "没选日期" }
        return DueCalendar.describe(DueCalendar.value(day: selected, time: time, aoe: aoe))
    }

    private func dayButton(_ day: Date) -> some View {
        let key = BoardLogic.ymd(day)
        let inMonth = BoardLogic.calendar.isDate(day, equalTo: month, toGranularity: .month)
        let isToday = BoardLogic.calendar.isDateInToday(day)
        let isSelected = key == selected
        return Button {
            pick(key)
        } label: {
            Text("\(BoardLogic.calendar.component(.day, from: day))")
                .font(.system(size: 11, weight: isSelected || isToday ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: 22)
                .foregroundStyle(isSelected ? Color(nsColor: .windowBackgroundColor) : (inMonth ? Color.primary : Color.secondary))
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? Color.primary : (isToday ? Color.primary.opacity(0.10) : Color.clear))
                )
        }
        .buttonStyle(.plain)
    }

    private func quick(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
    }

    private func shiftMonth(_ delta: Int) {
        month = BoardLogic.calendar.date(byAdding: .month, value: delta, to: month) ?? month
    }

    private func load() {
        let parsed = DueCalendar.parse(item.due)
        selected = parsed?.day
        time = parsed?.time ?? ""
        aoe = parsed?.aoe ?? false
        if let day = parsed?.day, let date = DueCalendar.date(day) {
            month = date
        } else {
            month = Date()
        }
    }

    private func pick(_ day: String) {
        selected = day
        if let date = DueCalendar.date(day) { month = date }
    }

    private func commitSelection() {
        guard let selected else { return }
        commit(DueCalendar.value(day: selected, time: time, aoe: aoe))
    }

    private func commit(_ value: String) {
        state.updateItem(item, fields: ["due": value])
        close()
    }
}

/// Daily, weekdays, or chosen days, plus the time the day rolls over.
/// One write, when 完成 or 不重复 is pressed: every click would be its own request, and a slow
/// one can land after a fast one and undo it.
struct RepeatEditor: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let close: () -> Void

    @State private var days: Set<Int> = []
    @State private var time = ""

    private let order = [1, 2, 3, 4, 5, 6, 0]
    private let names = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("重复")
                .font(.system(size: 12, weight: .semibold))
            HStack(spacing: 6) {
                preset("每天", days: Set(0...6))
                preset("工作日", days: Set(1...5))
                Spacer()
                Button("不重复") {
                    days = []
                    commit()
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                ForEach(order, id: \.self) { day in
                    Button(names[day]) { toggle(day) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: days.contains(day) ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(days.contains(day) ? Color.primary.opacity(0.16) : Color.primary.opacity(0.06))
                        )
                }
            }
            HStack(spacing: 6) {
                Text("几点刷新")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("HH:MM", text: $time)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12).monospaced())
                    .frame(width: 78)
                    .onSubmit(commit)
            }
            HStack {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("完成") { commit() }
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .padding(4)
        .onAppear {
            days = Set(item.repeatRule?.days ?? [])
            time = item.repeatRule?.time ?? ""
        }
    }

    private var label: String {
        guard !days.isEmpty else { return "不重复" }
        return BoardLogic.repeatLabel(BoardRepeat(days: Array(days), time: time.isEmpty ? nil : time))
    }

    private func preset(_ title: String, days: Set<Int>) -> some View {
        Button(title) { setDays(days) }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: self.days == days ? .semibold : .regular))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(self.days == days ? Color.primary.opacity(0.16) : Color.primary.opacity(0.07)))
    }

    private func toggle(_ day: Int) {
        if days.contains(day) { days.remove(day) } else { days.insert(day) }
    }

    private func setDays(_ next: Set<Int>) {
        days = next
    }

    private func commit() {
        if days.isEmpty {
            state.updateItem(item, fields: ["repeat": NSNull()])
        } else {
            var rule: [String: Any] = ["days": days.sorted()]
            let trimmed = time.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { rule["time"] = trimmed }
            state.updateItem(item, fields: ["repeat": rule])
        }
        close()
    }
}

/// The editor the web page opens from the menu: title, note, due, priority, card, a comment, and delete.
struct ItemEditor: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let close: () -> Void

    @State private var title = ""
    @State private var note = ""
    @State private var due = ""
    @State private var priority = ""
    @State private var group = ""
    @State private var project = ""
    @State private var whereText = ""
    @State private var agentNote = ""
    @State private var waitingOn = ""
    @State private var reason = ""
    @State private var comment = ""
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("编辑")
                .font(.system(size: 12, weight: .semibold))
            field("要做的事", text: $title)
            field("备注", text: $note)
            if item.repeatRule == nil || !(item.due ?? "").isEmpty {
                field("截止：无", text: $due)
            }
            if item.status == "agent" {
                field("挂在哪", text: $whereText)
                PlaceChips(board: state.board, typed: whereText) { whereText = $0 }
                field("它在做什么、回来要看什么", text: $agentNote)
            }
            if item.status == "waiting" {
                field("在等谁、等什么", text: $waitingOn)
            }
            if item.status == "dropped" {
                field("为什么不做了", text: $reason)
            }

            Picker("优先级", selection: $priority) {
                Text("无").tag("")
                Text("高").tag("high")
                Text("中").tag("medium")
                Text("低").tag("low")
            }
            .labelsHidden()
            .font(.system(size: 12))

            Picker("放在", selection: $group) {
                ForEach(state.cardChoices, id: \.id) { choice in
                    Text(choice.title).tag(choice.id)
                }
            }
            .labelsHidden()
            .font(.system(size: 12))

            field("项目（不填就没有）", text: $project)
            ProjectChips(board: state.board, typed: project) { project = $0 }

            HStack(spacing: 6) {
                field("写一条评论", text: $comment)
                Button("发送") { sendComment() }
                    .font(.system(size: 12))
                    .disabled(comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 6) {
                Button(confirmingDelete ? "确认删除" : "删除") {
                    if confirmingDelete {
                        state.deleteItem(item)
                        close()
                    } else {
                        confirmingDelete = true
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.red)
                Spacer()
                Button("取消") { close() }
                Button("保存") { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .font(.system(size: 12))
        }
        .padding(4)
        .onAppear(perform: load)
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12))
    }

    private func load() {
        title = item.title
        note = item.note ?? ""
        due = item.due ?? ""
        priority = item.priority ?? ""
        group = item.group
        project = item.project ?? ""
        whereText = item.agent?.place ?? ""
        agentNote = item.agent?.note ?? ""
        waitingOn = item.waitingOn ?? ""
        reason = item.reason ?? ""
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        var fields: [String: Any] = [
            "title": trimmedTitle,
            "note": note.trimmingCharacters(in: .whitespacesAndNewlines),
            "due": due.trimmingCharacters(in: .whitespacesAndNewlines),
            "priority": priority,
            "group": group,
            "project": project.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        if item.status == "agent" {
            fields["agent"] = [
                "where": whereText.trimmingCharacters(in: .whitespacesAndNewlines),
                "note": agentNote.trimmingCharacters(in: .whitespacesAndNewlines),
            ]
        }
        if item.status == "waiting" {
            fields["waitingOn"] = waitingOn.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if item.status == "dropped" {
            fields["reason"] = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        state.updateItem(item, fields: fields)
        close()
    }

    private func sendComment() {
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        state.addComment(item, text: text)
        comment = ""
    }
}

/// Month cells and the due-date text, matching web/lib/due.js and web/components/DatePicker.js.
enum DueCalendar {
    static func cells(of month: Date) -> [Date] {
        let calendar = BoardLogic.calendar
        let parts = calendar.dateComponents([.year, .month], from: month)
        guard let first = calendar.date(from: parts) else { return [] }
        let weekday = calendar.component(.weekday, from: first)
        let leading = (weekday + 5) % 7
        let start = calendar.date(byAdding: .day, value: -leading, to: first) ?? first
        let days = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let count = Int(ceil(Double(leading + days) / 7)) * 7
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func offset(_ days: Int) -> String {
        let date = BoardLogic.calendar.date(byAdding: .day, value: days, to: Date()) ?? Date()
        return BoardLogic.ymd(date)
    }

    static func nextMonday() -> String {
        let weekday = BoardLogic.calendar.component(.weekday, from: Date())
        let until = (9 - weekday) % 7
        return offset(until == 0 ? 7 : until)
    }

    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return BoardLogic.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func value(day: String, time: String, aoe: Bool) -> String {
        let trimmed = time.trimmingCharacters(in: .whitespaces)
        let clock = trimmed.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil
            ? " " + (trimmed.count == 4 ? "0" + trimmed : trimmed)
            : ""
        return day + clock + (aoe ? " AoE" : "")
    }

    static func parse(_ raw: String?) -> (day: String, time: String?, aoe: Bool)? {
        guard let info = BoardLogic.dueInfo(raw) else { return nil }
        return (BoardLogic.ymd(info.date), info.time, info.isAoE)
    }

    static func describe(_ raw: String) -> String {
        guard let info = BoardLogic.dueInfo(raw) else { return raw.isEmpty ? "没选日期" : raw }
        return info.absolute
    }
}

/// The rules of the status menu, the same ones the web page follows (web/components/Popover.js StatusMenu).
enum StatusMenuRules {
    /// A recurring item that is due today and still open can be checked in.
    static func canCheckIn(_ item: BoardItem) -> Bool {
        guard item.repeatRule != nil else { return false }
        guard let state = BoardLogic.repeatState(item) else { return false }
        return state.scheduled && BoardLogic.openStatuses.contains(item.status)
    }

    /// The label of the check-in line: it takes the check-in back when it is already done.
    static func checkInLabel(_ item: BoardItem) -> String {
        BoardLogic.repeatState(item)?.doneToday == true ? "取消今天的打卡" : "今天做完了"
    }

    /// The statuses on offer. A recurring item is never "done", only checked in for today.
    static func statuses(for item: BoardItem) -> [String] {
        let recurring = item.repeatRule != nil
        return BoardLogic.statusOrder.filter { !(recurring && $0 == "done") }
    }

    /// Agent, waiting and dropped ask one more question before the status changes.
    static func asksBeforeChanging(to status: String) -> Bool {
        status == "agent" || status == "waiting" || status == "dropped"
    }

    /// A one-off item can set a due date. A recurring item cannot; its schedule is the repeat rule.
    static func showsDue(_ item: BoardItem) -> Bool {
        item.repeatRule == nil
    }

    static func dueLabel(_ item: BoardItem) -> String {
        let due = item.due?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return due.isEmpty ? "设截止日期" : "改截止日期"
    }

    static func repeatLabel(_ item: BoardItem) -> String {
        item.repeatRule == nil ? "设为重复" : "改重复"
    }
}
