import PlayerEngine
import SwiftUI

/// The player: picture, what lies on it, controls.
struct PlayerScreen: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session
    @Environment(\.sideBarEdge) private var barEdge
    @State private var camera: CGRect?
    /// What the bars take on the inner screen of an iPhone Duo, by the shape of
    /// the player. They go with the status bar, and the controls would slide
    /// while they fade.
    @State private var rooms: [Room: EdgeInsets] = [:]

    private struct Room: Hashable { var width: CGFloat, height: CGFloat, edge: HorizontalEdge? }

    private func measure(_ g: GeometryProxy) -> (PlayerMetrics, Room) {
        let i = g.safeAreaInsets
        var m = PlayerMetrics(size: CGSize(width: g.size.width + i.leading + i.trailing, height: g.size.height + i.top + i.bottom), insets: i)
        let room = Room(width: m.size.width, height: m.size.height, edge: barEdge)
        m.hasSideBar = barEdge != nil
        if m.hasSideBar { m.camera = camera }
        if var f = g.fold {
            f.frame = f.frame.offsetBy(dx: i.leading, dy: i.top)
            m.fold = f
            if let r = rooms[room] { m.insets = EdgeInsets(top: max(i.top, r.top), leading: max(i.leading, r.leading), bottom: max(i.bottom, r.bottom), trailing: max(i.trailing, r.trailing)) }
        }
        return (m, room)
    }

    var body: some View {
        GeometryReader { g in
            let (m, room) = measure(g)
            ZStack {
                PlayerBackdrop(ui: ui)
                    .onGeometryChange(for: CGRect?.self) { $0.camera } action: { camera = $0 }
                PlayerContent(ui: ui, metrics: m)
                    .frame(width: m.size.width, height: m.size.height)
                    .modifier(PlayerPresence(ui: ui, metrics: m, presence: ui.presence))
            }
            .ignoresSafeArea()
            .onChange(of: m, initial: true) { _, m in ui.metrics = m; if m.fold != nil { rooms[room] = m.insets } }
            .onChange(of: ui.engine.details?.video?.displaySize) { _, now in if now != nil, ui.presence == 1 { ui.turnToFit() } }
        }
        .sheet(item: Binding { ui.sheet } set: { ui.sheet = $0 }, onDismiss: { ui.host?.becomeFirstResponder() }) { s in
            Group {
                switch s {
                case .onlineSubtitles: OnlineSubtitlesSheet(ui: ui)
                case .danmakuSearch(let q): DanmakuSearchSheet(query: q)
                case .information: MediaInformationSheet(ui: ui)
                }
            }
            .preferredColorScheme(.dark)
        }
        .environment(\.iconStyle, .line)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .persistentSystemOverlays(.hidden)
        .tint(.white)
    }
}

/// Black behind the picture, gone as far as the picture is.
private struct PlayerBackdrop: View {
    let ui: PlayerUI
    var body: some View {
        let pulled = min(1, max(0, ui.pull.height) / 320)
        Color.black.opacity(ui.presence * (1 - pulled * 0.7)).ignoresSafeArea()
    }
}

/// Moves the whole player between the screen and the artwork of the mini
/// player, or with the finger that pulls it. On the way it is cut down to the
/// film's picture, which is what lands there.
private struct PlayerPresence: ViewModifier, Animatable {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    /// Every step on the way counts, not only its ends.
    var presence: Double
    var animatableData: Double { get { presence } set { presence = newValue } }

