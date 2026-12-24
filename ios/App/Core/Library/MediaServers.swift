import Foundation
import Observation
import SwiftUI

/// Jellyfin, Emby and Plex: their homes, kept for the next start, and what
/// the user changed of an item (watched, favourite), at once on every card.
@Observable
final class MediaServers {
    static let shared = MediaServers()

    /// One server's home.
    @Observable
    final class Home {
        fileprivate(set) var value: API.MSHome?
        fileprivate(set) var error: String?
        fileprivate(set) var isLoading = false
        @ObservationIgnored fileprivate var read = Date.distantPast
        /// The rows further down and the sizes: when they were asked for, the
        /// newest such asking, and the libraries it is still to bring.
        @ObservationIgnored fileprivate var restRead = Date.distantPast
        @ObservationIgnored fileprivate var turn = 0
        @ObservationIgnored fileprivate var coming: Set<String> = []
    }

    /// What changed of an item since it was fetched; cards observe theirs alone.
    @Observable
    final class Change {
        fileprivate(set) var played: Bool?
        fileprivate(set) var favorite: Bool?
        @ObservationIgnored fileprivate var at = Date.distantPast
    }

    @ObservationIgnored private var homes: [String: Home] = [:]
    @ObservationIgnored private var changes: [String: Change] = [:]
    /// Grows with every change: lists that depend on the marks look again.
    private(set) var version = 0
    @ObservationIgnored private let backend = Backend.shared

    private static func key(_ i: API.MSItem) -> String { i.serverId + "|" + i.id }

    // MARK: Homes

    func home(_ server: String) -> Home {
        if let h = homes[server] { return h }
        let h = Home()
        h.value = Self.restore(server)
        if let v = h.value { note(v.latest.flatMap(\.items) + v.favorites + v.featured + v.resume) }
        homes[server] = h
        return h
    }

    /// Asks again when what is there is older than `age` seconds. The page comes
    /// in parts: its top first; the newest of the other libraries and what each
    /// holds follow, unless they came within some minutes (`all`: anyway).
    func refresh(_ server: String, olderThan age: Double = 0, all: Bool = false) async {
        let h = home(server)
        guard !h.isLoading, h.read.timeIntervalSinceNow < -age else { return }
        h.isLoading = true
        let asked = Date.now
        do {
            var v = try await backend.msHome(server)
            // The suggestions are drawn anew each time: they stay for the day.
            if let old = h.value, !old.featured.isEmpty, Calendar.current.isDateInToday(Self.day(server)) {
                let ids = Set(v.views.map(\.id)), was = Set(old.views.map(\.id))
                if ids == was { v.featured = old.featured }
            } else { UserDefaults.standard.set(Date.now, forKey: "home.day." + server) }
            settle(v.resume + v.nextUp + v.favorites + v.latest.flatMap(\.items), asked: asked)
            v.favorites = merged(v.favorites); v.featured = merged(v.featured); note(v.resume)
            for n in v.latest.indices { v.latest[n].items = merged(v.latest[n].items) }
            show(h, Self.over(v, h.value))
            h.read = asked
            h.error = nil
            if all || h.restRead.timeIntervalSinceNow < -300 { fill(server, h, v) }
        } catch is CancellationError {} catch { h.error = error.localizedDescription.withoutTrace }
        h.isLoading = false
    }

    private func show(_ h: Home, _ v: API.MSHome) {
        guard h.value != v else { return }
        withMotion(.layout) { h.value = v }
        Self.keep(v)
    }

    /// The top of a page, with what is known of the parts to come.
    private static func over(_ top: API.MSHome, _ old: API.MSHome?) -> API.MSHome {
        guard let old else { return top }
        var v = top
        if v.needCounts {
            let was = Dictionary(old.views.map { ($0.id, $0) }) { a, _ in a }
            for n in v.views.indices { if let o = was[v.views[n].id] { (v.views[n].itemCount, v.views[n].episodeCount) = (o.itemCount, o.episodeCount) } }
        }
        v.latest = ordered(v, v.latest + old.latest.filter { v.pending.contains($0.view.id) })
        return v
    }

    /// Rows in the order of the libraries, without empty ones.
    private static func ordered(_ h: API.MSHome, _ rows: [API.MSShelf]) -> [API.MSShelf] {
        let by = Dictionary(rows.map { ($0.view.id, $0) }) { _, b in b }
        return h.views.compactMap { by[$0.id] }.filter { !$0.items.isEmpty }
    }

