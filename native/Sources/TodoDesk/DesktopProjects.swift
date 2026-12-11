import SwiftUI

/// The project view: every project a row, with the items in it from every card. A project is only a name on the
/// item, so the items stay in their cards; that is why every row says which card it is in.
struct ProjectsBlock: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme

    var body: some View {
        let projects = state.projectViews
        let rest = state.unassignedItems
        VStack(alignment: .leading, spacing: theme.compact ? 26 : 40) {
            if projects.isEmpty && rest.isEmpty {
                Text("还没有项目。在条目的编辑框里写上项目名，它就会出现在这里。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            ForEach(projects) { project in
                ProjectRow(project: project, theme: theme, state: state)
            }
            if !rest.isEmpty {
                ProjectRow(
                    project: DisplayProject(
                        id: "none",
                        name: "未归类",
                        items: rest,
                        openCount: rest.filter { BoardLogic.openStatuses.contains($0.status) }.count,
                        lastChange: ""
                    ),
                    theme: theme,
                    state: state
                )
            }
        }
    }
}

/// One project: the name and the count on the left, the items on the right.
struct ProjectRow: View {
    let project: DisplayProject
    let theme: BoardTheme
    @ObservedObject var state: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 6) {
                Text(project.name)
                    .font(.system(size: 20, weight: .bold))
                Text("\(project.openCount) 条未完成 · 共 \(project.items.count) 条")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 150, alignment: .leading)

            ProjectCard(project: project, theme: theme, state: state)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The items of a project in a card, the way the board's cards look.
struct ProjectCard: View {
    let project: DisplayProject
    let theme: BoardTheme
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(project.items.enumerated()), id: \.element.id) { index, item in
                BoardItemRow(
                    item: item,
                    theme: theme,
                    state: state,
                    cardLabel: cardLabel(item),
                    showProject: false
                )
                if index < project.items.count - 1 {
                    Divider().opacity(0.5)
                }
            }
            if project.id != "none" {
                AddItemRow(
                    state: state,
                    project: project.name,
                    startsOpen: true,
                    suggested: state.board.flatMap { BoardLogic.recentGroup(among: project.items, in: $0) }
                )
            }
        }
        .padding(theme.compact ? 13 : 18)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }

    /// The card the item is in, so it is clear where it stays on the board.
    private func cardLabel(_ item: BoardItem) -> String? {
        state.board.flatMap { BoardLogic.cardLabel(in: $0, group: item.group) }
    }
}
