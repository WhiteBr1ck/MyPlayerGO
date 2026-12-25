import SwiftUI

/// A show made of files: its episodes from every folder it lies in.
@Observable
final class FileShowModel {
    struct Episode: Identifiable, Hashable {
        var item: API.MediaItem
        /// What the file's name says; the match knows better.
        var season: Int, episode: Int
        var id: String { item.serverId + "|" + item.path }
    }

    let item: API.MediaItem
    private(set) var episodes: [Episode] = []
    private(set) var error: String?
    private(set) var hasLoaded = false

    init(_ i: API.MediaItem) {
        item = i
        if let w = LibraryStore.shared.work(i.id) { episodes = Self.known(w) }
    }

    private static func known(_ w: Work) -> [Episode] {
        w.files.map { f in
            let m = LibraryStore.shared.matches[Works.fileKey(f)]
            let own = numbers(f)
            return Episode(item: f, season: m.map { $0.season } ?? own.season, episode: m.map { $0.episode } ?? own.episode)
        }
    }

    /// S01E02 in a name, for what no listing numbered.
    private static func numbers(_ f: API.MediaItem) -> (season: Int, episode: Int) {
        let n = MetaStore.fileName(f.path)
        if let m = n.firstMatch(of: /(?i)s(\d{1,2})[ ._-]?e(\d{1,4})/) { return (Int(m.1) ?? 1, Int(m.2) ?? 0) }
        return (1, 0)
    }

    var folders: [Work.Folder] {
        LibraryStore.shared.work(item.id)?.folders ?? (item.showPath.isEmpty ? [] : [.init(kind: item.shortcutId.isEmpty ? "server" : "shortcut", id: item.shortcutId.isEmpty ? item.serverId : item.shortcutId, path: item.showPath, isSeason: item.showSeason)])
    }

    /// The folders themselves: more than the home's scan reads.
    func load() async {
        var found: [Episode] = [], seen = Set<String>(), failed: String?
        for f in folders {
            do {
                for e in try await Backend.shared.folderEpisodes(f.kind, id: f.id, path: f.path) {
                    let one = Episode(item: e.item, season: e.season, episode: e.episode)
                    if seen.insert(one.id).inserted { found.append(one) }
                }
            } catch is CancellationError { return } catch { failed = error.localizedDescription }
        }
        if let w = LibraryStore.shared.work(item.id) { found += Self.known(w).filter { seen.insert($0.id).inserted } }
        hasLoaded = true
        withMotion(.fade) {
            if !found.isEmpty { if found != episodes { episodes = found } } else if episodes.isEmpty { error = failed ?? L("ms.listEmpty") }
        }
    }

    /// With the matches laid over: seasons in order, specials last.
    func arranged() -> [(season: Int, episodes: [Episode])] {
        let all = episodes.map { e in
            guard let m = MetaStore.shared.slot(for: e.item).meta, m.kind == "tv", m.season + m.episode > 0 else { return e }
            return Episode(item: e.item, season: m.season, episode: m.episode)
        }
        return Dictionary(grouping: all, by: \.season).map { s, l in (s, l.sorted { ($0.episode, $0.item.path) < ($1.episode, $1.item.path) }) }
            .sorted { ($0.0 == 0 ? Int.max : $0.0) < ($1.0 == 0 ? Int.max : $1.0) }
    }
}

struct FileShowScreen: View {
    @State private var show: FileShowModel
    @State private var facts = FileFacts()
    @State private var season = ""
    @State private var match: MatchRequest?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session

    init(_ i: API.MediaItem) { _show = State(initialValue: FileShowModel(i)) }

    /// The show's own data, from the first episode that has it.
    private var meta: (key: String, view: API.MetaView)? {
        var first: (String, API.MetaView)?
        for e in show.episodes {
            guard let m = MetaStore.shared.slot(for: e.item).meta, m.kind == "tv" else { continue }
            if !m.backdropUrl.isEmpty || !m.posterUrl.isEmpty { return (MetaStore.key(e.item), m) }
            if first == nil { first = (MetaStore.key(e.item), m) }
        }
        return first
    }

