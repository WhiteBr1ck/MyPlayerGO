import AVKit
import PlayerEngine
import SwiftUI

struct PlayerControls: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session

    var body: some View {
        ZStack {
            if ui.showsControls {
                PlayerGroup {
                    ZStack {
                        // In the middle of the screen, where the ring is too.
                        if session.problem == nil { CentreControls(ui: ui, metrics: metrics).frame(maxWidth: .infinity, maxHeight: .infinity) }
                        ZStack {
                        TopControls(ui: ui, metrics: metrics).frame(maxHeight: .infinity, alignment: .top)
                        // Nothing to move in when it failed; a channel has the others.
                        if session.problem == nil || session.kind == .live { BottomControls(ui: ui, metrics: metrics).frame(maxHeight: .infinity, alignment: .bottom).blurFade() }
                        }
                        .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing).padding(.top, metrics.top).padding(.bottom, metrics.bottom)
                    }
                }
                .motion(.fade, value: session.problem == nil)
                .blurFade()
            } else if ui.showsUnlock {
                PlayerDisc(.lock, L("pl.unlock"), size: 48) { ui.unlock() }
                    .accessibilityIdentifier("player.unlock")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: metrics.isLandscape ? .leading : .bottom)
                    .padding(.leading, metrics.leading).padding(.trailing, metrics.trailing).padding(.bottom, metrics.isLandscape ? 0 : metrics.bottom + 40)
                    .blurFade()
            }
        }
        .task(id: "\(ui.engine.hasPicture) \(metrics.size)") {
            // The first picture, or another place for the words on it.
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled, ui.showsControls { ui.measureBrightness() }
        }
    }
}

private struct TopControls: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session

    private var line: String {
        guard let i = session.item, !i.episodeLabel.isEmpty else { return "" }
        let name = i.title == session.title ? "" : i.title
        return [i.episodeLabel, name].filter { !$0.isEmpty }.joined(separator: "  ")
    }
    /// Without a match it is the file that plays.
    private var file: String? {
        guard let i = session.item, i.isScrapable, i.posterUrl.isEmpty, MetaStore.shared.slot(for: i).meta == nil else { return nil }
        return MetaStore.fileName(i.path)
    }
    private var title: String {
        if let file { return file }
        guard let i = session.item, !i.episodeLabel.isEmpty, !i.originalTitle.isEmpty else { return session.title }
        return i.originalTitle
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            row
            // Upright there is no room for it beside the title.
            if !metrics.isLandscape, !metrics.isPad { NetSpeed(ui: ui) }
        }
        .motion(.quick, value: ui.engine.pictureInPicture.isPossible)
    }

    private var row: some View {
        HStack(spacing: 12) {
            PlayerDisc(.chevronDown, L("pl.minimize")) { ui.minimize() }.accessibilityIdentifier("player.close")
            VStack(alignment: .leading, spacing: 1) {
                if let logo = session.logoURL {
                    // Its picture is there already; flush with the line below.
                    ZStack { if let i = ImageStore.shared.cached(logo)?.image { Image(uiImage: Lettering.shared.light(i) ?? i).resizable().scaledToFit() } else { RemoteImage(logo, mode: .fit, placeholder: false) } }
                        .frame(maxWidth: 150, maxHeight: 38, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement().accessibilityLabel(title).accessibilityIdentifier("player.title").transition(.opacity)
                } else {
                    Text(verbatim: title).font(.system(file == nil ? .headline : .footnote, weight: .semibold)).lineLimit(file == nil ? 1 : 2).truncationMode(.middle).accessibilityIdentifier("player.title")
                }
                if !line.isEmpty { Text(verbatim: line).font(.system(.footnote, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1) }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(ui.brightness.top ? 0.75 : 0.35), radius: ui.brightness.top ? 5 : 3)
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if metrics.isLandscape || metrics.isPad { NetSpeed(ui: ui) }
                AirPlayDisc(ui: ui)
                if ui.engine.pictureInPicture.isPossible, session.kind != .audio {
                    PlayerDisc(.pictureInPicture, L("pl.pip")) { ui.engine.startPictureInPicture() }.blurFade()
                }
                MoreMenu(ui: ui)
            }
        }
    }
}

