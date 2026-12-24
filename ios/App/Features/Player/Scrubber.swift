import PlayerEngine
import SwiftUI

/// The line of time in a flat capsule: thin, without a knob, thicker while
/// it is held. Above the finger a still, the time and the chapter's name.
struct Scrubber: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics

    var body: some View {
        let shown = ui.position
        let rolls = ui.scrubTime != nil || ui.isJumping
        HStack(spacing: 12) {
            ClockText(seconds: shown, rolls: rolls).accessibilityHidden(true)
            ScrubLine(ui: ui, metrics: metrics)
            TimeAtEnd(ui: ui, rolls: rolls)
        }
        .padding(.horizontal, 16).frame(height: 44)
        .playerBed(Capsule())
    }
}

/// What is left, or how long it is in all: a tap changes it.
struct TimeAtEnd: View {
    let ui: PlayerUI
    let rolls: Bool
    var body: some View {
        let total = Preferences.shared.showsTotalTime, all = ui.engine.timeline.duration, time = total ? all : max(0, all - ui.position)
        Button { Haptics.select(); withMotion(.quick) { Preferences.shared.showsTotalTime.toggle() }; ui.poke() } label: {
            ZStack(alignment: .trailing) {
                ClockText(seconds: time, sign: total ? "" : "−", rolls: rolls && !total).id(total).transition(.blurFade)
            }
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L(total ? "pl.totalTime" : "pl.timeLeft")).accessibilityValue(PlayerText.time(time))
        .accessibilityIdentifier("player.time")
    }
}

/// The chapter the film is in, above the start of the line.
struct ChapterName: View {
    let ui: PlayerUI
    var body: some View {
        if let name = ui.engine.chapter(at: ui.position)?.title.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            Text(verbatim: name).font(.system(.footnote, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                .contentTransition(.opacity).motion(.fade, value: name)
                // As the title: no bed. One of glass lay over the words.
                .shadow(color: .black.opacity(ui.brightness.bottom ? 0.75 : 0.35), radius: ui.brightness.bottom ? 5 : 3).padding(.leading, 18)
                .allowsHitTesting(false)
        }
    }
}

/// Digits that keep their places and roll when the user moves in time.
struct ClockText: View {
    let seconds: Double
    var sign = ""
    let rolls: Bool
    var body: some View {
        let s = PlayerText.time(seconds)
        Text(verbatim: sign + s)
            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
            .foregroundStyle(.white)
            .contentTransition(rolls && !Motion.isReduced ? .numericText(value: seconds.rounded()) : .identity)
            .animation(rolls ? Motion.quick.animation : nil, value: s)
            .lineLimit(1).fixedSize()
    }
}

struct ScrubLine: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    /// No stills and no chapters.
    var isMusic = false
    @Environment(PlayerSession.self) private var session
    @State private var width: CGFloat = 1
    /// Where the finger was last, and how fine it moves there.
    @State private var last: CGFloat?
    @State private var fine = 1.0

    private var isHeld: Bool { last != nil }

