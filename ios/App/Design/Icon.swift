import SwiftUI

enum IconStyle: Hashable {
    case duotone, line
    /// A filled glyph, for one that sits on a disc or capsule (play, pause,
    /// skip, heart, star, bookmark); the others stay as they are.
    case solid
}

extension EnvironmentValues {
    /// The style of the icons in a subtree: outlined, unless something is chosen.
    @Entry var iconStyle = IconStyle.line
}

extension IconName {
    /// The symbol in the asset catalogue, for `Image(_:)` and `Tab(_:image:)`.
    func asset(_ style: IconStyle = .line) -> String {
        if style == .solid, Self.solids.contains(self) { return "Icons/\(rawValue).solid" }
        let s: IconStyle = Self.lineOnly.contains(self) ? .line : Self.duotoneOnly.contains(self) ? .duotone : style
        return "Icons/\(rawValue).\(s == .line ? "line" : "duotone")"
    }
}

/// A Kubai icon. `size` is the side of its box at the standard text size and
/// grows with Dynamic Type; without it the icon follows the font around it.
/// A changed name morphs into the new icon.
struct Icon: View {
    let name: IconName
    var style: IconStyle?
    var size: CGFloat?
    @Environment(\.iconStyle) private var around
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ name: IconName, style: IconStyle? = nil, size: CGFloat? = nil) {
        self.name = name; self.style = style; self.size = size
    }

    /// The box is 1.24 em wide.
    private static let em: CGFloat = 1.24

    var body: some View {
        let box = size.map { $0 * min(scale, 1.6) }
        Image(name.asset(style ?? around))
            .symbolRenderingMode(.hierarchical)
            .font(box.map { .system(size: $0 / Self.em) })
            .imageScale(.medium)
            .contentTransition(Motion.isReduced ? .opacity : .symbolEffect(.replace.offUp))
            .animation(Motion.quick.animation, value: name)
            .frame(width: box, height: box)
            .accessibilityHidden(true)
    }
}

/// The two arrows with the seconds they jump (1 to 60).
struct SeekIcon: View {
    enum Direction { case back, forward }
    let direction: Direction
    let seconds: Int
    var size: CGFloat = 28
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ direction: Direction, _ seconds: Int, size: CGFloat = 28) {
        self.direction = direction; self.seconds = seconds; self.size = size
    }

    var body: some View {
        Icon(direction == .back ? .rotateCcw : .rotateCw, style: .line, size: size)
            .overlay {
                Text(verbatim: "\(seconds)")
                    .font(.system(size: size * min(scale, 1.6) * 0.33, weight: .bold))
                    .rolling(Double(seconds))
                    .offset(y: size * min(scale, 1.6) * 0.02)
            }
            .accessibilityLabel("\(direction == .back ? "−" : "+")\(seconds) s")
    }
}

extension Label where Title == Text, Icon == Image {
    /// A label for menus and swipe actions: `Label("Play", icon: .play)`.
    /// Line icons, because menus paint both tones of the others alike; in a
    /// tool bar take `style: .duotone`.
    init(_ title: String, icon: IconName, style: IconStyle = .line) {
        self.init(title, image: icon.asset(style))
    }
}
