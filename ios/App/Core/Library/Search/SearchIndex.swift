import Foundation

nonisolated enum SearchGroup: String, CaseIterable, Sendable {
    case films, series, episodes, people, servers, folders, files, online, channels, settings
    /// Groups are ordered by their best hit, weighted by what they are.
    var weight: Float { switch self { case .films, .series: 1; case .people: 0.9; case .episodes: 0.85; case .folders: 0.8; case .files: 0.72; case .servers: 0.7; case .channels: 0.65; case .online: 0.5; case .settings: 0.45 } }
}

nonisolated enum SearchScope: String, CaseIterable, Sendable {
    case all, library, files, servers, online
    func has(_ g: SearchGroup) -> Bool {
        switch self {
        case .all: true
        case .library: [.films, .series, .episodes, .people].contains(g)
        case .files: g == .files || g == .folders
        case .servers: g == .servers
        case .online: g == .online
        }
    }
}

nonisolated struct SearchFile: Hashable, Sendable {
    /// "srv:<id>" or "sc:<id>".
    var source: String
    var path: String
    var isFolder: Bool
}

nonisolated struct SearchHit: Identifiable, Hashable, Sendable {
    enum Target: Hashable, Sendable { case work(Work), episode(API.MediaItem), person(String), file(SearchFile), server(API.MSItem), online(API.Candidate), channel(API.ChannelView), setting(SettingsPage, String) }
    var id: String
    var group: SearchGroup
    var title: String
    var sub = "", side = "", image = ""
    var target: Target
    var score: Float = 0
}

nonisolated struct SearchResults: Equatable, Sendable {
    struct Group: Identifiable, Equatable, Sendable { var id: SearchGroup; var hits: [SearchHit]; var total: Int }
    var query = ""
    var groups: [Group] = []
    var total: Int { groups.reduce(0) { $0 + $1.total } }

    /// By their best hit; ties in the order of the kinds.
    mutating func arrange() {
        func best(_ g: Group) -> Float { (g.hits.first?.score ?? 0) * g.id.weight }
        let order = Dictionary(uniqueKeysWithValues: SearchGroup.allCases.enumerated().map { ($1, $0) })
        groups.sort { (best($0), order[$1.id]!) > (best($1), order[$0.id]!) }
    }
}