    @ViewBuilder func body(content: Content) -> some View {
        let p = min(1.02, max(0, presence)), pulled = min(1, max(0, ui.pull.height) / 420)
        let full = CGRect(origin: .zero, size: metrics.size), still = Motion.isReduced
        if !still, let to = target(full) {
            // The part of the picture that has the shape of where it goes.
            let picture = crop(source, to.width / max(1, to.height))
            let small = to.width / max(1, picture.width), shrink = 1 - pulled * 0.28
            let scale = shrink * (small + (1 - small) * p)
            let centre = CGPoint(x: to.midX + (picture.midX - to.midX) * p, y: to.midY + (picture.midY - to.midY) * p)
            content
                // Soon only the picture: the black around it isn't what flies.
                .clipShape(Cut(part: p * p * p, from: picture, to: full, radius: p < 1 ? 7 / small + (30 - 7 / small) * p : pulled > 0 ? 36 : 0))
                .scaleEffect(scale)
                .offset(x: centre.x - full.midX - (picture.midX - full.midX) * scale / shrink + ui.pull.width * 0.6,
                        y: centre.y - full.midY - (picture.midY - full.midY) * scale / shrink + ui.pull.height * 0.75)
                .opacity(min(1, p * 4))
        } else {
            content
                .clipShape(Cut(part: 1, from: full, to: full, radius: pulled > 0 ? 36 : 0))
                .scaleEffect(still ? 1 : (0.94 + 0.06 * p) * (1 - pulled * 0.28))
                .offset(x: ui.pull.width * 0.6, y: ui.pull.height * 0.75)
                .opacity(min(1, p))
        }
    }

    /// Nil: it only fades.
    private func target(_ full: CGRect) -> CGRect? {
        switch ui.way {
        case .mini: PlayerMini.frame ?? CGRect(x: 32, y: full.maxY - metrics.insets.bottom - 100, width: 34, height: 34)
        case .spot(let r): r
        case .nowhere: nil
        }
    }

    private func crop(_ r: CGRect, _ shape: CGFloat) -> CGRect {
        let w = min(r.width, r.height * shape), h = min(r.height, r.width / shape)
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    /// The film's picture, or the cover of the music.
    private var source: CGRect {
        let full = CGRect(origin: .zero, size: metrics.size)
        if ui.session.kind == .audio {
            let side = min(full.width, full.height) * 0.8
            if metrics.pose != .flat { let s = metrics.stage, side = min(s.width, s.height) * 0.7; return CGRect(x: s.midX - side / 2, y: s.midY - side / 2, width: side, height: side) }
            return CGRect(x: full.midX - side / 2, y: full.midY - side * (metrics.isLandscape ? 0.5 : 0.72), width: side, height: side)
        }
        let video = ui.engine.details?.video?.displaySize ?? CGSize(width: 16, height: 9), fills = ui.engine.aspect == .fill, film = metrics.film(video, fills: fills)
        return PictureFrame.rect(of: video, in: film, fills: fills).intersection(film)
    }

    private struct Cut: Shape {
        var part: Double
        var from: CGRect, to: CGRect
        var radius: CGFloat
        var animatableData: AnimatablePair<Double, CGFloat> { get { .init(part, radius) } set { part = newValue.first; radius = newValue.second } }
        func path(in _: CGRect) -> Path {
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
            let r = CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY), width: mix(from.width, to.width), height: mix(from.height, to.height))
            return Path(roundedRect: r, cornerRadius: min(max(0, radius), min(r.width, r.height) / 2), style: .continuous)
        }
    }
}

/// Where the player goes when it is put away.
enum PlayerMini {
    fileprivate(set) static var frame: CGRect?
}

extension View {
    /// Marks the mini player's artwork: the player shrinks into it and grows
    /// out of it.
    func playerMiniArtwork() -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { PlayerMini.frame = $0.width > 0 ? $0 : nil }
    }
}

