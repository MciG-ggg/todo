import SwiftUI

/// The pages of the desktop app: the board and the settings.
enum DesktopPage: String, CaseIterable, Identifiable {
    case board
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .board: return "看板"
        case .settings: return "设置"
        }
    }

    var symbol: String {
        switch self {
        case .board: return "checklist"
        case .settings: return "gearshape"
        }
    }
}

/// The desktop app: a window with the board on one page and the settings on the other.
struct DesktopWindowView: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            page
        }
        .frame(minWidth: 760, minHeight: 460)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(DesktopPage.allCases) { candidate in
                Button {
                    state.page = candidate
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: candidate.symbol)
                            .font(.system(size: 12))
                            .frame(width: 16)
                        Text(candidate.title)
                            .font(.system(size: 13))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(state.page == candidate ? Color.primary : Color.secondary)
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(state.page == candidate ? Color.primary.opacity(0.10) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .frame(width: 132)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var page: some View {
        switch state.page {
        case .board:
            DesktopBoardView(state: state)
        case .settings:
            SettingsView(state: state)
        }
    }
}
