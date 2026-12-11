import SwiftUI

/// The top of the desktop window: the counts the web page shows, and the items handed off to agents.
struct DesktopHeader: View {
    @ObservedObject var state: AppState

    var body: some View {
        let theme = state.boardTheme
        VStack(alignment: .leading, spacing: theme.compact ? 26 : 40) {
            OverviewRow(state: state, theme: theme)
            AgentBlock(state: state, theme: theme)
        }
    }
}

/// How many items are in doing, agent, waiting and to do.
struct OverviewRow: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme

    private var counts: [(String, Int, String)] {
        [
            ("doing", state.board?.items.filter { $0.status == "doing" }.count ?? 0, "我在做"),
            ("agent", state.agentActiveItems.count, "Agent"),
            ("waiting", state.board?.items.filter { $0.status == "waiting" }.count ?? 0, "等别人"),
            ("todo", state.board?.items.filter { $0.status == "todo" }.count ?? 0, "还没做"),
        ]
    }

    var body: some View {
        HStack(spacing: 14) {
            ForEach(counts, id: \.0) { _, count, label in
                VStack(spacing: 4) {
                    Image(systemName: icon(for: label))
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                    Text("\(count)")
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                    Text(label)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }
        }
    }

    private func icon(for label: String) -> String {
        switch label {
        case "Agent": return "gearshape.2.fill"
        case "我在做": return "play.fill"
        case "等别人": return "clock"
        default: return "circle"
        }
    }
}

/// The items handed off to agents, least recently checked first.
struct AgentBlock: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            Text("Agent")
                .font(.system(size: 20, weight: .bold))
                .frame(width: 150, alignment: .leading)

            VStack(spacing: 14) {
                if state.agentActiveItems.isEmpty {
                    Text("现在没有挂在 Agent 上的事。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                } else {
                    ForEach(state.agentActiveItems) { item in
                        AgentCard(item: item, theme: theme, state: state)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One agent item: where it runs, since when, and when it was last looked at.
struct AgentCard: View {
    let item: BoardItem
    let theme: BoardTheme
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            StrikeTitle(
                text: item.title,
                font: .system(size: 15, weight: .bold),
                struck: item.status == "done" || item.status == "dropped",
                drawing: state.isStriking(item.id)
            )
            HStack(spacing: 6) {
                Text("挂在 \(item.agent?.place?.isEmpty == false ? item.agent!.place! : "没写")")
                if let group = state.groupTitle(for: item.group) {
                    Text("· \(group)")
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                if let since = BoardLogic.ago(item.agent?.since) {
                    Text("挂了 \(since)")
                }
                if let seen = BoardLogic.ago(item.agent?.lastSeen) {
                    Text("上次看 \(seen)")
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.tertiary)

            HStack(spacing: 8) {
                Button("看过了") {
                    state.markSeen(item)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("⋯") {
                    state.openStatusMenu(for: item, from: .boardAgent)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("更多")

                Button(item.repeatRule == nil ? "做完了" : "今天做完了") {
                    state.complete(item)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("收回来自己做") {
                    state.setStatus(item, "doing")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("编辑") {
                    state.openItemEditor(for: item, from: .boardAgent)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.top, 4)
            .background(
                AnchorProbe(
                    active: state.statusMenuItem?.id == item.id && state.statusMenuSource == .boardAgent,
                    token: PillAnchorKey.key(.boardAgent, item.id)
                )
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
    }
}
