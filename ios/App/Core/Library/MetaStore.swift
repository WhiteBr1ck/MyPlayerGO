import Foundation
import Observation

/// Scraped matches of files on the user's own shares. A card asks for its
/// file (`meta(for:)`); requests are batched, and answers and later matches
/// redraw only the views that show that file.
@Observable
final class MetaStore {
    static let shared = MetaStore()

    /// One file's match; views observe it alone.
    @Observable
    final class Slot {
        fileprivate(set) var meta: API.MetaView?
        fileprivate(set) var isKnown = false
        /// The user took its match away.
        fileprivate(set) var isRemoved = false
    }

    private(set) var status = API.Status() { didSet { if status.running != isRunning { isRunning = status.running } } }
    /// Apart from `status`, which changes with every film: a page that follows
    /// that is drawn anew each time, and an open menu on it loses the finger.
    private(set) var isRunning = false

    @ObservationIgnored private var slots: [String: Slot] = [:]
    @ObservationIgnored private var pending: [String: String] = [:]
    @ObservationIgnored private var flushing: Task<Void, Never>?
    /// Whose poster was asked for again in this run.
    @ObservationIgnored private var asked = Set<String>()
    @ObservationIgnored private let backend = Backend.shared

    init() {
        Task { [weak self] in
            for await c in Backend.shared.events(API.Events.meta) { withMotion(.layout) { self?.set(c.key, c.meta) } }
        }
        Task { [weak self] in
            for await s in Backend.shared.events(API.Events.scrape) { self?.status = s }
        }
    }

    static func key(_ item: API.MediaItem) -> String { "\(item.serverId)|\(item.path)" }

    /// The file's slot; asks for the match when it isn't known yet.
    func slot(for item: API.MediaItem) -> Slot {
        let key = Self.key(item)
        if let s = slots[key] { return s }
        let s = Slot()
        slots[key] = s
        if item.isScrapable {
            pending[key] = Self.fileName(item.path)
            if flushing == nil {
                flushing = Task {
                    try? await Task.sleep(for: .milliseconds(40))
                    flush()
                }
            }
        } else { s.isKnown = true }
        return s
    }

    /// The match known for a file, without asking.
    func known(_ item: API.MediaItem) -> API.MetaView? { slots[Self.key(item)]?.meta }

    /// A file with its match laid over it. Artwork next to the file stays first.
    func dressed(_ item: API.MediaItem) -> API.MediaItem { item.dressed(with: slot(for: item).meta) }

    func set(_ key: String, _ meta: API.MetaView?) {
        let s = slots[key] ?? Slot()
        slots[key] = s
        if s.meta != meta { s.meta = meta }
        if meta != nil, s.isRemoved { s.isRemoved = false }
        if !s.isKnown { s.isKnown = true }
    }

    /// Matches files again; what the user wrote stays.
    func rescrape(_ items: [API.MediaItem]) async throws -> Int {
        let reqs = items.filter(\.isScrapable).map { Self.request($0) }
        return reqs.isEmpty ? 0 : try await backend.metaRescrape(reqs)
    }

    /// Forgets a file's match, the user's own data too, and matches it again.
    func reset(_ item: API.MediaItem) async throws {
        set(Self.key(item), nil)
        slots[Self.key(item)]?.isRemoved = false
        try await backend.metaReset(Self.key(item), name: Self.fileName(item.path))
    }

    /// Takes a wrong match off, and it stays off until the user matches again.
    func remove(_ item: API.MediaItem) async throws {
        let key = Self.key(item)
        try await backend.metaCancel(key)
        set(key, nil)
        slots[key]?.isRemoved = true
    }

    /// Everything is asked for again (the cache was cleared, a key was set).
    func forgetAll() {
        let old = slots
        slots = [:]
        for (_, s) in old { s.meta = nil; s.isKnown = false }
    }

    private static func request(_ item: API.MediaItem) -> API.MetaReq {
        var r = API.MetaReq()
        r.key = key(item)
        r.name = fileName(item.path)
        return r
    }

