import Foundation
import Observation
import SwiftUI

/// 电视直播: playlists, channels with what is on, favourites. Lists of tens of
/// thousands of channels are read and indexed off the main thread.
@Observable
final class LiveStore {
    static let shared = LiveStore()

    enum Look: String { case list, grid }

    private(set) var state: Loadable<Bool> = .loading
    private(set) var sources: [API.Source] = []
    private(set) var index = LiveIndex()
    private(set) var favorites: [String] = []
    private(set) var favoriteSet: Set<String> = []
    private(set) var recent: [String] = []
    private(set) var busy: Set<String> = []
    /// What the page shows: the list chosen, or what was looked for.
    private(set) var shown: [API.ChannelView] = []
    /// Every 30 seconds while the page is there: the lines of the programmes move.
    private(set) var now = Date.now

    /// "" all, "fav:", "recent:" or "grp:<source>\0<group>", as the backend
    /// names the list that channel up and down go through.
    var list: String { didSet { if list != oldValue { UserDefaults.standard.set(list, forKey: "live.list"); arrange() } } }
    var query = "" { didSet { if query != oldValue { search() } } }
    /// nil: rows on a phone, tiles on an iPad.
    var look: Look? { didSet { UserDefaults.standard.set(look?.rawValue, forKey: "live.look") } }
    var showsGuide: Bool { didSet { UserDefaults.standard.set(showsGuide, forKey: "live.guide") } }

    @ObservationIgnored private var reloading: Task<Void, Never>?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private var guides: [String: ChannelGuide] = [:]
    @ObservationIgnored private var loadedAt = Date.distantPast
    @ObservationIgnored private var round = 0

    init() {
        let d = UserDefaults.standard
        list = d.string(forKey: "live.list") ?? ""
        look = d.string(forKey: "live.look").flatMap(Look.init)
        showsGuide = d.bool(forKey: "live.guide")
        Task { [weak self] in
            for await _ in Backend.shared.events(API.Events.iptvChanged) { self?.reloadSoon() }
        }
    }

    // MARK: Loading

    private func reloadSoon() {
        reloading?.cancel()
        reloading = Task {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { await load() }
        }
    }

    func load() async {
        round += 1
        let mine = round, old = index
        do {
            let (data, fresh) = try await Task.detached(priority: .userInitiated) {
                var d = try await Backend.shared.iptvGetData()
                let same = d.channels == old.channels
                let i = same ? nil : LiveIndex(d.channels)
                d.channels = []
                return (d, i)
            }.value
            guard mine == round else { return }
            loadedAt = .now
            if sources.map(\.epgUpdatedAt) != data.sources.map(\.epgUpdatedAt) || sources.map(\.id) != data.sources.map(\.id) { guides.values.forEach { $0.isOld = true } }
            // Rows come and go with a movement, not what is on in them.
            let moves = state.value == nil || sources.map(\.id) != data.sources.map(\.id)
            func take() {
                set(\.sources, data.sources); set(\.favorites, data.favorites); set(\.recent, data.recent); set(\.busy, Set(data.busy))
                favoriteSet = Set(data.favorites)
                if let fresh { index = fresh }
                settle()
                arrange()
                state = .loaded(true)
            }
            if moves { withMotion(.fade, take) } else { take() }
        } catch {
            if mine == round, state.value == nil { withMotion(.fade) { state = .failed(error.localizedDescription) } }
        }
    }

    private func set<V: Equatable>(_ path: ReferenceWritableKeyPath<LiveStore, V>, _ v: V) { if self[keyPath: path] != v { self[keyPath: path] = v } }

    /// A group that is gone falls back to all channels.
    private func settle() { if list.hasPrefix("grp:"), index.members[list] == nil, !index.channels.isEmpty || sources.isEmpty { list = "" } }