    var body: some View {
        let found = meta, m = found?.view
        let seasons = show.arranged()
        let all = seasons.flatMap { $0.episodes.map(\.item) }
        let next = model.nextEpisode(all)
        let folder = show.folders.first
        let cover = folder.flatMap { FolderCovers.shared.slot(.init(kind: $0.kind, id: $0.id), $0.path).cover?.posterUrl } ?? ""
        let title = model.settings.showScrapedTitle && m?.title.isEmpty == false ? m!.title : folder?.name ?? show.item.title
        DetailPage(title: title, backdrop: facts.backdrop(of: m), poster: cover.isEmpty || m?.custom == true && m?.posterUrl.isEmpty == false ? m?.posterUrl ?? show.item.posterUrl : cover, logo: m?.logoUrl ?? "", awaitsArt: m == nil && next.isScrapable && MetaStore.shared.isRunning, icon: .tv, refresh: { await show.load() }) { l in
            head(m, seasons.map(\.season), all, next, l)
        } content: { l in
            Story(tagline: m?.tagline ?? "", text: m?.overview ?? "", layout: l)
            if let g = m?.genres, !g.isEmpty { ChipFlow(items: g.map { x in .init(name: x) { router.search(x) } }).padding(.horizontal, l.margin) }
            if let e = show.error { ErrorLine(e).padding(.horizontal, l.margin) }
            episodes(seasons, next, l)
            if let m { PeopleShelf(people: FilePeople.of(m), layout: l) }
            StillsShelf(of: all.first.flatMap { .init(file: $0, MetaStore.shared.slot(for: $0).meta, show: true) })
            FactRows(rows: rows(m), layout: l)
        }
        .task {
            if let folder { FolderCovers.shared.want(.init(kind: folder.kind, id: folder.id), folder.path) }
            await show.load()
        }
        .task(id: next.path) { await FileDetails.shared.load([next], beside: session) }
        .task(id: (found?.key ?? "") + (m?.backdropUrl ?? "")) { if let k = found?.key { await facts.sharpen(k, m) } }
        .sheet(item: $match) { MatchSheet(request: $0) }
    }

    @ViewBuilder private func head(_ m: API.MetaView?, _ seasons: [Int], _ all: [API.MediaItem], _ next: API.MediaItem, _ l: DetailLayout) -> some View {
        let center = l.centered
        let real = seasons.count { $0 > 0 }
        FactsAndScores(isWide: l.isWide) {
            FactLine(facts: [(m?.year ?? 0) > 0 ? String(m!.year) : "", real > 0 ? L("detail.series.seasonsCount", ["count": real]) : "", L("detail.series.episodesCount", ["count": all.count])], certificate: m?.officialRating ?? "", centered: center)
            ScoreLine(scores: Score.all(own: m?.rating ?? 0, from: m.map { MatchSource.name($0.source) } ?? ""), awaits: m == nil && next.isScrapable && MetaStore.shared.isRunning, centered: center)
        }
        FileBadges(file: next, centered: center)
        let p = model.progress(of: next), going = p > 0.02 && p < Continue.done ? p : 0
        let code = MetaStore.shared.dressed(next).episodeLabel
        let length = model.entry(of: next)?.durationSec ?? 0
        ActionRow(fills: !l.isWide) {
            PlayButton(title: code.isEmpty ? L(going > 0 ? "detail.resume" : "common.play") : L(going > 0 ? "detail.series.continueEp" : "detail.series.playEp", ["code": code]),
                       detail: going > 0 && length > 0 ? Clock.left(Int(length * (1 - going))) : "", progress: going, wide: !l.isWide) { session.play(file: next, in: all) }
        } discs: {
            let seen = !all.isEmpty && all.allSatisfy { model.isWatched($0) }
            let id = all.first?.id ?? ""
            let liked = model.isFavorite(id)
            HeartButton(isOn: liked) { model.toggleFavorite(id) }
            RoundButton(.check, L(seen ? "detail.series.markAllUnwatched" : "detail.series.markAllWatched"), isOn: seen) { model.setWatched(all, !seen) }
            DetailMenu {
                MatchMenu(files: all, request: $match)
                Section {
                    if all.first.map(model.canDownload) == true { Button { model.download(all.map(MetaStore.shared.dressed)) } label: { Label(L("common.download"), icon: .download) } }
                    if let r = all.first?.folderRoute { Button { router.push(r) } label: { Label(L("menus.openFolder"), icon: .folderOpen) } }
                }
            }
        }
    }

