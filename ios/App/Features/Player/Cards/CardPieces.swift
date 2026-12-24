import SwiftUI

/// The line of a slider without a knob; it thickens while it is held.
struct FlatSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    /// Where it catches (the default).
    var home: Double?
    let text: (Double) -> String
    /// Told when the finger comes and goes.
    var held: (Bool) -> Void = { _ in }
    let set: (Double) -> Void
    @State private var start: Double?

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(verbatim: title).font(.system(.callout)).foregroundStyle(.white)
                Spacer(minLength: 8)
                Text(verbatim: text(value)).font(.system(.callout, weight: .medium)).foregroundStyle(.white.opacity(0.75)).rolling(value)
            }
            GeometryReader { g in
                let part = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                Capsule().fill(.white.opacity(0.18))
                    .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: max(0, g.size.width * min(1, part))) }
                    .clipShape(.capsule)
                    .frame(height: start == nil ? 5 : 11).frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { d in
                            if start == nil { start = value; Haptics.tap(); held(true) }
                            move(to: start! + d.translation.width / g.size.width * (range.upperBound - range.lowerBound))
                        }
                        .onEnded { _ in start = nil; held(false) })
            }
            .frame(height: 30)
        }
        .padding(.horizontal, 20)
        .motion(.quick, value: start == nil)
        .accessibilityElement().accessibilityLabel(title).accessibilityValue(text(value))
        .accessibilityAdjustableAction { move(to: value + ($0 == .increment ? step : -step)) }
    }

    private func move(to raw: Double) {
        var v = (min(max(raw, range.lowerBound), range.upperBound) / step).rounded() * step
        if let home, abs(v - home) < step * 1.5 { v = home }
        guard v != value else { return }
        if v == home { Haptics.select() }
        set(v)
    }
}

/// Leads to the next page of a card, or does something.
struct CardLink: View {
    let title: String
    var icon: IconName?
    var value: String?
    var leads = true
    let action: () -> Void
    var body: some View {
        Button(action: action) { CardLinkLabel(title: title, icon: icon, value: value, mark: leads ? .chevronRight : nil) }.buttonStyle(CardPress())
    }
}

struct CardLinkLabel: View {
    let title: String
    var icon: IconName?
    var value: String?
    var mark: IconName?
    var body: some View {
        HStack(spacing: 12) {
            if let icon { Icon(icon, size: 21).frame(width: 24) }
            Text(verbatim: title).font(.system(.callout)).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let value { Text(verbatim: value).font(.system(.callout)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).contentTransition(.opacity) }
            if let mark { Icon(mark, size: 16).foregroundStyle(.white.opacity(0.5)) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).frame(minHeight: 44).contentShape(.rect)
    }
}

struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { if configuration.isPressed { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.1)).padding(.horizontal, 8) } }
            .motion(.press, value: configuration.isPressed)
    }
}

struct CardToggle: View {
    let title: String
    let isOn: Bool
    let set: (Bool) -> Void
    var body: some View {
        Toggle(isOn: Binding { isOn } set: { v in Haptics.select(); set(v) }) { Text(verbatim: title).font(.system(.callout)).foregroundStyle(.white) }
            .tint(Color(white: 0.62))
            .padding(.horizontal, 20).frame(minHeight: 44)
    }
}

/// The head of a second page: back, title.
struct CardBack: View {
    let title: String
    let action: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Button { withMotion(.layout) { action() } } label: { Icon(.chevronLeft, size: 20).frame(width: 40, height: 40).contentShape(.circle) }
                .buttonStyle(PressStyle(scale: 0.88)).accessibilityLabel(L("common.back")).accessibilityIdentifier("player.card.back")
            Text(verbatim: title).font(.system(.headline, weight: .semibold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white).padding(.horizontal, 8).padding(.top, 9).padding(.bottom, 2)
    }
}

/// One line that says how something goes, or what went wrong.
struct CardNote: View {
    let text: String
    var isError = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isError { Icon(.circleAlert).font(.footnote) }
            Text(verbatim: text).font(.footnote).monospacedDigit().contentTransition(.opacity).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isError ? Color(hex: "#FFB86B") : .white.opacity(0.62))
        .padding(.horizontal, 20).padding(.vertical, 6)
    }
}

/// A few choices side by side.
struct CardChoice<V: Hashable>: View {
    let options: [(V, String)]
    let value: V
    let set: (V) -> Void
    @Namespace private var space
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { v, title in
                let on = v == value
                Button { guard !on else { return }; Haptics.select(); withMotion(.glide) { set(v) } } label: {
                    Text(verbatim: title).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? .black : .white).padding(.horizontal, 6)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background { if on { Capsule().fill(.white).matchedGeometryEffect(id: "bed", in: space) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(.white.opacity(0.1), in: .capsule).padding(.horizontal, 16)
    }
}
