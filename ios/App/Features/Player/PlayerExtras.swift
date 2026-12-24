import PlayerEngine
import SwiftUI

/// 跳过片头, 跳过片尾, 下一集, and 返回 after a part was skipped by itself.
struct SkipPill: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    /// What the lower controls take.
    @State private var room: CGFloat = 0

    var body: some View {
        ZStack {
            if let s = session.segment {
                HStack(spacing: 8) {
                    Button { Haptics.tap(); session.skipSegment() } label: {
                        HStack(spacing: 9) {
                            if let c = session.skipCountdown { Ring(value: c).blurFade() } else { Icon(.skipForward, style: .solid, size: 19).blurFade() }
                            Text(verbatim: title(s)).font(.system(.subheadline, weight: .semibold)).contentTransition(.opacity)
                        }
                        .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 44)
                        .playerBed(Capsule(), isInteractive: true).contentShape(.capsule)
                    }
                    .accessibilityIdentifier("player.skip")
                    if session.skipCountdown != nil {
                        PlayerDisc(.x, L("common.cancel"), size: 44, glyph: 20) { session.cancelSkip() }.blurFade()
                    }
                }
                .buttonStyle(PressStyle()).blurFade()
            } else if session.skipped != nil {
                Button { Haptics.tap(); session.undoSkip() } label: {
                    HStack(spacing: 9) {
                        Icon(.undo, size: 19)
                        Text(verbatim: L("common.back")).font(.system(.subheadline, weight: .semibold))
                    }
                    .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 44)
                    .playerBed(Capsule(), isInteractive: true).contentShape(.capsule)
                }
                .buttonStyle(PressStyle()).blurFade().accessibilityIdentifier("player.unskip")
            }
        }
        .motion(.quick, value: session.skipCountdown == nil)
        .playerHidden(ui.scrubTime != nil || ui.card != nil || ui.isLocked)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing)
        // In one place, whether the controls show or not: clear of the subtitles.
        .padding(.bottom, max(metrics.bottom, room) + 12)
        .onChange(of: ui.controlsTop, initial: true) { _, top in if top < metrics.size.height { room = min(metrics.size.height - top, metrics.size.height / 2) } }
    }

    private func title(_ s: API.Segment) -> String {
        if session.segmentPlaysNext { return L("skip.next") }
        return L(["intro", "recap", "outro", "preview"].contains(s.kind) ? "skip.\(s.kind)" : "skip.intro")
    }
}

/// A ring that fills.
struct Ring: View {
    let value: Double
    var size: CGFloat = 19
    var line: CGFloat = 2.5
    var body: some View {
        Circle().stroke(.white.opacity(0.28), lineWidth: line)
            .overlay { Circle().trim(from: 0, to: value).stroke(.white, style: .init(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)) }
            .frame(width: size - line, height: size - line).frame(width: size, height: size)
            .animation(.linear(duration: 0.5), value: value)
    }
}

/// After the last frame: the next episode, by itself only if the settings
/// say so (自动跳过片尾 with 片尾播放下一集).
struct EndCard: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @State private var part: Double?
    @State private var isClosed = false

    private static let wait = 10.0
    private var isOver: Bool { ui.engine.state == .ended && session.kind == .video && session.problem == nil }

    var body: some View {
        ZStack {
            if isOver, !isClosed, let next = session.queue.next {
                HStack(spacing: 14) {
                    Artwork(image: next.backdropUrl.isEmpty ? next.posterUrl : next.backdropUrl, shape: .thumb, radius: 12).frame(width: 128)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: L("skip.next")).font(.system(.caption, weight: .semibold)).foregroundStyle(.white.opacity(0.62))
                        Text(verbatim: next.playerTitle).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                        HStack(spacing: 8) {
                            Button { play() } label: {
                                HStack(spacing: 7) {
                                    if let part { Ring(value: part, size: 17) } else { Icon(.play, style: .solid, size: 17) }
                                    Text(verbatim: L("common.play")).font(.system(.footnote, weight: .semibold))
                                }
                                .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 34).background(.white.opacity(0.16), in: .capsule)
                            }
                            .accessibilityIdentifier("player.end.play")
                            Button { withMotion(.fade) { isClosed = true; part = nil } } label: {
                                Icon(.x, size: 17).foregroundStyle(.white).frame(width: 34, height: 34).background(.white.opacity(0.16), in: .circle)
                            }
                            .accessibilityLabel(L("common.close"))
                        }
                        .buttonStyle(PressStyle()).padding(.top, 5)
                    }
                    .frame(maxWidth: 190, alignment: .leading)
                }
                .padding(14)
                .playerBed(RoundedRectangle(cornerRadius: 26, style: .continuous), isDense: true)
                .blurFade()
            }
        }
        .motion(.fade, value: isOver)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: metrics.isLandscape ? .bottomTrailing : .bottom)
        .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing)
        .padding(.bottom, max(metrics.bottom, min(metrics.size.height - min(ui.controlsTop, metrics.size.height), metrics.size.height / 2) + 14))
        .task(id: isOver) {
            isClosed = false; part = nil
            guard isOver else { return }
            ui.showControls()
            let s = AppModel.shared.settings
            guard s.skipAutoOutro, s.skipNext, session.queue.next != nil, !session.stopsAfterThis else { return }
            for i in 0...Int(Self.wait * 2) {
                guard !Task.isCancelled, !isClosed, isOver else { return }
                part = Double(i) / (Self.wait * 2)
                try? await Task.sleep(for: .milliseconds(500))
            }
            if !Task.isCancelled, !isClosed { play() }
        }
    }

    private func play() { Haptics.tap(); session.playNext() }
}

