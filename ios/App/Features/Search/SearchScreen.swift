import SwiftUI

struct SearchScreen: View {
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    @Environment(PlayerSession.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    @State private var online: API.Candidate?
    /// A few of the library in today's order; those with a picture show.
    @State private var drawn: [Tile] = []
    private let search = SearchModel.shared

    var body: some View {
        @Bindable var router = router
        let isEmpty = router.query.trimmingCharacters(in: .whitespaces).isEmpty
        ZStack {
            if isEmpty { before.transition(.opacity) } else { found.transition(.opacity) }
        }
        .motion(.fade, value: isEmpty)
        .navigationTitle(L("common.search"))
        .searchable(text: $router.query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("search.prompt"))
        .autocorrectionDisabled().textInputAutocapitalization(.never)
        .onSubmit(of: .search) { search.remember(router.query) }
        .onChange(of: router.query, initial: true) { _, q in search.ask(q) }
        .task { await search.start() }
        .task(id: LibraryStore.shared.matchVersion) { await search.build() }
        .task(id: LibraryStore.shared.shelves.map(\.works.count)) { drawn = Self.draw(LibraryStore.shared.shelves.flatMap(\.works).map(Tile.work), 60) }
        .sheet(item: $online) { OnlineSheet(candidate: $0) }
    }

    // MARK: Before typing

    private var before: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                if !search.recent.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            SectionTitle(L("search.recent"))
                            Spacer()
                            Button(L("search.clearRecent")) { search.forget(nil) }.font(.subheadline).foregroundStyle(.ink2)
                        }
                        ForEach(search.recent.prefix(8), id: \.self) { r in
                            Button { router.query = r } label: {
                                HStack(spacing: 14) {
                                    Icon(.history, size: 20).foregroundStyle(.ink3)
                                    Text(verbatim: r).foregroundStyle(.ink1).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 46).contentShape(.rect)
                            }
                            .buttonStyle(PressStyle(scale: 0.99))
                            .contextMenu { Button(role: .destructive) { search.forget(r) } label: { Label(L("search.removeRecent"), icon: .x) } }
                        }
                    }
                    .padding(.horizontal, Space.margin(width))
                }
                if !search.genres.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle(L("search.genres"))
                        ChipFlow(items: search.genres.map { g in .init(name: g) { router.query = g } })
                    }
                    .padding(.horizontal, Space.margin(width))
                }
                let picks = suggestions
                if !picks.isEmpty { Shelf(L("search.suggestions"), items: picks) { TileCard(tile: $0, space: "suggested") } }
                if search.recent.isEmpty, search.genres.isEmpty, picks.isEmpty { EmptyState(.search, L("search.pageEmptyTitle")).padding(.top, 140) }
            }
            .padding(.vertical, Space.m)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    /// A few of the library, others every day, and only what has a poster: a
    /// match that isn't known yet is asked for by looking.
    private var suggestions: [Tile] {
        let served = model.mediaServers.flatMap { MediaServers.shared.home($0.id).value?.featured ?? [] }.filter { !$0.posterUrl.isEmpty }.map(Tile.server)
        let files = drawn.filter { t in
            guard case .work(let w) = t else { return false }
            return !WorkLook(w, meta: MetaStore.shared.slot(for: w.sample).meta, cover: nil).poster.isEmpty
        }
        let all = Self.draw(served + files, 14)
        return all.count > 2 ? all : []
    }

    /// Everybody has a number of the day, whatever else is in the list: one more
    /// film doesn't shuffle the others.
    static func draw(_ all: [Tile], _ n: Int, day: Int = Int(Date.now.timeIntervalSince1970 / 86_400)) -> [Tile] {
        func number(_ s: String) -> UInt64 { (s + "\(day)").utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
        return Array(all.map { ($0, number($0.id)) }.sorted { $0.1 < $1.1 }.prefix(n).map(\.0))
    }

    // MARK: Results

    private var found: some View {
        let r = search.results
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                ForEach(r.groups) { g in ResultGroup(group: g, scope: search.scope, query: r.query, open: open) }
                if !search.waiting.isEmpty {
                    HStack(spacing: 10) {
                        Spinner(size: 18)
                        Text(verbatim: L("search.searchingRemote", ["names": search.waiting.sorted().joined(separator: L("common.listSep"))]))
                    }
                    .font(.footnote).foregroundStyle(.ink3).padding(.horizontal, Space.margin(width)).transition(.opacity)
                } else if r.groups.isEmpty, r.query == router.query.trimmingCharacters(in: .whitespacesAndNewlines) {
                    EmptyState(.searchX, L("search.noResults", ["query": r.query]) + "\n" + L("search.noResultsHint"), action: search.scope == .all ? nil : L("search.tryAll")) { search.scope = .all }.padding(.top, 100)
                }
                ForEach(search.errors, id: \.self) { ErrorLine($0).padding(.horizontal, Space.margin(width)) }
            }
            .padding(.vertical, Space.m)
        }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaBar(edge: .top, spacing: 0) { ScopeBar(search: search) }
        .accessibilityIdentifier("search.results")
    }

    private func open(_ h: SearchHit) {
        search.remember(router.query)
        switch h.target {
        case .work(let w): router.push(.file(w.routeItem), zoom: "found/" + h.id)
        case .episode(let f): router.push(.file(f))
        case .person(let name): router.push(.person(server: "", id: "", name: name))
        case .server(let i): router.push(i.type == "Person" ? .person(server: i.serverId, id: i.id, name: i.name) : .item(i), zoom: "found/" + h.id)
        case .online(let c): online = c
        case .file(let f): open(f)
        case .channel(let c): session.playChannel(c.asChannel, group: "")
        case .setting(let page, let key): router.settingsFocus = key; router.openSettings(page)
        }
    }

    private func open(_ f: SearchFile) {
        let id = String(f.source.drop { $0 != ":" }.dropFirst()), isServer = f.source.hasPrefix("srv:")
        if f.isFolder { router.push(isServer ? .folder(server: id, path: f.path) : .shortcut(id, path: f.path)); return }
        Task {
            do { router.push(.file(try await Backend.shared.searchResolveFile(f.source, p: f.path))) } catch { Toast.error(error.localizedDescription) }
        }
    }
}

