import PlayerEngine
import SwiftUI

/// The place of the scrubber for a channel: 直播, what is on and how far it
/// is, or how the connection does; the line to rewind where there is one.
struct LiveBar: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @State private var channel: API.ChannelView?
    @State private var turn = 0

    private var isBehind: Bool { ui.engine.timeline.liveRange != nil && ui.engine.timeline.secondsBehindLive > 12 }

    var body: some View {
        let state = session.liveState.state
        VStack(spacing: 8) {
            if isBehind, ui.scrubTime == nil {
                HStack {
                    Spacer()
                    Button { Haptics.tap(); Task { await ui.engine.seekToLive() } } label: {
                        HStack(spacing: 7) { Icon(.fastForward, style: .solid, size: 16); Text(verbatim: L("pl.live.back")).font(.system(.footnote, weight: .semibold)) }
                            .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 34).playerBed(Capsule(), isInteractive: true)
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("player.live.back")
                }
                .blurFade()
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Circle().fill(state == "failed" || state == "reconnecting" || isBehind ? .white.opacity(0.4) : Color(hex: "#F2484D")).frame(width: 7, height: 7)
                        Text(verbatim: L("iptv.player.live")).font(.system(size: 13, weight: .bold))
                    }
                    if let n = channel?.number, n > 0 { Text(verbatim: "\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.55)) }
                    ZStack(alignment: .leading) {
                        switch state {
                        case "reconnecting":
                            HStack(spacing: 8) {
                                Spinner(size: 15)
                                Text(verbatim: L("iptv.player.reconnecting"))
                                if session.liveState.attempt > 1 { Text(verbatim: L("iptv.player.attempt", ["n": session.liveState.attempt, "max": session.liveState.max])).foregroundStyle(.white.opacity(0.55)) }
                            }
                            .blurFade()
                        case "failed":
                            HStack(spacing: 8) {
                                Text(verbatim: L("iptv.player.signalLost"))
                                Button { session.retryLive() } label: { Text(verbatim: L("iptv.player.retry")).padding(.horizontal, 12).frame(height: 28).background(.white.opacity(0.16), in: .capsule) }.buttonStyle(PressStyle())
                            }
                            .blurFade()
                        default: programme.blurFade()
                        }
                    }
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 44)
                if let r = ui.engine.timeline.liveRange, r.upperBound - r.lowerBound > 30 { RewindLine(ui: ui, range: r).padding(.bottom, 6) }
            }
            .foregroundStyle(.white).padding(.horizontal, 16)
            .playerBed(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .motion(.layout, value: state)
        .motion(.layout, value: isBehind)
        .task(id: "\(session.request?.channelId ?? "") \(turn)") {
            guard let id = session.request?.channelId, !id.isEmpty else { return }
            let c = try? await Backend.shared.iptvChannelInfo(id)
            withMotion(.fade) { channel = c }
            // Again when the programme ends.
            let end = Double(c?.now?.stop ?? 0) / 1000 - Date.now.timeIntervalSince1970
            try? await Task.sleep(for: .seconds(end > 0 ? min(end + 2, 1800) : 300))
            if !Task.isCancelled { turn += 1 }
        }
    }

    @ViewBuilder private var programme: some View {
        if let p = channel?.now {
            HStack(spacing: 10) {
                Text(verbatim: p.title)
                if metrics.size.width > 500 { Text(verbatim: LiveTime.clock(p.start)).foregroundStyle(.white.opacity(0.55)).monospacedDigit() }
                ProgrammeLine(programme: p).frame(minWidth: 40)
                Text(verbatim: LiveTime.clock(p.stop)).foregroundStyle(.white.opacity(0.55)).monospacedDigit()
                if metrics.size.width > 760, let n = channel?.next { Text(verbatim: L("iptv.player.upNext")).foregroundStyle(.white.opacity(0.55)); Text(verbatim: n.title) }
            }
        } else if channel != nil { Text(verbatim: L("iptv.noGuide")).foregroundStyle(.white.opacity(0.55)) }
    }

    /// Back as far as the channel is kept.
    private struct RewindLine: View {
        let ui: PlayerUI
        let range: ClosedRange<Double>
        @State private var isHeld = false
        var body: some View {
            let t = ui.scrubTime ?? ui.engine.timeline.position, total = range.upperBound - range.lowerBound
            HStack(spacing: 10) {
                Text(verbatim: "−" + PlayerText.time(range.upperBound - t)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7)).frame(minWidth: 44, alignment: .leading)
                    // Live is live: no "−0:00".
                    .opacity(range.upperBound - t < 1 ? 0 : 1)
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: g.size.width * min(1, max(0, (t - range.lowerBound) / total))) }
                        .clipShape(.capsule).frame(height: isHeld ? 11 : 5).frame(maxHeight: .infinity).contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { d in
                                if !isHeld { withMotion(.quick) { isHeld = true }; Haptics.tap() }
                                ui.scrubLive(to: range.lowerBound + min(1, max(0, d.location.x / g.size.width)) * total)
                            }
                            .onEnded { _ in withMotion(.quick) { isHeld = false }; ui.endLiveScrub() })
                }
                .frame(height: 26)
            }
            .accessibilityElement().accessibilityLabel(L("player.scrubber.progressAria")).accessibilityValue("−" + PlayerText.time(range.upperBound - t))
        }
    }
}
