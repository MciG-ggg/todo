import SwiftUI

/// Where the pill that opened the menu sits, in the coordinates of the board page.
struct PillAnchorKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// The status menu, drawn over the whole board page instead of inside the row: a menu inside the
/// scroll view gets clipped, and the scroll view must not be told not to clip or the content
/// would slide over the title bar.
struct StatusMenuLayer: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let close: () -> Void

    @State private var anchor: CGRect = .zero

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                // A clear layer that catches the click that closes the menu.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                if anchor != .zero {
                    StatusMenu(item: item, state: state, close: close)
                        .fixedSize(horizontal: false, vertical: true)
                        .position(position(in: geometry.size))
                }
            }
            .onPreferenceChange(PillAnchorKey.self) { anchor = $0 }
        }
    }

    private func position(in size: CGSize) -> CGPoint {
        let menuWidth: CGFloat = 186
        let x = min(max(12, anchor.minX + anchor.width / 2), size.width - menuWidth / 2 - 12)
        let y = max(anchor.minY - 12, 34)
        return CGPoint(x: x, y: y)
    }
}
