import QuartzCore
import SwiftUI

/// 抽片: pulling the home down draws a strip of film out of the top of the
/// screen, every frame a poster of the library. Let go and it runs, slower and
/// slower, and stops at one.
@Observable
final class FilmPull {
    struct Pick: Identifiable, Hashable {
        var id: String, poster: String, title: String, facts: [String]
        var tile: Tile
        var route: Route { switch tile { case .server(let i): .item(i); case .work(let w): .file(w.routeItem) } }
    }
    enum Phase { case rest, runs, landed }

    private(set) var phase = Phase.rest
    /// How far the page is pulled, and how far the finger went sideways.
    private(set) var over: CGFloat = 0
    private(set) var sway: CGFloat = 0
    /// Which frame is at the anchor, with what lies between two; and how much
    /// of the way from the top to the middle the anchor has gone.
    private(set) var position = 0.0
    private(set) var run = 0.0
    private(set) var picks: [Pick] = []
    @ObservationIgnored private var isFull = false
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored fileprivate var refresh: (() async -> Void)?
    /// Runs begun: another one starts from the frame the last one ended at.
    @ObservationIgnored private var began = (at: 0.0, from: 0.0, frames: 0.0)

    static let reach: CGFloat = 84
    private static let length = 2.1
    private var isReady: Bool { picks.count >= 4 }
    /// The one it stopped at.
    var chosen: Pick? { phase == .landed ? picks[Int(position.rounded()) % picks.count] : nil }

    // MARK: The finger

    func pulled(_ now: CGFloat, x: CGFloat, isHeld: Bool) {
        guard phase == .rest else { return }
        let now = isReady ? max(0, now) : 0
        if over != now { over = now }
        if now == 0 { if sway != 0 { sway = 0 }; isFull = false; return }
        guard isHeld else { return }
        sway = x
        if isFull != (now >= Self.reach) { isFull.toggle(); if isFull { Haptics.tap() } }
    }

    func released() {
        guard phase == .rest else { return }
        if over > 40 || !isReady { Task { await refresh?() } }
        if isFull { isFull = false; start() }
    }

    // MARK: The run

