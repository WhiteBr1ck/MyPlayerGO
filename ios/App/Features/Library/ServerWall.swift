import SwiftUI

/// A wall that knows its length at once and fills it page by page as it is
/// looked at: 5000 films scroll like 50, and one can jump anywhere.
@Observable
final class WallModel {
    /// One place on the wall; its card observes it alone.
    @Observable
    final class Spot: Identifiable {
        let id: Int
        fileprivate(set) var item: API.MSItem?
        init(_ id: Int) { self.id = id }
    }

    struct Order: Codable, Equatable { var key = "added"; var descending = true }
    struct Filter: Equatable { var mark = ""; var genre = ""; var year = 0; var isActive: Bool { !mark.isEmpty || !genre.isEmpty || year > 0 } }

    let view: API.MSItem
    /// What shows: a film the server lists twice stands once.
    private(set) var spots: [Spot] = []
    /// Every place as the server counts them.
    @ObservationIgnored private var all: [Spot] = []
    @ObservationIgnored private var keys: [String: Int] = [:]
    private(set) var state: Loadable<Bool> = .loading
    private(set) var genres: [String] = []
    var order: Order { didSet { if order != oldValue { remember(); restart() } } }
    var filter: Filter { didSet { if filter != oldValue { restart() } } }

    @ObservationIgnored private var asked = Set<Int>()
    @ObservationIgnored private var round = 0
    static let page = 120
    /// Who answers; tests put a wall of their own there.
    @ObservationIgnored private let fetch: (API.MSQuery) async throws -> API.MSPage

    init(_ v: API.MSItem, genre: String = "", fetch: ((API.MSQuery) async throws -> API.MSPage)? = nil) {
        view = v
        self.fetch = fetch ?? { try await MediaServers.shared.items(v.serverId, $0) }
        filter = Filter(genre: genre)
        let own = UserDefaults.standard.data(forKey: "wall.\(v.serverId).\(v.id)").flatMap { try? JSONDecoder().decode(Order.self, from: $0) }
        order = own ?? (v.listKind == .resume ? Order(key: "played") : v.listKind != nil ? Order(key: "premiere") : v.collectionType == "music" || v.collectionType == "boxsets" ? Order(key: "name", descending: false) : Order())
    }

    var shape: CardShape { view.collectionType == "music" ? .square : view.collectionType == "homevideos" || view.listKind == .resume ? .thumb : .poster }

    private func remember() {
        if view.listKind == nil, let d = try? JSONEncoder().encode(order) { UserDefaults.standard.set(d, forKey: "wall.\(view.serverId).\(view.id)") }
    }

    private func query(_ start: Int) -> API.MSQuery {
        var q = API.MSQuery()
        (q.start, q.limit, q.sortBy, q.sortOrder, q.recursive) = (start, Self.page, order.key, order.descending ? "desc" : "asc", true)
        q.types = ["Movie", "Series"]
        switch view.listKind {
        case .year: q.years = [Int(view.name) ?? 0]
        case .studio: q.studioIds = [view.id]
        case .tag: q.tags = [view.name]
        case .genre: q.genres = [view.name]
        case .favorites: (q.filters, q.types) = (["favorite"], ["Movie", "Series", "Episode", "BoxSet"])
        case .resume: (q.filters, q.types) = (["resumable"], ["Movie", "Episode", "Video"])
        case .nextUp: break
        case nil:
            q.parentId = view.id
            switch view.collectionType {
            case "movies": q.types = ["Movie"]
            case "tvshows": q.types = ["Series"]
            case "boxsets": q.types = ["BoxSet"]
            case "homevideos": q.types = ["Video", "Movie"]
            case "musicvideos": q.types = ["MusicVideo"]
            case "music": q.types = ["MusicAlbum"]
            default: if view.type == "Folder" { (q.types, q.recursive) = ([], false) }
            }
        }
        if !filter.mark.isEmpty { q.filters.append(filter.mark) }
        if !filter.genre.isEmpty { q.genres = [filter.genre] }
        if filter.year > 0 { q.years = [filter.year] }
        return q
    }

