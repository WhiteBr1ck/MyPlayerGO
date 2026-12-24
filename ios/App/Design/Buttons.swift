import SwiftUI

/// A disc with an icon.
struct RoundButton: View {
    enum Size { case small, regular, large
        var disc: CGFloat { self == .small ? 32 : self == .regular ? 42 : 56 }
        var icon: CGFloat { self == .small ? 18 : self == .regular ? 22 : 30 }
    }
    enum Look {
        /// On the page; the main one, in the accent; on a picture.
        case soft, filled, onPicture
    }
    let icon: IconName
    let label: String
    var size: Size = .regular
    var look: Look = .soft
    /// Switched on: the disc fills with the accent.
    var isOn = false
    var isBusy = false
    let action: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.iconStyle) private var style
    @Environment(\.isEnabled) private var isEnabled

    init(_ icon: IconName, _ label: String, size: Size = .regular, look: Look = .soft, isOn: Bool = false, isBusy: Bool = false, action: @escaping () -> Void) {
        self.icon = icon; self.label = label; self.size = size; self.look = look; self.isOn = isOn; self.isBusy = isBusy; self.action = action
    }

    private var full: Bool { look == .filled || isOn }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isBusy { Spinner(size: size.icon).blurFade() } else { Icon(icon, style: style == .line ? nil : .solid, size: size.icon).blurFade() }
            }
            .foregroundStyle(full ? accent.onColor : look == .onPicture ? .white : .ink1)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .frame(width: size.disc, height: size.disc)
            .background {
                ZStack {
                    if look == .onPicture { Circle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark) }
                    Circle().fill(full ? accent.color : look == .onPicture ? .black.opacity(0.2) : .control)
                }
            }
            .opacity(isEnabled ? 1 : 0.4)
            .padding(max(0, (44 - size.disc) / 2))
            .contentShape(.circle)
            .padding(-max(0, (44 - size.disc) / 2))
        }
        .buttonStyle(PressStyle(scale: 0.9))
        .disabled(isBusy)
        .motion(.quick, value: isOn)
        .motion(.quick, value: isBusy)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The look of capsule buttons, for `Button`, `AsyncButton`, `Menu`, links.
struct CapsuleStyle: ButtonStyle {
    enum Look { case primary, soft, destructive }
    var look: Look = .soft
    /// As wide as its place.
    var wide = false
    @Environment(\.accent) private var accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.button)
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(look == .primary ? accent.onColor : look == .destructive ? .bad : .ink1)
            .padding(.horizontal, 20)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 46)
            .background(look == .primary ? accent.color : configuration.isPressed ? .controlPressed : .control, in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? 0.97 : 1)
            .opacity(configuration.isPressed && look == .primary ? 0.88 : 1)
            .motion(.press, value: configuration.isPressed)
    }
}

/// The words and icon in a capsule; the icon turns into a spinner.
struct CapsuleLabel: View {
    let title: String
    var icon: IconName?
    var isBusy = false
    var body: some View {
        HStack(spacing: 8) {
            if isBusy { Spinner(size: 18).blurFade() } else if let icon { Icon(icon, style: .solid, size: 21).blurFade() }
            Text(verbatim: title).contentTransition(.opacity)
        }
        .motion(.quick, value: isBusy)
        .motion(.quick, value: title)
    }
}

/// The one main action of a page: a capsule in the accent.
struct PrimaryButton: View {
    let title: String
    var icon: IconName?
    var wide = false
    let action: () -> Void
    init(_ title: String, icon: IconName? = nil, wide: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.wide = wide; self.action = action
    }
    var body: some View {
        Button(action: action) { CapsuleLabel(title: title, icon: icon) }.buttonStyle(CapsuleStyle(look: .primary, wide: wide))
    }
}

/// The other actions next to it.
struct SoftButton: View {
    let title: String
    var icon: IconName?
    var wide = false
    let action: () -> Void
    init(_ title: String, icon: IconName? = nil, wide: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.wide = wide; self.action = action
    }
    var body: some View {
        Button(action: action) { CapsuleLabel(title: title, icon: icon) }.buttonStyle(CapsuleStyle(look: .soft, wide: wide))
    }
}

