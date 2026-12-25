import SwiftUI

/// What is known of an item's page; what was seen before shows at once.
@Observable
final class ServerFilmModel {
    private(set) var item: API.MSItem
    private(set) var detail: API.ItemDetail?
    /// Other items of the server that are this film too, with their files.
    private(set) var twins: [(item: API.MSItem, sources: [API.MSSource])] = []
    private(set) var similar: [API.MSItem] = []
    private(set) var siblings: [API.MSItem] = []
    private(set) var collection: API.MSItem?
    private(set) var collected: [API.MSItem] = []
    private(set) var error: String?
    /// The item itself was read, not only what a card or the history knows of it.
    private(set) var isRead = false
    @ObservationIgnored private static var kept: [String: (item: API.MSItem, detail: API.ItemDetail)] = [:]

    init(_ i: API.MSItem) {
        item = i
        if let k = Self.kept[i.serverId + "|" + i.id] { item = k.item; detail = k.detail; isRead = true }
    }

    fileprivate func take(siblings s: [API.MSItem]) { siblings = s }

    fileprivate func take(_ t: [(item: API.MSItem, sources: [API.MSSource])]) {
        if t.map(\.item) != twins.map(\.item) || t.map(\.sources) != twins.map(\.sources) { withMotion(.layout) { twins = t } }
    }

    func load() async {
        let b = Backend.shared, asked = Date.now
        do {
            async let one = b.msItem(item.serverId, id: item.id)
            async let more = b.mediaServerDetail(item.serverId, itemID: item.id)
            let i = try await one
            MediaServers.shared.settle([i], asked: asked)
            withMotion(.fade) { if i != item { item = i }; isRead = true }
            let d = try await more
            if d != detail { withMotion(.fade) { detail = d } }
            Self.kept[i.serverId + "|" + i.id] = (i, d)
            if error != nil { error = nil }
        } catch is CancellationError {} catch { if detail == nil { withMotion(.fade) { self.error = error.localizedDescription } } }
        if !isRead { isRead = true }
        if item.isEpisode {
            if let e = try? await b.msEpisodes(item.serverId, seriesID: item.seriesId, seasonID: item.seasonId), e != siblings { withMotion(.fade) { siblings = e } }
        } else {
            await loadTwins()
            if let s = try? await b.msSimilar(item.serverId, id: item.id) { let one = MediaServers.shared.merged(s); if one != similar { withMotion(.fade) { similar = one } } }
            if let c = await Collections.shared.of(item) { withMotion(.fade) { collection = c.set; collected = c.items } }
        }
    }
}

extension ServerFilmModel {
    /// Asks the server for the film by its name: a version may not have been
    /// on any list yet.
    fileprivate func loadTwins() async {
        guard let k = item.twinKey else { return }
        var q = API.MSQuery()
        (q.search, q.types, q.recursive, q.limit) = (item.name, ["Movie"], true, 20)
        guard let found = try? await MediaServers.shared.items(item.serverId, q).items.filter({ $0.twinKey == k && $0.id != item.id }) else { return }
        var out: [(item: API.MSItem, sources: [API.MSSource])] = []
        for t in found { if let d = try? await Backend.shared.mediaServerDetail(t.serverId, itemID: t.id) { out.append((t, d.sources)) } }
        take(out)
    }
}

/// Which collection a film is in: servers only tell it the other way round.
final class Collections {
    static let shared = Collections()
    private var sets: [String: Task<[(set: API.MSItem, items: [API.MSItem])], Never>] = [:]

    func of(_ item: API.MSItem) async -> (set: API.MSItem, items: [API.MSItem])? {
        guard item.type == "Movie" else { return nil }
        let server = item.serverId
        let task = sets[server] ?? Task(priority: .utility) {
            var q = API.MSQuery()
            (q.types, q.recursive, q.limit, q.sortBy) = (["BoxSet"], true, 60, "name")
            guard let all = try? await Backend.shared.msItems(server, q: q).items, !all.isEmpty else { return [] }
            return await withTaskGroup(of: (Int, [API.MSItem]).self) { g in
                var found: [Int: [API.MSItem]] = [:], next = 0
                func add() {
                    guard next < all.count else { return }
                    let n = next, id = all[n].id
                    next += 1
                    g.addTask {
                        var q = API.MSQuery()
                        (q.parentId, q.sortBy, q.limit) = (id, "premiere", 60)
                        return (n, (try? await Backend.shared.msItems(server, q: q).items) ?? [])
                    }
                }
                for _ in 0..<4 { add() }
                while let (n, items) = await g.next() { found[n] = items; add() }
                return all.indices.compactMap { n in found[n].map { (all[n], $0) } }
            }
        }
        sets[server] = task
        return await task.value.first { $0.items.contains { $0.id == item.id } }
    }
}

