import Foundation

/// A film or a show made of files: every version of the film, every episode
/// of the show, wherever they lie.
nonisolated struct Work: Identifiable, Hashable, Sendable {
    var id: String
    /// A film's versions, the newest first; a show's episodes in name order.
    var files: [API.MediaItem]
    var isShow = false
    /// The show's folders (`MediaItem.showPath`), one for each it is spread over.
    var folders: [Folder] = []
    /// When its newest file came.
    var added = 0

    struct Folder: Hashable, Sendable {
        var kind: String, id: String, path: String
        /// One season of the show, better known by its own name.
        var isSeason = false
        var name: String { API.MediaItem.split(path.split(separator: "/").last.map(String.init) ?? path).title }
    }

    /// The file its poster and title come from.
    var sample: API.MediaItem { files.first ?? API.MediaItem() }

    /// What the router takes; `Work.showKind` marks a show.
    var routeItem: API.MediaItem {
        var i = sample
        guard isShow else { return i }
        i.id = id
        i.kind = Self.showKind
        if let f = folders.first { i.path = f.path; i.showPath = f.path; i.title = f.name; i.showSeason = f.isSeason }
        return i
    }

    static let showKind = "show"
}

/// Which film or show a match is of ("tmdb|1396"), as the desktop's
/// lib/workKey.ts has it: an NFO carries TMDB's ids.
nonisolated enum WorkKey {
    static func of(source: String, id: Int, title: String, year: Int) -> String {
        if id != 0 { return "\(source.isEmpty || source == "nfo" ? "tmdb" : source)|\(id)" }
        return source == "nfo" && !title.isEmpty ? "nfo|\(title)|\(year == 0 ? "" : String(year))" : ""
    }
    static func of(_ m: API.MetaView) -> String { of(source: m.source, id: m.id, title: m.title, year: m.year) }
}

/// What grouping has to know of a match.
nonisolated struct Match: Hashable, Sendable {
    var key: String
    var isShow: Bool
    var season = 0, episode = 0

    init(_ m: API.MetaView) { key = WorkKey.of(m); isShow = m.kind == "tv"; season = m.season; episode = m.episode }
    init(_ m: API.SearchMeta) { key = WorkKey.of(source: m.source, id: m.id, title: m.title, year: m.year); isShow = m.kind == "tv"; season = m.season; episode = m.episode }
    init(key: String, isShow: Bool, season: Int = 0, episode: Int = 0) { self.key = key; self.isShow = isShow; self.season = season; self.episode = episode }
}

nonisolated enum Works {
    static func fileKey(_ i: API.MediaItem) -> String { "\(i.serverId)|\(i.path)" }

    /// Files as the shelves show them: a show's episodes are one poster, also
    /// when its seasons lie in folders of their own; so are the versions of a
    /// film. Each stands where its first file stands.
    static func group(_ items: [API.MediaItem], matches: [String: Match]) -> [Work] {
        var out: [Work] = []
        var at: [String: Int] = [:]
        // The match of a folder is the one of its first matched episode.
        var folderKey: [String: String] = [:]
        func folder(_ i: API.MediaItem) -> Work.Folder {
            i.shortcutId.isEmpty ? .init(kind: "server", id: i.serverId, path: i.showPath, isSeason: i.showSeason) : .init(kind: "shortcut", id: i.shortcutId, path: i.showPath, isSeason: i.showSeason)
        }
        func name(_ f: Work.Folder) -> String { "\(f.kind)|\(f.id)|\(f.path)" }
        for i in items where !i.showPath.isEmpty {
            let n = name(folder(i))
            if folderKey[n] == nil, let m = matches[fileKey(i)], m.isShow, !m.key.isEmpty { folderKey[n] = "show|" + m.key }
        }
        for i in items {
            var key: String, isShow = false, from: Work.Folder?
            let match = matches[fileKey(i)]
            if !i.showPath.isEmpty {
                let f = folder(i)
                (key, isShow, from) = (folderKey[name(f)] ?? "folder|" + name(f), true, f)
            } else if let match, !match.key.isEmpty, match.isShow, match.season + match.episode > 0 {
                (key, isShow) = ("show|" + match.key, true)
            } else if let match, !match.key.isEmpty, !match.isShow {
                key = "film|" + match.key
            } else { key = "file|" + fileKey(i) }
            let n: Int
            if let have = at[key] { n = have } else {
                n = out.count
                at[key] = n
                out.append(Work(id: key, files: [], isShow: isShow))
            }
            out[n].files.append(i)
            out[n].added = max(out[n].added, i.modTime)
            if let from, !out[n].folders.contains(from) { out[n].folders.append(from) }
        }
        for n in out.indices where out[n].isShow {
            out[n].files.sort { a, b in
                let x = matches[fileKey(a)], y = matches[fileKey(b)]
                if let x, let y, (x.season, x.episode) != (y.season, y.episode) { return order(x) < order(y) }
                return a.path.localizedStandardCompare(b.path) == .orderedAscending
            }
            out[n].folders.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
        return out
    }

    /// Specials after the seasons.
    private static func order(_ m: Match) -> (Int, Int) { (m.season == 0 ? Int.max : m.season, m.episode) }

    /// The desktop's lib/libraryNames.ts: libraries of one name say where they are.
    static func named(_ libs: [(name: String, server: String, path: String)], label: (String, String) -> String) -> [String] {
        func counts(_ n: [String]) -> [String: Int] { n.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
        func place(_ l: (name: String, server: String, path: String), fully: Bool) -> String {
            var parts = !l.server.isEmpty && l.server != l.name ? [l.server] : []
            if fully { parts.append(l.path) } else if parts.isEmpty { parts.append(l.path.split(separator: "/").last.map(String.init) ?? l.path) }
            return label(l.name, parts.joined(separator: " "))
        }
        let first = counts(libs.map(\.name))
        let named = libs.map { first[$0.name]! > 1 ? place($0, fully: false) : $0.name }
        let again = counts(named)
        return zip(libs, named).map { again[$1]! > 1 ? place($0, fully: true) : $1 }
    }
}