/// Where to look. The system's own row lies on the results when the word wasn't
/// typed but came from a genre, a recent search or a link (iOS 27.2).
private struct ScopeBar: View {
    let search: SearchModel
    @Environment(\.accent) private var accent
    @Environment(\.horizontalSizeClass) private var width
    @Namespace private var space

    private func title(_ s: SearchScope) -> String { L(s == .online ? "search.scopeOnline" : s == .servers ? "search.scopeServers" : "search.scope.\(s.rawValue)") }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(search.scopes, id: \.self) { s in
                    let on = s == search.scope
                    Button {
                        guard !on else { return }
                        Haptics.select()
                        withMotion(.glide) { search.scope = s }
                    } label: {
                        Text(verbatim: title(s))
                            .font(.system(.subheadline, weight: .medium)).lineLimit(1)
                            .foregroundStyle(on ? accent.onColor : .ink1)
                            .padding(.horizontal, 14).frame(minHeight: 34)
                            .background {
                                ZStack {
                                    // Solid: results pass under it.
                                    Capsule().fill(.canvas).overlay { Capsule().fill(.control) }
                                    if on { Capsule().fill(accent.color).matchedGeometryEffect(id: "bed", in: space) }
                                }
                            }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("scope.\(s.rawValue)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, Space.margin(width), for: .scrollContent)
        .padding(.vertical, 8)
    }
}

private struct ResultGroup: View {
    let group: SearchResults.Group
    let scope: SearchScope
    let query: String
    let open: (SearchHit) -> Void
    @State private var showsAll = false
    @Environment(\.horizontalSizeClass) private var width

    private var title: String { group.id == .online ? "TMDB" : L("search.group.\(group.id.rawValue)") }

    var body: some View {
        switch group.id {
        case .films, .series, .servers, .online:
            // Looked for alone they fill the page.
            if scope == .all || group.hits.count < 4 { Shelf(title, items: group.hits) { card($0) } } else {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title).padding(.horizontal, Space.margin(width))
                    PosterGrid(items: group.hits, image: { $0.image }) { card($0) }
                }
            }
        case .people:
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(title).padding(.horizontal, Space.margin(width))
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(group.hits) { h in
                            Button { open(h) } label: { PersonFace(person: .init(id: h.id, name: h.title, role: h.sub, image: h.image)) }.buttonStyle(PressStyle())
                        }
                    }
                }
                .contentMargins(.horizontal, Space.margin(width), for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled()
            }
        case .episodes, .files, .folders, .channels, .settings:
            let few = scope == .all ? 4 : 40
            let q = SearchQuery(query)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionTitle(title)
                    Spacer()
                    if group.hits.count > few {
                        Button { withMotion(.layout) { showsAll.toggle() } } label: { Text(verbatim: showsAll ? L("search.showLess") : L("search.showAllCount", ["count": group.hits.count])).font(.subheadline).foregroundStyle(.ink2).contentTransition(.opacity) }
                    }
                }
                ForEach(showsAll ? group.hits : Array(group.hits.prefix(few))) { h in
                    Button { open(h) } label: { ResultRow(hit: h, query: q) }.buttonStyle(PressStyle(scale: 0.99)).accessibilityIdentifier("hit." + h.title)
                }
            }
            .padding(.horizontal, Space.margin(width))
        }
    }

    @ViewBuilder private func card(_ h: SearchHit) -> some View {
        switch h.target {
        case .work(let w): PosterCard(h.title, subtitle: h.side.isEmpty ? h.sub : h.side, image: h.image, icon: w.isShow ? .tv : .film, zoom: "found/" + h.id) { open(h) } menu: { WorkMenu(work: w) }
        case .server(let i): PosterCard(h.title, subtitle: h.sub, image: h.image, icon: i.icon, zoom: "found/" + h.id) { open(h) } menu: { ServerMenu(item: i) }
        default: PosterCard(h.title, subtitle: h.sub, image: h.image) { open(h) }
        }
    }
}