/// A film, a video or an episode of a media server.
struct ServerFilmScreen: View {
    @State private var film: ServerFilmModel
    @State private var tracks = TrackChoice()
    @State private var version: String
    /// The episode the page is asked for: another one than it began with, later.
    private let wanted: API.MSItem
    @State private var way = 1
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session

    init(_ item: API.MSItem) {
        _film = State(initialValue: ServerFilmModel(item))
        _version = State(initialValue: Self.kept(item))
        wanted = item
    }

    private static func key(_ i: API.MSItem) -> String { "version.\(i.serverId).\(i.id)" }
    private static func kept(_ i: API.MSItem) -> String { UserDefaults.standard.string(forKey: key(i)) ?? "" }

    /// The season's row stays as it is, only its mark moves on.
    private func exchange() {
        guard wanted.id != film.item.id else { return }
        let old = film.item
        way = (wanted.parentIndex, wanted.index) < (old.parentIndex, old.index) ? -1 : 1
        let new = ServerFilmModel(wanted)
        if wanted.seasonId == old.seasonId { new.take(siblings: film.siblings) }
        withAnimation(Motion.isReduced ? .easeOut(duration: 0.18) : .smooth(duration: 0.42)) { film = new; tracks = TrackChoice(); version = Self.kept(wanted) }
    }

    private var sources: [API.MSSource] {
        let all = (film.detail?.sources ?? []) + film.twins.flatMap(\.sources), near = all.filter { !$0.isOutOfReach }
        return near.isEmpty ? all : near
    }
    /// The item a version belongs to.
    private func owner(_ s: API.MSSource?) -> API.MSItem { film.twins.first { t in t.sources.contains { $0.id == s?.id } }?.item ?? film.item }
    /// The one picked, else the server's first; a disc only when there is no file.
    private var source: API.MSSource? { sources.first { $0.id == version } ?? (sources.first?.isDisc == true ? sources.first { !$0.isDisc } : nil) ?? sources.first }

    /// The film as its card has it, but as far as the version chosen here was
    /// seen: that the other one was finished doesn't hide its place.
    private var shown: API.MSItem {
        var i = MediaServers.shared.live(film.item)
        guard film.twins.count > 0 else { return i }
        let own = owner(source)
        if own.progress > 0 { (i.positionSec, i.runtimeSec, i.played) = (own.positionSec, own.runtimeSec, false) }
        return i
    }

    var body: some View {
        let i = shown, d = film.detail
        DetailPage(title: i.isEpisode && !i.seriesName.isEmpty ? i.seriesName : i.name, backdrop: i.backdropUrl.isEmpty ? (i.isEpisode ? i.thumbUrl : "") : i.backdropUrl, poster: i.posterUrl, logo: i.logoUrl, isLogoSettled: film.isRead, awaitsArt: !film.isRead, icon: i.icon,
                   subject: i.id, refresh: { await film.load() }) { l in
            Exchange(id: i.id, way: way, alignment: l.centered ? .top : .topLeading) { head(i, d, l) }
        } content: { l in
            Exchange(id: i.id, way: way, alignment: .topLeading, spacing: 32) { Story(tagline: d?.tagline ?? "", text: i.overview.isEmpty ? d?.overview ?? "" : i.overview, layout: l) }
            let genres = d?.genres.isEmpty == false ? d!.genres : i.genres
            if !genres.isEmpty { ChipFlow(items: genres.map { g in .init(name: g) { router.push(.library(server: i.serverId, item: .list(.genre, server: i.serverId, name: g))) } }).padding(.horizontal, l.margin) }
            if i.isEpisode, film.siblings.count > 1 {
                SeasonShelf(title: i.seasonName.isEmpty ? L("ms.thisSeason") : i.seasonName, episodes: film.siblings, current: i.id)
            }
            if let error = film.error { ErrorLine(error).padding(.horizontal, l.margin) }
            PeopleShelf(people: d.map { People.of($0, server: i.serverId) } ?? [], layout: l)
            StillsShelf(of: d.map { .init($0) })
            if let c = film.collection { Shelf(c.name, items: film.collected.filter { $0.id != i.id }, more: { router.push(.item(c)) }) { ServerCard(item: $0, space: "collection") } }
            if !film.similar.isEmpty { Shelf(L("detail.moreLike"), items: film.similar) { ServerCard(item: $0, space: "similar") } }
            if let d { ServerFacts(item: i, detail: d, layout: l) }
            if let source { MediaInfoSection(source: source, layout: l, target: .item(owner(source), version: source.id)) }
        }
        .task(id: film.item.id) { await film.load() }
        .onChange(of: wanted.id) { exchange() }
        .onChange(of: model.history.first?.playedAt) { Task { try? await Task.sleep(for: .seconds(1)); await film.load() } }
        .onChange(of: version) { _, v in tracks = TrackChoice(); if !v.isEmpty { UserDefaults.standard.set(v, forKey: Self.key(film.item)) } }
    }

