import SwiftUI

/// A media server's own start page: what goes on, what is new, its libraries.
struct ServerHomeScreen: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var width
    @State private var size = CGSize(width: 402, height: 874)
    @State private var side = EdgeInsets()
    @State private var fold: CGFloat?
    @Environment(\.sideBarEdge) private var barEdge
    @State private var edge = BoardEdge()
    private let hero = HomeHero(), around = Surroundings()

    var body: some View {
        let home = MediaServers.shared.home(id)
        let name = model.server(id)?.displayName ?? ""
        let state: Loadable<API.MSHome> = home.value.map { .loaded($0) } ?? home.error.map { .failed($0) } ?? .loading
        LoadingContent(state, retry: { Task { await MediaServers.shared.refresh(id) } }) { h in page(h) } skeleton: {
            KitBoard("server.waits", rows: [BoardRow(waiting: "1", .thumb), BoardRow(waiting: "2", .poster)], around: around, hero: hero([], height: heroHeight, isWide: size.width > 660, side: side, waits: true), edge: edge, refresh: {}).ignoresSafeArea()
        }
        .modifier(BarOverArt(edge: edge, title: name))
        .toolbar {
            MoreItem(edge: barEdge) {
                Button { router.sheet = .speedTest(.init(label: name, server: id)) } label: { Label(L("servers.speedTest"), icon: .gauge) }
                Button { router.sheet = .editServer(id) } label: { Label(L("browser.editConnection"), icon: .pencil) }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.pageSize } action: { size = $0 }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets.sides } action: { side = $0 }
        .onGeometryChange(for: CGFloat?.self) { $0.bookFold } action: { x in withMotion(.layout) { fold = x } }
        .task { await MediaServers.shared.refresh(id, olderThan: 30) }
        .onChange(of: model.history.first?.playedAt) { Task { try? await Task.sleep(for: .seconds(1.2)); await MediaServers.shared.refreshContinue(id) } }
    }

    private var heroHeight: CGFloat { size.width > size.height ? max(300, size.height * 0.78) : width == .regular ? size.height * 0.46 : min(size.height * 0.62, size.width * 1.3) }

    private func page(_ h: API.MSHome) -> some View {
        let live = MediaServers.shared
        let resume = h.resume.map(live.live).filter { !$0.played }, next = h.nextUp.map(live.live).filter { n in !n.played && !resume.contains { $0.id == n.id } }, liked = h.favorites.map(live.live).filter(\.favorite)
        let heroes = h.featured.filter { !$0.backdropUrl.isEmpty }.prefix(6).compactMap { HeroItem(.server($0)) }
        var rows: [BoardRow] = []
        if !h.views.isEmpty { rows.append(BoardRow("libraries", L("library.libraries"), .thumb, items: h.views) { LibraryCard(view: $0) }) }
        if !resume.isEmpty { rows.append(BoardRow("resume", L("home.continueWatching"), .thumb, items: resume, more: { list(.resume, L("home.continueWatching")) }) { ServerCard(item: $0, shape: .thumb, space: "resume") }) }
        if !next.isEmpty { rows.append(BoardRow("nextup", L("home.mediaCenter.nextUp"), .thumb, items: next) { ServerCard(item: $0, shape: .thumb, space: "nextup") }) }
        for s in h.latest where !s.items.isEmpty {
            let shape: CardShape = s.view.collectionType == "homevideos" ? .thumb : .poster
            rows.append(BoardRow("latest" + s.view.id, L("home.mediaCenter.recentlyAddedIn", ["name": s.view.name]), shape, items: s.items, more: { router.push(.library(server: id, item: s.view)) }) { ServerCard(item: $0, shape: shape, space: "latest" + s.view.id) })
        }
        if !liked.isEmpty { rows.append(BoardRow("liked", L("nav.favorites"), items: liked, more: { list(.favorites, L("nav.favorites")) }) { ServerCard(item: $0, space: "liked") }) }
        return KitBoard("server.home", rows: rows, around: around, hero: hero(Array(heroes), height: heroHeight, isWide: size.width > 660, side: side, fold: fold), edge: edge, refresh: { await MediaServers.shared.refresh(id, all: true) })
            .ignoresSafeArea()
            .lightStatusBar(until: edge, !heroes.isEmpty)
            .task(id: heroes.map(\.image)) { ImageStore.shared.prefetch(heroes.map(\.image), pixels: 1800) }
    }

    private func list(_ k: API.MSItem.ListKind, _ name: String) { router.push(.library(server: id, item: .list(k, server: id, name: name))) }
}

