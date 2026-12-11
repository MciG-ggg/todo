import SwiftUI

/// Short motions. They are skipped when the system asks for reduced motion.
enum BoardMotion {
    static var quick: Animation? { animation(reduced: reduced, duration: 0.16) }
    static var list: Animation? { animation(reduced: reduced, duration: 0.2) }

    static func animation(reduced: Bool, duration: Double) -> Animation? {
        reduced ? nil : .easeOut(duration: duration)
    }

    private static var reduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    static var reduceMotion: Bool { reduced }

    /// The line takes this long to cross the title. The row stays a little longer, so the line can finish.
    static let strikeDuration = 0.42
    static let strikeHold = 0.7
}

/// Where the control that opened the menu sits. The key is "source|item id", so a pill and an
/// agent card for the same item do not overwrite each other.
struct PillAnchorKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }

    static func key(_ source: MenuSource, _ itemID: String) -> String {
        "\(source.rawValue)|\(itemID)"
    }
}

/// Reports this control's frame while it is the one that opened the menu.
struct AnchorProbe: View {
    let active: Bool
    let token: String

    var body: some View {
        GeometryReader { geometry in
            Color.clear.preference(
                key: PillAnchorKey.self,
                value: active ? [token: geometry.frame(in: .named("board"))] : [:]
            )
        }
    }
}

struct MenuSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// Where the menu's top-left goes so it sits under the control and stays inside the window.
enum MenuPlacement {
    static func origin(anchor: CGRect, menu: CGSize, bounds: CGSize, margin: CGFloat = 8) -> CGPoint {
        let menuWidth = max(menu.width, 1)
        let menuHeight = max(menu.height, 1)
        let target = usable(anchor, in: bounds)
            ? anchor
            : CGRect(x: bounds.width / 2 - 20, y: min(72, bounds.height / 3), width: 40, height: 24)
        var x = target.minX
        if x + menuWidth > bounds.width - margin {
            x = bounds.width - menuWidth - margin
        }
        if x < margin { x = margin }
        var y = target.maxY + 6
        if y + menuHeight > bounds.height - margin {
            y = target.minY - menuHeight - 6
        }
        if y < margin { y = margin }
        if y + menuHeight > bounds.height - margin {
            y = max(margin, bounds.height - menuHeight - margin)
        }
        return CGPoint(x: x, y: y)
    }

    /// A missing anchor, or one measured in the wrong space, must not push the menu off screen.
    static func usable(_ anchor: CGRect, in bounds: CGSize) -> Bool {
        guard anchor.width > 1, anchor.height > 1, bounds.width > 1, bounds.height > 1 else { return false }
        let area = CGRect(origin: .zero, size: bounds).insetBy(dx: -120, dy: -120)
        return area.intersects(anchor)
    }
}

/// The status menu, drawn over the whole page instead of inside the row. A menu inside the scroll
/// view gets clipped. The anchor comes from the page that owns the control: a preference read
/// inside this overlay cannot see the control, because the overlay is not its ancestor.
struct StatusMenuLayer: View {
    let item: BoardItem
    @ObservedObject var state: AppState
    let anchor: CGRect
    let close: () -> Void

    @State private var menuSize = CGSize(width: 220, height: 280)

    var body: some View {
        GeometryReader { geometry in
            let shown = MenuPlacement.usable(anchor, in: geometry.size)
            let origin = MenuPlacement.origin(anchor: anchor, menu: menuSize, bounds: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { close() }

                StatusMenu(item: item, state: state, close: close, startOnEditor: state.statusMenuPage == .edit)
                    .fixedSize()
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: MenuSizeKey.self, value: proxy.size)
                        }
                    )
                    .opacity(shown ? 1 : 0)
                    .offset(x: origin.x, y: origin.y)
                    .animation(BoardMotion.quick, value: shown)
                    .animation(BoardMotion.quick, value: menuSize)
            }
            .onPreferenceChange(MenuSizeKey.self) { newSize in
                if newSize != .zero, newSize != menuSize {
                    menuSize = newSize
                }
            }
        }
    }
}