    @ViewBuilder private func episodes(_ seasons: [(season: Int, episodes: [FileShowModel.Episode])], _ next: API.MediaItem, _ l: DetailLayout) -> some View {
        if !seasons.isEmpty {
            let start = seasons.first { $0.episodes.contains { $0.item.path == next.path } } ?? seasons[0]
            let shown = seasons.first { String($0.season) == season } ?? start
            VStack(alignment: .leading, spacing: 18) {
                if seasons.count > 1 {
                    SeasonBar(seasons: seasons.map { s in .init(id: String(s.season), name: name(s.season), left: s.episodes.count { !model.isWatched($0.item) }) }, selection: Binding { String(shown.season) } set: { season = $0 }, layout: l)
                } else { SectionTitle(name(shown.season)).padding(.horizontal, l.margin) }
                EpisodeList(id: String(shown.season), layout: l, isLoading: false, items: shown.episodes) { e in
                    FileEpisodeRow(episode: e, all: seasons.flatMap { $0.episodes.map(\.item) })
                }
            }
        }
    }

    private func name(_ s: Int) -> String { s > 0 ? L("detail.series.seasonN", ["n": s]) : L("detail.series.specials") }

    private func rows(_ m: API.MetaView?) -> [FactRows.Row] {
        var out: [FactRows.Row] = []
        if let d = m?.directors, !d.isEmpty { out.append(.init(label: L("ms.factDirector"), values: d.prefix(4).map { x in (x, { router.push(.person(server: "", id: "", name: x)) }) })) }
        if let s = m?.studios, !s.isEmpty { out.append(.init(label: L("ms.factStudio"), values: s.prefix(4).map { ($0, nil) })) }
        if let m, !m.originalTitle.isEmpty, m.originalTitle != m.title { out.append(.init(label: L("match.fieldOriginalTitle"), values: [(m.originalTitle, nil)])) }
        if let m, !m.source.isEmpty, !m.isRemoved { out.append(.init(label: L("detail.source"), values: [(MatchSource.name(m.custom ? "custom" : m.source), nil)])) }
        let places = Set(show.folders.compactMap { model.server($0.id)?.displayName })
        if !places.isEmpty { out.append(.init(label: L("detail.location"), values: places.sorted().map { ($0, nil) })) }
        return out
    }
}

private struct FileEpisodeRow: View {
    let episode: FileShowModel.Episode
    let all: [API.MediaItem]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    var body: some View {
        let f = episode.item, m = MetaStore.shared.slot(for: f).meta
        let own = model.settings.showScrapedTitle
        let p = model.progress(of: f), going = p > 0.02 && p < Continue.done ? p : 0
        let h = model.entry(of: f)
        let length = h.map { Int($0.durationSec) } ?? (m?.runtimeMin ?? 0) * 60
        let named = own && m?.episodeTitle.isEmpty == false
        // Without a title of its own the number is the title.
        EpisodeRow(number: named || !own ? episode.episode : 0, title: named ? m!.episodeTitle : episode.episode > 0 && own ? L("detail.episodeN", ["n": episode.episode]) : f.title,
                   image: FilePeople.still(m, f), detail: [Clock.runtime(length), going > 0 && length > 0 ? Clock.left(Int(Double(length) * (1 - going))) : ""],
                   overview: own ? m?.episodeOverview ?? "" : "", progress: going, watched: model.isWatched(f)) { session.play(file: f, in: all) } open: { router.push(.file(f)) } menu: { FileMenu(file: f) }
    }
}