private struct ResultRow: View {
    let hit: SearchHit
    let query: SearchQuery
    var body: some View {
        HStack(spacing: 14) {
            switch hit.group {
            case .episodes: RemoteImage(hit.image, icon: .tv).frame(width: 92, height: 52).clipShape(.rect(cornerRadius: Radius.thumb))
            case .channels: if case .channel(let c) = hit.target { LogoTile(address: c.logo).frame(width: 64, height: 44) }
            case .settings: if case .setting(let p, _) = hit.target { Icon(p.icon, size: 26).foregroundStyle(.ink2).frame(width: 32) }
            default: Icon(hit.group == .folders ? .folder : .fileVideo, size: 26).foregroundStyle(.ink2).frame(width: 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                Marked(text: hit.title, query: query).foregroundStyle(.ink1).lineLimit(2)
                if !hit.sub.isEmpty { Text(verbatim: hit.sub).font(.footnote).foregroundStyle(.ink3).lineLimit(1).truncationMode(.middle) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7).frame(minHeight: 48).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// What matched stands out.
private struct Marked: View {
    let text: String
    let query: SearchQuery
    var body: some View {
        var s = AttributedString(text)
        for r in SearchMatch.highlight(text, query) {
            let a = text.utf16.index(text.startIndex, offsetBy: r.lowerBound), b = text.utf16.index(text.startIndex, offsetBy: r.upperBound)
            if let x = AttributedString.Index(a, within: s), let y = AttributedString.Index(b, within: s) { s[x..<y].inlinePresentationIntent = .stronglyEmphasized }
        }
        return Text(s)
    }
}

/// A film the library doesn't have.
private struct OnlineSheet: View {
    let candidate: API.Candidate
    @State private var detail: API.MetaView?
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let c = candidate, d = detail
        SheetPage(L("search.onlineTitle")) {
            ScrollView {
                VStack(spacing: 18) {
                    RemoteImage(d?.posterUrl.isEmpty == false ? d!.posterUrl : c.posterUrl, icon: c.kind == "tv" ? .tv : .film).frame(width: 150, height: 225).clipShape(.rect(cornerRadius: Radius.card))
                    VStack(spacing: 6) {
                        Text(verbatim: d?.title ?? c.title).font(.pageTitle).foregroundStyle(.ink1)
                        let original = d?.originalTitle ?? c.originalTitle
                        if !original.isEmpty, original != c.title { Text(verbatim: original).font(.subheadline).foregroundStyle(.ink3) }
                        Lines(spacing: 12, centered: true) {
                            ForEach([c.year > 0 ? String(c.year) : "", L(c.kind == "tv" ? "common.series" : "common.movie"), (d?.runtimeMin ?? 0) > 0 ? Clock.runtime(d!.runtimeMin * 60) : "", (d?.rating ?? 0) > 0 ? String(format: "TMDB %.1f", d!.rating) : "", L("search.notInLibrary")].filter { !$0.isEmpty }, id: \.self) { Text(verbatim: $0) }
                        }
                        .font(.subheadline).foregroundStyle(.ink2)
                    }
                    .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        if SearchModel.shared.scopes.contains(.files) { SoftButton(L("search.findInFiles"), icon: .folderSearch) { dismiss(); SearchModel.shared.scope = .files; router.query = c.originalTitle.isEmpty ? c.title : c.originalTitle } }
                        if ["", "tmdb"].contains(c.source), let u = URL(string: "https://www.themoviedb.org/\(c.kind == "tv" ? "tv" : "movie")/\(c.id)") { SoftButton(L("search.openTmdb"), icon: .externalLink) { openURL(u) } }
                    }
                    let story = d?.overview.isEmpty == false ? d!.overview : c.overview
                    if !story.isEmpty { ExpandableText(story, lines: 8).font(.callout).lineSpacing(3).foregroundStyle(.ink2) }
                    if let cast = d?.cast, !cast.isEmpty { Text(verbatim: L("match.cast", ["names": cast.prefix(6).map(\.name).joined(separator: L("common.listSep"))])).font(.footnote).foregroundStyle(.ink3).frame(maxWidth: .infinity, alignment: .leading) }
                }
                .padding(20)
            }
        }
        .task { if let v = try? await Backend.shared.metaPreview(c.source, kind: c.kind, id: c.id) { withMotion(.fade) { detail = v } } }
    }
}