    var body: some View {
        let t = ui.engine.timeline
        let total = max(t.duration, 0.001)
        let at = min(1, max(0, ui.position / total))
        let height: CGFloat = isHeld ? 11 : 5
        ZStack(alignment: .leading) {
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.22))
                ForEach(Array(t.bufferedRanges.enumerated()), id: \.offset) { _, r in
                    Rectangle().fill(.white.opacity(0.26))
                        .frame(width: max(0, (min(r.upperBound, total) - r.lowerBound) / total * width))
                        .offset(x: r.lowerBound / total * width)
                }
                ForEach(session.skip.segments, id: \.self) { s in
                    Rectangle().fill(Color(hex: "#F5B423").opacity(0.75))
                        .frame(width: max(2, (min(s.end, total) - s.start) / total * width))
                        .offset(x: s.start / total * width)
                }
                Rectangle().fill(.white).frame(width: max(0, at * width))
                    .animation(ui.isJumping && !isHeld ? Motion.layout.animation : nil, value: at)
            }
            .frame(height: height)
            .mask { ChapterShape(starts: starts(total), width: width).fill(.white) }
        }
        .frame(maxWidth: .infinity).frame(height: 44)
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { width = max(1, $0) }
        .contentShape(.rect)
        .gesture(drag(total))
        .overlay(alignment: .top) {
            // Stands on the upper edge.
            Color.clear.frame(height: 0).overlay(alignment: .bottomLeading) { if !isMusic { bubble(at) } }
        }
        .motion(.quick, value: isHeld)
        .allowsHitTesting(ui.engine.canSeek && t.duration > 0)
        .accessibilityElement()
        .accessibilityLabel(L("player.scrubber.progressAria"))
        .accessibilityValue(L("pl.elapsed", ["time": PlayerText.time(t.position)]))
        .accessibilityAdjustableAction { d in ui.skip(d == .increment ? .forward : .back) }
        .accessibilityIdentifier("player.scrubber")
    }

    private func starts(_ total: Double) -> [Double] {
        let c = ui.engine.chapters
        guard c.count > 1, CGFloat(c.count) * 9 < width else { return [] }
        return c.map { $0.start / total }.filter { $0 > 0.004 && $0 < 0.996 }
    }

    private func drag(_ total: Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { g in
                guard let before = last else {
                    last = g.location.x; fine = 1
                    ui.beginScrub()
                    Haptics.tap()
                    return
                }
                // The further up the finger, the finer.
                let up = max(0, -g.location.y)
                let now = up < 70 ? 1 : up < 130 ? 0.5 : up < 190 ? 0.25 : 0.1
                if now != fine { Haptics.select(); fine = now }
                let dx = g.location.x - before
                last = g.location.x
                if dx != 0, let from = ui.scrubTime { ui.moveScrub(to: from + dx / width * total * now) }
            }
            .onEnded { g in
                let isTap = abs(g.translation.width) < 4 && abs(g.translation.height) < 8
                if isTap { ui.moveScrub(to: g.location.x / width * total) }
                last = nil; fine = 1
                ui.endScrub()
            }
    }

    @ViewBuilder private func bubble(_ at: Double) -> some View {
        if let time = ui.scrubTime {
            let w: CGFloat = metrics.isPad ? 260 : metrics.isLandscape ? 200 : 176
            ScrubBubble(ui: ui, time: time, width: w, fine: isHeld ? fine : 1)
                .frame(width: w).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)
                // Not over the ends of the capsule.
                .offset(x: min(max(at * width - w / 2, -56), width - w + 56))
                .allowsHitTesting(false)
                .blurFade()
        }
    }
}

/// The line, cut at the chapters.
private struct ChapterShape: Shape {
    let starts: [Double]
    let width: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(), from: CGFloat = 0
        for (i, x) in (starts + [1]).enumerated() {
            let to = x * r.width - (i < starts.count ? 1.25 : 0)
            let piece = CGRect(x: from, y: r.minY, width: max(1, to - from), height: r.height)
            let ends = starts.isEmpty ? r.height / 2 : min(r.height / 2, 2.5)
            p.addRoundedRect(in: piece, cornerSize: CGSize(width: ends, height: ends))
            from = x * r.width + 1.25
        }
        return p
    }
}

private struct ScrubBubble: View {
    let ui: PlayerUI
    let time: Double
    let width: CGFloat
    let fine: Double

    var body: some View {
        VStack(spacing: 6) {
            // Only once there is a picture: until then the time alone.
            if ui.engine.scrub?.still != nil || ui.engine.thumbnails.systemView != nil {
                let size = ui.engine.details?.video?.displaySize ?? CGSize(width: 16, height: 9)
                let ratio = min(2.6, max(0.8, size.width / max(1, size.height)))
                Color.black.aspectRatio(ratio, contentMode: .fit)
                    .overlay { ScrubStillView(engine: ui.engine) }
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .transition(.blurFade)
            }
            HStack(spacing: 8) {
                Text(verbatim: PlayerText.time(time)).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    .contentTransition(Motion.isReduced ? .identity : .numericText(value: time.rounded())).motion(.quick, value: Int(time))
                if fine < 1 { Text(verbatim: "1/\(Int(1 / fine))").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.65)).monospacedDigit().blurFade() }
                if let c = ui.engine.chapter(at: time)?.title, !c.isEmpty {
                    Text(verbatim: c).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).contentTransition(.opacity)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).frame(height: 32)
            .playerBed(Capsule())
        }
        .motion(.quick, value: fine)
        .motion(.quick, value: ui.engine.scrub?.still == nil)
    }
}