    /// Keeps the clock while the page is on the screen.
    func run() async {
        if -loadedAt.timeIntervalSinceNow > 20 || state.value == nil { await load() }
        while !Task.isCancelled {
            now = .now
            // Programmes ended: what follows them is asked for.
            if index.firstEnd < now, -loadedAt.timeIntervalSinceNow > 110 { await load() }
            try? await Task.sleep(for: .seconds(30))
        }
    }

    // MARK: Lists

    func channels(in key: String) -> [API.ChannelView] {
        switch key {
        case "": index.channels
        case "fav:": favorites.compactMap { index[$0] }
        case "recent:": recent.compactMap { index[$0] }
        default: (index.members[key] ?? []).map { index.channels[$0] }
        }
    }

    private func arrange() {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { search(); return }
        let l = channels(in: list)
        if l != shown { shown = l }
    }

    private func search() {
        searching?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { arrange(); return }
        let index = index
        searching = Task {
            let found = await Task.detached(priority: .userInitiated) { index.find(q) }.value
            if !Task.isCancelled, found != shown { shown = found }
        }
    }

    /// Where channel up and down go from here.
    var playGroup: String { query.trimmingCharacters(in: .whitespaces).isEmpty ? list : "" }

    func title(of key: String) -> String {
        switch key {
        case "": L("iptv.allChannels")
        case "fav:": L("iptv.favorites")
        case "recent:": L("iptv.recent")
        default: LiveIndex.groupName(key.split(separator: "\u{0}", maxSplits: 1, omittingEmptySubsequences: false).last.map(String.init) ?? "")
        }
    }

    // MARK: Doing

    func isFavorite(_ id: String) -> Bool { favoriteSet.contains(id) }

    func toggleFavorite(_ c: API.ChannelView) {
        let on = !isFavorite(c.id)
        Haptics.tap()
        let old = favorites
        put(favorites: on ? favorites + [c.id] : favorites.filter { $0 != c.id })
        Task {
            do { put(favorites: try await Backend.shared.iptvSetFavorite(c.id, on: on)) } catch { put(favorites: old); Toast.error(error.localizedDescription) }
        }
    }

    private func put(favorites l: [String]) {
        guard l != favorites else { return }
        withMotion(.quick) { favorites = l; favoriteSet = Set(l); if list == "fav:" { arrange() } }
    }

    func refresh(_ id: String = "") async {
        do {
            try await Backend.shared.iptvRefresh(id)
            Toast.show(L("iptv.toast.refreshed"), icon: .check)
        } catch { Toast.error(LiveError.plain(error.localizedDescription)) }
    }

    /// Adds or changes a playlist. The error is in plain words.
    func save(_ s: API.Source) async throws -> API.Source {
        do {
            let saved = try await Backend.shared.iptvSaveSource(s)
            await load()
            await AppModel.shared.refreshLive()
            return saved
        } catch { throw Backend.Failure(message: LiveError.plain(error.localizedDescription)) }
    }

    func remove(_ s: API.Source) async throws {
        try await Backend.shared.iptvRemoveSource(s.id)
        LiveFiles.remove(s.url)
        if list.hasPrefix("grp:\(s.id)\u{0}") { list = "" }
        await load()
        await AppModel.shared.refreshLive()
    }

    /// To the page, once the shell shows its tab: it comes with the first playlist.
    func show() async {
        for _ in 0..<40 where !Router.shared.isShown(.live) { try? await Task.sleep(for: .milliseconds(25)) }
        Router.shared.go(.live)
    }

    // MARK: Guides

    func guide(of id: String) -> ChannelGuide {
        if let g = guides[id] { return g }
        let g = ChannelGuide(id)
        guides[id] = g
        return g
    }
}

/// A channel's programmes from the one on now to tomorrow.
@Observable
final class ChannelGuide {
    let id: String
    private(set) var programmes: [API.Programme]?
    @ObservationIgnored var isOld = false
    @ObservationIgnored private var at = Date.distantPast
    init(_ id: String) { self.id = id }