    func start() async {
        if state.value == nil { await load(0) }
        if genres.isEmpty, view.listKind == nil, let g = try? await Backend.shared.msGenres(view.serverId, parentID: view.id) { withMotion(.quick) { genres = g } }
    }

    private func restart() { Task { await reload() } }

    /// From the start; what is shown stays until the answer is there.
    func reload() async {
        round += 1
        asked = []
        await load(0)
    }

    /// A card came on screen: its page and the one after it are asked for.
    func appeared(_ i: Int) {
        for p in [i / Self.page, (i + Self.page / 2) / Self.page] where p * Self.page < all.count && !asked.contains(p) { Task { await load(p) } }
    }

    private func load(_ p: Int) async {
        guard asked.insert(p).inserted else { return }
        let mine = round
        do {
            let r = try await fetch(query(p * Self.page))
            guard mine == round else { return }
            if p == 0 {
                let fresh = all.count != r.total || state.value == nil || zip(all, r.items).contains { $0.item?.id != $1.id }
                if fresh { withMotion(.fade) { all = (0..<max(r.total, r.items.count)).map(Spot.init); spots = all; keys = [:]; fill(r.items, at: 0); state = .loaded(true) } } else { fill(r.items, at: 0) }
            } else { fill(r.items, at: p * Self.page) }
        } catch is CancellationError { asked.remove(p) } catch {
            asked.remove(p)
            if mine == round, state.value == nil { withMotion(.fade) { state = .failed(error.localizedDescription) } } else if mine == round, p == 0 { Toast.error(error.localizedDescription) }
        }
    }

    private func fill(_ items: [API.MSItem], at start: Int) {
        var twice = Set<Int>()
        for (n, i) in items.enumerated() where start + n < all.count {
            let at = start + n
            if all[at].item != i { all[at].item = i }
            guard let k = i.twinKey else { continue }
            if let first = keys[k], first != at { twice.insert(at) } else { keys[k] = at }
        }
        if !twice.isEmpty { spots.removeAll { twice.contains($0.id) } }
        ImageStore.shared.prefetch(items.prefix(start == 0 ? 30 : 60).map { shape == .thumb ? $0.wideImage : $0.posterUrl }.filter { !$0.isEmpty }, pixels: 480)
    }

    /// What the scroller says at a place: a letter, a year, a rating.
    func label(at i: Int) -> String {
        guard spots.indices.contains(i), let m = spots[i].item else { return "" }
        switch order.key {
        case "name": return Pinyin.initial(m.name)
        case "premiere": return m.year > 0 ? String(m.year) : ""
        case "rating": return m.rating > 0 ? String(format: "%.1f", m.rating) : ""
        case "added": return m.dateCreated > 0 ? Date(timeIntervalSince1970: Double(m.dateCreated) / 1000).formatted(.dateTime.year().month(.twoDigits)) : ""
        case "runtime": return Clock.runtime(m.runtimeSec)
        default: return ""
        }
    }
}

enum Pinyin {
    /// The letter a title is filed under: 沙丘 → S.
    static func initial(_ s: String) -> String {
        guard let c = s.first else { return "" }
        let latin = String(c).applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false)?.uppercased().first ?? c
        return latin.isLetter ? String(latin) : "#"
    }
}

/// A library of a media server, or a list of it (a year, a genre, a studio).
struct ServerWallScreen: View {
    @State private var wall: WallModel
    @State private var showsArtists = false
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    init(_ v: API.MSItem, genre: String = "") { _wall = State(initialValue: WallModel(v, genre: genre)) }

    private var isMusic: Bool { wall.view.collectionType == "music" }

    var body: some View {
        WallScroll(wall: wall) {
            if isMusic { ArtistsShelf(library: wall.view) }
        }
        .navigationTitle(wall.view.listKind == .year ? L("ms.yearTitle", ["year": wall.view.name]) : wall.view.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItemGroup(placement: .primaryAction) { filters; sorting } }
        .task { await wall.start() }
        .onChange(of: model.history.first?.playedAt) { Task { await wall.reload() } }
    }

    private static let sorts = ["name", "added", "premiere", "rating", "runtime", "played", "random"]

