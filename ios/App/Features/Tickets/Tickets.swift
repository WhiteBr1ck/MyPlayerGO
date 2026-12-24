import Foundation
import Observation
import PlayerEngine
import SwiftUI

/// 观影票根: the passes of the account (the backend keeps and syncs them), and
/// how one is made of what was watched, as the desktop's ticketModel.ts does.
@Observable
final class Tickets {
    static let shared = Tickets()

    struct Opened: Identifiable {
        let id = UUID()
        var ticket: API.Ticket
        /// Where a new one's pictures are; a saved one has its own.
        var poster = "", logo = ""
        /// The film just ended.
        var greets = false
        var isNew: Bool { ticket.id.isEmpty }
    }

    /// Newest first.
    private(set) var all: [API.Ticket] = []
    private(set) var isLoaded = false
    /// Shown over everything (`RootView`).
    var opened: Opened?

    @ObservationIgnored private var base = ""
    @ObservationIgnored private var isListening = false
    /// The picture and sound of what played, by the film's address.
    @ObservationIgnored private var specs: [String: (picture: String, sound: String)] = [:]
    /// Waved away in the player: not offered again as it closes.
    @ObservationIgnored var declined = Set<String>()
    @ObservationIgnored private let backend = Backend.shared

    func start() async {
        if !isListening {
            isListening = true
            Task { for await _ in Backend.shared.events(API.Events.ticketsChanged) { await load() } }
            Task { for await _ in Backend.shared.events(API.Events.accountSwitched) { await load() } }
            Task {
                for await p in Backend.shared.events(API.Events.ticketPrompt) where declined.remove(p.path) == nil {
                    // The player is on its way out.
                    try? await Task.sleep(for: .milliseconds(450))
                    guard opened == nil, !Router.shared.showsSettings, Router.shared.sheet == nil else { continue }
                    await offer(TicketSource(p), greets: true)
                }
            }
        }
        await load()
    }

    func load() async {
        if base.isEmpty { base = (try? await backend.ticketImageBase()) ?? "" }
        guard let l = try? await backend.ticketList() else { return }
        if l != all { withMotion(.layout) { all = l } }
        if !isLoaded { isLoaded = true }
    }

    func image(_ file: String) -> String { file.isEmpty ? "" : file.contains("://") ? file : base + file }

    func note(_ path: String, _ d: MediaDetails) { specs[path] = Self.spec(Feature.of(d, name: "")) }
    fileprivate func spec(of path: String) -> (picture: String, sound: String)? { specs[path] }

    /// "4K Dolby Vision P7 FEL", "Dolby Atmos 7.1".
    static func spec(_ f: [Feature]) -> (picture: String, sound: String) {
        let sounds: [Feature.Kind: String] = [.atmos: "Dolby Atmos", .dtsx: "DTS:X", .truehd: "Dolby TrueHD", .digitalPlus: "Dolby Digital Plus", .digital: "Dolby Digital", .dtshd: "DTS-HD MA", .dts: "DTS"]
        var picture = [f.first { $0.kind == .resolution }?.label ?? ""], sound: [String] = []
        if let r = f.first(where: { [.dolbyVision, .hdr10plus, .hdr10, .hlg].contains($0.kind) }) { picture.append(r.kind == .dolbyVision ? r.title.replacingOccurrences(of: "Profile ", with: "P") : r.label) }
        if let s = f.lazy.compactMap({ sounds[$0.kind] }).first { sound = [s, f.first { $0.kind == .channels }?.label ?? ""] }
        return (picture.filter { !$0.isEmpty }.joined(separator: " "), sound.filter { !$0.isEmpty }.joined(separator: " "))
    }

    // MARK: Counting

    static func film(_ t: API.Ticket) -> String { !t.path.isEmpty ? t.path : !t.mediaId.isEmpty ? t.mediaId : "\(t.title)|\(t.year)|\(t.episode)" }

