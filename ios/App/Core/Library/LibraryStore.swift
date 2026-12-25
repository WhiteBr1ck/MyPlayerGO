import Foundation
import Observation
import SwiftUI

/// The films and shows in the folders the user put on the home page and in
/// the folders of this device: read by the backend, grouped into works.
@Observable
final class LibraryStore {
    static let shared = LibraryStore()

    /// One folder the user added.
    struct Shelf: Identifiable, Hashable {
        var id: String
        var name: String
        var server = "", shortcut = "", path: String
        var works: [Work]
        var route: Route { shortcut.isEmpty ? .folder(server: server, path: path) : .shortcut(shortcut, path: "") }
    }

    private(set) var shelves: [Shelf] = []
    private(set) var items: [API.MediaItem] = []
    private(set) var isScanning = false
    private(set) var hasLoaded = false
    /// Servers that didn't answer the last scan, and what they said. Their films
    /// stay: a phone is often away from them.
    private(set) var failures: [String: String] = [:]
    /// Grows with every new match: what is derived from matches looks again.
    private(set) var matchVersion = 0

    @ObservationIgnored private(set) var matches: [String: Match] = [:]
    @ObservationIgnored private var works: [String: Work] = [:]
    @ObservationIgnored private var workOf: [String: String] = [:]
    @ObservationIgnored private var regrouping: Task<Void, Never>?
    @ObservationIgnored private var scanned = ""
    @ObservationIgnored private var scannedAt = Date.distantPast
    @ObservationIgnored private let backend = Backend.shared

    init() {
        Task { [weak self] in
            for await c in Backend.shared.events(API.Events.meta) { self?.matched(c) }
        }
        Task { [weak self] in
            for await _ in Backend.shared.events(API.Events.accountSwitched) { self?.forget() }
        }
        Task { [weak self] in
            // A server is back.
            for await all in Backend.shared.events(API.Events.serverStatus) {
                guard let self, all.contains(where: { $0.status == "online" && self.failures[$0.id] != nil }) else { continue }
                await self.scan()
            }
        }
    }

    private func forget() {
        items = []; shelves = []; matches = [:]; works = [:]; workOf = [:]; hasLoaded = false; scanned = ""; failures = [:]
        Task { await load() }
    }

    // MARK: Reading

    /// The folders that count: a change means reading them again.
    private var sources: String {
        let m = AppModel.shared
        return (m.servers.filter { !$0.isMediaServer }.map { $0.id + ":" + $0.libraryPaths.joined(separator: ",") } + m.shortcuts.map { $0.id + ":" + $0.path + ":" + $0.name }).joined(separator: ";")
    }

    /// What was known last time at once, then what is there now.
    func load() async {
        if !hasLoaded {
            async let cached = try? backend.getCachedLibrary()
            async let metas = try? backend.searchMetaAll()
            let (c, m) = await (cached ?? [], metas ?? [])
            for x in m { matches[x.key] = Match(x) }
            // The backend's list forgets a server that was away.
            let own = Self.kept()
            if items.isEmpty, !c.isEmpty || !own.isEmpty { items = files(Self.joined(c, keeping: own, of: Set(own.map(\.serverId)).subtracting(c.map(\.serverId)), servers: AppModel.shared.servers)) }
            await regroup()
            hasLoaded = true
        }
        // New files show without being asked for; a server that was away is tried sooner.
        if scanned != sources || scannedAt.timeIntervalSinceNow < (failures.isEmpty ? -600 : -30) { await scan() }
    }

    /// `byUser`: also the servers whose folders aren't due yet.
    func scan(byUser: Bool = false) async {
        // One under way may leave servers out: the user's comes after it.
        while byUser, isScanning, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        scanned = sources
        guard let all = try? await (byUser ? backend.rescanAllSources() : backend.scanAllSources()), let state = try? await backend.getState() else { return }
        scannedAt = .now
        let away = state.servers.filter { !$0.isMediaServer && !$0.libraryPaths.isEmpty && $0.status == "error" }
        let said = Dictionary(away.map { ($0.id, $0.lastError.withoutTrace) }, uniquingKeysWith: { a, _ in a })
        if said != failures { withMotion(.fade) { failures = said } }
        let new = files(Self.joined(all, keeping: items, of: Set(said.keys), servers: state.servers))
        guard new != items else { return }
        items = new
        Self.keep(new)
        await regroup()
    }

    /// What was found, and what is remembered of the servers `away`, as far as
    /// their folders are still on the home page.
    static func joined(_ found: [API.MediaItem], keeping old: [API.MediaItem], of away: Set<String>, servers: [API.MountServer]) -> [API.MediaItem] {
        guard !away.isEmpty else { return found }
        let paths = Dictionary(servers.map { ($0.id, Set($0.libraryPaths)) }, uniquingKeysWith: { a, _ in a })
        let have = Set(found.map(Works.fileKey))
        return found + old.filter { away.contains($0.serverId) && paths[$0.serverId]?.contains($0.libraryPath) == true && !have.contains(Works.fileKey($0)) }
    }

    // MARK: Kept for the next start

    private struct Kept: Codable { var gateway: String; var items: [API.MediaItem] }

    private static func file() -> URL {
        let d = URL.cachesDirectory.appending(path: "library", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appending(path: "items-" + AppModel.shared.activeProfileId.filter { $0.isLetter || $0.isNumber || $0 == "-" } + ".json")
    }

    private static func keep(_ items: [API.MediaItem]) {
        let k = Kept(gateway: AppModel.shared.gatewayBase, items: items), f = file()
        Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(k) { try? d.write(to: f, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) } }
    }