    func load() async {
        guard programmes == nil || isOld || -at.timeIntervalSinceNow > 600 else { return }
        guard let l = try? await Backend.shared.iptvGuide(id, n: 0) else { return }
        (isOld, at) = (false, .now)
        if l != programmes { if programmes == nil { withMotion(.fade) { programmes = l } } else { programmes = l } }
    }
}

/// Lookups over all channels, made once per list.
nonisolated struct LiveIndex: Sendable {
    struct Group: Identifiable, Hashable, Sendable {
        var source, name: String
        var count = 0
        var key: String { "grp:\(source)\u{0}\(name)" }
        var id: String { key }
        var title: String { LiveIndex.groupName(name) }
    }

    private(set) var channels: [API.ChannelView] = []
    private(set) var members: [String: [Int]] = [:]
    /// Of each playlist, in its order.
    private(set) var groups: [String: [Group]] = [:]
    /// When the first programme that is on now ends.
    private(set) var firstEnd = Date.distantFuture
    private var at: [String: Int] = [:]
    /// Name, group and programme, and the name in Latin letters.
    private var words: [String] = []

    init() {}

    init(_ all: [API.ChannelView]) {
        channels = all
        at.reserveCapacity(all.count)
        words.reserveCapacity(all.count)
        var place: [String: Int] = [:], end = Int.max
        var latin: [Character: String] = [:]
        for (i, c) in all.enumerated() {
            at[c.id] = i
            for g in Self.split(c.group) {
                let key = "grp:\(c.sourceId)\u{0}\(g)"
                members[key, default: []].append(i)
                if let p = place[key] { groups[c.sourceId]![p].count += 1 } else {
                    place[key] = groups[c.sourceId]?.count ?? 0
                    groups[c.sourceId, default: []].append(Group(source: c.sourceId, name: g, count: 1))
                }
            }
            if let n = c.now { end = min(end, n.stop) }
            var full = "", first = ""
            for ch in c.name where ch.unicodeScalars.contains(where: { 0x3400...0x9fff ~= $0.value }) {
                let l = latin[ch] ?? {
                    let t = String(ch).applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? ""
                    latin[ch] = t
                    return t
                }()
                full += l; first += l.prefix(1)
            }
            words.append(Self.fold([c.name, full, first, c.group, c.now?.title ?? ""].joined(separator: "\n")))
        }
        if end < Int.max { firstEnd = Date(ms: end) }
    }

    subscript(id: String) -> API.ChannelView? { at[id].map { channels[$0] } }

    /// By number, name (also as pinyin), group or what is on.
    func find(_ q: String) -> [API.ChannelView] {
        let terms = q.split(separator: " ").map { Self.fold(String($0)) }
        var exact: [API.ChannelView] = [], others: [API.ChannelView] = []
        for (i, w) in words.enumerated() {
            if Task.isCancelled { return [] }
            if String(channels[i].number) == q { exact.append(channels[i]) } else if terms.allSatisfy({ w.contains($0) }) { others.append(channels[i]) }
        }
        return exact + others
    }

    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }

    /// "News;Science" is in two groups; without one a channel is in "".
    static func split(_ group: String) -> [String] {
        guard !group.isEmpty else { return [""] }
        var out: [String] = []
        for g in group.split(separator: ";") {
            let t = g.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty, !out.contains(t) { out.append(t) }
        }
        return out.isEmpty ? [""] : out
    }

    static func groupName(_ g: String) -> String { g.isEmpty ? L("iptv.ungrouped") : g }
}

nonisolated extension Date {
    init(ms: Int) { self.init(timeIntervalSince1970: Double(ms) / 1000) }
    var ms: Int { Int(timeIntervalSince1970 * 1000) }
}

nonisolated extension API.Programme {
    func part(at d: Date) -> Double { stop > start ? min(1, max(0, Double(d.ms - start) / Double(stop - start))) : 0 }
    func minutesLeft(at d: Date) -> Int { max(1, Int((Double(stop - d.ms) / 60000).rounded())) }
    func isOn(at d: Date) -> Bool { start <= d.ms && d.ms < stop }
    var times: String { LiveTime.clock(start) + "–" + LiveTime.clock(stop) }
}