    private var sorting: some View {
        Menu {
            Picker(L("browser.sortMode"), selection: Binding { wall.order.key } set: { k in wall.order = .init(key: k, descending: !["name", "random"].contains(k)) }) {
                ForEach(Self.sorts.filter { !isMusic || ["name", "added", "played", "random"].contains($0) }, id: \.self) { Text(verbatim: L("ms.sorts." + $0)).tag($0) }
            }
            if wall.order.key != "random" {
                Picker(L("browser.sortMode"), selection: $wall.order.descending) {
                    Text(verbatim: L("library.ascending")).tag(false)
                    Text(verbatim: L("library.descending")).tag(true)
                }
            }
            if wall.view.listKind == nil, ["CollectionFolder", "UserView"].contains(wall.view.type) {
                let on = model.isOnHome(wall.view.serverId, "/" + wall.view.id)
                Section { Button { model.setOnHome(wall.view.serverId, "/" + wall.view.id, !on) } label: { Label(L(on ? "menus.removeFromHome" : "home.addTo"), icon: .home) } }
            }
        } label: { Label(L("browser.sortMode"), icon: .sort, style: .line) }
        .accessibilityIdentifier("wall.sort")
    }

    private var filters: some View {
        Menu {
            Picker(L("library.filter"), selection: $wall.filter.mark) {
                Text(verbatim: L("ms.filters.all")).tag("")
                if !isMusic {
                    Text(verbatim: L("ms.filters.unplayed")).tag("unplayed")
                    Text(verbatim: L("ms.filters.played")).tag("played")
                }
                Text(verbatim: L("ms.filters.favorite")).tag("favorite")
            }
            if !wall.genres.isEmpty {
                Picker(selection: $wall.filter.genre) {
                    Text(verbatim: L("library.anyGenre")).tag("")
                    ForEach(wall.genres, id: \.self) { Text(verbatim: $0).tag($0) }
                } label: { Label(L("ms.genre"), icon: .tag) }
                .pickerStyle(.menu)
            }
            if !isMusic {
                Picker(selection: $wall.filter.year) {
                    Text(verbatim: L("library.anyYear")).tag(0)
                    let now = Calendar.current.component(.year, from: .now)
                    ForEach((1930...now + 1).reversed(), id: \.self) { Text(verbatim: String($0)).tag($0) }
                } label: { Label(L("library.year"), icon: .calendar) }
                .pickerStyle(.menu)
            }
            if wall.filter.isActive { Section { Button { wall.filter = .init() } label: { Label(L("library.clearFilters"), icon: .x) } } }
        } label: { Label(L("library.filter"), icon: .filter, style: .line) }
        .tint(wall.filter.isActive ? model.accent.ink : nil)
        .accessibilityValue([wall.filter.genre, wall.filter.year > 0 ? String(wall.filter.year) : ""].filter { !$0.isEmpty }.joined(separator: " "))
        .accessibilityIdentifier("wall.filter")
    }
}

/// The wall itself, with a handle at the edge that flies through it.
struct WallScroll<Top: View>: View {
    let wall: WallModel
    @ViewBuilder let top: Top

    var body: some View {
        LoadingContent(wall.state, retry: { Task { await wall.reload() } }) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    top
                    if wall.spots.isEmpty {
                        EmptyState(.film, L(wall.filter.isActive ? "ms.libNoMatch" : wall.view.listKind == nil ? "ms.libEmpty" : "ms.listEmpty"), action: wall.filter.isActive ? L("library.clearFilters") : nil) { wall.filter = .init() }
                            .padding(.top, 120)
                    } else {
                        PosterGrid(wall.shape, items: wall.spots) { s in WallCard(spot: s, shape: wall.shape).onAppear { wall.appeared(s.id) } }
                    }
                }
                .padding(.vertical, Space.m)
            }
            .fastScroller(wall.spots.count) { wall.label(at: $0) }
            .refreshable { await wall.reload() }
        } skeleton: { ScrollView { GridSkeleton(shape: wall.shape) }.scrollDisabled(true) }
    }
}