/// How fast the film comes in: from our own reader, else from the engine's.
/// An island of its own that stays, also while nothing has to come.
private struct NetSpeed: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.settings.showNetSpeed, session.isRemote, session.kind != .audio {
            let bytes = session.speed
            Text(verbatim: PlayerText.network(bytes)).font(.system(.footnote, weight: .semibold)).rolling(bytes).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                // As wide as the longest: it doesn't tremble with the digits.
                .frame(width: 78).padding(.horizontal, 8).frame(height: 42)
                .playerBed(Capsule())
                .accessibilityIdentifier("player.netspeed").blurFade()
        }
    }
}

/// Our disc; the system's picker lies on it unseen and takes the tap.
struct AirPlayDisc: View {
    let ui: PlayerUI
    var body: some View {
        Icon(.airplay, size: 22)
            .foregroundStyle(ui.engine.airPlay.isActive ? .black : .white)
            .frame(width: 42, height: 42)
            .background { if ui.engine.airPlay.isActive { Circle().fill(.white) } }
            .playerBed(Circle())
            .overlay { RoutePicker() }
            .accessibilityElement(children: .ignore).accessibilityLabel(L("pl.airplay")).accessibilityAddTraits(.isButton)
            .motion(.quick, value: ui.engine.airPlay.isActive)
    }

    private struct RoutePicker: UIViewRepresentable {
        func makeUIView(context: Context) -> AVRoutePickerView {
            let v = AVRoutePickerView()
            v.tintColor = .clear; v.activeTintColor = .clear; v.backgroundColor = .clear
            v.prioritizesVideoDevices = true
            return v
        }
        func updateUIView(_ v: AVRoutePickerView, context: Context) {}
    }
}

struct MoreMenu: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session
    var body: some View {
        Menu {
            if session.kind != .audio {
                Section {
                    Button { ui.open(.picture) } label: { Label(L("pl.picture"), icon: .ratio, style: .line) }
                    Button { ui.screenshot() } label: { Label(L("player.screenshot"), icon: .camera, style: .line) }
                }
            }
            Section {
                Menu {
                    MenuChoice(L("pl.sleep"), Binding { ui.sleep } set: { ui.setSleep($0) },
                               [(nil, L("common.off"))] + [15, 30, 45, 60, 90].map { (.minutes($0), L("pl.minutes", ["n": $0])) } + [(.end, L("pl.sleepEnd"))])
                } label: {
                    if let at = ui.sleepsAt { Text(verbatim: L("pl.sleep")); Text(verbatim: LiveTime.clock(Int(at.timeIntervalSince1970 * 1000))); Image(IconName.moonStar.asset(.line)) }
                    else { Label(L("pl.sleep"), icon: .moonStar, style: .line) }
                }
                Button { ui.show(.information) } label: { Label(L("player.cards.info"), icon: .info, style: .line) }
            }
            Section { Button(role: .destructive) { session.close() } label: { Label(L("pl.stop"), icon: .x, style: .line) } }
        } label: {
            Icon(.moreHorizontal, size: 22).foregroundStyle(.white).frame(width: 42, height: 42)
                .playerBed(Circle(), isInteractive: true).contentShape(.circle)
        }
        .menuOrder(.fixed)
        .opacity(ui.hidesButton(.picture) ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PlayerScreen.space)).whole } action: { ui.anchor(.picture, $0) }
        .accessibilityLabel(L("common.more")).accessibilityIdentifier("player.more")
        .simultaneousGesture(TapGesture().onEnded { ui.poke() })
    }
}