    /// Brings the rest, by itself: a page that goes doesn't end it.
    private func fill(_ server: String, _ h: Home, _ top: API.MSHome) {
        guard !top.pending.isEmpty || top.needCounts else { return }
        h.turn += 1
        let turn = h.turn, asked = Date.now
        h.restRead = asked
        h.coming = Set(top.pending)
        Task {
            defer { if h.turn == turn { h.coming = [] } }
            do {
                if !top.pending.isEmpty {
                    let lists = try await backend.msLatest(server, ids: top.pending)
                    guard h.turn == turn, var v = h.value else { return }
                    settle(lists.flatMap { $0 }, asked: asked)
                    let rows = zip(top.pending, lists).compactMap { id, items -> API.MSShelf? in
                        guard let view = v.views.first(where: { $0.id == id }) else { return nil }
                        var s = API.MSShelf()
                        (s.view, s.items) = (view, merged(items))
                        return s
                    }
                    v.latest = Self.ordered(v, v.latest + rows)
                    show(h, v)
                }
                if top.needCounts {
                    let counts = try await backend.msViewCounts(server, views: top.views.map { var c = API.MSViewCount(); (c.id, c.type) = ($0.id, $0.collectionType); return c })
                    guard h.turn == turn, var v = h.value else { return }
                    let by = Dictionary(counts.filter(\.ok).map { ($0.id, $0) }) { a, _ in a }
                    for n in v.views.indices { if let c = by[v.views[n].id] { (v.views[n].itemCount, v.views[n].episodeCount) = (c.items, c.episodes) } }
                    show(h, v)
                }
            } catch { if h.turn == turn { h.restRead = .distantPast } }
        }
    }

    /// After something was played: only the rows that change with it.
    func refreshContinue(_ server: String) async {
        let h = home(server)
        guard h.value != nil else { return await refresh(server) }
        let asked = Date.now
        guard let c = try? await backend.msContinue(server), var v = h.value else { return }
        settle(c.resume + c.nextUp, asked: asked)
        note(c.resume)
        (v.resume, v.nextUp) = (c.resume, c.nextUp)
        show(h, v)
    }

    private static func day(_ server: String) -> Date { UserDefaults.standard.object(forKey: "home.day." + server) as? Date ?? .distantPast }

    // MARK: Kept for the next start

    private struct Kept: Codable { var gateway: String; var home: API.MSHome }