extension View {
    /// A handle at the edge that flies through a wall of `count` cards, with
    /// what stands there (a letter, a year) beside it. For a `ScrollView`.
    func fastScroller(_ count: Int, label: @escaping (Int) -> String) -> some View { modifier(FastScroller(count: count, label: label)) }
}

private struct FastScroller: ViewModifier {
    let count: Int
    let label: (Int) -> String
    @State private var position = ScrollPosition()
    @State private var scroller = Scroller()
    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .scrollIndicators(count > 60 ? .hidden : .automatic)
            .onScrollGeometryChange(for: Scroller.Place.self) { g in
                .init(offset: g.contentOffset.y + g.contentInsets.top, range: max(1, g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height))
            } action: { _, p in scroller.moved(p) }
            .onScrollPhaseChange { _, p in scroller.phase(p.isScrolling) }
            .overlay(alignment: .trailing) {
                if count > 60 { ScrollHandle(scroller: scroller) { label(Int(($0 * Double(count - 1)).rounded())) } jump: { position.scrollTo(y: $0) } }
            }
    }
}

private struct WallCard: View {
    let spot: WallModel.Spot
    let shape: CardShape
    var body: some View {
        if let i = spot.item { ServerCard(item: i, shape: shape, space: "wall") } else { CardSkeleton(shape: shape) }
    }
}

/// Where the wall is, for the handle alone: the wall isn't drawn again for it.
@Observable
final class Scroller {
    struct Place: Equatable { var offset: CGFloat; var range: CGFloat }
    private(set) var place = Place(offset: 0, range: 1)
    private(set) var isShown = false
    var isHeld = false { didSet { if isHeld != oldValue { phase(isHeld) } } }
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func moved(_ p: Place) { if abs(p.offset - place.offset) > 2 || p.range != place.range { place = p } }

    func phase(_ moves: Bool) {
        hiding?.cancel()
        if moves { if !isShown { withMotion(.quick) { isShown = true } } } else if !isHeld {
            hiding = Task {
                try? await Task.sleep(for: .seconds(2.2))
                if !Task.isCancelled { withMotion(.fade) { isShown = false } }
            }
        }
    }
    var fraction: Double { min(1, max(0, place.offset / max(1, place.range))) }
}

private struct ScrollHandle: View {
    let scroller: Scroller
    let label: (Double) -> String
    let jump: (CGFloat) -> Void
    @State private var said = ""

    var body: some View {
        GeometryReader { g in
            let room = max(1, g.size.height - 56 - 32), y = 16 + room * scroller.fraction
            let text = scroller.isHeld ? label(scroller.fraction) : ""
            HStack(spacing: 12) {
                if scroller.isHeld, !text.isEmpty {
                    Text(verbatim: text).font(.system(.title3, weight: .bold)).monospacedDigit().foregroundStyle(.ink1).contentTransition(.opacity)
                        .padding(.horizontal, 16).frame(minWidth: 52, minHeight: 46).glassEffect(.regular, in: .capsule).blurFade()
                }
                Capsule().fill(.ink2).frame(width: scroller.isHeld ? 8 : 5, height: 44).frame(width: 30, height: 56).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("wall.handle")).onChanged { v in
                        if !scroller.isHeld { Haptics.tap(); withMotion(.quick) { scroller.isHeld = true } }
                        let f = min(1, max(0, (v.location.y - 44) / room))
                        jump(f * scroller.place.range)
                        let now = label(f)
                        if now != said { if !said.isEmpty { Haptics.select() }; said = now }
                    }.onEnded { _ in withMotion(.quick) { scroller.isHeld = false }; said = "" })
                    .accessibilityElement()
                    .accessibilityLabel(L("library.scroller")).accessibilityValue(label(scroller.fraction)).accessibilityIdentifier("wall.handle")
                    .accessibilityAdjustableAction { d in jump(min(1, max(0, scroller.fraction + (d == .increment ? 0.1 : -0.1))) * scroller.place.range) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .offset(y: y)
            .opacity(scroller.isShown ? 1 : 0)
            .allowsHitTesting(scroller.isShown)
        }
        .coordinateSpace(.named("wall.handle"))
        .frame(width: 180)
    }
}
