import SwiftUI
import UIKit

/// The app's movements. With Reduce Motion of iOS every one
/// is a short cross-fade.
enum Motion: CaseIterable {
    /// Press and release.
    case press
    /// Small state changes: an icon, a tick, a colour.
    case quick
    /// Selections that glide to another place.
    case glide
    /// Layout: something opens, closes or grows.
    case layout
    /// Content that arrives.
    case fade

    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    var animation: Animation {
        if Motion.isReduced { return .easeOut(duration: 0.18) }
        switch self {
        case .press: return .spring(duration: 0.22, bounce: 0.2)
        case .quick: return .smooth(duration: 0.22)
        case .glide: return .spring(duration: 0.34, bounce: 0.14)
        case .layout: return .smooth(duration: 0.34)
        case .fade: return .easeOut(duration: 0.24)
        }
    }
}

func withMotion<R>(_ m: Motion, _ body: () throws -> R) rethrows -> R { try withAnimation(m.animation, body) }

extension View {
    /// Animates the change of `value`.
    func motion<V: Equatable>(_ m: Motion, value: V) -> some View { animation(m.animation, value: value) }

    /// Fades in and out with blur; plain with Reduce Motion.
    func blurFade() -> some View { transition(.blurFade) }

    /// Numbers roll to the next.
    func rolling(_ value: Double) -> some View {
        monospacedDigit()
            .contentTransition(Motion.isReduced ? .opacity : .numericText(value: value))
            .motion(.quick, value: value)
    }
}

extension AnyTransition {
    static var blurFade: AnyTransition {
        Motion.isReduced ? .opacity : .modifier(active: BlurFade(shown: false), identity: BlurFade(shown: true))
    }
}

private struct BlurFade: ViewModifier {
    let shown: Bool
    func body(content: Content) -> some View { content.opacity(shown ? 1 : 0).blur(radius: shown ? 0 : 8) }
}

/// Shrinks a little under the finger.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .motion(.press, value: configuration.isPressed)
    }
}

enum Haptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let impact = UIImpactFeedbackGenerator(style: .light)
    private static let notice = UINotificationFeedbackGenerator()

    static func select() { selection.selectionChanged() }
    static func tap() { impact.impactOccurred() }
    static func success() { notice.notificationOccurred(.success) }
    static func error() { notice.notificationOccurred(.error) }
}
