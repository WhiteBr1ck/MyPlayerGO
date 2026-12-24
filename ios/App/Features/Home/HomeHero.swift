import CoreImage
import SwiftUI

/// One page of the hero.
struct HeroItem: Identifiable, Hashable {
    var id: String
    var tile: Tile
    var title: String, line: String
    var image: String, logo: String
    /// Its colours stand in until the wide picture is there.
    var poster = ""
    var rating = 0.0
    var facts: [String] = []
    var overview = ""
    /// Under which our own matching finds a larger wide picture.
    var sharp = ""

    /// What the media server suggests, else films drawn from the folders, new
    /// ones every day. Not what is being watched: that has a row of its own.
    static func items(_ model: AppModel, shelves: [HomeShelf], limit: Int = 8) -> [HeroItem] {
        var out: [HeroItem] = [], seen = Set<String>()
        func add(_ t: Tile) { if out.count < limit, let h = HeroItem(t), seen.insert(h.key).inserted { out.append(h) } }
        let servers = HomeContent.isMerged ? model.mediaServers : [HomeContent.current(model)].compactMap { $0 }
        if !servers.isEmpty {
            for i in HomeContent.interleaved(servers.map { MediaServers.shared.home($0.id).value?.featured ?? [] }).map(MediaServers.shared.live) where i.progress == 0 { add(.server(i)) }
        } else {
            let day = Int(Date.now.timeIntervalSinceReferenceDate / 86_400)
            func draw(_ s: String) -> UInt64 { (s + String(day)).utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
            let works = shelves.flatMap { s in if case .files(let f) = s.source { f.works } else { [Work]() } }
            for w in works.sorted(by: { draw($0.id) < draw($1.id) }) { if out.count >= limit { break }; add(.work(w)) }
        }
        // Too few to go round: the newest join them.
        if out.count < 3 { for t in HomeContent.interleaved(shelves.filter { $0.shape == .poster }.map { Array($0.tiles.prefix(12)) }) { add(t) } }
        return out
    }

    /// The same film twice: the pictures' addresses may differ.
    private var key: String { title.lowercased().filter { $0.isLetter || $0.isNumber } }

    private static func facts(_ i: API.MSItem) -> [String] {
        [i.year > 0 ? String(i.year) : "", i.genres.prefix(2).joined(separator: L("common.listSep")), i.type == "Series" ? "" : Clock.runtime(i.runtimeSec), i.officialRating].filter { !$0.isEmpty }
    }
    private static func facts(_ m: API.MetaView) -> [String] {
        [m.year > 0 ? String(m.year) : "", m.genres.prefix(2).joined(separator: L("common.listSep")), Clock.runtime(m.runtimeMin * 60), m.officialRating].filter { !$0.isEmpty }
    }

    init?(_ t: Tile) {
        switch t {
        case .server(let i):
            guard !i.backdropUrl.isEmpty else { return nil }
            (image, logo, title, poster) = (i.backdropUrl, i.logoUrl, i.cardTitle, i.posterUrl)
            line = i.isEpisode ? i.episodeLabel : ""
            (rating, facts, overview) = (i.rating, Self.facts(i), i.overview)
        case .work(let w):
            guard let m = MetaStore.shared.slot(for: w.sample).meta, !m.backdropUrl.isEmpty else { return nil }
            (image, logo, title, poster) = (m.backdropUrl, m.logoUrl, WorkLook(w, meta: m, cover: nil).title, m.posterUrl)
            line = ""
            (rating, facts, overview) = (m.rating, Self.facts(m), m.overview)
            sharp = MetaStore.key(w.sample)
        }
        (id, tile) = ("new/" + t.id, t)
    }
}

/// Full-bleed artwork under the status bar; the finger turns the pages, round
/// and round.
struct HomeHero: DynamicProperty {
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accent) private var accent

    /// `isWide`: words at the leading edge. `side`: the safe area at the sides,
    /// each its own: the artwork goes under it, the words don't.
    func callAsFunction(_ items: [HeroItem], height: CGFloat, isWide: Bool, side: EdgeInsets, fold: CGFloat? = nil, waits: Bool = false) -> HeroStage? {
        items.isEmpty && !waits ? nil : HeroStage(items: items, height: height, look: .init(height: height, isWide: isWide, side: side, fold: isWide ? fold : nil, type: type), words: { i in
            AnyView(HeroWords(item: i, height: height, isWide: isWide, side: side, fold: isWide ? fold : nil, open: { open(i) }, play: { play(i) })
                .environment(\.accent, accent).environment(\.dynamicTypeSize, type))
        }, open: open)
    }