    private static func file(_ server: String) -> URL? {
        let d = URL.cachesDirectory.appending(path: "library", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appending(path: "home-" + server.filter { $0.isLetter || $0.isNumber || $0 == "-" } + ".json")
    }

    private static func keep(_ h: API.MSHome) {
        let k = Kept(gateway: AppModel.shared.gatewayBase, home: h)
        Task.detached(priority: .utility) {
            if let d = try? JSONEncoder().encode(k), let f = await file(h.serverId) { try? d.write(to: f, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        }
    }

    private static func restore(_ server: String) -> API.MSHome? {
        guard let f = file(server), let d = try? Data(contentsOf: f), let k = try? JSONDecoder().decode(Kept.self, from: d) else { return nil }
        // The gateway has another port in every run.
        let now = AppModel.shared.gatewayBase
        guard k.gateway != now, !k.gateway.isEmpty else { return k.home }
        let old = k.gateway.replacingOccurrences(of: "/", with: "\\/"), new = now.replacingOccurrences(of: "/", with: "\\/")
        let text = String(decoding: d, as: UTF8.self).replacingOccurrences(of: old, with: new).replacingOccurrences(of: k.gateway, with: now)
        return try? JSONDecoder().decode(Kept.self, from: Data(text.utf8)).home
    }

    // MARK: Marks

    private func change(_ i: API.MSItem) -> Change {
        let k = Self.key(i)
        if let c = changes[k] { return c }
        let c = Change()
        changes[k] = c
        return c
    }

    // MARK: Versions the server lists apart

    /// One film in two folders is two items there. Here it is one, the others
    /// are versions of it.
    @ObservationIgnored private var twins: [String: [API.MSItem]] = [:]

    func note(_ items: [API.MSItem]) {
        for i in items {
            guard let k = i.twinKey else { continue }
            var l = twins[k] ?? []
            if let n = l.firstIndex(where: { $0.id == i.id }) { l[n] = i } else { l.append(i) }
            twins[k] = l
        }
    }

    /// Every item of the film, this one first.
    func versions(_ i: API.MSItem) -> [API.MSItem] {
        guard let k = i.twinKey, let l = twins[k], l.count > 1 else { return [i] }
        return [i] + l.filter { $0.id != i.id }
    }

    /// The list with each film once.
    func merged(_ items: [API.MSItem]) -> [API.MSItem] {
        note(items)
        var seen = Set<String>()
        return items.filter { i in i.twinKey.map { seen.insert($0).inserted } ?? true }
    }

    /// The item with what the user changed since it was fetched; a film in
    /// several versions is as far as the one it was seen in.
    func live(_ item: API.MSItem) -> API.MSItem {
        let all = versions(item)
        guard all.count > 1 else { return changed(item) }
        let l = all.map(changed)
        var i = l[0]
        i.played = l.contains(where: \.played)
        i.favorite = l.contains(where: \.favorite)
        if i.played { i.positionSec = 0 } else if i.positionSec == 0, let going = l.first(where: { $0.progress > 0 }) { (i.positionSec, i.runtimeSec) = (going.positionSec, going.runtimeSec) }
        return i
    }

    /// The version to go on with.
    func going(_ item: API.MSItem) -> API.MSItem {
        let l = versions(item).map(changed)
        return l[0].progress > 0 ? l[0] : l.first { $0.progress > 0 } ?? l[0]
    }

    private func changed(_ item: API.MSItem) -> API.MSItem {
        let c = change(item)
        var i = item
        if let p = c.played, p != i.played {
            i.played = p
            i.positionSec = 0
            if i.isFolder { i.unplayedCount = p ? 0 : max(i.unplayedCount, i.episodeCount) }
        }
        if let f = c.favorite { i.favorite = f }
        return i
    }

    /// Fresh answers of the server win over changes made before they were asked
    /// for. Their value is kept: a page may still hold the item as it was.
    func settle(_ items: [API.MSItem], asked: Date) {
        for i in items {
            guard let c = changes[Self.key(i)], c.at < asked else { continue }
            if c.played != nil, c.played != i.played { c.played = i.played }
            if c.favorite != nil, c.favorite != i.favorite { c.favorite = i.favorite }
        }
    }

    func setPlayed(_ item: API.MSItem, _ on: Bool) {
        let all = versions(item).map { ($0, change($0), change($0).played) }
        withMotion(.quick) { for (_, c, _) in all { c.played = on; c.at = .now } }
        Haptics.tap()
        Task {
            do {
                for (i, c, _) in all { try await backend.msSetPlayed(i.serverId, id: i.id, played: on); c.at = .now }
                version += 1
                await refresh(item.serverId)
            } catch {
                withMotion(.quick) { for (_, c, was) in all { c.played = was } }
                Toast.error(error.localizedDescription)
            }
        }
    }

    func setFavorite(_ item: API.MSItem, _ on: Bool) {
        let all = versions(item).map { ($0, change($0), change($0).favorite) }
        withMotion(.quick) { for (_, c, _) in all { c.favorite = on; c.at = .now } }
        Haptics.tap()
        Task {
            do {
                for (i, c, _) in all { try await backend.msSetFavorite(i.serverId, id: i.id, fav: on); c.at = .now }
                version += 1
                await refresh(item.serverId)
            } catch {
                withMotion(.quick) { for (_, c, was) in all { c.favorite = was } }
                Toast.error(error.localizedDescription)
            }
        }
    }

    // MARK: Shelves of libraries

    /// The newest of a library the home has no row for (music, collections).
    @Observable
    final class Row { fileprivate(set) var items: [API.MSItem] = []; @ObservationIgnored fileprivate var read = Date.distantPast }
    @ObservationIgnored private var rows: [String: Row] = [:]

    func newest(_ view: API.MSItem) -> [API.MSItem] {
        if let s = homes[view.serverId]?.value?.latest.first(where: { $0.view.id == view.id }) { return s.items }
        return row(view).items
    }

    private func row(_ v: API.MSItem) -> Row {
        if let r = rows[Self.key(v)] { return r }
        let r = Row()
        rows[Self.key(v)] = r
        return r
    }

    func refreshRow(_ view: API.MSItem) async {
        let h = home(view.serverId)
        guard !h.coming.contains(view.id), h.value?.latest.contains(where: { $0.view.id == view.id }) != true else { return }
        let r = row(view)
        guard r.read.timeIntervalSinceNow < -30 else { return }
        r.read = .now
        var q = API.MSQuery()
        (q.parentId, q.sortBy, q.sortOrder, q.limit, q.recursive) = (view.id, "added", "desc", 24, view.collectionType == "music")
        if view.collectionType == "music" { q.types = ["MusicAlbum"] }
        if let p = try? await items(view.serverId, q), merged(p.items) != r.items { withMotion(.layout) { r.items = merged(p.items) } }
    }

    // MARK: Asking

    func items(_ server: String, _ q: API.MSQuery) async throws -> API.MSPage {
        let asked = Date.now
        let p = try await backend.msItems(server, q: q)
        settle(p.items, asked: asked)
        note(p.items)
        return p
    }

    /// The episode of a series that was left half way last: the servers' own
    /// "next up" names the first such one instead.
    func going(series: API.MSItem) -> API.MSItem? {
        home(series.serverId).value?.resume.first { $0.isEpisode && $0.seriesId == series.id }.map(live).flatMap { $0.progress > 0 ? $0 : nil }
    }

    /// What a press on 播放 plays: the film, or the episode to go on with.
    func target(_ item: API.MSItem) async throws -> (item: API.MSItem, list: [API.MSItem])? {
        switch item.type {
        case "Series":
            let all = try await backend.msEpisodes(item.serverId, seriesID: item.id, seasonID: "")
            let next = try? await backend.msNextUp(item.serverId, seriesID: item.id)
            let pick = going(series: item) ?? next.flatMap { n in all.first { $0.id == n.id } ?? n } ?? all.first { !$0.played && $0.parentIndex > 0 } ?? all.first { !$0.played } ?? all.first
            return pick.map { ($0, all) }
        case "Season":
            let all = try await backend.msEpisodes(item.serverId, seriesID: item.seriesId, seasonID: item.id)
            return (all.first { !$0.played } ?? all.first).map { ($0, all) }
        case "Episode" where !item.seriesId.isEmpty:
            let all = (try? await backend.msEpisodes(item.serverId, seriesID: item.seriesId, seasonID: "")) ?? []
            return (item, all)
        case "MusicAlbum", "BoxSet", "Playlist":
            var q = API.MSQuery()
            (q.parentId, q.sortBy, q.limit, q.recursive) = (item.id, item.type == "BoxSet" ? "premiere" : "name", 300, item.type == "MusicAlbum")
            if item.type == "MusicAlbum" { q.types = ["Audio"] }
            let all = try await items(item.serverId, q).items
            return (all.first { !$0.played && $0.media != nil } ?? all.first { $0.media != nil }).map { ($0, all) }
        default: return item.media == nil ? nil : (going(item), [])
        }
    }
}

extension API.MountServer {
    var isMediaServer: Bool { ["Jellyfin", "Emby", "Plex"].contains(self.protocol) }
}

extension AppModel {
    func server(_ id: String) -> API.MountServer? { servers.first { $0.id == id } }
    var mediaServers: [API.MountServer] { servers.filter(\.isMediaServer) }
}

// MARK: - Items

nonisolated extension API.MSItem {
    var isFolder: Bool { ["Series", "Season", "BoxSet"].contains(type) }
    var isEpisode: Bool { type == "Episode" }
    var isMusic: Bool { ["MusicAlbum", "MusicArtist", "Audio"].contains(type) }
    var isPlayable: Bool { media != nil || ["Series", "Season", "MusicAlbum", "BoxSet"].contains(type) }

    /// 0...1, nothing once it is watched or hardly begun.
    var progress: Double {
        guard !played, runtimeSec > 0, positionSec > 15 else { return 0 }
        return min(1, Double(positionSec) / Double(runtimeSec))
    }

    /// The same for every version of a film that the server lists apart.
    var twinKey: String? { type == "Movie" && !name.isEmpty && year > 0 ? "\(serverId)|\(name)|\(originalTitle)|\(year)" : nil }

    /// What a card is called: an episode shows its series.
    var cardTitle: String { isEpisode && !seriesName.isEmpty ? seriesName : name }

    /// The wide picture of a card.
    var wideImage: String { thumbUrl.isEmpty ? backdropUrl : thumbUrl }

    /// Films, series and episodes with the server's resume point, as the player takes them.
    var playItem: API.MediaItem? {
        guard var m = media else { return nil }
        if isEpisode { m.title = name }
        if !seriesName.isEmpty { m.originalTitle = seriesName }
        m.episodeLabel = episodeLabel
        if runtimeSec > 0 { m.durationSec = runtimeSec }
        m.progress = !played && m.durationSec > 0 ? Double(positionSec) / Double(m.durationSec) : 0
        if m.posterUrl.isEmpty { m.posterUrl = posterUrl }
        if !wideImage.isEmpty { m.backdropUrl = wideImage }
        m.watched = played
        if m.container.uppercased() == "ISO" { m.streamUrl = API.MSSource.image(m.streamUrl) }
        return m
    }

    /// A list that isn't a thing of its own on the server: everything of a
    /// year, a studio, a tag; what goes on. The wall shows it as a library.
    static func list(_ kind: ListKind, server: String, id: String = "", name: String) -> API.MSItem {
        var i = API.MSItem()
        (i.type, i.serverId, i.id, i.name) = ("list." + kind.rawValue, server, id, name)
        return i
    }
    enum ListKind: String { case year, studio, tag, genre, favorites, resume, nextUp }
    var listKind: ListKind? { type.hasPrefix("list.") ? ListKind(rawValue: String(type.dropFirst(5))) : nil }
}

nonisolated extension String {
    /// An error of the backend without the net's own words behind it
    /// (`（Post "http://…": dial tcp …）`).
    var withoutTrace: String { replacingOccurrences(of: #"\s*[（(：:]\s*(Post|Get|Head|dial|read|write)\b.*$"#, with: "", options: .regularExpression) }
}

nonisolated extension API.MSSource {
    /// An image of a disc, or the folder of one.
    var isDisc: Bool { disc || container.lowercased().hasPrefix("bluray") }
    /// Emby lists the folder of a disc but doesn't send it.
    var isOutOfReach: Bool { container.lowercased() == "bluray" }

    /// The address of a disc image says that it is one: Emby's answer doesn't
    /// (`video/iso`), and the player would take it for a stream.
    static func image(_ address: String) -> String {
        address.replacingOccurrences(of: #"(/Videos/[^/?]+/stream)(\?|$)"#, with: "$1.iso$2", options: [.regularExpression, .caseInsensitive])
    }
    var address: String { disc && path.lowercased().hasSuffix(".iso") ? Self.image(streamUrl) : streamUrl }
}

extension API.MSItem {
    /// The line under the title: an episode's number and title, else the year.
    var cardSubtitle: String {
        switch type {
        case "Episode": [episodeLabel, seriesName.isEmpty ? "" : name].filter { !$0.isEmpty }.joined(separator: "  ")
        case "Series" where year > 0 && status == "Continuing": L("ms.yearContinuing", ["year": year])
        case "BoxSet" where childCount > 0: L("ms.libItems", ["count": childCount])
        default: year > 0 ? String(year) : ""
        }
    }

    /// A season as the app calls it; servers often have only "Season 1", "Specials".
    var seasonTitle: String {
        if index == 0, ["", "Specials", "Season 0"].contains(name) { return L("detail.series.specials") }
        return name.isEmpty || name == "Season \(index)" ? L("detail.series.seasonN", ["n": index]) : name
    }

    /// 128 部电影, 24 部剧集 612 集.
    var libraryCount: String {
        guard itemCount > 0 else { return "" }
        switch collectionType {
        case "tvshows": return episodeCount > 0 ? L("ms.libSeriesEpisodes", ["series": itemCount, "episodes": episodeCount]) : L("ms.libSeries", ["count": itemCount])
        case "movies": return L("ms.libMovies", ["count": itemCount])
        default: return L("ms.libItems", ["count": itemCount])
        }
    }
}

/// Times as the pages say them.
enum Clock {
    /// 2 小时 12 分钟.
    static func runtime(_ seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let m = max(1, Int((Double(seconds) / 60).rounded()))
        return m >= 60 ? L("time.hrMin", ["h": m / 60, "m": m % 60]) : L("time.minOnly", ["m": m])
    }
    static func left(_ seconds: Int) -> String { L("detail.remaining", ["time": runtime(max(60, seconds))]) }
    static func short(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