    private static func kept() -> [API.MediaItem] {
        guard let d = try? Data(contentsOf: file()), let k = try? JSONDecoder().decode(Kept.self, from: d) else { return [] }
        let now = AppModel.shared.gatewayBase
        guard k.gateway != now, !k.gateway.isEmpty else { return k.items }
        return k.items.map { i in
            var i = i
            for p in [\API.MediaItem.streamUrl, \.posterUrl, \.backdropUrl] where i[keyPath: p].hasPrefix(k.gateway) { i[keyPath: p] = now + i[keyPath: p].dropFirst(k.gateway.count) }
            return i
        }
    }

    /// Media servers show their libraries themselves.
    private func files(_ all: [API.MediaItem]) -> [API.MediaItem] {
        let remote = Set(AppModel.shared.mediaServers.map(\.id))
        return all.filter { !remote.contains($0.serverId) && $0.remoteId.isEmpty }.sorted { $0.modTime > $1.modTime }
    }

    // MARK: Matches

    private func matched(_ c: API.MetaChange) {
        let new = c.meta.map(Match.init)
        guard matches[c.key] != new else { return }
        matches[c.key] = new
        guard regrouping == nil else { return }
        regrouping = Task {
            try? await Task.sleep(for: .milliseconds(600))
            regrouping = nil
            matchVersion += 1
            await regroup()
        }
    }

    private struct Source: Hashable { var server: String, shortcut: String, path: String }

    private func regroup() async {
        let model = AppModel.shared
        let (items, matches) = (items, matches)
        let names = Dictionary(model.shortcuts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let servers = Dictionary(model.servers.map { ($0.id, $0.displayName) }, uniquingKeysWith: { a, _ in a })
        let where_ = L("home.libraryWhere")
        let (new, all) = await Task.detached(priority: .userInitiated) { () -> ([Shelf], [Work]) in
            var order: [Source] = [], per: [Source: [API.MediaItem]] = [:]
            for i in items {
                let s = Source(server: i.serverId, shortcut: i.shortcutId, path: i.shortcutId.isEmpty ? i.libraryPath : "")
                if per[s] == nil { order.append(s) }
                per[s, default: []].append(i)
            }
            let plain = order.map { s in (name: names[s.shortcut] ?? per[s]?.first.map { $0.library } ?? "", server: servers[s.server] ?? "", path: s.path) }
            let labels = Works.named(plain) { n, w in where_.replacingOccurrences(of: "{name}", with: n).replacingOccurrences(of: "{where}", with: w) }
            let shelves = zip(order, labels).map { s, name in
                Shelf(id: s.shortcut.isEmpty ? "files|\(s.server)|\(s.path)" : "device|\(s.shortcut)", name: name, server: s.server, shortcut: s.shortcut, path: s.path, works: Works.group(per[s]!, matches: matches))
            }
            return (shelves, order.count == 1 ? shelves[0].works : Works.group(items, matches: matches))
        }.value
        works = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        workOf = [:]
        for w in all { for f in w.files { workOf[Works.fileKey(f)] = w.id } }
        if new != shelves { withMotion(.layout) { shelves = new } }
    }

    // MARK: Looking up

    func work(_ id: String) -> Work? { _ = shelves; return works[id] }

    /// The film or show a file belongs to.
    func work(of item: API.MediaItem) -> Work? {
        _ = shelves
        return workOf[Works.fileKey(item)].flatMap { works[$0] } ?? works[item.id]
    }

    var allWorks: [Work] { Array(works.values) }

    func item(id: String, path: String = "") -> API.MediaItem? { items.first { $0.id == id || (!path.isEmpty && $0.path == path) } }

    /// The key that says two things in 继续观看 are of one show.
    func showKey(_ item: API.MediaItem) -> String {
        if let w = workOf[Works.fileKey(item)] { return w }
        if let m = matches[Works.fileKey(item)], !m.key.isEmpty { return (m.isShow ? "show|" : "film|") + m.key }
        return "file|" + Works.fileKey(item)
    }
}

/// The shelves of the home page: their order, which are hidden, and what was
/// taken out of 继续观看. Of this device.
@Observable
final class HomeLayout {
    static let shared = HomeLayout()
    private(set) var order: [String]
    private(set) var hidden: Set<String>
    /// The media server the home shows.
    var server: String { didSet { defaults.set(server, forKey: "home.server") } }
    /// What was removed from 继续观看 and when: it returns once it plays again.
    private(set) var dismissed: [String: Double]
    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        order = defaults.stringArray(forKey: "home.order") ?? []
        server = defaults.string(forKey: "home.server") ?? ""
        hidden = Set(defaults.stringArray(forKey: "home.hidden") ?? [])
        dismissed = defaults.dictionary(forKey: "home.dismissed") as? [String: Double] ?? [:]
    }

    /// `ids` in the user's order; new ones at the end.
    func arranged<T>(_ all: [T], id: (T) -> String) -> [T] {
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return all.enumerated().sorted { (place[id($0.element)] ?? 10_000 + $0.offset) < (place[id($1.element)] ?? 10_000 + $1.offset) }.map(\.element)
    }

    func setOrder(_ ids: [String]) { order = ids; defaults.set(ids, forKey: "home.order") }

    func setHidden(_ id: String, _ on: Bool) {
        if on { hidden.insert(id) } else { hidden.remove(id) }
        defaults.set(Array(hidden), forKey: "home.hidden")
    }

    func dismiss(_ key: String) {
        dismissed[key] = Date.now.timeIntervalSince1970 * 1000
        if dismissed.count > 300 { for (k, _) in dismissed.sorted(by: { $0.value < $1.value }).prefix(100) { dismissed[k] = nil } }
        defaults.set(dismissed, forKey: "home.dismissed")
    }
}