private struct PlayerContent: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session

    var body: some View {
        ZStack {
            if session.kind == .audio { MusicScreen(ui: ui, metrics: metrics).transition(.opacity) } else { film.transition(.opacity) }
            if session.kind != .audio {
                Deck(metrics: metrics) { controls($0) }.transition(.opacity)
                StatisticsPanel(ui: ui, metrics: metrics).playerHidden(ui.presence == 0).transition(.opacity)
            }
            Deck(metrics: metrics) { m in
                ZStack {
                    PlayerStateView(ui: ui)
                    CardHost(ui: ui, metrics: m)
                }
            }
        }
        .motion(.fade, value: session.kind == .audio)
        .motion(.layout, value: metrics.pose)
    }

    private var film: some View {
        ZStack {
            PlayerPicture(ui: ui, metrics: metrics)
            if session.kind == .video { DanmakuLayer(ui: ui, metrics: metrics).ignoresSafeArea() }
            if session.kind == .video { SubtitleLayer(ui: ui, metrics: metrics).ignoresSafeArea() }
            PlayerGestures(ui: ui)
                .accessibilityElement()
                .accessibilityLabel(L("pl.controls"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { ui.showControls() }
                .accessibilityIdentifier("player.picture")
            SkipRipple(ui: ui, metrics: metrics)
            PlayerHint(ui: ui, metrics: metrics)
            RangeMark(ui: ui, metrics: metrics)
        }
    }

    private func controls(_ metrics: PlayerMetrics) -> some View {
        ZStack {
            // On the way to the mini player only the picture flies.
            // Of a fixed size: what stands beside them measures itself by them, and
            // moving them in turn was a layout without an end (closing the phone).
            PlayerControls(ui: ui, metrics: metrics).disabled(ui.isPinching).playerHidden(ui.presence == 0)
                .frame(width: metrics.size.width, height: metrics.size.height)
            // On the play button while that shows.
            WaitingRing(ui: ui)
            Group {
                SkipPill(ui: ui, metrics: metrics)
                TicketOffer(ui: ui, metrics: metrics)
                EndCard(ui: ui, metrics: metrics)
            }
            .playerHidden(ui.presence == 0)
        }
    }
}

/// The controls' part of the screen: all of it, or a half while an iPhone Duo
/// is folded. The coordinates in it are its own.
private struct Deck<Content: View>: View {
    let metrics: PlayerMetrics
    @ViewBuilder let content: (PlayerMetrics) -> Content
    var body: some View {
        let r = metrics.deck
        content(metrics.onDeck)
            .frame(width: r.width, height: r.height)
            .coordinateSpace(.named(PlayerScreen.space))
            .position(x: r.midX, y: r.midY)
    }
}

extension PlayerScreen {
    /// The coordinates of the controls and cards.
    static let space = "player"
}

private struct PlayerPicture: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    var body: some View {
        let film = metrics.film(ui.engine.details?.video?.displaySize ?? .zero, fills: ui.engine.aspect == .fill), isTable = metrics.pose == .table
        ZStack {
            Color.black
            OpeningBackdrop(ui: ui, part: isTable ? film : nil)
            PlayerSurface(engine: ui.engine).scaleEffect(ui.pinch)
                .frame(width: film.width, height: film.height).clipShape(Rectangle().inset(by: isTable ? 0 : -2000))
                .position(x: film.midX, y: film.midY)
            // A little darker as a whole while the controls show.
            Color.black.opacity(ui.showsControls && ui.scrubTime == nil && !isTable ? 0.22 : 0)
        }
        .accessibilityHidden(true)
    }
}

/// Failed: what went wrong, and what can be done.
private struct PlayerStateView: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session

    var body: some View {
        ZStack { if let p = session.problem { PlayerProblem(text: text(p), ui: ui).blurFade() } }
            .motion(.fade, value: session.problem)
    }

    private func text(_ p: PlayerSession.Problem) -> String {
        switch p {
        case .message(let s): s
        case .playback(let f, let server): PlaybackText.failure(f, server: server)
        }
    }
}

private struct PlayerProblem: View {
    let text: String
    let ui: PlayerUI
    var body: some View {
        VStack(spacing: 18) {
            Icon(.circleAlert, size: 44)
            Text(verbatim: text).font(.callout.weight(.medium)).multilineTextAlignment(.center).textSelection(.enabled)
            HStack(spacing: 10) {
                Button { ui.session.retry() } label: { PlayerCapsuleLabel(title: L("common.retry"), icon: .rotateCw) }.accessibilityIdentifier("player.retry")
                Button { ui.session.close() } label: { PlayerCapsuleLabel(title: L("common.close"), icon: .x) }
            }
            .buttonStyle(PressStyle())
        }
        .foregroundStyle(.white)
        .padding(26).frame(maxWidth: 400)
        .playerBed(RoundedRectangle(cornerRadius: 28, style: .continuous), isDense: true)
        .padding(24)
        .accessibilityIdentifier("player.problem")
    }
}

struct PlayerCapsuleLabel: View {
    let title: String
    var icon: IconName?
    var body: some View {
        HStack(spacing: 7) {
            if let icon { Icon(icon, size: 18) }
            Text(verbatim: title).font(.system(.subheadline, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).frame(minHeight: 40)
        .background(.white.opacity(0.14), in: .capsule)
        .contentShape(.capsule)
    }
}
