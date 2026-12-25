import SwiftUI

@Observable
final class ServerSeriesModel {
    private(set) var item: API.MSItem
    private(set) var detail: API.ItemDetail?
    private(set) var seasons: [API.MSItem] = []
    private(set) var episodes: [String: [API.MSItem]] = [:]
    private(set) var next: API.MSItem?
    private(set) var similar: [API.MSItem] = []
    private(set) var features: [Feature] = []
    private(set) var error: String?
    private(set) var isRead = false
    var season = "" { didSet { if season != oldValue, episodes[season] == nil { Task { await loadSeason(season) } } } }
    @ObservationIgnored private static var kept: [String: ServerSeriesModel] = [:]

    init(_ i: API.MSItem) {
        // An episode or season only knows its series by name.
        item = i.type == "Season" ? i.series : i
        season = i.type == "Season" ? i.id : i.seasonId
        guard let k = Self.kept[i.serverId + "|" + item.id] else { return }
        (item, detail, seasons, episodes, next, similar, features) = (k.item, k.detail, k.seasons, k.episodes, k.next, k.similar, k.features)
        isRead = true
        if season.isEmpty { season = k.season }
    }

    func load() async {
        let b = Backend.shared, asked = Date.now, s = item.serverId, id = item.id
        do {
            async let one = b.msItem(s, id: id)
            async let all = b.msSeasons(s, seriesID: id)
            async let nextUp = try? b.msNextUp(s, seriesID: id)
            let (i, list, n) = try await (one, all, nextUp)
            MediaServers.shared.settle([i] + list, asked: asked)
            withMotion(.fade) {
                if i != item { item = i }
                isRead = true
                if list != seasons { seasons = list }
                if (n ?? nil) != next { next = n ?? nil }
                // Where the next episode is, else the first real season.
                if season.isEmpty || !list.contains(where: { $0.id == season }) { season = (list.first { $0.id == MediaServers.shared.going(series: item)?.seasonId } ?? list.first { $0.id == next?.seasonId } ?? list.first { $0.index > 0 } ?? list.first)?.id ?? "" }
            }
            if error != nil { error = nil }
        } catch is CancellationError { return } catch {
            if seasons.isEmpty { withMotion(.fade) { self.error = error.localizedDescription } }
            return
        }
        await loadSeason(season)
        // What goes on is on the server's start page.
        await MediaServers.shared.refresh(s, olderThan: 5)
        if let d = try? await b.mediaServerDetail(s, itemID: id), d != detail { withMotion(.fade) { detail = d } }
        if let e = next?.id ?? episodes[season]?.first?.id, let d = try? await b.mediaServerDetail(s, itemID: e), let src = d.sources.first {
            let f = Feature.of(src.streams, name: src.path)
            if f != features { withMotion(.fade) { features = f } }
        }
        if similar.isEmpty, let x = try? await b.msSimilar(s, id: id) { withMotion(.fade) { similar = x } }
        // The other seasons, so that switching shows them at once.
        for x in seasons.prefix(20) where episodes[x.id] == nil { await loadSeason(x.id) }
        Self.kept[s + "|" + id] = self
    }

    private func loadSeason(_ id: String) async {
        guard !id.isEmpty else { return }
        let asked = Date.now
        guard let e = try? await Backend.shared.msEpisodes(item.serverId, seriesID: item.id, seasonID: id) else { return }
        MediaServers.shared.settle(e, asked: asked)
        if e != episodes[id] { withMotion(.fade) { episodes[id] = e } }
    }
}

/// A series with its seasons and episodes.
struct ServerSeriesScreen: View {
    @State private var series: ServerSeriesModel
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session

    init(_ item: API.MSItem) { _series = State(initialValue: ServerSeriesModel(item)) }

    var body: some View {
        let i = MediaServers.shared.live(series.item), d = series.detail
        DetailPage(title: i.name, backdrop: i.backdropUrl, poster: i.posterUrl, logo: i.logoUrl, isLogoSettled: series.isRead || series.error != nil, awaitsArt: !series.isRead && series.error == nil, icon: .tv, refresh: { await series.load() }) { l in
            head(i, l)
        } content: { l in
            Story(tagline: d?.tagline ?? "", text: i.overview, layout: l)
            if !i.genres.isEmpty { ChipFlow(items: i.genres.map { g in .init(name: g) { router.push(.library(server: i.serverId, item: .list(.genre, server: i.serverId, name: g))) } }).padding(.horizontal, l.margin) }
            if let e = series.error { ErrorLine(e).padding(.horizontal, l.margin) }
            episodes(l)
            PeopleShelf(people: d.map { People.of($0, server: i.serverId) } ?? [], layout: l)
            StillsShelf(of: d.map { .init($0) })
            if !series.similar.isEmpty { Shelf(L("detail.moreLike"), items: series.similar) { ServerCard(item: $0, space: "similar") } }
            if let d { ServerFacts(item: i, detail: d, layout: l) }
        }
        .task { await series.load() }
        .onChange(of: model.history.first?.playedAt) { Task { try? await Task.sleep(for: .seconds(1)); await series.load() } }
        .onChange(of: MediaServers.shared.version) { Task { await series.load() } }
    }