/// The picture is under the bar: its buttons are dark and the name waits.
private struct BarOverArt: ViewModifier {
    let edge: BoardEdge, title: String
    func body(content: Content) -> some View { content.titleAfterArt(title, edge.isPast).toolbarColorScheme(edge.isPast ? nil : .dark, for: .navigationBar) }
}

/// A library with its picture and what it holds.
struct LibraryCard: View {
    let view: API.MSItem
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    var body: some View {
        let on = model.isOnHome(view.serverId, "/" + view.id)
        MediaCard(.thumb, view.name, subtitle: view.libraryCount, artwork: Artwork(image: view.posterUrl.isEmpty ? view.wideImage : view.posterUrl, icon: view.icon)) {
            router.push(.library(server: view.serverId, item: view))
        } menu: {
            Button { model.setOnHome(view.serverId, "/" + view.id, !on) } label: { Label(L(on ? "menus.removeFromHome" : "home.addTo"), icon: .home) }
        }
        .hoverEffect(.lift)
        .accessibilityIdentifier("library." + view.name)
    }
}

/// An actor or director: who they are, and what the server has of them. Without
/// a server only the name is known: every media server is asked for it, and the
/// films among the files are there too.
struct PersonScreen: View {
    let server: String, id: String, name: String
    /// Of files.
    @State private var own: [Work] = []
    @State private var picture = ""
    @State private var person: API.MSPerson?
    @State private var works: [API.MSItem]?
    @State private var error: String?
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header.padding(.horizontal, Space.margin(width))
                if let error { ErrorLine(error).padding(.horizontal, Space.margin(width)) }
                if let works {
                    if works.isEmpty, own.isEmpty { EmptyState(.film, L("ms.personEmpty")).padding(.top, 40) }
                    group(L("common.movie"), works.filter { $0.type != "Series" })
                    group(L("common.series"), works.filter { $0.type == "Series" })
                    if !own.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(L("person.files")).padding(.horizontal, Space.margin(width))
                            PosterGrid(items: own) { WorkCard(work: $0, space: "person") }
                        }
                    }
                }
            }
            .padding(.vertical, Space.l)
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if works == nil { await load() } }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(.control)
                if let u = person.map({ $0.imageUrl.isEmpty ? picture : $0.imageUrl }) ?? (picture.isEmpty ? nil : picture), !u.isEmpty { RemoteImage(u, icon: .user, alignment: .top) } else { Text(verbatim: String(name.prefix(1))).font(.system(size: 52, weight: .semibold)).foregroundStyle(.ink3) }
            }
            .frame(width: 148, height: 148).clipShape(.circle)
            VStack(spacing: 4) {
                Text(verbatim: person?.name.isEmpty == false ? person!.name : name).font(.pageTitle).foregroundStyle(.ink1)
                ForEach(facts, id: \.self) { Text(verbatim: $0).font(.subheadline).foregroundStyle(.ink2) }
            }
            .multilineTextAlignment(.center)
            if let o = person?.overview.paragraphs, !o.isEmpty { ExpandableText(o, lines: 4).font(.callout).lineSpacing(3).foregroundStyle(.ink2).frame(maxWidth: 720).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity)
        .motion(.fade, value: person)
    }

    private var facts: [String] {
        guard let p = person else { return [] }
        let age = Self.age(p.born, p.died)
        var out: [String] = []
        if !p.born.isEmpty { out.append(age > 0 && p.died.isEmpty ? L("ms.bornAge", ["date": p.born, "age": age]) : L("ms.born", ["date": p.born])) }
        if !p.died.isEmpty { out.append(age > 0 ? L("ms.diedAge", ["date": p.died, "age": age]) : L("ms.died", ["date": p.died])) }
        if !p.birthplace.isEmpty { out.append(p.birthplace) }
        return out
    }

    static func age(_ born: String, _ died: String) -> Int {
        let f = DateFormatter()
        (f.dateFormat, f.locale, f.timeZone) = ("yyyy-MM-dd", Locale(identifier: "en_US_POSIX"), .gmt)
        guard let b = f.date(from: born) else { return 0 }
        let y = Calendar.current.dateComponents([.year], from: b, to: f.date(from: died) ?? .now).year ?? 0
        return y > 0 && y < 130 ? y : 0
    }

    @ViewBuilder private func group(_ title: String, _ l: [API.MSItem]) -> some View {
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title).padding(.horizontal, Space.margin(width))
                PosterGrid(items: l) { ServerCard(item: $0, space: "person") }
            }
        }
    }

    private func load() async {
        guard !server.isEmpty else { await find(); return }
        var q = API.MSQuery()
        (q.personIds, q.recursive, q.types, q.sortBy, q.sortOrder, q.limit) = ([id], true, ["Movie", "Series"], "premiere", "desc", 300)
        async let p = try? Backend.shared.msPerson(server, id: id)
        do {
            let l = try await MediaServers.shared.items(server, q).items
            withMotion(.fade) { works = l }
        } catch is CancellationError {} catch { if works == nil { withMotion(.fade) { self.error = error.localizedDescription } } }
        if let p = await p { withMotion(.fade) { person = p } }
    }

    /// By the name: each server has a person of its own for it.
    private func find() async {
        let name = name, wanted = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        async let metas = try? Backend.shared.searchMetaAll()
        var found: [(person: API.MSPerson?, works: [API.MSItem])] = [], failed: [String] = []
        await withTaskGroup(of: (API.MSPerson?, [API.MSItem], String?).self) { g in
            for s in AppModel.shared.mediaServers {
                let id = s.id, title = s.displayName
                g.addTask {
                    do {
                        var ask = API.MSQuery()
                        (ask.search, ask.types, ask.recursive, ask.limit) = (name, ["Person"], true, 20)
                        let who = try await Backend.shared.msItems(id, q: ask).items.filter { $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) == wanted }.map(\.id)
                        guard !who.isEmpty else { return (nil, [], nil) }
                        var q = API.MSQuery()
                        (q.personIds, q.recursive, q.types, q.sortBy, q.sortOrder, q.limit) = (who, true, ["Movie", "Series"], "premiere", "desc", 300)
                        let works = try await MediaServers.shared.items(id, q).items
                        return (try? await Backend.shared.msPerson(id, id: who[0]), works, nil)
                    } catch { return (nil, [], title + ": " + error.localizedDescription) }
                }
            }
            for await (p, w, e) in g { if let e { failed.append(e) } else { found.append((p, w)) } }
        }
        guard !Task.isCancelled else { return }
        // Of files: whose match names them.
        var keys = Set<String>(), image = ""
        for m in await metas ?? [] {
            if let n = m.cast.firstIndex(of: name) { keys.insert(m.key); if image.isEmpty, n < m.castImages.count { image = m.castImages[n] } } else if m.directors.contains(name) { keys.insert(m.key) }
        }
        let files = LibraryStore.shared.allWorks.filter { w in w.files.contains { keys.contains(Works.fileKey($0)) } }.sorted { $0.added > $1.added }
        let best = found.compactMap(\.person).max { ($0.overview.count, $0.imageUrl.count) < ($1.overview.count, $1.imageUrl.count) }
        withMotion(.fade) {
            works = HomeContent.interleaved(found.map(\.works)); own = files; picture = image
            if let best { person = best }
            error = found.isEmpty && files.isEmpty ? failed.first : nil
        }
    }
}

extension String {
    /// Biographies come with empty lines and indents of every kind.
    nonisolated var paragraphs: String { split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n") }
}