nonisolated extension API.ChannelView {
    /// What is on and what follows at `d`: the list may be some minutes old.
    func onAir(at d: Date) -> (now: API.Programme?, next: API.Programme?) {
        if let now, now.stop > d.ms { return (now, next) }
        if let next, next.stop > d.ms { return next.start <= d.ms ? (next, nil) : (nil, next) }
        return (nil, nil)
    }
}

/// Hours and minutes as on the desktop: 24 hours in both languages.
nonisolated enum LiveTime {
    static func clock(_ ms: Int) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date(ms: ms))
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return L("live.today") }
        if Calendar.current.isDateInTomorrow(d) { return L("live.tomorrow") }
        return d.formatted(.dateTime.month().day().weekday().locale(StringTable.shared.text("live.locale") == "en" ? Locale(identifier: "en") : Locale(identifier: "zh-Hans")))
    }
}

/// Playlists picked in Files: a copy of their own, as the right to read the
/// original ends. The backend moves the path along when iOS moves the app.
enum LiveFiles {
    static func isFile(_ url: String) -> Bool { url.hasPrefix("/") }
    static func name(_ url: String) -> String { (url as NSString).lastPathComponent }

    static func keep(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let folder = try Folders.make(.applicationSupportDirectory, "playlists").appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let to = folder.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: to)
        return to.path
    }

    static func remove(_ path: String) {
        guard isFile(path), path.contains("/playlists/") else { return }
        try? FileManager.default.removeItem(at: URL(filePath: path).deletingLastPathComponent())
    }
}

/// The net's own words for a playlist or guide that can't be read, in plain ones.
nonisolated enum LiveError {
    static func plain(_ raw: String) -> String {
        let s = raw.lowercased()
        func has(_ all: String...) -> Bool { all.contains { s.contains($0) } }
        if has("no channels in playlist") { return L("live.err.noChannels") }
        if has("no such host", "server misbehaving") { return L("live.err.host") }
        if has("connection refused", "connection reset", "eof", "no route to host", "network is unreachable", "host is down") { return L("live.err.refused") }
        if has("deadline exceeded", "timeout", "timed out") { return L("live.err.timeout") }
        if has("http 401", "http 403") { return L("live.err.denied") }
        if has("http 404", "http 410") { return L("live.err.missing") }
        if let r = s.range(of: #"http \d{3}"#, options: .regularExpression) { return L("live.err.status", ["code": String(s[r].suffix(3))]) }
        if has("x509", "certificate", "tls:") { return L("live.err.certificate") }
        if has("no such file") { return L("live.err.file") }
        if has("unsupported protocol", "invalid url", "first path segment", "missing protocol scheme", "invalid character", "no host in request") { return L("live.err.address") }
        return raw
    }
}

/// How a logo's ink reads, asked once and kept.
final class LogoTones {
    static let shared = LogoTones()
    private var kept: [String: String] = [:]
    private var missing: Set<String> = []
    private var saving: Task<Void, Never>?
    private static let file = URL.cachesDirectory.appending(path: "logo-tones.json")

    init() { if let d = try? Data(contentsOf: Self.file), let k = try? JSONDecoder().decode([String: String].self, from: d) { kept = k } }

    subscript(url: String) -> String? { kept[url] }
    /// A logo that didn't load isn't tried again while the app runs.
    func isMissing(_ url: String) -> Bool { missing.contains(url) }
    func markMissing(_ url: String) { missing.insert(url) }

    func tone(of url: String) async -> String {
        if let t = kept[url] { return t }
        let t = (try? await Backend.shared.iptvLogoTone(url)) ?? ""
        guard !t.isEmpty else { return "" }
        kept[url] = t
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, let d = try? JSONEncoder().encode(kept) { try? d.write(to: Self.file, options: .atomic) }
        }
        return t
    }
}