    /// The episode 播放 starts.
    private var target: API.MSItem? {
        if let going = MediaServers.shared.going(series: series.item) { return going }
        let known = series.next.flatMap { n in series.episodes[n.seasonId]?.first { $0.id == n.id } ?? n } ?? series.episodes[series.season]?.first { !$0.played } ?? series.episodes[series.season]?.first
        return known.map(MediaServers.shared.live)
    }

    @ViewBuilder private func head(_ i: API.MSItem, _ l: DetailLayout) -> some View {
        let center = l.centered
        let count = series.seasons.count { $0.index > 0 }
        FactsAndScores(isWide: l.isWide) {
            FactLine(facts: [i.year > 0 ? (i.status == "Continuing" ? L("ms.yearContinuing", ["year": i.year]) : String(i.year)) : "", count > 0 ? L("detail.series.seasonsCount", ["count": count]) : "", i.episodeCount > 0 ? L("detail.series.episodesCount", ["count": i.episodeCount]) : ""],
                     certificate: i.officialRating, centered: center)
            ScoreLine(scores: Score.all(own: i.rating, from: model.server(i.serverId)?.protocol ?? "", critics: series.detail?.criticRating ?? 0), awaits: series.detail == nil && series.error == nil, centered: center)
        }
        if !series.features.isEmpty { Lines(spacing: 6, lineSpacing: 6, centered: center) { ForEach(series.features) { Badge($0) } }.foregroundStyle(.white).transition(.opacity) }
        let t = target
        ActionRow(fills: !l.isWide) {
            PlayButton(title: t.map { L($0.progress > 0 ? "detail.series.continueEp" : "detail.series.playEp", ["code": $0.episodeLabel]) } ?? L("common.play"),
                       detail: t.map { $0.progress > 0 ? Clock.left($0.runtimeSec - $0.positionSec) : "" } ?? "", progress: t?.progress ?? 0, wide: !l.isWide) { session.play(t ?? i) }
        } discs: {
            HeartButton(isOn: i.favorite) { MediaServers.shared.setFavorite(i, !i.favorite) }
            RoundButton(.check, L(i.played ? "ms.markUnplayed" : "ms.markPlayed"), isOn: i.played) { MediaServers.shared.setPlayed(i, !i.played) }
            DetailMenu {
                let open = (series.episodes[series.season] ?? []).map(MediaServers.shared.live)
                if !open.isEmpty {
                    Button { model.download(open.compactMap(\.playItem)) } label: { Label(L("downloads.downloadSeason"), icon: .download) }
                    let left = open.filter { !$0.played }
                    if !left.isEmpty, left.count < open.count { Button { model.download(left.compactMap(\.playItem)) } label: { Label(L("downloads.downloadUnwatched", ["count": left.count]), icon: .download) } }
                }
                Button { UIPasteboard.general.string = i.name; Toast.show(L("common.copied"), icon: .check) } label: { Label(L("detail.copyName"), icon: .copy) }
                ForEach(series.detail?.externalLinks ?? [], id: \.self) { x in if let u = URL(string: x.url) { Link(destination: u) { Label(x.name, icon: .externalLink) } } }
            }
        }
    }

    @ViewBuilder private func episodes(_ l: DetailLayout) -> some View {
        if !series.seasons.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                if series.seasons.count > 1 {
                    SeasonBar(seasons: series.seasons.map { s in .init(id: s.id, name: s.seasonTitle, left: series.episodes[s.id].map { $0.count { !MediaServers.shared.live($0).played } } ?? s.unplayedCount) }, selection: $series.season, layout: l)
                } else { SectionTitle(series.seasons[0].seasonTitle).padding(.horizontal, l.margin) }
                EpisodeList(id: series.season, layout: l, isLoading: series.episodes[series.season] == nil, items: series.episodes[series.season] ?? []) { raw in
                    let e = MediaServers.shared.live(raw)
                    EpisodeRow(number: e.index, title: e.name, image: e.wideImage, detail: [Clock.runtime(e.runtimeSec), e.progress > 0 ? Clock.left(e.runtimeSec - e.positionSec) : e.premiereDate], overview: e.overview, progress: e.progress, watched: e.played) {
                        session.play(e)
                    } open: { router.push(.item(e)) } menu: { ServerMenu(item: e) }
                }
            }
        }
    }
}

