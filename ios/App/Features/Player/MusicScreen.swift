import PlayerEngine
import SwiftUI

/// What plays when it is music: the cover large, the page in its colour.
struct MusicScreen: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @State private var info = API.MusicInfo()
    @State private var tone: Color?
    @State private var lyrics = SongWords()
    @Environment(AppModel.self) private var model
    @Namespace private var space

    private var cover: String { info.coverUrl.isEmpty ? session.item?.posterUrl ?? "" : info.coverUrl }
    private var title: String { info.title.isEmpty ? session.title : info.title }

    var body: some View {
        ZStack {
            Color(hex: "#17181B")
            if let tone { tone.transition(.opacity) }
            PlayerGestures(ui: ui)
            if metrics.pose != .flat {
                let stage = metrics.stage, side = min(stage.width - metrics.leading * 2, stage.height - 96, 520)
                if lyrics.isOpen {
                    // Below the button in the corner.
                    let top = metrics.top + 50, height = max(80, stage.height - top - 20)
                    board.frame(width: stage.width - metrics.leading * 2, height: height).position(x: stage.midX, y: stage.minY + top + height / 2)
                } else { art(side).position(x: stage.midX, y: stage.midY) }
            } else if metrics.isLandscape {
                HStack(spacing: metrics.isPad ? 64 : 40) {
                    // The buttons beside it need 300 points.
                    let side = min(metrics.size.height - metrics.top - metrics.bottom - (metrics.isPad ? 160 : 24), metrics.size.width * 0.42, metrics.size.width - metrics.leading - metrics.trailing - 396)
                    if lyrics.isOpen { board.frame(width: max(side, min(metrics.size.width * 0.44, metrics.size.width - metrics.leading - metrics.trailing - 396)), height: metrics.size.height - metrics.top - metrics.bottom - (metrics.isPad ? 80 : 8)) } else { art(side) }
                    VStack(spacing: metrics.isPad ? 28 : 14) { Spacer(minLength: 0); words; line; transport; tools; Spacer(minLength: 0) }.frame(maxWidth: 520)
                }
                .padding(.leading, metrics.isPad ? 0 : 56)
                .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing).padding(.top, metrics.top).padding(.bottom, metrics.bottom)
            } else {
                VStack(spacing: 0) {
                    if lyrics.isOpen {
                        Color.clear.frame(height: metrics.top + 50)
                        board.frame(maxWidth: 640, maxHeight: .infinity)
                        Color.clear.frame(height: 18)
                    } else {
                        Spacer(minLength: metrics.top + 60)
                        // What stands below it takes some 300 points: on a low screen the cover gives way.
                        art(min(metrics.size.width - metrics.leading - metrics.trailing - 12, metrics.size.height * 0.46, 520, metrics.size.height - metrics.top - metrics.bottom - 386))
                        Spacer(minLength: 20)
                    }
                    VStack(spacing: metrics.size.height < 760 ? 18 : 26) { words; line; transport; tools }.frame(maxWidth: 560)
                }
                .padding(.leading, metrics.leading + 4).padding(.trailing, metrics.trailing + 4).padding(.bottom, metrics.bottom + 6)
            }
            if metrics.pose != .flat {
                let m = metrics.onDeck, deck = metrics.deck
                VStack(spacing: 22) { Spacer(minLength: 0); words; line; transport; tools; Spacer(minLength: 0) }.frame(maxWidth: 560)
                    .padding(.leading, m.leading).padding(.trailing, m.trailing).padding(.top, m.top).padding(.bottom, m.bottom)
                    .frame(width: deck.width, height: deck.height).coordinateSpace(.named(PlayerScreen.space)).position(x: deck.midX, y: deck.midY)
            }
            HStack {
                PlayerDisc(.chevronDown, L("pl.minimize")) { ui.minimize() }.accessibilityIdentifier("player.close")
                Spacer()
            }
            .frame(maxHeight: .infinity, alignment: .top).padding(.leading, metrics.leading).padding(.trailing, metrics.trailing).padding(.top, metrics.top)
        }
        .foregroundStyle(.white)
        .task(id: "\(session.request?.displayPath ?? "") \(ui.engine.details != nil)") {
            guard session.request != nil, let i = try? await Backend.shared.playerMusicInfo() else { return }
            withMotion(.fade) { info = i }
        }
        .task(id: "\(session.request?.displayPath ?? "") \(ui.engine.details != nil) \(model.settings.lyricsOff)") {
            await lyrics.follow(session.request?.displayPath ?? "", ready: ui.engine.details != nil, on: !model.settings.lyricsOff)
        }
        .task(id: cover) {
            guard !cover.isEmpty, let c = await ImageStore.shared.tone(cover) else { withMotion(.fade) { tone = nil }; return }
            // Dark enough for white words, whatever the cover.
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            withAnimation(.smooth(duration: 0.6)) { tone = Color(hue: h, saturation: min(s * 1.05, 0.62), brightness: min(max(b, 0.16), 0.32)) }
        }
    }

    private var board: some View {
        LyricsView(words: lyrics.words) { ui.engine.currentPosition } seek: { ui.jump(to: $0) }.transition(.blurFade).accessibilityLabel(L("player.music.lyrics"))
    }

    private func art(_ side: CGFloat) -> some View {
        Artwork(image: cover, shape: .square, radius: side * 0.055)
            .matchedGeometryEffect(id: "cover", in: space)
            // As large as that, or as there is room for.
            .frame(maxWidth: max(80, side), maxHeight: max(80, side)).layoutPriority(1)
            // Steps back while nothing plays.
            .scaleEffect(ui.engine.wantsToPlay || Motion.isReduced ? 1 : 0.86)
            .animation(Motion.isReduced ? nil : .spring(duration: 0.5, bounce: 0.28), value: ui.engine.wantsToPlay)
            .animation(Motion.fade.animation, value: cover)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var words: some View {
        HStack(spacing: 14) {
            // The words have the cover's place.
            if lyrics.isOpen { Artwork(image: cover, shape: .square, radius: 7).matchedGeometryEffect(id: "cover", in: space).frame(width: 60, height: 60).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(.title2, weight: .bold)).lineLimit(2).contentTransition(.opacity).accessibilityIdentifier("player.title")
                let second = [info.artist, info.album].filter { !$0.isEmpty }
                if !second.isEmpty { Text(verbatim: second.joined(separator: "  ")).font(.system(.body, weight: .medium)).foregroundStyle(.white.opacity(0.66)).lineLimit(1) }
                Text(verbatim: format).font(.system(.caption, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.5)).padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
        .motion(.fade, value: title)
    }

    /// "FLAC  24 bit  96 kHz".
    private var format: String {
        guard let t = ui.engine.audioTracks.first(where: { $0.id == ui.engine.selectedAudioTrack }) ?? ui.engine.audioTracks.first else { return " " }
        let rate = info.sampleRate > 0 ? info.sampleRate : t.sampleRate, bits = info.bitDepth > 0 ? info.bitDepth : t.bitDepth
        return [PlaybackText.name(t.codec), bits > 0 ? "\(bits) bit" : "", rate > 0 ? String(format: "%g kHz", Double(rate) / 1000) : "", t.channels > 2 ? PlaybackText.channels(t.channels, layout: t.layout) : ""]
            .filter { !$0.isEmpty }.joined(separator: "  ")
    }

    private var line: some View {
        let now = ui.position, rolls = ui.scrubTime != nil || ui.isJumping
        return VStack(spacing: 0) {
            ScrubLine(ui: ui, metrics: metrics, isMusic: true).frame(height: 34)
            HStack {
                ClockText(seconds: now, rolls: rolls)
                Spacer()
                TimeAtEnd(ui: ui, rolls: rolls)
            }
            .opacity(0.66)
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            small(.shuffle, L("pl.shuffle"), isOn: session.isShuffled, id: "shuffle") { withMotion(.quick) { session.setShuffled(!session.isShuffled) } }
                .opacity(session.queue.items.count > 1 ? 1 : 0.3).disabled(session.queue.items.count < 2)
            Spacer()
            skip(.skipBack, L("common.previous"), session.queue.previous != nil || true) {
                if ui.engine.currentPosition > 5 || session.queue.previous == nil { ui.jump(to: 0) } else { session.playPrevious() }
            }
            Spacer()
            Button { Haptics.tap(); ui.engine.togglePlayPause() } label: {
                ZStack { if ui.isWaiting { Spinner(size: 36).blurFade() } else { Icon(ui.engine.wantsToPlay ? .pause : .play, style: .solid, size: 40).blurFade() } }
                    .foregroundStyle(.black).frame(width: 72, height: 72).background(.white, in: .circle)
            }
            .buttonStyle(PressStyle(scale: 0.92)).accessibilityLabel(L(ui.engine.wantsToPlay ? "common.pause" : "common.play")).accessibilityIdentifier("player.play")
            Spacer()
            skip(.skipForward, L("common.next"), session.queue.next != nil || session.repeats == .all) { session.playNext() }
            Spacer()
            small(session.repeats == .one ? .repeat1 : .repeat, L("pl.repeat.\(session.repeats.rawValue)"), isOn: session.repeats != .off, id: "repeat") {
                session.repeats = session.repeats == .off ? .all : session.repeats == .all ? .one : .off
            }
        }
        .dynamicTypeSize(.large)
    }

    private func skip(_ i: IconName, _ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: { Icon(i, style: .solid, size: 34).frame(width: 56, height: 56).contentShape(.circle) }
            .buttonStyle(PressStyle(scale: 0.86)).disabled(!on).opacity(on ? 1 : 0.35).accessibilityLabel(title)
    }

    private func small(_ i: IconName, _ title: String, isOn: Bool, id: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.select(); action() } label: {
            Icon(i, size: 22).foregroundStyle(isOn ? .black : .white).frame(width: 40, height: 40)
                .background { if isOn { Circle().fill(.white.opacity(0.92)).blurFade() } }.contentShape(.circle)
        }
        .buttonStyle(PressStyle(scale: 0.88)).motion(.quick, value: isOn)
        .accessibilityLabel(title).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("player.\(id)")
    }

    private var tools: some View {
        PlayerGroup {
            HStack(spacing: 10) {
                CardButton(ui: ui, kind: .speed, title: L("player.cards.speed")) { SpeedGlyph(ui: ui) }
                AirPlayDisc(ui: ui)
                let on = lyrics.isOpen
                PlayerDisc(L(on ? "player.music.lyricsOff" : "player.music.lyrics"), size: 40) {
                    Haptics.select()
                    // Switched on already, and there are none.
                    if !model.settings.lyricsOff, lyrics.areMissing { Toast.show(L("player.music.lyricsNone"), icon: .quote) } else { model.settings.lyricsOff.toggle() }
                } label: {
                    Icon(.quote, size: 21).foregroundStyle(on ? .black : .white).background { if on { Circle().fill(.white.opacity(0.92)).frame(width: 40, height: 40).blurFade() } }
                }
                .motion(.quick, value: on).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("player.lyrics")
                Spacer()
                if session.queue.items.count > 1 { CardButton(ui: ui, kind: .episodes, title: L("pl.queue")) { Icon(.listVideo, size: 21) } }
                MoreMenu(ui: ui)
            }
        }
    }
}