    private func open(_ item: HeroItem) {
        switch item.tile {
        case .server(let i): router.push(.item(i))
        case .work(let w): router.push(.file(w.routeItem))
        }
    }

    private func play(_ item: HeroItem) {
        switch item.tile {
        case .server(let i): session.play(i)
        case .work(let w): session.play(file: w.isShow ? AppModel.shared.nextEpisode(w.files) : w.sample, in: w.isShow ? w.files : [])
        }
    }
}

struct HeroDots: View {
    let turn: HeroTurn
    let go: (Int) -> Void
    var body: some View { if turn.count > 1 { dots(turn.count, min(turn.index, turn.count - 1)) } }

    private func dots(_ count: Int, _ index: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(.ink1.opacity(i == index ? 0.9 : 0.25)).frame(width: i == index ? 18 : 6, height: 6)
            }
        }
        .motion(.glide, value: index)
        .padding(.vertical, 14).padding(.horizontal, 20).contentShape(.rect)
        .accessibilityElement()
        .accessibilityLabel(L("home.heroSlide", ["index": index + 1]))
        // VoiceOver turns the pages with a finger up or down.
        .accessibilityAdjustableAction { d in
            go(d == .increment ? 1 : -1)
        }
    }
}

/// What lies on the picture: lettering, facts, what it is about, the buttons.
private struct HeroWords: View {
    let item: HeroItem
    let height: CGFloat
    let isWide: Bool, side: EdgeInsets
    let fold: CGFloat?
    let open: () -> Void, play: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: isWide ? .leading : .center, spacing: 10) {
            TitleLogo(title: item.title, logo: item.logo, height: isWide ? min(120, height * 0.32) : 96, width: isWide ? 420 : 290, leading: isWide)
                .padding(.bottom, 2)
            if !item.line.isEmpty { Text(verbatim: item.line).font(.system(.subheadline, weight: .semibold)).monospacedDigit() }
            if item.rating > 0 || !item.facts.isEmpty {
                HStack(spacing: 12) {
                    if item.rating > 0 {
                        HStack(spacing: 4) {
                            Icon(.star, style: .solid, size: 15).foregroundStyle(Color(hex: "F5C518"))
                            Text(verbatim: String(format: "%.1f", item.rating)).fontWeight(.semibold)
                        }
                    }
                    ForEach(item.facts, id: \.self) { Text(verbatim: $0).lineLimit(1) }
                }
                .font(.system(.footnote, weight: .medium)).monospacedDigit().foregroundStyle(.ink1.opacity(0.86))
            }
            if !item.overview.isEmpty, !type.isAccessibilitySize {
                Text(verbatim: item.overview).font(.footnote).foregroundStyle(scheme == .dark ? .white.opacity(0.68) : .ink1.opacity(0.72)).lineLimit(2).lineSpacing(2)
                    .multilineTextAlignment(isWide ? .leading : .center).frame(maxWidth: isWide ? 480 : 340)
            }
            HStack(spacing: 12) {
                PrimaryButton(L("common.play"), icon: .play, action: play)
                RoundButton(.info, L("home.detail"), look: scheme == .dark ? .onPicture : .soft, action: open)
            }
            .padding(.top, 6)
        }
        .foregroundStyle(.ink1)
        .frame(maxWidth: fold.map { max(220, $0 - 52) }, alignment: .leading)
        .padding(.leading, (isWide ? 40 : Space.xl) + side.leading).padding(.trailing, (isWide ? 40 : Space.xl) + side.trailing)
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isWide ? .bottomLeading : .bottom)
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain)
    }
}

