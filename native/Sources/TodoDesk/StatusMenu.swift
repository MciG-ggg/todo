import SwiftUI

/// The menu the status pill opens, the same one the web page shows: the six statuses with the current one
/// marked, a check-in at the top for recurring items, and the follow-up question for agent, waiting and dropped.
struct StatusMenu: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let close: () -> Void

    @State private var asking: String?

    private var repeatState: RepeatState? { BoardLogic.repeatState(item) }
    private var canCheckIn: Bool { StatusMenuRules.canCheckIn(item) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if asking == nil {
                menu
            } else {
                AskView(item: item, state: state, status: asking ?? "", close: close)
            }
        }
        .padding(6)
        .frame(width: 186)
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
                    label: StatusMenuRules.checkInLabel(item),
                    state: state
                ) {
                    checkIn()
                }
                Divider().padding(.vertical, 4)
            }

            ForEach(StatusMenuRules.statuses(for: item), id: \.self) { status in
                MenuRow(
                    symbol: BoardLogic.statusSymbol(status),
                    label: BoardLogic.statusLabel(status),
                    current: item.status == status,
                    state: state
                ) {
                    pick(status)
                }
            }
        }
    }

    private func pick(_ status: String) {
        if status == item.status {
            close()
            return
        }
        // Agent, waiting and dropped ask one more question before the change.
        if StatusMenuRules.asksBeforeChanging(to: status) {
            asking = status
            return
        }
        state.setStatus(item, status)
        close()
    }

    private func checkIn() {
        guard let repeatState else { return }
        state.toggleCheckIn(item, done: !repeatState.doneToday)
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
        case "agent": return "挂在哪"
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
}