private struct CentreControls: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        let big: CGFloat = metrics.isPad ? 88 : 72, small: CGFloat = metrics.isPad ? 60 : 52
        HStack(spacing: metrics.isLandscape ? 28 : 16) {
            // At the end there is only: again, or the next one on its card.
            if hasNeighbours, !isOver {
                PlayerDisc(.skipBack, L("pl.previousEpisode"), style: .solid, size: small * 0.86, glyph: 22) { ui.session.playPrevious() }.modifier(Seat(isTaken: session.queue.previous != nil, size: small * 0.86))
            }
            if ui.engine.canSeek, session.kind != .live, !isOver { seek(.back, model.settings.seekBackSec, small) }
            // While it waits the ring is there, and no button under it.
            if ui.isWaiting { Color.clear.frame(width: big, height: big).accessibilityHidden(true) } else {
            PlayerDisc(L(ui.engine.wantsToPlay ? "common.pause" : "common.play"), size: big) {
                Haptics.tap()
                ui.engine.togglePlayPause()
                ui.poke()
            } label: {
                Icon(isOver ? .rotateCcw : ui.engine.wantsToPlay ? .pause : .play, style: isOver ? .line : .solid, size: big * 0.5)
            }
            .accessibilityIdentifier("player.play").blurFade()
            }
            if ui.engine.canSeek, session.kind != .live, !isOver { seek(.forward, model.settings.seekForwardSec, small) }
            if hasNeighbours, !isOver {
                PlayerDisc(.skipForward, L("pl.nextEpisode"), style: .solid, size: small * 0.86, glyph: 22) { ui.session.playNext() }.modifier(Seat(isTaken: session.queue.next != nil, size: small * 0.86))
            }
        }
        .motion(.layout, value: ui.engine.canSeek)
        .motion(.layout, value: isOver)
        .motion(.fade, value: ui.isWaiting)
        .playerHidden(!isShown)
    }

    private var isOver: Bool { ui.engine.state == .ended }
    private var hasNeighbours: Bool { session.queue.previous != nil || session.queue.next != nil }

    /// Keeps the place of a missing one: play stays in the middle.
    private struct Seat: ViewModifier {
        let isTaken: Bool
        let size: CGFloat
        func body(content: Content) -> some View {
            if isTaken { content } else { Color.clear.frame(width: size, height: size).accessibilityHidden(true) }
        }
    }

    /// Out of the way of the finger on the line, of cards, of the ring.
    private var isShown: Bool { ui.scrubTime == nil && (ui.card == nil || metrics.isPad) && !(ui.isWaiting && !ui.engine.hasPicture) }

    private func seek(_ side: PlayerUI.Side, _ step: Int, _ size: CGFloat) -> some View {
        let back = side == .back
        let title = step < 0 ? L(back ? "player.prevKeyframe" : "player.nextKeyframe") : L(back ? "player.seekBack" : "player.seekForward", ["sec": step])
        return PlayerDisc(title, size: size) { ui.skip(side) } label: {
            Group {
                if step < 0 { Icon(back ? .stepBack : .stepForward, size: size * 0.46) } else {
                    // Quick taps add up: the disc shows the sum.
                    SeekIcon(back ? .back : .forward, sum(side) ?? step, size: size * 0.6)
                }
            }
        }
        .accessibilityIdentifier(back ? "player.back" : "player.forward")
    }

    private func sum(_ side: PlayerUI.Side) -> Int? { ui.skip?.side == side ? ui.skip?.seconds : nil }
}