/// The film's own lettering, else its title large.
struct TitleLogo: View {
    let title: String
    let logo: String
    var height: CGFloat = 96
    var width: CGFloat = 280
    var leading = false
    /// It is known whether there is lettering; until then the place stays empty.
    var isSettled = true
    /// The title in words: there is no lettering, or it took too long. Then the
    /// words stay: one after the other looked like a mistake.
    @State private var isMissing = false
    @State private var since = Date.now
    @State private var image: UIImage?
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: leading ? .bottomLeading : .bottom) {
            if let image = image ?? cached {
                let s = Self.fit(image.size, width, height)
                // White lettering is dark on a light page.
                let dark = scheme == .light ? Lettering.shared.dark(image) : Lettering.shared.light(image), inks = scheme == .light && dark != nil
                Image(uiImage: dark ?? image).resizable().interpolation(.high).frame(width: s.width, height: s.height)
                    .shadow(color: inks ? .white.opacity(0.5) : .black.opacity(scheme == .light ? 0.4 : 0.3), radius: 10, y: inks ? 0 : 2)
                    .transition(.opacity)
            } else if logo.isEmpty && isSettled || isMissing {
                Text(verbatim: title).font(.system(size: (title.count > 12 ? 30 : 36) * min(scale, 1.4), weight: .bold)).foregroundStyle(scheme == .light ? .ink1 : .white)
                    .multilineTextAlignment(leading ? .leading : .center).lineLimit(3).minimumScaleFactor(0.7)
                    .shadow(color: scheme == .light ? .white.opacity(0.5) : .black.opacity(0.35), radius: 12, y: scheme == .light ? 0 : 2)
                    .transition(.opacity)
            } else { Color.clear.frame(width: 1, height: height * 0.7) }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
        // Another match: the lettering of the one before isn't its title.
        .onChange(of: logo) { old, _ in if !old.isEmpty { image = nil; isMissing = false; since = .now } }
        .task(id: logo + (isSettled ? "" : "?")) {
            // Held here: the memory of all pictures may let it go.
            if let c = cached, !isMissing { image = c; return }
            if logo.isEmpty {
                // Remembered, so that lettering found right after doesn't push it out.
                if !isSettled { try? await Task.sleep(for: .seconds(2.5)) }
                if !Task.isCancelled { withMotion(.fade) { isMissing = true } }
                return
            }
            // A match found while the page was being read may bring its own.
            let wasMissing = isMissing
            if wasMissing, since.timeIntervalSinceNow > -6 { return }
            let late = Task {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled, image == nil { withMotion(.fade) { isMissing = true } }
            }
            let e = await ImageStore.shared.load(logo, pixels: 840)
            late.cancel()
            guard !Task.isCancelled, !isMissing || wasMissing else { return }
            withMotion(.fade) { image = e?.image; isMissing = e == nil }
        }
    }

    private var cached: UIImage? { logo.isEmpty ? nil : ImageStore.shared.cached(logo)?.image }

    /// Every logo as heavy as the others: wide ones reach the width, square
    /// ones the height.
    static func fit(_ s: CGSize, _ w: CGFloat, _ h: CGFloat) -> CGSize {
        guard s.width > 0, s.height > 0 else { return .zero }
        let r = s.width / s.height
        let area = w * h * 0.52
        var out = CGSize(width: (area * r).squareRoot(), height: (area / r).squareRoot())
        let k = min(1, w / out.width, h / out.height)
        out.width *= k; out.height *= k
        return out
    }
}

/// Lettering made for a dark ground, for a light one.
final class Lettering {
    static let shared = Lettering()
    private final class Answer { let image: UIImage?; init(_ i: UIImage?) { image = i } }
    private let known = NSCache<UIImage, Answer>()
    private let context = CIContext(options: [.cacheIntermediates: false])

    init() { known.countLimit = 40 }

    /// White and grey lettering turned round, so that what is dark in it stays
    /// readable too; nil for one with colours, or dark already.
    func dark(_ image: UIImage) -> UIImage? { tone(image) > 0 ? turnedOnce(image) : nil }
    /// The other way round: black lettering on a dark ground.
    func light(_ image: UIImage) -> UIImage? { tone(image) < 0 ? turnedOnce(image) : nil }

    private func turnedOnce(_ image: UIImage) -> UIImage? {
        if let k = known.object(forKey: image) { return k.image }
        let out = turned(image)
        known.setObject(Answer(out), forKey: image)
        return out
    }
    private let tones = NSCache<UIImage, NSNumber>()
    /// 1: white or grey and light, -1: black or grey and dark, 0: with colours.
    private func tone(_ image: UIImage) -> Int {
        if let t = tones.object(forKey: image) { return t.intValue }
        let t = measured(image)
        tones.setObject(NSNumber(value: t), forKey: image)
        return t
    }

    private func turned(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let i = CIImage(cgImage: cg).applyingFilter("CIColorInvert").cropped(to: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return context.createCGImage(i, from: i.extent).map { UIImage(cgImage: $0, scale: image.scale, orientation: image.imageOrientation) }
    }

    private func measured(_ image: UIImage) -> Int {
        let n = 48
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let cg = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var plain = 0.0, light = 0.0, all = 0.0
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 40 {
            let a = Double(px[i + 3]) / 255, r = Double(px[i]) / a / 255, g = Double(px[i + 1]) / a / 255, b = Double(px[i + 2]) / a / 255
            let hi = max(r, g, b)
            all += a; light += hi * a
            if hi - min(r, g, b) < 0.16 { plain += a }
        }
        guard all > 0, plain / all > 0.86 else { return 0 }
        return light / all > 0.5 ? 1 : light / all < 0.36 ? -1 : 0
    }
}