    @ViewBuilder private func head(_ i: API.MSItem, _ d: API.ItemDetail?, _ l: DetailLayout) -> some View {
        let center = l.centered
        if i.isEpisode {
            VStack(alignment: center ? .center : .leading, spacing: 3) {
                Text(verbatim: i.name).font(.system(.title3, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(center ? .center : .leading)
                Text(verbatim: L("detail.seasonEpisode", ["season": i.parentIndex, "episode": i.index])).font(.system(.subheadline, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
        }
        FactsAndScores(isWide: l.isWide) {
            FactLine(facts: [i.isEpisode ? i.premiereDate : i.year > 0 ? String(i.year) : "", !l.isWide && i.progress > 0 ? Clock.left(i.runtimeSec - i.positionSec) : Clock.runtime(i.runtimeSec)], certificate: i.officialRating, centered: center)
            ScoreLine(scores: Score.all(own: i.rating, from: model.server(i.serverId)?.protocol ?? "", critics: d?.criticRating ?? 0), awaits: awaits, centered: center)
        }
        let f = source.map { Feature.of($0.streams, name: $0.name + " " + $0.path) } ?? []
        SpecRow(hasBadges: !f.isEmpty, hasChoices: hasChoices, isWide: l.isWide) {
            if !f.isEmpty { Lines(spacing: 6, lineSpacing: 6) { ForEach(f) { Badge($0) } }.foregroundStyle(.white).transition(.opacity) }
        } choices: { choices }
        ActionRow(fills: !l.isWide) {
            PlayButton(title: L(i.progress > 0 ? "detail.resume" : "common.play"), detail: i.progress > 0 ? Clock.left(i.runtimeSec - i.positionSec) : "", progress: i.progress, wide: !l.isWide) { play(i) }
        } discs: {
            HeartButton(isOn: i.favorite) { MediaServers.shared.setFavorite(i, !i.favorite) }
            RoundButton(.check, L(i.played ? "ms.markUnplayed" : "ms.markPlayed"), isOn: i.played) { MediaServers.shared.setPlayed(i, !i.played) }.accessibilityIdentifier("detail.watched")
            if let m = owner(source).playItem { DownloadDisc(item: m) }
            DetailMenu {
                if i.progress > 0 { Button { play(i, fromStart: true) } label: { Label(L("detail.fromStart"), icon: .rotateCcw) } }
                if i.isEpisode { Button { router.push(.item(i.series)) } label: { Label(L("detail.goToSeries"), icon: .tv) } }
                if let m = owner(source).playItem { Button { Task { await Tickets.shared.offer(TicketSource.of(m)) } } label: { Label(L("ticket.make"), icon: .ticket) } }
                InfoButton(.item(owner(source), version: source?.id ?? ""))
                Button { UIPasteboard.general.string = i.isEpisode ? i.cardTitle : i.name; Toast.show(L("common.copied"), icon: .check) } label: { Label(L("detail.copyName"), icon: .copy) }
                ForEach(d?.externalLinks ?? [], id: \.self) { link in
                    if let u = URL(string: link.url) { Link(destination: u) { Label(link.name, icon: .externalLink) } }
                }
            }
        }
        if let m = owner(source).playItem { DownloadNote(item: m) }
    }

    private func play(_ i: API.MSItem, fromStart: Bool = false) {
        // The server's own first one, and no other to choose: as it says.
        guard sources.count > 1 || source?.id != film.detail?.sources.first?.id else { session.play(i, fromStart: fromStart, tracks: tracks); return }
        var one = owner(source)
        // Going on, whichever version it was seen in.
        if one.positionSec == 0 { (one.positionSec, one.played) = (min(i.positionSec, max(0, one.runtimeSec - 60)), i.played) }
        session.play(one, source: source, fromStart: fromStart, tracks: tracks)
    }

    private var audio: [API.MSStream] { source?.streams.filter { $0.type == "Audio" } ?? [] }
    private var subs: [API.MSStream] { source?.streams.filter { $0.type == "Subtitle" && !$0.isExternal } ?? [] }
    /// Files beside the film on the server; VobSub is two of them, which it doesn't hand out.
    private var beside: [(offset: Int, element: API.MSStream)] {
        guard model.settings.autoLoadExternalSub else { return [] }
        return (source?.streams.filter { $0.type == "Subtitle" && $0.isExternal } ?? []).enumerated().filter { !["dvdsub", "vobsub", "dvd_subtitle"].contains($0.element.codec.lowercased()) }
    }
    private var hasChoices: Bool { sources.count > 1 || audio.count > 1 || !subs.isEmpty || !beside.isEmpty }

    /// Versions, audio, subtitles; each only when there is a choice.
    @ViewBuilder private var choices: some View {
        let audio = audio, subs = subs, beside = beside
        let names = MediaNames.distinct(sources.map(Self.name), sources.map { s in [s.isDisc ? (s.path.lowercased().hasSuffix(".iso") ? "ISO" : "BDMV") : s.container.uppercased(), s.size > 0 ? Bytes.text(s.size) : ""] })
        if sources.count > 1, let source {
            ChoiceIcon(icon: .layers, label: L("detail.version"), value: names[sources.firstIndex { $0.id == source.id } ?? 0], isSet: !version.isEmpty && source.id == version) {
                ForEach(Array(zip(names, sources)), id: \.1.id) { n, s in MenuOption(n, s.size > 0 && !n.hasSuffix(Bytes.text(s.size)) ? Bytes.text(s.size) : MetaStore.fileName(s.path), isOn: s.id == source.id) { withMotion(.quick) { version = s.id } } }
            }
            .accessibilityIdentifier("detail.version")
        }
        if audio.count > 1 {
            ChoiceIcon(icon: .audioLines, label: L("detail.audio"), value: tracks.audio.map { MediaNames.track(audio[$0]) } ?? L("detail.auto"), isSet: tracks.audio != nil) {
                MenuOption(L("detail.auto"), isOn: tracks.audio == nil) { tracks.audio = nil }
                ForEach(Array(audio.enumerated()), id: \.offset) { n, s in MenuOption(MediaNames.track(s), MediaNames.trackDetail(s), isOn: tracks.audio == n) { tracks.audio = n } }
            }
            .accessibilityIdentifier("detail.audio")
        }
        if !subs.isEmpty || !beside.isEmpty {
            ChoiceIcon(icon: .subtitles, label: L("detail.subtitles"), value: subtitleName(subs), isSet: tracks.subtitle != .automatic) {
                MenuOption(L("detail.auto"), isOn: tracks.subtitle == .automatic) { tracks.subtitle = .automatic }
                MenuOption(L("detail.noSubtitles"), isOn: tracks.subtitle == .off) { tracks.subtitle = .off }
                ForEach(Array(subs.enumerated()), id: \.offset) { n, s in MenuOption(MediaNames.track(s), MediaNames.trackDetail(s), isOn: tracks.subtitle == .track(n)) { tracks.subtitle = .track(n) } }
                ForEach(beside, id: \.offset) { n, s in MenuOption(MediaNames.track(s), MediaNames.trackDetail(s), isOn: tracks.subtitle == .beside(n)) { tracks.subtitle = .beside(n) } }
            }
            .accessibilityIdentifier("detail.subtitles")
        }
    }

    /// The details are on their way: their place is kept, so that nothing moves as they come.
    private var awaits: Bool { film.detail == nil && film.error == nil }

    private func subtitleName(_ subs: [API.MSStream]) -> String {
        switch tracks.subtitle { case .automatic: L("detail.auto"); case .off: L("detail.subtitlesOff"); case .track(let n): MediaNames.track(subs[n])
        case .beside(let n): source.map { $0.streams.filter { $0.type == "Subtitle" && $0.isExternal } }.flatMap { $0.indices.contains(n) ? MediaNames.track($0[n]) : nil } ?? L("detail.subtitles") }
    }

    /// 4K Dolby Vision, 1080p: what tells versions apart, then their own name.
    static func name(_ s: API.MSSource) -> String {
        let v = s.streams.first { $0.type == "Video" }
        let parts = [v.flatMap { Feature.resolution($0.width, $0.height)?.label } ?? "", v.flatMap { Feature.range($0.videoRangeType.isEmpty ? $0.videoRange : $0.videoRangeType, dolbyVision: $0.dvProfile) }.map { $0.kind == .dolbyVision ? "Dolby Vision" : $0.label } ?? "", s.isDisc ? L("common.disc") : ""].filter { !$0.isEmpty }
        return parts.isEmpty ? (s.name.isEmpty ? L("detail.version") : s.name) : parts.joined(separator: " ")
    }
}

enum People {
    static func of(_ d: API.ItemDetail, server: String) -> [PersonTile] {
        d.people.enumerated().map { n, p in
            let role = p.role.isEmpty || p.role == p.type ? L("detail.role" + p.type, or: "") : p.role
            return PersonTile(id: "\(n)/\(p.id)", name: p.name, role: role, image: p.imageUrl, route: p.id.isEmpty ? nil : .person(server: server, id: p.id, name: p.name))
        }
    }
}

/// The text of `key`, or `other` when there is none.
func L(_ key: String, or other: String) -> String { StringTable.shared.entries[key] == nil ? other : L(key) }

/// Director, studio, dates, tags: every name leads to its list.
struct ServerFacts: View {
    let item: API.MSItem
    let detail: API.ItemDetail
    let layout: DetailLayout
    @Environment(Router.self) private var router

    var body: some View { FactRows(rows: rows, layout: layout) }

    private var rows: [FactRows.Row] {
        let s = item.serverId
        var out: [FactRows.Row] = []
        func crew(_ type: String, _ label: String) {
            let p = detail.people.filter { $0.type == type }.prefix(4)
            if !p.isEmpty { out.append(.init(label: L(label), values: p.map { x in (x.name, x.id.isEmpty ? nil : { router.push(.person(server: s, id: x.id, name: x.name)) }) })) }
        }
        crew("Director", "ms.factDirector"); crew("Writer", "ms.factWriter")
        if !detail.studioLinks.isEmpty { out.append(.init(label: L("ms.factStudio"), values: detail.studioLinks.prefix(4).map { x in (x.name, { router.push(.library(server: s, item: .list(.studio, server: s, id: x.id, name: x.name))) }) })) }
        let first = detail.premiereDate.isEmpty ? item.premiereDate : detail.premiereDate
        if !first.isEmpty {
            let label = item.type == "Series" ? "ms.factPremiere" : item.isEpisode ? "ms.factAired" : "ms.factRelease"
            let text = item.type == "Series" && !detail.endDate.isEmpty ? L("ms.dateRange", ["start": first, "end": detail.endDate]) : first
            out.append(.init(label: L(label), values: [(text, item.year > 0 && !item.isEpisode ? { router.push(.library(server: s, item: .list(.year, server: s, name: String(item.year)))) } : nil)]))
        }
        if item.type == "Series", !item.status.isEmpty { out.append(.init(label: L("ms.factStatus"), values: [(L("ms.status" + item.status, or: item.status), nil)])) }
        if !item.originalTitle.isEmpty, item.originalTitle != item.name { out.append(.init(label: L("match.fieldOriginalTitle"), values: [(item.originalTitle, nil)])) }
        if !detail.dateAdded.isEmpty { out.append(.init(label: L("ms.factDateAdded"), values: [(detail.dateAdded, nil)])) }
        if !detail.tags.isEmpty { out.append(.init(label: L("ms.factTags"), values: detail.tags.prefix(8).map { t in (t, { router.push(.library(server: s, item: .list(.tag, server: s, name: t))) }) })) }
        return out
    }
}

/// The other episodes of a season, at the one whose page it is.
struct SeasonShelf: View {
    let title: String
    let episodes: [API.MSItem]
    let current: String
    var body: some View {
        ScrollViewReader { r in
            Shelf(title, .thumb, items: episodes) { e in
                ServerCard(item: e, shape: .thumb, space: "season", amongEpisodes: true).opacity(e.id == current ? 0.5 : 1)
            }
            .onAppear { r.scrollTo(current, anchor: .center) }
        }
    }
}