    private func flush() {
        flushing = nil
        let reqs = pending.map { k, v in var r = API.MetaReq(); r.key = k; r.name = v; return r }
        pending = [:]
        guard !reqs.isEmpty else { return }
        Task {
            guard let found = try? await backend.metaLookup(reqs) else {
                for r in reqs where slots[r.key]?.isKnown == false { slots[r.key] = nil }
                return
            }
            let none = reqs.map(\.key).filter { found[$0] == nil }
            if !none.isEmpty, let gone = try? await backend.hostMetaBlocked(none) { for k in gone { slots[k]?.isRemoved = true } }
            for r in reqs where found[r.key] != nil || slots[r.key]?.isKnown != true { set(r.key, found[r.key]) }
            askForPosters(reqs.filter { found[$0.key]?.lacksPoster == true })
            // What isn't known yet was queued: whether it is still looked for.
            if reqs.contains(where: { found[$0.key] == nil }), let now = try? await backend.metaScrapeStatus() { status = now }
        }
    }

    /// Matches whose poster didn't come (a slow network) are asked for once more
    /// in every run, a while after the page is up. What the user wrote stays.
    private func askForPosters(_ reqs: [API.MetaReq]) {
        let new = reqs.filter { asked.insert($0.key).inserted }
        guard !new.isEmpty, AppModel.shared.settings.scrapeEnabled else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            _ = try? await backend.metaRescrape(new)
        }
    }

    /// The name of a file or address, readable.
    static func fileName(_ path: String) -> String {
        let plain = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? path
        let name = plain.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? path
        return path.lowercased().hasPrefix("http") ? (name.removingPercentEncoding ?? name) : name
    }
}

extension API.MetaView {
    /// The user took the match off.
    var isRemoved: Bool { custom && id == 0 && overview.isEmpty && posterUrl.isEmpty && backdropUrl.isEmpty && cast.isEmpty }

    /// Found at a source, but its poster never arrived.
    /// The lettering for its wide picture; a still of an episode goes without.
    var wideLogo: String { stillUrl.isEmpty && !backdropUrl.isEmpty ? logoUrl : "" }
    var lacksPoster: Bool { posterUrl.isEmpty && id > 0 && !custom && !local && source != "nfo" && source != "custom" }
}

extension API.MediaItem {
    /// Films and episodes in files are matched; songs, streams and a media
    /// server's items aren't.
    var isScrapable: Bool {
        guard isRealFile, remoteId.isEmpty, !path.isEmpty, kind != "music", !isAudio else { return false }
        return !path.lowercased().hasPrefix("http") || streamUrl.contains("/stream/webdav/")
    }

    /// "银翼杀手2049 (2017)" is 银翼杀手2049 of 2017: how folders of films are named.
    nonisolated static func split(_ name: String) -> (title: String, year: Int) {
        guard let m = name.wholeMatch(of: /(.*\S)\s*[(（\[]((?:19|20)\d\d)[)）\]]/), let y = Int(m.2) else { return (name, 0) }
        return (String(m.1), y)
    }

    func dressed(with m: API.MetaView?) -> API.MediaItem {
        guard let m else {
            let (t, y) = Self.split(title)
            guard y > 0 else { return self }
            var i = self
            (i.title, i.year) = (t, y)
            return i
        }
        var i = self
        let own = !AppModel.shared.settings.showScrapedTitle
        if !own, !m.title.isEmpty { i.title = m.title }
        if !own, !m.originalTitle.isEmpty { i.originalTitle = m.originalTitle }
        if m.year > 0 { i.year = m.year }
        if m.kind == "tv" {
            i.kind = "series"
            if m.season > 0, m.episode > 0 { i.episodeLabel = String(format: "S%02dE%02d", m.season, m.episode) }
        }
        // What the user chose, then what lies beside the file, then the source's.
        if i.posterUrl.isEmpty || m.custom && !m.posterUrl.isEmpty { i.posterUrl = m.posterUrl }
        if i.backdropUrl.isEmpty || m.custom && !m.backdropUrl.isEmpty { i.backdropUrl = m.stillUrl.isEmpty ? m.backdropUrl : m.stillUrl }
        return i
    }
}
