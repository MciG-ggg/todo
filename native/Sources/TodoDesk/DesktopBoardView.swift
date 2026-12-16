import SwiftUI

/// The board, laid out like the web page: sections down the left, their cards on the right.
struct DesktopBoardView: View {
    @ObservedObject var state: AppState

    var body: some View {
        let theme = state.boardTheme
        VStack(spacing: 0) {
            DesktopTitleBar(state: state, theme: theme)
            Divider()
            board(theme: theme)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .coordinateSpace(name: "board")
        .overlayPreferenceValue(PillAnchorKey.self) { anchors in
            boardMenu(anchors)
                .animation(BoardMotion.quick, value: state.statusMenuItem?.id)
        }
    }

    @ViewBuilder
    private func boardMenu(_ anchors: [String: CGRect]) -> some View {
        if let menuItem = state.statusMenuItem,
           state.statusMenuSource == .boardPill || state.statusMenuSource == .boardAgent || state.statusMenuSource == .boardCalendar {
            let token = PillAnchorKey.key(state.statusMenuSource, menuItem.id)
            StatusMenuLayer(item: menuItem, state: state, anchor: anchors[token] ?? .zero) {
                state.closeStatusMenu()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
        }
    }

    private func board(theme: BoardTheme) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.compact ? 26 : 40) {
                switch state.boardView {
                case .projects:
                    ProjectsBlock(state: state, theme: theme)
                case .reading:
                    DesktopReadingView(state: state)
                case .board:
                    if theme.showsHero {
                        HeroView(style: theme.heroStyle, mode: theme.mode, height: CGFloat(theme.heroHeight))
                    }
                    DesktopHeader(state: state)
                    if theme.showsRepeat {
                        CheckInBlock(state: state, theme: theme)
                    }
                    if theme.showsCalendar {
                        CalendarBlock(state: state, theme: theme)
                    }
                    ForEach(state.boardSections) { section in
                        if theme.stacked {
                            SectionStack(section: section, theme: theme, state: state)
                        } else {
                            SectionRow(section: section, theme: theme, state: state)
                        }
                    }
                    if theme.showsDone {
                        RecentDoneBlock(state: state, theme: theme)
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .coordinateSpace(name: "viewport")
        .background(
            GeometryReader { geometry in
                Color.clear.preference(key: ViewportSizeKey.self, value: geometry.size)
            }
        )
    }
}

/// The bar at the top of the window: the board's name, the counts and a refresh button.
struct DesktopTitleBar: View {
    @ObservedObject var state: AppState
    let theme: BoardTheme

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(state.boardTitle)
                    .font(.system(size: 15, weight: .semibold))
                Text("\(state.openCount) 项未完成 · 今天 \(state.todayCount)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(state.updatedLabel)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Picker("", selection: $state.boardView) {
                ForEach(BoardView.allCases) { view in
                    Text(view.title).tag(view)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)
            .help("看板、按项目看，或者阅读清单")
            Button {
                state.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .help("刷新")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }
}

/// One section: the title on the left, its cards stacked on the right.
struct SectionRow: View {
    let section: DisplaySection
    let theme: BoardTheme
    @ObservedObject var state: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 6) {
                Text(section.title)
                    .font(.system(size: 20, weight: .bold))
                if let sub = section.sub, !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 150, alignment: .leading)

            VStack(spacing: 18) {
                ForEach(section.groups) { group in
                    CardView(group: group, theme: theme, state: state)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The same, but with the title above the cards (the web page's "stacked" layout).
struct SectionStack: View {
    let section: DisplaySection
    let theme: BoardTheme
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(section.title)
                .font(.system(size: 20, weight: .bold))
            ForEach(section.groups) { group in
                CardView(group: group, theme: theme, state: state)
            }
        }
    }
}

/// A card: its title, the number of open items, and the items themselves.
struct CardView: View {
    let group: DisplayGroup
    let theme: BoardTheme
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if group.showTitle {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(group.title)
                        .font(.system(size: 16, weight: .bold))
                    if group.openCount > 0 {
                        Text("\(group.openCount)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 10)
            }
            VStack(spacing: 0) {
                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                    BoardItemRow(item: item, theme: theme, state: state)
                    if index < group.items.count - 1 {
                        Divider().opacity(0.5)
                    }
                }
            }
            AddItemRow(state: state, group: group.id)
        }
        .padding(theme.compact ? 13 : 18)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.radiusValue, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}