/// The episodes of the chosen season; they cross-fade as the season changes
/// and the page keeps its height until the new ones are there.
struct EpisodeList<Item: Identifiable, Row: View>: View {
    let id: String
    let layout: DetailLayout
    let isLoading: Bool
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row
    var body: some View {
        ZStack(alignment: .top) {
            if isLoading { EpisodeSkeleton().padding(.horizontal, layout.margin).transition(.opacity) } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32, alignment: .top), count: layout.width > 900 ? 2 : 1), alignment: .leading, spacing: 20) {
                    ForEach(items) { row($0) }
                }
                .padding(.horizontal, layout.margin)
                .id(id)
                .transition(.opacity)
            }
        }
        .motion(.layout, value: id)
    }
}

private struct EpisodeSkeleton: View {
    @State private var isSlow = false
    var body: some View {
        VStack(spacing: 20) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(alignment: .top, spacing: 14) {
                    Bone(width: 148, height: 83, radius: 10)
                    VStack(alignment: .leading, spacing: 9) { Bone(width: 150, height: 13); Bone(width: 80, height: 10); Bone(height: 10) }
                }
            }
        }
        .opacity(isSlow ? 1 : 0)
        .task { try? await Task.sleep(for: .milliseconds(250)); withMotion(.fade) { isSlow = true } }
    }
}

/// The page of anything a media server has.
struct ServerItemScreen: View {
    let item: API.MSItem
    var body: some View {
        switch item.type {
        case "Series", "Season": ServerSeriesScreen(item)
        case "BoxSet": CollectionScreen(item)
        case "MusicAlbum", "Playlist": AlbumScreen(item)
        case "MusicArtist": ArtistScreen(item)
        case "CollectionFolder", "Folder", "UserView": ServerWallScreen(item)
        default: ServerFilmScreen(item)
        }
    }
}

/// The films of a collection, in the order they came out.
struct CollectionScreen: View {
    let item: API.MSItem
    @State private var full: API.MSItem?
    @State private var films: [API.MSItem] = []
    @State private var error: String?
    @Environment(PlayerSession.self) private var session
    @Environment(Router.self) private var router

    init(_ i: API.MSItem) { item = i }

    var body: some View {
        let i = MediaServers.shared.live(full ?? item)
        let shown = films.map(MediaServers.shared.live)
        // A collection rarely has a wide picture of its own: its first film's does.
        DetailPage(title: i.name, backdrop: i.backdropUrl.isEmpty ? films.first { !$0.backdropUrl.isEmpty }?.backdropUrl ?? "" : i.backdropUrl, poster: i.posterUrl, logo: i.logoUrl, icon: .layers, refresh: { await load() }) { l in
            FactLine(facts: [films.isEmpty ? "" : L("ms.libItems", ["count": films.count]), years(films)], centered: l.centered)
            ActionRow(fills: !l.isWide) {
                if let first = shown.first(where: { !$0.played }) ?? shown.first {
                    PlayButton(title: L(first.progress > 0 ? "detail.resume" : "common.play"), detail: first.name, progress: first.progress, wide: !l.isWide) { session.play(first) }
                }
            } discs: { HeartButton(isOn: i.favorite) { MediaServers.shared.setFavorite(i, !i.favorite) } }
        } content: { l in
            Story(tagline: "", text: i.overview, layout: l)
            if let error { ErrorLine(error).padding(.horizontal, l.margin) }
            PosterGrid(items: films) { ServerCard(item: $0, space: "set") }
        }
        .task { await load() }
    }

    private func years(_ l: [API.MSItem]) -> String {
        let y = l.map(\.year).filter { $0 > 0 }
        guard let a = y.min(), let b = y.max() else { return "" }
        return a == b ? String(a) : "\(a) – \(b)"
    }

    private func load() async {
        var q = API.MSQuery()
        (q.parentId, q.sortBy, q.limit) = (item.id, "premiere", 200)
        do {
            async let one = Backend.shared.msItem(item.serverId, id: item.id)
            let page = try await MediaServers.shared.items(item.serverId, q).items
            let i = try? await one
            withMotion(.fade) { if films != page { films = page }; if let i, i != full { full = i } }
        } catch is CancellationError {} catch { if films.isEmpty { self.error = error.localizedDescription } }
    }
}
