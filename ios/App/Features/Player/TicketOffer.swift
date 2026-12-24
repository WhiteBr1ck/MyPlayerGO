import PlayerEngine
import SwiftUI

/// 生成观影票根, as the film reaches its end: one tap makes the pass and the
/// film plays on.
struct TicketOffer: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @State private var phase = Phase.none
    @State private var draft: (ticket: API.Ticket, poster: String, logo: String)?
    @State private var made: API.Ticket?

    enum Phase { case none, offer, making, made, failed }
    private static let credits = /片尾|演职员|职员表|credits?|end ?roll|staff ?roll|ending|^ed\b|エンディング|スタッフ/.ignoresCase()

    private var isNearEnd: Bool {
        let t = ui.engine.timeline, at = ui.engine.currentPosition
        guard session.kind == .video, t.duration >= 600, at > 0 else { return false }
        return at >= t.duration * 0.95 || ui.engine.chapters.contains { $0.start >= t.duration * 0.7 && at >= $0.start && $0.title.contains(Self.credits) }
    }

    var body: some View {
        ZStack {
            if phase != .none {
                HStack(spacing: 4) {
                    Button { act() } label: {
                        HStack(spacing: 10) {
                            ZStack { if phase == .making { Spinner(size: 19).blurFade() } else { Icon(phase == .made ? .check : .ticket, size: 20).blurFade() } }.frame(width: 22)
                            Text(verbatim: L("ticket.cue." + (phase == .offer ? "make" : "\(phase)"))).font(.system(.subheadline, weight: .semibold)).contentTransition(.opacity)
                            if phase == .made { Text(verbatim: L("ticket.cue.view")).font(.system(.footnote, weight: .semibold)).padding(.horizontal, 11).frame(height: 28).background(.white.opacity(0.18), in: .capsule).blurFade() }
                        }
                        .padding(.leading, 16).frame(height: 44).contentShape(.rect)
                    }
                    .disabled(phase == .making || phase == .failed).accessibilityIdentifier("player.ticket")
                    Button { decline() } label: { Icon(.x, size: 18).frame(width: 42, height: 44).contentShape(.rect) }.accessibilityLabel(L("ticket.cue.dismiss"))
                }
                .foregroundStyle(.white).playerBed(Capsule(), isInteractive: true)
                .buttonStyle(PressStyle()).blurFade()
            }
        }
        .motion(.layout, value: phase)
        .playerHidden(ui.scrubTime != nil || ui.card != nil || ui.isLocked)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Below the title: at the bottom are the skip button and the subtitles.
        .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing).padding(.top, metrics.top + 62)
        .task(id: session.request?.displayPath) { await watch() }
    }

    private func watch() async {
        (phase, draft, made) = (.none, nil, nil)
        guard let path = session.request?.displayPath else { return }
        Tickets.shared.declined.remove(path)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard isNearEnd else { continue }
            guard !AppModel.shared.settings.ticketPromptOff, let r = try? await Backend.shared.ticketCue() else { return }
            guard r.ok, let p = r.prompt else {
                // Too little of it was watched yet; more may do.
                if r.retry { try? await Task.sleep(for: .seconds(15)); continue } else { return }
            }
            let d = await Tickets.shared.draft(TicketSource(p))
            guard !Task.isCancelled, Tickets.shared.existing(d.ticket) == nil else { return }
            draft = d
            phase = .offer
            await leave(.offer, after: 12)
            return
        }
    }

    private func leave(_ p: Phase, after seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
        if !Task.isCancelled, phase == p { phase = .none }
    }

    private func act() {
        Haptics.tap()
        if phase == .made, let made {
            phase = .none
            ui.minimize()
            Task { try? await Task.sleep(for: .milliseconds(500)); Tickets.shared.open(made) }
            return
        }
        guard phase == .offer, let d = draft else { return }
        phase = .making
        Task {
            do {
                var t = d.ticket
                let art = await PassStore.art(poster: d.poster, logo: "")
                (t.color, t.logo) = (art.poster.flatMap(PassPainter.color) ?? PassPainter.fallback(t.title), d.logo)
                made = try await Tickets.shared.save(t, poster: d.poster)
                Haptics.success()
                phase = .made
                await leave(.made, after: 6)
            } catch { phase = .failed; await leave(.failed, after: 4) }
        }
    }

    private func decline() {
        Haptics.tap()
        if phase == .offer, let p = session.request?.displayPath { Tickets.shared.declined.insert(p) }
        phase = .none
    }
}
