import SwiftUI

/// The title, with the line the web page draws across it.
/// A finished item keeps the line. An item that just closed draws it from the left.
struct StrikeTitle: View {
    let text: String
    let font: Font
    var color: Color = .primary
    var lineColor: Color = .secondary
    var lineLimit: Int? = nil
    /// Menu and card titles wrap. A calendar chip stays on one line.
    var expands = true
    var selectable = false
    var struck: Bool
    var drawing: Bool

    @State private var grown = false

    private var fraction: CGFloat {
        if struck && !drawing { return 1 }
        if drawing && BoardMotion.reduceMotion { return 1 }
        return grown ? 1 : 0
    }

    var body: some View {
        title
            .font(font)
            .foregroundStyle(color)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: expands)
            .overlay { line }
            .onAppear(perform: grow)
            .onChange(of: drawing) { _, _ in grow() }
    }

    private var title: some View {
        let text = Text(text)
        return Group {
            if selectable {
                text.textSelection(.enabled)
            } else {
                text
            }
        }
    }

    private var line: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(lineColor)
                .frame(width: geo.size.width * fraction, height: 1)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .offset(y: geo.size.height * 0.02)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Both values in one update would leave the line fully drawn. It starts at zero,
    /// then grows on the next turn.
    private func grow() {
        let animate = drawing
            && BoardMotion.animation(reduced: BoardMotion.reduceMotion, duration: BoardMotion.strikeDuration) != nil
        guard animate else {
            grown = struck || drawing
            return
        }
        grown = false
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: BoardMotion.strikeDuration)) {
                grown = true
            }
        }
    }
}
