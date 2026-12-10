import SwiftUI

/// One item: the status pill on the left, the title and the meta line on the right.
struct BoardItemRow: View {
    let item: BoardItem
    let theme: BoardTheme
    @ObservedObject var state: AppState

    private var due: DueInfo? { BoardLogic.dueInfo(item.due) }
    private var repeatState: RepeatState? { BoardLogic.repeatState(item) }
    private var isOpen: Bool { BoardLogic.openStatuses.contains(item.status) }

    /// A recurring item done for today, or resting today, has a faded title (web/styles.css .today-done).
    private var faded: Bool {
        guard let repeatState else { return false }
        return repeatState.doneToday || !repeatState.scheduled
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusPill(item: item, theme: theme, state: state)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: theme.fontSizeValue))
                    .strikethrough(item.status == "done" || item.status == "dropped", color: .secondary)
                    .foregroundStyle(faded || !isOpen ? Color.secondary : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if let note = item.note, !note.isEmpty, !BoardLogic.isDocNote(note) {
                    Text(note)
                        .font(.system(size: theme.fontSizeValue - 1.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                MetaLine(item: item, due: due, repeatState: repeatState)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, theme.compact ? 6 : 10)
        .contentShape(Rectangle())
    }
}

/// The small line under the title: priority, due date, repeat rule, where the agent runs, who it waits on.
struct MetaLine: View {
    let item: BoardItem
    let due: DueInfo?
    let repeatState: RepeatState?

    var body: some View {
        let parts = self.parts
        if !parts.isEmpty {
            HStack(spacing: 7) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    part
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.top, 1)
        }
    }

    /// The parts of the meta line, in the order the web page shows them.
    private var parts: [AnyView] {
        var out: [AnyView] = []
        if let priority = item.priority, priority != "low" {
            out.append(AnyView(
                Text(priority == "high" ? "高优先级" : "中优先级")
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(priority == "high" ? Color.primary : Color.primary.opacity(0.12))
                    )
                    .foregroundStyle(priority == "high" ? Color(nsColor: .windowBackgroundColor) : Color.primary)
            ))
        }
        if let due {
            out.append(AnyView(
                Text("截止 \(due.absolute)")
                    .foregroundStyle(due.isOverdue ? Color.red : Color.secondary)
            ))
        }
        if let repeatState {
            out.append(AnyView(Text("↻ \(repeatState.label)")))
        }
        if item.status == "agent", let place = item.agent?.place, !place.isEmpty {
            out.append(AnyView(Text("挂在 \(place)")))
        }
        if item.status == "waiting", let waiting = item.waitingOn, !waiting.isEmpty {
            out.append(AnyView(Text("在等 \(waiting)")))
        }
        return out
    }
}

/// The status pill on the left of an item: the same states the web page shows, and clicking it finishes the item.
struct StatusPill: View {
    let item: BoardItem
    let theme: BoardTheme
    @ObservedObject var state: AppState

    private var repeatState: RepeatState? { BoardLogic.repeatState(item) }
    private var busy: Bool { state.completing.contains(item.id) }
    private var doneToday: Bool { repeatState?.doneToday ?? false }

    /// The pill shows the short names, like the web page (web/lib/model.js SHORT); a recurring item
    /// shows whether it is done for today instead.
    private var text: String {
        if let repeatState, repeatState.scheduled {
            return doneToday ? "今天做完了" : "今天要做"
        }
        if let repeatState, !repeatState.scheduled {
            return "今天休息"
        }
        return BoardLogic.shortLabel(item.status)
    }

    private var symbol: String {
        if doneToday { return "checkmark" }
        switch item.status {
        case "doing": return "play.fill"
        case "agent": return "gearshape.2.fill"
        case "waiting": return "clock"
        case "done": return "checkmark"
        case "dropped": return "xmark"
        default: return "circle"
        }
    }

    private var canComplete: Bool {
        guard BoardLogic.openStatuses.contains(item.status) else { return false }
        guard let repeatState else { return true }
        return repeatState.scheduled && !repeatState.doneToday
    }

    var body: some View {
        label
            .opacity(busy ? 0.6 : 1)
            .background(
                // Where the pill is, so the menu layer can put itself next to it.
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: PillAnchorKey.self,
                        value: geometry.frame(in: .named("board"))
                    )
                }
            )
            .onTapGesture { openMenu() }
            .help("改状态")
    }

    /// The menu opens in the layer over the board: inside the scroll view it would be clipped.
    private func openMenu() {
        guard !busy else { return }
        state.openStatusMenu(for: item)
    }

    private var label: some View {
        HStack(spacing: 5) {
            if busy {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 11))
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 9)
        .frame(height: 26)
        .frame(minWidth: 86, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(border, style: StrokeStyle(lineWidth: 1, dash: item.status == "agent" ? [3, 2] : []))
        )
        .contentShape(Rectangle())
    }

    private var foreground: Color {
        if item.status == "doing" { return .white }
        if item.status == "done" || item.status == "dropped" { return .secondary }
        return .primary
    }

    private var background: Color {
        if item.status == "doing" { return theme.accentColor }
        if item.status == "waiting" { return Color.primary.opacity(0.10) }
        return Color(nsColor: .controlBackgroundColor)
    }

    private var border: Color {
        if item.status == "agent" { return Color.primary.opacity(0.55) }
        return Color.primary.opacity(0.18)
    }
}