/// The documents and how a query runs over them; all of it off the main thread.
actor SearchIndex {
    static let shared = SearchIndex()

    private struct Doc { var prep: PreparedDoc; var hit: SearchHit; var isKnown = false }
    private var library: [Doc] = []
    private var names: [Doc] = []
    /// Titles of the media servers: they know no pinyin and forgive no typos.
    private var served: [Doc] = []
    private var servedWords = Vocabulary()
    private var words = Vocabulary()
    private var nameWords = Vocabulary()
    private var known = Set<String>()
    private(set) var genres: [String] = []

    // MARK: Building

    func setLibrary(_ works: [Work], metas list: [API.SearchMeta], scraped: Bool) {
        words = Vocabulary()
        let metas = Dictionary(list.map { ($0.key, $0) }, uniquingKeysWith: { _, b in b })
        var docs: [Doc] = [], count: [String: Int] = [:]
        known = []
        var people: [String: (works: Set<String>, image: String, directs: Bool)] = [:]

        func titles(_ m: API.SearchMeta?, own: String, shown: String) -> [SearchField] {
            var f = [SearchField.title(shown)]
            if let m {
                if !m.title.isEmpty, m.title != shown { f.append(.title(m.title, 0.95)) }
                if !m.originalTitle.isEmpty, m.originalTitle != shown { f.append(.title(m.originalTitle, 0.85)) }
            }
            if !own.isEmpty, own != shown { f.append(.title(own, 0.8)) }
            return f
        }
        func crew(_ m: API.SearchMeta?) -> [SearchField] {
            guard let m else { return [] }
            return m.directors.prefix(3).map { .title($0, 0.62) } + m.cast.prefix(8).map { .title($0, 0.6) } + (m.genres.isEmpty ? [] : [SearchField(m.genres.joined(separator: " "), 0.45)])
        }

        for w in works {
            for f in w.files { known.insert(Works.fileKey(f)) }
            let first = w.sample
            let m = w.files.lazy.compactMap { metas[Works.fileKey($0)] }.first
            // Without a match as its page says it: "银翼杀手2049 (2017)" is of 2017.
            let plain = API.MediaItem.split(first.title)
            let own = w.isShow ? w.folders.first?.name ?? first.title : plain.year > 0 ? plain.title : first.title
            let shown = scraped && m?.title.isEmpty == false ? m!.title : own
            let year = m?.year ?? (plain.year > 0 ? plain.year : first.year)
            if let m {
                for g in m.genres { count[g, default: 0] += 1 }
                for (n, name) in m.cast.prefix(8).enumerated() where !name.isEmpty {
                    var p = people[name] ?? ([], "", false)
                    p.works.insert(w.id)
                    if p.image.isEmpty, n < m.castImages.count { p.image = m.castImages[n] }
                    people[name] = p
                }
                for name in m.directors where !name.isEmpty { var p = people[name] ?? ([], "", false); p.works.insert(w.id); p.directs = true; people[name] = p }
            }
            let original = m.map { $0.originalTitle == shown ? "" : $0.originalTitle } ?? ""
            var fields = titles(m, own: own, shown: shown) + crew(m)
            if !w.isShow { fields += w.files.map { SearchField(Self.name($0.path), 0.3, fuzzy: true) } }
            docs.append(Doc(prep: PreparedDoc(fields, year: year, season: w.isShow ? 0 : m?.season ?? 0, episode: w.isShow ? 0 : m?.episode ?? 0, readsNumbers: m == nil && !w.isShow, vocabulary: words),
                            hit: SearchHit(id: w.id, group: w.isShow ? .series : .films, title: shown, sub: w.isShow ? L("search.episodesCount", ["count": w.files.count]) : original,
                                           side: year > 0 ? String(year) : "", image: first.posterUrl.isEmpty ? m?.posterUrl ?? "" : first.posterUrl, target: .work(w))))
            guard w.isShow else { continue }
            for f in w.files {
                let e = metas[Works.fileKey(f)]
                let code = e.map { $0.season + $0.episode > 0 ? String(format: "S%02dE%02d", $0.season, $0.episode) : "" } ?? f.episodeLabel
                let title = e?.episodeTitle.isEmpty == false ? e!.episodeTitle : Self.name(f.path)
                docs.append(Doc(prep: PreparedDoc([.title(e?.episodeTitle ?? ""), .title(shown, 0.55, context: true), .title(m?.originalTitle ?? "", 0.5, context: true), SearchField(Self.name(f.path), 0.35, fuzzy: true)],
                                                  year: e?.year ?? 0, season: e?.season ?? 0, episode: e?.episode ?? 0, readsNumbers: e == nil, vocabulary: words),
                                hit: SearchHit(id: "episode/" + Works.fileKey(f), group: .episodes, title: title, sub: [shown, code].filter { !$0.isEmpty }.joined(separator: "  "),
                                               image: [e?.stillUrl ?? "", e?.posterUrl ?? "", f.posterUrl].first { !$0.isEmpty } ?? "", target: .episode(f))))
            }
        }
        for (name, p) in people {
            docs.append(Doc(prep: PreparedDoc([.title(name)], vocabulary: words),
                            hit: SearchHit(id: "person/" + name, group: .people, title: name, sub: L(p.directs ? "search.personDirector" : "search.personWorks", ["count": p.works.count]), image: p.image, target: .person(name))))
        }
        library = docs
        genres = count.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        for i in names.indices { names[i].isKnown = isKnown(names[i].hit) }
    }

    func setServed(_ items: [(item: API.MSItem, hit: SearchHit)]) {
        servedWords = Vocabulary()
        served = items.map { i, hit in
            Doc(prep: PreparedDoc([.title(i.name), .title(i.originalTitle, 0.85), SearchField(i.genres.joined(separator: " "), 0.45)], year: i.year, vocabulary: servedWords), hit: hit)
        }
    }

    private var roots: [String: (name: String, server: String, root: String)] = [:]

    /// The names of files and folders on the shares; `sources` by "srv:<id>".
    func setFiles(_ index: API.SearchFiles, sources: [String: (name: String, server: String, root: String)]) {
        nameWords = Vocabulary()
        roots = sources
        names = index.rows.compactMap { r in
            guard r.count >= 3, let n = r[0].double.map(Int.init), index.sources.indices.contains(n), let s = sources[index.sources[n]], let path = r[1].string else { return nil }
            let folder = r[2].double == 1, name = Self.name(path)
            let parent = path.split { $0 == "/" || $0 == "\\" }.dropLast().joined(separator: "/")
            var d = Doc(prep: PreparedDoc([.title(name), SearchField(parent, 0.3)], readsNumbers: true, vocabulary: nameWords),
                        hit: SearchHit(id: "file/\(index.sources[n])/\(path)", group: folder ? .folders : .files, title: name, sub: [s.name, parent].filter { !$0.isEmpty }.joined(separator: "  "),
                                       target: .file(SearchFile(source: index.sources[n], path: path, isFolder: folder))))
            d.isKnown = isKnown(d.hit)
            return d
        }
    }

    /// A file the library shows already.
    private func isKnown(_ h: SearchHit) -> Bool {
        guard case .file(let f) = h.target, !f.isFolder, let s = roots[f.source] else { return false }
        return known.contains(s.server + "|" + (s.root + f.path))
    }

    static func name(_ p: String) -> String {
        let n = p.split(separator: "?").first?.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? p
        return p.lowercased().hasPrefix("http") ? n.removingPercentEncoding ?? n : n
    }

    // MARK: Asking

    func run(_ text: String, scope: SearchScope, limit: Int) -> SearchResults {
        let q = SearchQuery(text)
        var out = SearchResults(query: text)
        guard !q.isEmpty else { return out }
        var found: [SearchGroup: [SearchHit]] = [:]
        func look(_ docs: [Doc], _ v: Vocabulary) {
            let d = SearchMatch.Distances(q, v)
            for (n, doc) in docs.enumerated() where scope.has(doc.hit.group) && !(doc.isKnown && scope == .all) {
                if n % 2048 == 0, Task.isCancelled { return }
                let s = SearchMatch.score(doc.prep, q, d)
                if s > 0 { var h = doc.hit; h.score = s; found[h.group, default: []].append(h) }
            }
        }
        look(library, words)
        look(names, nameWords)
        look(served, servedWords)
        for (g, hits) in found {
            let sorted = hits.sorted { ($0.score, $1.title.count, $1.title) > ($1.score, $0.title.count, $0.title) }
            out.groups.append(.init(id: g, hits: Array(sorted.prefix(limit)), total: hits.count))
        }
        out.arrange()
        return out
    }

    /// The titles and years of the library: what TMDB finds of them isn't offered again.
    func has(_ c: API.Candidate) -> Bool {
        let key = (c.kind == "tv" ? "show|" : "film|") + WorkKey.of(source: c.source, id: c.id, title: c.title, year: c.year)
        return library.contains { $0.hit.id == key }
    }
}