private struct BottomControls: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session

    var body: some View {
        let isApart = !metrics.isLandscape || metrics.isPad
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                ChapterName(ui: ui)
                Spacer(minLength: 0)
                if isApart { keep }
            }
            .modifier(HidesWhileScrubbing(ui: ui))
            Group { if session.kind == .live { LiveBar(ui: ui, metrics: metrics) } else { Scrubber(ui: ui, metrics: metrics) } }
                // On a phone's side subtitles stand next to the chapter's name, clear of the play button.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PlayerScreen.space)).whole.minY } action: { if !isApart { ui.controlsTop = $0 } }
            HStack(spacing: metrics.size.width < 380 ? 5 : 8) {
                if session.kind == .live {
                    CardButton(ui: ui, kind: .channels, title: L("iptv.player.channels")) { Icon(.listVideo, size: 21) }
                } else {
                    CardButton(ui: ui, kind: .speed, title: L("player.cards.speed")) { SpeedGlyph(ui: ui) }
                }
                if ui.engine.audioTracks.count > (session.kind == .live ? 1 : 0) { CardButton(ui: ui, kind: .audio, title: L("player.cards.audio")) { Icon(.audioLines, size: 21) } }
                if session.kind == .video || !ui.engine.subtitleTracks.isEmpty {
                    CardButton(ui: ui, kind: .subtitles, title: L("player.cards.subtitle")) { Icon(ui.engine.selectedSubtitleTrack == nil ? .captionsOff : .subtitles, size: 21) }
                }
                if session.kind == .video {
                    CardButton(ui: ui, kind: .danmaku, title: L("danmaku.title")) { Icon(.messageSquareText, size: 21).opacity(session.danmaku.on ? 1 : 0.55) }
                }
                if session.queue.items.count > 1 { CardButton(ui: ui, kind: .episodes, title: L("pl.episodes")) { Icon(.listVideo, size: 21) } }
                if ui.engine.chapters.count > 1 || ui.engine.discTitles.count > 1 { CardButton(ui: ui, kind: .chapters, title: L("player.cards.chapters")) { Icon(.bookmark, size: 21) } }
                PlayerDisc(L("player.stats.title"), size: 40) { Haptics.tap(); withMotion(.fade) { ui.showsStatistics.toggle() }; ui.poke() } label: { Icon(.activity, size: 21) }
                    .accessibilityIdentifier("player.statistics.toggle")
                Spacer(minLength: 0)
                if !isApart { keep }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PlayerScreen.space)).whole.minY } action: { if isApart { ui.controlsTop = $0 } }
        .onDisappear { ui.controlsTop = .infinity }
    }

    /// Lock, and turn the picture.
    @ViewBuilder private var keep: some View {
        PlayerDisc(.lockOpen, L("pl.lock"), size: 40, glyph: 20) { ui.lock() }.accessibilityIdentifier("player.lock")
        if ui.turnable {
            // Apple's own symbol: Kubai has none for this.
            PlayerDisc(L(metrics.isLandscape ? "pl.portrait" : "pl.landscape"), size: 40) { ui.rotate() } label: {
                Image(systemName: metrics.isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate").font(.system(size: 17, weight: .medium))
            }

                .accessibilityIdentifier("player.rotate")
        }
    }
}

extension CGRect {
    /// In whole points: a tremble below them is no movement.
    nonisolated var whole: CGRect { CGRect(x: minX.rounded(), y: minY.rounded(), width: width.rounded(), height: height.rounded()) }
}

private struct HidesWhileScrubbing: ViewModifier {
    let ui: PlayerUI
    func body(content: Content) -> some View { content.playerHidden(ui.scrubTime != nil) }
}

/// The gauge, or the speed when it isn't 1.
struct SpeedGlyph: View {
    let ui: PlayerUI
    var body: some View {
        let r = ui.engine.rate
        if abs(r - 1) < 0.01 { Icon(.gauge, size: 21) } else {
            Text(verbatim: PlayerText.speed(r)).font(.system(size: 13, weight: .bold)).rolling(r).minimumScaleFactor(0.7).padding(.horizontal, 3)
        }
    }
}

/// A small disc that opens its card. It hides while the card, which grew
/// out of it, is there.
struct CardButton<Label: View>: View {
    let ui: PlayerUI
    let kind: PlayerCardKind
    let title: String
    @ViewBuilder let label: Label

    var body: some View {
        PlayerDisc(title, size: 40) { ui.open(kind) } label: { label }
            .opacity(ui.hidesButton(kind) ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PlayerScreen.space)).whole } action: { ui.anchor(kind, $0) }
            .accessibilityIdentifier("player.\(kind.rawValue)")
    }
}