/// Runs async work: a spinner while it lasts, the error under the button, a
/// tick for a moment when it went well.
struct AsyncButton: View {
    let title: String
    var icon: IconName?
    var look: CapsuleStyle.Look = .primary
    var wide = false
    let work: () async throws -> Void
    @State private var isBusy = false
    @State private var isDone = false
    @State private var error: String?

    init(_ title: String, icon: IconName? = nil, look: CapsuleStyle.Look = .primary, wide: Bool = false, work: @escaping () async throws -> Void) {
        self.title = title; self.icon = icon; self.look = look; self.wide = wide; self.work = work
    }

    var body: some View {
        VStack(spacing: 8) {
            Button(action: run) { CapsuleLabel(title: title, icon: isDone ? .check : icon, isBusy: isBusy) }
                .buttonStyle(CapsuleStyle(look: look, wide: wide))
                .allowsHitTesting(!isBusy)
            if let error { ErrorLine(error).blurFade() }
        }
    }

    private func run() {
        withMotion(.layout) { isBusy = true; error = nil }
        Task {
            do {
                try await work()
                Haptics.success()
                withMotion(.quick) { isBusy = false; isDone = true }
                try? await Task.sleep(for: .seconds(1.4))
                withMotion(.quick) { isDone = false }
            } catch is CancellationError { isBusy = false } catch {
                Haptics.error()
                withMotion(.layout) { isBusy = false; self.error = error.localizedDescription }
            }
        }
    }
}

/// An error in its own words.
struct ErrorLine: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Icon(.circleAlert).font(.footnote)
            Text(verbatim: text).font(.footnote).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.bad)
        .accessibilityElement(children: .combine)
    }
}

/// An open ring that turns.
struct Spinner: View {
    var size: CGFloat = 20
    @State private var turning = false
    var body: some View {
        Circle().trim(from: 0, to: 0.7)
            .stroke(style: StrokeStyle(lineWidth: max(1.5, size * 0.1), lineCap: .round))
            .frame(width: size * 0.78, height: size * 0.78)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.85).repeatForever(autoreverses: false), value: turning)
            .frame(width: size, height: size)
            // It turns for ever, its place doesn't: a row it moves with would else
            // take it along between the old place and the new.
            .geometryGroup()
            .onAppear { turning = true }
            .accessibilityLabel(L("kit.loading"))
    }
}

/// A choice of a few; the bed glides to the chosen one.
struct Segmented<Value: Hashable>: View {
    struct Option: Identifiable { let value: Value; let title: String; var icon: IconName?; var id: Value { value } }
    @Binding var selection: Value
    let options: [Option]
    /// Each as wide as the others, over the whole width.
    var wide = false
    @Namespace private var space
    @Environment(\.accent) private var accent

    init(_ selection: Binding<Value>, _ options: [(Value, String)], wide: Bool = false) {
        _selection = selection; self.options = options.map { .init(value: $0.0, title: $0.1) }; self.wide = wide
    }
    init(_ selection: Binding<Value>, icons options: [(Value, String, IconName)], wide: Bool = false) {
        _selection = selection; self.options = options.map { .init(value: $0.0, title: $0.1, icon: $0.2) }; self.wide = wide
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { o in
                let on = o.value == selection
                Button {
                    guard !on else { return }
                    Haptics.select()
                    withMotion(.glide) { selection = o.value }
                } label: {
                    HStack(spacing: 6) {
                        if let icon = o.icon { Icon(icon, size: 18) }
                        Text(verbatim: o.title).lineLimit(1)
                    }
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(on ? accent.onColor : .ink2)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: wide ? .infinity : nil, minHeight: 34)
                    .background { if on { Capsule().fill(accent.color).matchedGeometryEffect(id: "bed", in: space) } }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.control, in: .capsule)
    }
}
