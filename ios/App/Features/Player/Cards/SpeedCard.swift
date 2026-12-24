import SwiftUI

struct SpeedCard: View {
    let ui: PlayerUI
    private let presets = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3]

    var body: some View {
        let r = ui.engine.rate
        VStack(spacing: 14) {
            Text(verbatim: PlayerText.speed(r)).font(.system(size: 34, weight: .semibold)).rolling(r).foregroundStyle(.white)
                .accessibilityIdentifier("player.speed.value")
            Ruler(value: r, range: ui.engine.rateRange) { ui.setRate($0) }
                .frame(height: 46)
                .accessibilityElement().accessibilityLabel(L("player.cards.speed")).accessibilityValue(PlayerText.speed(r))
                .accessibilityAdjustableAction { ui.setRate(r + ($0 == .increment ? 0.05 : -0.05)) }
                .accessibilityIdentifier("player.speed.ruler")
            HStack(spacing: 0) {
                ForEach(presets.filter { ui.engine.rateRange.contains($0) }, id: \.self) { p in
                    let on = abs(p - r) < 0.001
                    Button { Haptics.select(); withMotion(.glide) { ui.setRate(p) } } label: {
                        Text(verbatim: String(format: "%g", p)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(on ? .black : .white)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background { if on { Capsule().fill(.white).matchedGeometryEffect(id: "bed", in: space) } }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(PlayerText.speed(p)).accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("player.speed.\(String(format: "%g", p))")
                }
            }
            .padding(3).background(.white.opacity(0.1), in: .capsule).padding(.horizontal, 14)
        }
        .padding(.vertical, 18)
    }
    @Namespace private var space
}

/// A ruler under a fixed mark: 0.05 a line.
private struct Ruler: View {
    let value: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void
    @State private var start: Double?
    /// Between two lines, while the finger moves.
    @State private var loose: Double?

    private let gap: CGFloat = 10
    private let step = 0.05

    var body: some View {
        RulerTicks(value: loose ?? value, range: range, gap: gap, step: step)
            .animation(start == nil ? Motion.glide.animation : nil, value: loose ?? value)
            .overlay(alignment: .bottom) { Capsule().fill(.white).frame(width: 3, height: 32) }
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing) }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { g in
                    if start == nil { start = value }
                    move(to: start! - g.translation.width / gap * step)
                }
                .onEnded { g in
                    // Goes on a little, like a wheel.
                    let to = (start ?? value) - (g.translation.width + (g.predictedEndTranslation.width - g.translation.width) * 0.35) / gap * step
                    start = nil; loose = nil
                    set(min(max(to, range.lowerBound), range.upperBound))
                })
    }

    private func move(to raw: Double) {
        let v = min(max(raw, range.lowerBound), range.upperBound)
        loose = v
        let s = (v / step).rounded() * step
        if abs(s - value) > step / 2 { Haptics.select(); set(s) }
    }
}

private struct RulerTicks: View, Animatable {
    var value: Double
    let range: ClosedRange<Double>
    let gap: CGFloat
    let step: Double
    var animatableData: Double { get { value } set { value = newValue } }

    var body: some View {
        Canvas { c, size in
            let mid = size.width / 2
            let lo = Int((range.lowerBound / step).rounded()), hi = Int((range.upperBound / step).rounded())
            for i in lo...hi {
                let v = Double(i) * step, x = mid + (v - value) / step * gap
                guard x > -20, x < size.width + 20 else { continue }
                let whole = i % 20 == 0, half = i % 5 == 0
                let h: CGFloat = whole ? 20 : half ? 14 : 8
                c.fill(Path(roundedRect: CGRect(x: x - 0.75, y: size.height - h, width: 1.5, height: h), cornerRadius: 0.75), with: .color(.white.opacity(whole ? 0.85 : half ? 0.55 : 0.3)))
                if whole { c.draw(Text(verbatim: "\(i / 20)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7)), at: CGPoint(x: x, y: 7)) }
            }
        }
    }
}
