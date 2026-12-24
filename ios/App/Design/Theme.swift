import SwiftUI
import UIKit

// The look shared with the desktop app: its neutral greys
// (frontend/src/styles/tokens.css) and its accents (lib/accent.ts).

// MARK: Colours

extension UIColor {
    /// "#rrggbb" (or without the #).
    nonisolated convenience init(hex: String, alpha: Double = 1) {
        let c = RGB(hex: hex) ?? RGB(r: 0, g: 0, b: 0)
        self.init(red: c.r / 255, green: c.g / 255, blue: c.b / 255, alpha: alpha)
    }

    nonisolated static func dynamic(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

extension Color {
    nonisolated init(hex: String, alpha: Double = 1) { self.init(uiColor: UIColor(hex: hex, alpha: alpha)) }
    nonisolated static func dynamic(_ light: String, _ dark: String) -> Color {
        Color(uiColor: .dynamic(UIColor(hex: light), UIColor(hex: dark)))
    }
    /// Ink of the scheme at an opacity: near-black on light, white on dark.
    nonisolated static func wash(_ light: Double, _ dark: Double) -> Color {
        Color(uiColor: .dynamic(UIColor(hex: "17191f", alpha: light), UIColor(white: 1, alpha: dark)))
    }
}

/// `.background(.canvas)`, `.foregroundStyle(.ink2)` …
extension ShapeStyle where Self == Color {
    /// The page.
    nonisolated static var canvas: Color { .dynamic("f8f8f9", "111214") }
    /// Cards and rows that lie on the page.
    nonisolated static var raised: Color { .dynamic("ffffff", "1f2024") }
    /// Wells and image placeholders.
    nonisolated static var sunken: Color { .dynamic("ececee", "1b1c20") }

    /// The disc under a round button, a chip, a soft button; pressed.
    nonisolated static var control: Color { .wash(0.055, 0.08) }
    nonisolated static var controlPressed: Color { .wash(0.13, 0.16) }

    nonisolated static var hairline: Color { .wash(0.09, 0.09) }
    nonisolated static var hairlineStrong: Color { .wash(0.16, 0.16) }

    /// Titles; second lines; captions; what is switched off.
    nonisolated static var ink1: Color { .dynamic("16181d", "eeeff2") }
    nonisolated static var ink2: Color { .dynamic("555b67", "a3a8b3") }
    nonisolated static var ink3: Color { .dynamic("747a86", "858b97") }
    nonisolated static var ink4: Color { .dynamic("b4b8c0", "4b505a") }

    nonisolated static var ok: Color { .dynamic("16a34a", "4ade80") }
    nonisolated static var warn: Color { .dynamic("c2700a", "fbbf24") }
    nonisolated static var bad: Color { .dynamic("dc2626", "f87171") }
}

// MARK: Measures

enum Radius {
    /// Badges and small marks; thumbnails in rows; posters and cards; large panels.
    static let mark: CGFloat = 5, thumb: CGFloat = 8, card: CGFloat = 12, panel: CGFloat = 20
}

enum Space {
    static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 36
    /// The page's margin, the one of the system's titles and lists.
    static func margin(_ width: UserInterfaceSizeClass?) -> CGFloat { width == .regular ? 20 : 16 }
}

extension EdgeInsets {
    /// Left and right alone.
    nonisolated var sides: EdgeInsets { EdgeInsets(top: 0, leading: leading, bottom: 0, trailing: trailing) }
}

extension GeometryProxy {
    /// What a page has between its bars. From the whole screen, not from what
    /// the bars leave now: the pictures on it kept changing their height as the
    /// small player came and went.
    nonisolated var pageSize: CGSize {
        let all = size.height + safeAreaInsets.top + safeAreaInsets.bottom
        return CGSize(width: size.width, height: (all * (min(size.width, all) >= 600 ? 0.93 : 0.8)).rounded())
    }
}

/// The type scale, on the system's text styles so that it follows Dynamic Type.
extension Font {
    static let display = Font.system(.largeTitle, weight: .bold)
    static let pageTitle = Font.system(.title2, weight: .bold)
    static let section = Font.system(.title3, weight: .semibold)
    static let label = Font.system(.body, weight: .medium)
    static let cardTitle = Font.system(.footnote, weight: .medium)
    static let cardDetail = Font.system(.caption)
    static let button = Font.system(.callout, weight: .semibold)
}

// MARK: Accent

nonisolated struct RGB: Hashable, Sendable {
    var r, g, b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let n = UInt32(h, radix: 16) else { return nil }
        self.init(r: Double(n >> 16 & 255), g: Double(n >> 8 & 255), b: Double(n & 255))
    }

    var hex: String {
        func c(_ v: Double) -> String { String(format: "%02x", Int(max(0, min(255, v.rounded())))) }
        return "#" + c(r) + c(g) + c(b)
    }

    func mixed(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }

    var luminance: Double {
        func l(_ v: Double) -> Double { let s = v / 255; return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(r) + 0.7152 * l(g) + 0.0722 * l(b)
    }

    func color(_ alpha: Double = 1) -> UIColor { UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: alpha) }

    static let white = RGB(r: 255, g: 255, b: 255), black = RGB(r: 0, g: 0, b: 0)
}

/// The accent of the settings: a preset's id or "#rrggbb". Its colours follow
/// light and dark by themselves.
nonisolated struct Accent: Hashable, Sendable {
    struct Preset: Identifiable, Hashable, Sendable {
        let id, light, dark: String
        var nameKey: String { "accent.presets.\(id)" }
    }

    static let presets: [Preset] = [
        .init(id: "graphite", light: "#1d1f24", dark: "#e9eaee"), .init(id: "slate", light: "#5b6474", dark: "#9aa3b2"),
        .init(id: "sky", light: "#0a9fd8", dark: "#28b5ec"), .init(id: "blue", light: "#2f6bff", dark: "#5a8cff"),
        .init(id: "indigo", light: "#5b5bd6", dark: "#7b7cf0"), .init(id: "violet", light: "#8b5cf6", dark: "#a37cfa"),
        .init(id: "pink", light: "#e5487f", dark: "#f06a99"), .init(id: "red", light: "#e5484d", dark: "#f16a6e"),
        .init(id: "orange", light: "#f2711c", dark: "#f78a3c"), .init(id: "amber", light: "#d99a06", dark: "#f5b423"),
        .init(id: "green", light: "#2e9f5b", dark: "#46c47a"), .init(id: "teal", light: "#0f9b8e", dark: "#2bbfb0"),
    ]
    static let graphite = Accent("graphite")

    let id: String
    init(_ id: String) { self.id = id.isEmpty ? "graphite" : id }

    var isGraphite: Bool { base(dark: false) == RGB(hex: "#1d1f24") && base(dark: true) == RGB(hex: "#e9eaee") }

    /// Same rules as resolveAccent in the desktop's lib/accent.ts.
    func base(dark: Bool) -> RGB {
        if let p = Self.presets.first(where: { $0.id == id }) { return RGB(hex: dark ? p.dark : p.light)! }
        if let c = RGB(hex: id) { return dark && c.luminance < 0.12 ? c.mixed(.white, 0.25) : c }
        return RGB(hex: dark ? Self.presets[0].dark : Self.presets[0].light)!
    }

    private func pair(_ f: (RGB, Bool) -> UIColor) -> Color { Color(uiColor: .dynamic(f(base(dark: false), false), f(base(dark: true), true))) }

    /// Main buttons, progress, selected discs.
    var color: Color { pair { c, _ in c.color() } }
    /// Text and icons on `color`.
    var onColor: Color { pair { c, _ in c.luminance > 0.5 ? RGB(hex: "#111318")!.color() : .white } }
    /// Accented text and icons on the page.
    var ink: Color {
        if isGraphite { return .ink1 }
        return pair { c, dark in
            dark ? c.mixed(.white, 0.18).color() : c.mixed(.black, c.luminance > 0.45 ? 0.32 : 0.06).color()
        }
    }
    /// The bed of something selected.
    var soft: Color { pair { [isGraphite] c, dark in c.color(isGraphite ? (dark ? 0.12 : 0.07) : dark ? 0.2 : 0.12) } }
    /// The iPad's sidebar: under the white text of the chosen row, and the
    /// colour of the other rows' icons.
    var underWhite: Color { isGraphite ? .dynamic("1d1f24", "7b818e") : color }
    /// The tint of the system's switches and sliders, whose knob is white.
    var control: Color { isGraphite ? .dynamic("1d1f24", "8f95a1") : color }
}

extension EnvironmentValues {
    /// The accent chosen in the settings.
    @Entry var accent = Accent.graphite
}