    /// 第 N 次观看, and 今年第 N 部 (a show counts once).
    func counts(_ t: API.Ticket) -> (viewing: Int, inYear: Int, year: Int) {
        let pool = all.filter { t.id.isEmpty || $0.id != t.id } + [t], key = Self.film(t)
        func year(_ x: API.Ticket) -> Int { Calendar.current.component(.year, from: x.ended) }
        let mine = year(t)
        let works = Set(pool.filter { year($0) == mine && $0.endedAt <= t.endedAt }.map { $0.kind == "episode" ? "tv|" + $0.title : Self.film($0) })
        return (max(1, pool.count { Self.film($0) == key && $0.endedAt <= t.endedAt }), max(1, works.count), mine)
    }

    var nextNo: Int { (all.map(\.no).max() ?? 0) + 1 }

    /// A pass of the same sitting.
    func existing(_ t: API.Ticket) -> API.Ticket? {
        let key = Self.film(t)
        return all.first { Self.film($0) == key && abs($0.endedAt - t.endedAt) < 6 * 3_600_000 }
    }

    // MARK: Making

    func open(_ t: API.Ticket) { opened = Opened(ticket: t) }

    /// Shows a new pass, or the one this sitting has already.
    func offer(_ s: TicketSource, greets: Bool = false) async {
        if !isLoaded { await load() }
        let d = await draft(s)
        if let have = existing(d.ticket) {
            guard !greets else { return }
            open(have)
            Toast.show(L("ticket.already"), icon: .ticket)
        } else { opened = Opened(ticket: d.ticket, poster: d.poster, logo: d.logo, greets: greets) }
    }

    func save(_ t: API.Ticket, poster: String = "") async throws -> API.Ticket {
        let saved = try await backend.ticketSave(t, posterURL: poster)
        await load()
        return saved
    }

    func delete(_ id: String) async throws {
        try await backend.ticketDelete(id)
        await load()
    }

    /// Title, poster and year of the match or the media server; where it played.
    func draft(_ s: TicketSource) async -> (ticket: API.Ticket, poster: String, logo: String) {
        let model = AppModel.shared, server = model.server(s.serverId), item = s.item
        var t = API.Ticket(), poster = item.posterUrl, logo = ""
        (t.kind, t.mediaId, t.path, t.serverId, t.remoteId) = ("movie", s.mediaId, s.path, s.serverId, s.remoteId)
        (t.startedAt, t.endedAt, t.durationSec) = (s.startedAt, s.endedAt, s.durationSec)
        let own = API.MediaItem.split(item.title)
        (t.title, t.year) = (own.title.isEmpty ? item.title : own.title, item.year > 0 ? item.year : own.year)

        var meta: API.MetaView?
        if item.isScrapable {
            let key = MetaStore.key(item)
            meta = MetaStore.shared.known(item)
            if meta == nil { var r = API.MetaReq(); (r.key, r.name) = (key, MetaStore.fileName(item.path)); meta = try? await backend.metaLookup([r])[key] }
        }
        func code(_ season: Int, _ episode: Int, _ name: String) -> String { String(format: "S%02dE%02d", season, episode) + (name.isEmpty || name == t.title ? "" : " " + name) }
        if let m = meta, !m.isRemoved {
            let isEpisode = m.kind == "tv" && m.episode > 0
            t.kind = isEpisode ? "episode" : "movie"
            if !m.title.isEmpty { t.title = m.title }
            t.originalTitle = m.originalTitle == m.title ? "" : m.originalTitle
            if m.year > 0 { t.year = m.year }
            if isEpisode { t.episode = code(m.season, m.episode, m.episodeTitle) }
            if poster.isEmpty { poster = m.posterUrl }
            logo = m.logoUrl
            if m.id > 0, ["", "tmdb", "nfo"].contains(m.source) { t.link = "https://www.themoviedb.org/\(m.kind == "tv" ? "tv" : "movie")/\(m.id)" }
            if t.durationSec <= 0 { t.durationSec = Double(m.runtimeMin * 60) }
        } else if server?.isMediaServer == true, !s.remoteId.isEmpty {
            async let one = try? backend.msItem(s.serverId, id: s.remoteId)
            async let more = try? backend.mediaServerDetail(s.serverId, itemID: s.remoteId)
            func picture(_ id: String) -> String {
                func part(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
                return "\(model.gatewayBase)/proxy/image/\(part(s.serverId))/\(part(id))?type=Primary&w=600"
            }
            if let i = await one {
                t.kind = i.isEpisode ? "episode" : "movie"
                t.title = i.isEpisode && !i.seriesName.isEmpty ? i.seriesName : i.name
                t.originalTitle = i.isEpisode || i.originalTitle == i.name ? "" : i.originalTitle
                if i.year > 0 { t.year = i.year }
                if i.isEpisode { t.episode = code(i.parentIndex, i.index, i.name) }
                // An episode's own picture is a wide one: the show's poster fits.
                poster = i.isEpisode && !i.seriesId.isEmpty ? picture(i.seriesId) : i.posterUrl.isEmpty ? picture(s.remoteId) : i.posterUrl
                logo = i.logoUrl
                if t.durationSec <= 0 { t.durationSec = Double(i.runtimeSec) }
            }
            if let d = await more {
                func link(_ n: String) -> String? { d.externalLinks.first { ($0.name + " " + $0.url).localizedCaseInsensitiveContains(n) }?.url }
                t.link = link("themoviedb") ?? link("tmdb") ?? link("imdb") ?? ""
                if s.picture.isEmpty, spec(of: s.path) == nil, let v = d.sources.first { (t.picture, t.sound) = Self.spec(Feature.of(v.streams, name: v.name)) }
            }
        }
        if let known = spec(of: s.path) ?? FileDetails.shared.slot(for: item).details.map({ Self.spec(Feature.of($0, name: "")) }) { (t.picture, t.sound) = known }
        else if t.picture.isEmpty { t.picture = s.picture }
        t.venue = server?.displayName ?? (s.path.hasPrefix("/") ? L("ticket.venuePhone") : L("ticket.venueStream"))
        return (t, poster, logo)
    }
}

extension API.Ticket {
    var started: Date { Date(timeIntervalSince1970: Double(startedAt) / 1000) }
    var ended: Date { Date(timeIntervalSince1970: Double(endedAt) / 1000) }
}

/// What was watched, and when.
struct TicketSource {
    var item: API.MediaItem
    var mediaId: String, path: String, serverId: String, remoteId: String
    var startedAt: Int, endedAt: Int
    var durationSec: Double
    var picture = ""

