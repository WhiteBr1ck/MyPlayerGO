import SwiftUI

/// What a gesture is doing: brightness and volume as slim lines at their
/// side, the time large, the speed as a small capsule at the top.
struct PlayerHint: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics

    var body: some View {
        ZStack {
            switch ui.hint {
            case .brightness(let v): level(v, icon: v < 0.5 ? .sunDim : .sun, title: L("pl.brightness"), at: .leading)
            case .volume(let v): level(v, icon: v == 0 ? .volumeX : v < 0.5 ? .volume1 : .volume2, title: L("player.volume"), at: .trailing)
            case .time(let from, let to):
                VStack(spacing: 2) {
                    Text(verbatim: PlayerText.time(to)).font(.system(size: 44, weight: .semibold)).monospacedDigit().contentTransition(.numericText(value: to))
                    Text(verbatim: (to >= from ? "+" : "−") + PlayerText.time(abs(to - from))).font(.system(.headline, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
                }
                .foregroundStyle(.white).padding(.horizontal, 28).padding(.vertical, 14)
                .playerBed(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .blurFade()
                .position(x: middle.midX, y: middle.midY)
            case .speed(let r):
                HStack(spacing: 8) {
                    Icon(.fastForward, style: .solid, size: 18)
                    Text(verbatim: PlayerText.speed(r)).font(.system(.subheadline, weight: .semibold)).rolling(r)
                }
                .foregroundStyle(.white).padding(.horizontal, 16).frame(height: 36)
                .playerBed(Capsule())
                .blurFade()
                .frame(maxHeight: .infinity, alignment: .top).padding(.top, metrics.onStage.top + 6)
                .frame(width: metrics.stage.width).frame(maxWidth: .infinity, alignment: .leading)
            case nil: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Never in the fold.
    private var middle: CGRect { metrics.stage }

    private func level(_ v: Double, icon: IconName, title: String, at edge: Alignment) -> some View {
        VStack(spacing: 10) {
            Icon(icon, size: 22)
            Capsule().fill(.white.opacity(0.25)).frame(width: 5, height: 120)
                .overlay(alignment: .bottom) { Capsule().fill(.white).frame(width: 5, height: 120 * v) }
        }
        .foregroundStyle(.white).padding(.vertical, 14).frame(width: 42)
        .playerBed(Capsule())
        .blurFade()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
        // Over the film, not across the fold below it.
        .frame(height: metrics.pose == .table ? metrics.stage.height : nil).frame(maxHeight: .infinity, alignment: .top)
        .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing)
    }
}

/// The double tap's answer: a round wave from the finger and the sum.
struct SkipRipple: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    var body: some View {
        GeometryReader { g in
            if let s = ui.skip, let p = s.point {
                let back = s.side == .back
                ZStack {
                    Wave(count: s.taps).position(p)
                        .frame(width: g.size.width, height: g.size.height)
                        .mask(alignment: ui.skipZone == .left ? .leading : ui.skipZone == .right ? .trailing : .center) { Rectangle().frame(width: g.size.width * 0.42) }
                    VStack(spacing: 6) {
                        Icon(back ? .rewind : .fastForward, style: .solid, size: 34)
                        Text(verbatim: s.seconds.map { L("pl.seconds", ["n": $0]) } ?? L("pl.keyframes", ["n": s.taps]))
                            .font(.system(.subheadline, weight: .semibold)).rolling(Double(s.seconds ?? s.taps))
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 6)
                    .position(x: g.size.width * (ui.skipZone == .left ? 0.18 : ui.skipZone == .right ? 0.82 : back ? 0.32 : 0.68), y: metrics.pose == .table ? metrics.stage.midY : g.size.height * (ui.skipZone == .middle ? 0.3 : 0.5))
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Wave: View {
        let count: Int
        var body: some View {
            Circle().fill(.white)
                .frame(width: 620, height: 620)
                .keyframeAnimator(initialValue: (0.1, 0.0), trigger: count, content: { v, k in v.scaleEffect(k.0).opacity(k.1) }) { _ in
                    KeyframeTrack(\.0) { MoveKeyframe(0.1); CubicKeyframe(1, duration: 0.5) }
                    KeyframeTrack(\.1) { MoveKeyframe(0.2); CubicKeyframe(0.14, duration: 0.2); CubicKeyframe(0, duration: 0.35) }
                }
                .onAppear {}
        }
    }
}
