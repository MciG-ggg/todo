import SwiftUI

/// The board's own colors, the same ones the web page uses: black and white by default, with an optional accent.
/// The web page sets CSS variables from the theme; here they are read straight from the document.
struct BoardTheme: Hashable {
    var mode: String = "auto"
    var accent: String = ""
    var radius: Int = 12
    var fontSize: Int = 15
    var density: String = "comfortable"
    var layout: String = "sidebar"
    var closedMode: String = "recent"
    var recentDays: Int = 3
    var title: String = "ToDo"
    var showsHero = true
    var heroStyle: String = "landscape"
    var heroHeight: Int = 220
    var showsRepeat = true
    var showsCalendar = true
    var showsDone = true

    init() {}

    init(_ theme: ThemeFields?) {
        guard let theme else { return }
        mode = theme.mode ?? mode
        accent = theme.accent ?? accent
        radius = theme.radius ?? radius
        fontSize = theme.fontSize ?? fontSize
        density = theme.density ?? density
        layout = theme.layout ?? layout
        closedMode = theme.closedMode ?? closedMode
        recentDays = theme.recentDays ?? recentDays
        title = theme.title ?? title
        showsHero = theme.hero ?? showsHero
        heroStyle = theme.heroStyle ?? heroStyle
        heroHeight = theme.heroHeight ?? heroHeight
        showsRepeat = theme.showRepeat ?? showsRepeat
        showsCalendar = theme.showCalendar ?? showsCalendar
        showsDone = theme.showDone ?? showsDone
    }

    struct ThemeFields: Decodable {
        var title: String?
        var mode: String?
        var accent: String?
        var radius: Int?
        var fontSize: Int?
        var density: String?
        var layout: String?
        var closedMode: String?
        var recentDays: Int?
        var hero: Bool?
        var heroStyle: String?
        var heroHeight: Int?
        var showRepeat: Bool?
        var showCalendar: Bool?
        var showDone: Bool?
    }

    /// The accent color, as the web page reads it: "hsl(200 29% 45%)" or any CSS color.
    var accentColor: Color {
        guard !accent.isEmpty else { return .primary }
        if let hsl = Self.parseHSL(accent) { return hsl }
        return Color(accent)
    }

    /// The "doing" pill. With no accent the web page fills it with the ink and writes on it
    /// with the page background, so a light pill in dark mode keeps dark text.
    var doingFill: Color { accent.isEmpty ? .primary : accentColor }

    var doingInk: Color {
        guard !accent.isEmpty, let lightness = Self.lightness(accent) else {
            return Color(nsColor: .windowBackgroundColor)
        }
        return lightness > 0.62 ? Color(nsColor: .windowBackgroundColor) : .white
    }

    var radiusValue: CGFloat { CGFloat(radius) }
    var fontSizeValue: CGFloat { CGFloat(fontSize) }
    var compact: Bool { density == "compact" }
    var stacked: Bool { layout == "stacked" }

    /// Parses "hsl(200 29% 45%)" and the comma form "hsl(200, 29%, 45%)".
    static func parseHSL(_ text: String) -> Color? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("hsl("), trimmed.hasSuffix(")") else { return nil }
        let body = trimmed.dropFirst(4).dropLast()
        let parts = body
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 3,
              let hue = Double(parts[0]),
              let saturation = Double(parts[1].replacingOccurrences(of: "%", with: "")),
              let lightness = Double(parts[2].replacingOccurrences(of: "%", with: "")) else { return nil }
        return Color(hue: hue / 360, saturation: saturation / 100, brightness: lightness / 100)
    }

    static func lightness(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("hsl("), trimmed.hasSuffix(")") else { return nil }
        let body = trimmed.dropFirst(4).dropLast()
        let parts = body
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 3,
              let value = Double(parts[2].replacingOccurrences(of: "%", with: "")) else { return nil }
        return value / 100
    }
}