    func start() {
        guard isReady, phase != .runs else { return }
        let from = phase == .landed ? position : 0
        if Motion.isReduced {
            position = from + Double(Int.random(in: 1..<picks.count)); run = 1
            land(); return
        }
        // Once or twice round, to any but the one it stands at.
        let frames = Double(picks.count * (picks.count < 9 ? 3 : 2) + Int.random(in: 1..<picks.count))
        began = (CACurrentMediaTime(), from, frames)
        if from > 0 { withMotion(.quick) { phase = .runs } } else { phase = .runs }
        link?.invalidate()
        let l = CADisplayLink(target: Ticker { [weak self] in self?.tick() }, selector: #selector(Ticker.tick))
        l.preferredFrameRateRange = .init(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func tick() {
        let t = min(1, (CACurrentMediaTime() - began.at) / Self.length)
        let now = began.from + began.frames * (1 - pow(1 - t, 3.4))
        // A tick for each frame that passes, as long as they can be told apart.
        if Int(now) != Int(position), t > 0.32 { Haptics.select() }
        position = now
        run = began.from > 0 ? 1 : 1 - pow(1 - min(1, t * 2.4), 3)
        if t >= 1 { link?.invalidate(); link = nil; position = began.from + began.frames; land() }
    }

    private func land() {
        Haptics.success()
        withAnimation(Motion.isReduced ? .easeOut(duration: 0.18) : .spring(duration: 0.46, bounce: 0.32)) { phase = .landed }
    }

    func leave() {
        link?.invalidate(); link = nil
        withMotion(.layout) { phase = .rest; over = 0; sway = 0; run = 0 }
        position = 0
        prepare(again: true)
    }

    private final class Ticker: NSObject {
        let body: () -> Void
        init(_ body: @escaping () -> Void) { self.body = body }
        @objc func tick() { body() }
    }

    // MARK: What is on the strip

    /// The posters are there before anybody pulls.
    func prepare(again: Bool = false) {
        guard preparing == nil, again || !isReady else { return }
        preparing = Task {
            defer { preparing = nil }
            let all = await Self.draw(AppModel.shared)
            var there: [Pick] = []
            for p in all { if await ImageStore.shared.load(p.poster, pixels: 720, priority: .utility) != nil { there.append(p) } }
            if there.count >= 4, phase == .rest, over == 0 { picks = there }
        }
    }

    /// Films and series, unseen ones first, of the servers and of the files.
    private static func draw(_ model: AppModel) async -> [Pick] {
        var served: [Pick] = []
        await withTaskGroup(of: [API.MSItem].self) { g in
            for s in HomeContent.isMerged ? model.mediaServers : [HomeContent.current(model)].compactMap({ $0 }) {
                g.addTask {
                    var q = API.MSQuery()
                    (q.types, q.recursive, q.sortBy, q.limit) = (["Movie", "Series"], true, "random", 24)
                    return (try? await MediaServers.shared.items(s.id, q).items) ?? []
                }
            }
            for await l in g {
                let all = MediaServers.shared.merged(l).map(MediaServers.shared.live).filter { !$0.posterUrl.isEmpty }, new = all.filter { !$0.played && $0.progress == 0 }
                served += (new.count >= 4 ? new : all).map { i in
                    .init(id: i.serverId + "/" + i.id, poster: i.posterUrl, title: i.name, facts: [i.year > 0 ? String(i.year) : "", i.type == "Movie" ? Clock.runtime(i.runtimeSec) : L("common.series")].filter { !$0.isEmpty }, tile: .server(i))
                }
            }
        }
        let works = LibraryStore.shared.shelves.flatMap(\.works), unseen = works.filter { w in !w.files.allSatisfy { model.isWatched($0) } }
        let files = (unseen.count >= 4 ? unseen : works).shuffled().prefix(24).compactMap { w -> Pick? in
            let m = MetaStore.shared.slot(for: w.sample).meta, look = WorkLook(w, meta: m, cover: nil)
            guard !look.poster.isEmpty else { return nil }
            return .init(id: w.id, poster: look.poster, title: look.title, facts: [(m?.year ?? 0) > 0 ? String(m!.year) : "", w.isShow ? L("common.series") : Clock.runtime((m?.runtimeMin ?? 0) * 60)].filter { !$0.isEmpty }, tile: .work(w))
        }
        return Array((served + files).shuffled().prefix(12))
    }
}

struct FilmPullView: View {
    let film: FilmPull
    let refresh: () async -> Void
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var still

    private static let poster = CGSize(width: 112, height: 168), gap: CGFloat = 12, edge: CGFloat = 22
    private static var step: CGFloat { poster.height + gap }

    var body: some View {
        ZStack {
            if film.phase != .rest {
                Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark).ignoresSafeArea().transition(.opacity)
                    .overlay { Color.black.opacity(0.35).ignoresSafeArea() }
                    .onTapGesture { if film.phase == .landed { film.leave() } }
                    .accessibilityHidden(true)
            }
            if film.phase == .rest && film.over > 0 || film.phase == .runs { strip.transition(.opacity) }
            if let p = film.chosen { card(p).transition(.scale(scale: 0.56).combined(with: .opacity)) }
        }
        .motion(.fade, value: film.phase == .rest)
        .allowsHitTesting(film.phase != .rest)
        .onAppear { film.refresh = refresh }
        // Another tab: it isn't there any more on the way back.
        .onChange(of: router.tab) { if film.phase != .rest { film.leave() } }
    }

    /// The film: it hangs from above while it is pulled, and runs through the
    /// middle once it is let go.
    private var strip: some View {
        GeometryReader { g in
            let full = CGSize(width: g.size.width, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            let hangs = min(full.height * 0.62, film.over * 2.5) - Self.step / 2 - 6, middle = full.height / 2 - 40
            let anchor = hangs + (middle - hangs) * film.run
            let end = anchor + film.position * Self.step + Self.step / 2 + 6
            let all = film.picks
            ZStack(alignment: .top) {
                FilmBase(moved: anchor + film.position * Self.step).fill(.black, style: .init(eoFill: true))
                    .frame(width: Self.poster.width + 2 * Self.edge, height: max(0, min(end, full.height + 40)))
                ForEach(frames(anchor, full.height), id: \.self) { n in
                    RemoteImage(all[n % all.count].poster, icon: .film).frame(width: Self.poster.width, height: Self.poster.height)
                        .clipShape(.rect(cornerRadius: 7, style: .continuous))
                        .offset(y: anchor + (film.position - Double(n)) * Self.step - Self.poster.height / 2)
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
            .rotationEffect(.degrees(film.phase == .rest && !still ? Double(max(-9, min(9, -film.sway / 16))) : 0), anchor: .top)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
        .motion(.quick, value: film.phase == .runs)
        .accessibilityHidden(true)
    }

    /// The frames that show now, from the lower edge up.
    private func frames(_ anchor: CGFloat, _ height: CGFloat) -> [Int] {
        guard !film.picks.isEmpty else { return [] }
        let first = max(0, Int((film.position - Double((height + Self.step - anchor) / Self.step)).rounded(.up)))
        let last = Int((film.position + Double((anchor + Self.step) / Self.step)).rounded(.down))
        return last >= first ? Array(first...last) : []
    }

    private func card(_ p: FilmPull.Pick) -> some View {
        VStack(spacing: 18) {
            Button {
                router.push(p.route, zoom: "filmpull")
                Task { try? await Task.sleep(for: .seconds(0.7)); film.leave() }
            } label: {
                RemoteImage(p.poster, icon: .film).frame(width: 224, height: 336).clipShape(.rect(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .zoomSource("filmpull")
            .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
            .accessibilityLabel(p.title).accessibilityIdentifier("filmpull.poster")
            VStack(spacing: 5) {
                Text(verbatim: p.title).font(.system(.title3, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
                HStack(spacing: 12) { ForEach(p.facts, id: \.self) { Text(verbatim: $0) } }.font(.system(.footnote, weight: .medium)).monospacedDigit().opacity(0.7)
            }
            .foregroundStyle(.white).padding(.horizontal, 36)
            HStack(spacing: 12) {
                PrimaryButton(L("common.play"), icon: .play) {
                    film.leave()
                    switch p.tile {
                    case .server(let i): session.play(i)
                    case .work(let w): session.play(file: AppModel.shared.nextEpisode(w.files), in: w.isShow ? w.files : [])
                    }
                }
                .accessibilityIdentifier("filmpull.play")
                RoundButton(.shuffle, L("home.pull.again"), look: .onPicture) { film.start() }.accessibilityIdentifier("filmpull.again")
            }
        }
        .environment(\.colorScheme, .dark)
        .padding(.bottom, 40)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { film.leave() }
    }
}

/// The black of the film with its holes, which move with it.
private struct FilmBase: Shape {
    var moved: CGFloat
    var animatableData: CGFloat { get { moved } set { moved = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: r, cornerRadii: .init(bottomLeading: 8, bottomTrailing: 8))
        let hole = CGSize(width: 9, height: 12), every: CGFloat = 22.5
        var y = moved.truncatingRemainder(dividingBy: every) - every
        while y < r.maxY {
            if y > r.minY - hole.height, y + hole.height < r.maxY - 3 {
                for x in [r.minX + 6.5, r.maxX - 6.5 - hole.width] { p.addRoundedRect(in: CGRect(origin: CGPoint(x: x, y: y), size: hole), cornerSize: .init(width: 2.5, height: 2.5)) }
            }
            y += every
        }
        return p
    }
}
