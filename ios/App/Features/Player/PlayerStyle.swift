import SwiftUI

/// The bed of everything that lies on the picture: flat with real blur and a
/// slightly dark base, or the system's Liquid Glass.
private struct PlayerBed<S: InsettableShape>: ViewModifier {
    let shape: S
    let isDense: Bool
    let isInteractive: Bool
    @Environment(\.bedIsHidden) private var isHidden

    func body(content: Content) -> some View {
        if Preferences.shared.controlStyle == .glass {
            content.opacity(isHidden ? 0 : 1).glassEffect(isHidden ? .identity : isInteractive ? .regular.interactive() : .regular, in: shape)
        } else {
            content.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(.black.opacity(isDense ? 0.42 : 0.26))
                }
                .environment(\.colorScheme, .dark)
            }
        }
    }
}

extension EnvironmentValues {
    /// Glass doesn't follow `opacity`: it has to be told.
    @Entry fileprivate var bedIsHidden = false
}

private struct PlayerHidden: ViewModifier {
    let isHidden: Bool
    /// What is around it is hidden: its glass has to go too.
    @Environment(\.bedIsHidden) private var isAround
    func body(content: Content) -> some View {
        content.opacity(isHidden ? 0 : 1).environment(\.bedIsHidden, isHidden || isAround).allowsHitTesting(!isHidden).accessibilityHidden(isHidden)
            .motion(.quick, value: isHidden)
    }
}

extension View {
    /// Not seen and not touched, but keeps its place.
    func playerHidden(_ isHidden: Bool) -> some View { modifier(PlayerHidden(isHidden: isHidden)) }

    /// `isDense`: for cards with a lot to read.
    func playerBed(_ shape: some InsettableShape, isDense: Bool = false, isInteractive: Bool = false) -> some View {
        modifier(PlayerBed(shape: shape, isDense: isDense, isInteractive: isInteractive))
    }
}

/// Glass shapes near each other melt together; flat ones need no container.
struct PlayerGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content
    var body: some View {
        if Preferences.shared.controlStyle == .glass { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

/// A round button on the picture.
struct PlayerDisc<Label: View>: View {
    let title: String
    var size: CGFloat = 42
    let action: () -> Void
    @ViewBuilder let label: Label

    init(_ title: String, size: CGFloat = 42, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.title = title; self.size = size; self.action = action; self.label = label()
    }

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .playerBed(Circle(), isInteractive: true)
                .contentShape(Circle().inset(by: min(0, (size - 44) / 2)))
        }
        .buttonStyle(PressStyle(scale: 0.9))
        .accessibilityLabel(title)
    }
}

extension PlayerDisc where Label == Icon {
    init(_ icon: IconName, _ title: String, style: IconStyle? = nil, size: CGFloat = 42, glyph: CGFloat = 22, action: @escaping () -> Void) {
        self.init(title, size: size, action: action) { Icon(icon, style: style, size: glyph) }
    }
}