    init(_ p: API.TicketPrompt) {
        var h = API.HistoryEntry()
        (h.mediaId, h.path, h.serverId, h.remoteId, h.title, h.durationSec) = (p.mediaId, p.path, p.serverId, p.remoteId, p.title, p.durationSec)
        item = LibraryStore.shared.item(id: p.mediaId, path: p.path) ?? API.MediaItem(history: h)
        (mediaId, path, serverId, remoteId, startedAt, endedAt, durationSec) = (p.mediaId, p.path, p.serverId, p.remoteId, p.startedAt, p.endedAt, p.durationSec)
    }

    /// It ended when it was saved, and began as long before as was played.
    init(_ h: API.HistoryEntry) {
        item = LibraryStore.shared.item(id: h.mediaId, path: h.path) ?? API.MediaItem(history: h)
        (mediaId, path, serverId, remoteId, endedAt, durationSec) = (h.mediaId, h.path, h.serverId, h.remoteId, h.playedAt, h.durationSec)
        startedAt = h.playedAt - Int(min(h.positionSec > 0 ? h.positionSec : h.durationSec, h.durationSec > 0 ? h.durationSec : h.positionSec) * 1000)
        picture = ["", "SDR"].contains(h.hdrFormat) ? "" : h.hdrFormat.localizedCaseInsensitiveContains("vision") ? "Dolby Vision" : h.hdrFormat
    }

    /// From a film's page: its last sitting, else as if it ended now.
    static func of(_ i: API.MediaItem) -> TicketSource {
        if let h = AppModel.shared.history.first(where: { $0.path == i.path || (!i.remoteId.isEmpty && $0.remoteId == i.remoteId) || (!i.id.isEmpty && $0.mediaId == i.id) }) { return TicketSource(h) }
        let now = Int(Date.now.timeIntervalSince1970 * 1000)
        var h = API.HistoryEntry()
        (h.mediaId, h.path, h.serverId, h.remoteId, h.title) = (i.id, i.path, i.serverId, i.remoteId, i.title)
        (h.playedAt, h.durationSec, h.positionSec) = (now, Double(i.durationSec), Double(i.durationSec))
        var s = TicketSource(h)
        s.item = i
        return s
    }
}