/// Before the first picture: the film's own art, out of focus; until that is
/// there, what was seen last. Never a black moment between two films.
struct OpeningBackdrop: View {
    let ui: PlayerUI
    /// Only this part of the screen: the film above the fold.
    var part: CGRect?
    @Environment(PlayerSession.self) private var session
    var body: some View {
        if let part { art.frame(width: part.width, height: part.height).clipped().position(x: part.midX, y: part.midY) } else { art }
    }
    private var art: some View {
        let i = session.item, art = i.map { $0.backdropUrl.isEmpty ? $0.posterUrl : $0.backdropUrl } ?? ""
        return ZStack {
            if !ui.engine.hasPicture, session.problem == nil, session.kind != .audio, let last = ui.lastPicture {
                Image(decorative: last.image, scale: 1).resizable().blur(radius: 14, opaque: true).overlay(.black.opacity(0.25))
                    .frame(width: last.frame.width, height: last.frame.height).clipped().position(x: last.frame.midX, y: last.frame.midY)
                    // There at once, as the film is gone at once.
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            if !ui.engine.hasPicture, !art.isEmpty, session.kind == .video {
                RemoteImage(art, placeholder: false).blur(radius: 36, opaque: true).overlay(.black.opacity(0.45)).clipped().transition(.opacity)
            }
        }
        .motion(.fade, value: ui.engine.hasPicture)
        .accessibilityHidden(true)
    }
}

/// Waiting: a ring after a quarter of a second; with the share that is
/// there, and the speed of the net if that is wanted.
struct WaitingRing: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session
    @Environment(AppModel.self) private var model
    @State private var isSlow = false

    private var isWaiting: Bool {
        if session.problem != nil { return false }
        if session.isOpening { return true }
        if ui.landing != nil { return true }
        return switch ui.engine.state { case .loading, .buffering, .seeking: true; default: false }
    }
    private var progress: Double? { if case .buffering(let p) = ui.engine.state { p } else { nil } }

    var body: some View {
        ZStack {
            if isSlow {
                // In the play button's place, everything inside it.
                ZStack {
                    Spinner(size: 62)
                    if model.settings.showNetSpeed, session.speed > 0 {
                        let words = PlayerText.network(session.speed).split(separator: " ", maxSplits: 1)
                        VStack(spacing: 0) {
                            Text(verbatim: String(words.first ?? "")).font(.system(size: 13, weight: .bold)).rolling(session.speed)
                            if words.count > 1 { Text(verbatim: String(words[1])).font(.system(size: 9, weight: .semibold)).opacity(0.8) }
                        }
                    } else if let p = progress { Text(verbatim: "\(Int(p * 100))%").font(.system(size: 13, weight: .semibold)).rolling(p) }
                }
                .foregroundStyle(.white).shadow(color: .black.opacity(0.45), radius: 6).blurFade()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onChange(of: isSlow) { _, s in ui.isWaiting = s }
        .task(id: isWaiting) {
            guard isWaiting else { withMotion(.fade) { isSlow = false }; return }
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { withMotion(.fade) { isSlow = true } }
        }
    }
}

/// The film's dynamic range, quietly, as it starts.
struct RangeMark: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(AppModel.self) private var model
    @State private var shown: Feature?
    @State private var seen = ""

    private var feature: Feature? {
        guard ui.engine.hasPicture, let v = ui.engine.details?.video else { return nil }
        return switch v.dynamicRange { case .sdr: nil; case .hdr10: .hdr10; case .hdr10Plus: .hdr10plus; case .hlg: .hlg; case .dolbyVision: .dolbyVision }
    }

    /// Words like the title's, no plate.
    private func mark(_ f: Feature) -> some View {
        HStack(spacing: 6) {
            if f.kind == .dolbyVision { DoubleD().fill(.white).frame(width: 17, height: 11.5) }
            Text(verbatim: f.kind == .dolbyVision ? "Dolby Vision" : f.label).font(.system(size: 15, weight: .medium)).tracking(0.2)
        }
        .foregroundStyle(.white.opacity(0.88))
        .shadow(color: .black.opacity(0.45), radius: 5, y: 1)
    }

    var body: some View {
        let m = metrics.onStage
        // Flush with the buttons at the upper right, below them; upright the
        // net's speed stands there first.
        ZStack { if let shown { mark(shown).blurFade() } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.trailing, m.trailing + 6)
            .padding(.top, m.top + (!metrics.isLandscape && !metrics.isPad && model.settings.showNetSpeed ? 104 : 56))
            .frame(width: metrics.stage.width).frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore).accessibilityLabel(shown?.title ?? "").accessibilityIdentifier("player.range")
            .task(id: "\(ui.session.request?.displayPath ?? "") \(feature?.id ?? "")") {
                let path = ui.session.request?.displayPath ?? ""
                guard let feature, !model.settings.hideHdrSplash, seen != path, ui.session.kind == .video else { return }
                seen = path
                try? await Task.sleep(for: .seconds(0.5))
                withMotion(.fade) { shown = feature }
                try? await Task.sleep(for: .seconds(2.6))
                withMotion(.fade) { shown = nil }
            }
    }
}
