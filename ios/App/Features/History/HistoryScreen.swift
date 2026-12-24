import SwiftUI

/// What was played, by day.
struct HistoryScreen: View {
    @Environment(AppModel.self) private var model
    @State private var asksClear = false

    var body: some View {
        Group {
            if model.history.isEmpty { EmptyState(.history, L("history.emptyTitle")) } else { list }
        }
        .navigationTitle(L("nav.history")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.history.isEmpty {
                ToolbarItem(placement: .primaryAction) { Button { asksClear = true } label: { Label(L("history.clearHistory"), icon: .trash) }.accessibilityIdentifier("history.clear") }
            }
        }
        .confirmationDialog(L("history.clearAsk"), isPresented: $asksClear, titleVisibility: .visible) {
            Button(L("history.clearHistory"), role: .destructive) { save([]) }
        }
    }

    private var list: some View {
        List {
            ForEach(Self.days(model.history), id: \.label) { d in
                Section(d.label) {
                    ForEach(d.entries, id: \.self) { h in
                        HistoryRow(entry: h) { remove(h) }
                            .swipeActions { Button(role: .destructive) { remove(h) } label: { Label(L("common.remove"), icon: .trash) }.tint(.red) }
                    }
                }
            }
        }
        .kitForm()
        .refreshable { await model.refresh() }
        .accessibilityIdentifier("history")
    }

    private func remove(_ h: API.HistoryEntry) { save(model.history.filter { $0 != h }) }
    private func save(_ l: [API.HistoryEntry]) {
        Task { do { try await model.saveHistory(l) } catch { Toast.error(error.localizedDescription) } }
    }

    struct Day { var label: String; var entries: [API.HistoryEntry] }

    /// Today, yesterday, each day of the week, then by month.
    static func days(_ all: [API.HistoryEntry], now: Date = .now) -> [Day] {
        let cal = Calendar.current, locale = Language.shared.code.locale
        var out: [Day] = []
        for h in all.sorted(by: { $0.playedAt > $1.playedAt }) {
            let d = Date(timeIntervalSince1970: Double(h.playedAt) / 1000)
            let ago = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 0
            let label = switch ago {
            case ...0: L("history.today")
            case 1: L("history.yesterday")
            case 2..<7: d.formatted(.dateTime.weekday(.wide).locale(locale))
            default: d.formatted(cal.isDate(d, equalTo: now, toGranularity: .year) ? .dateTime.month(.wide).day().locale(locale) : .dateTime.year().month(.wide).locale(locale))
            }
            if out.last?.label == label { out[out.count - 1].entries.append(h) } else { out.append(Day(label: label, entries: [h])) }
        }
        return out
    }
}

/// How an entry of the history is shown, and what a tap does.
struct HistoryLook {
    let entry: API.HistoryEntry
    let raw: API.MediaItem
    let title: String, episode: String, image: String
    /// The lettering on `image`, where that has none.
    let logo: String
    let progress: Double
    var isDone: Bool { progress > Continue.done }
    var rest: String { isDone ? L("history.watched") : entry.durationSec > 0 ? Clock.left(Int(entry.durationSec - entry.positionSec)) : L("history.played") }

    init(_ entry: API.HistoryEntry) {
        let model = AppModel.shared
        self.entry = entry
        raw = LibraryStore.shared.item(id: entry.mediaId, path: entry.path) ?? API.MediaItem(history: entry)
        let m = MetaStore.shared.slot(for: raw).meta, i = raw.dressed(with: m)
        let isEpisode = m?.kind == "tv" && (m?.episode ?? 0) > 0 && model.settings.showScrapedTitle
        title = isEpisode ? m!.title : i.title
        episode = isEpisode ? [i.episodeLabel, m!.episodeTitle].filter { !$0.isEmpty }.joined(separator: "  ") : ""
        progress = entry.durationSec > 0 ? min(1, entry.positionSec / entry.durationSec) : 0
        // The server's own picture of an item it played.
        var served = ""
        if !entry.remoteId.isEmpty, model.server(entry.serverId)?.isMediaServer == true {
            func part(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
            served = "\(model.gatewayBase)/proxy/image/\(part(entry.serverId))/\(part(entry.remoteId))?type=Backdrop&w=480"
        }
        logo = served.isEmpty ? m?.wideLogo ?? "" : ""
        image = [served, m?.stillUrl ?? "", i.backdropUrl, i.posterUrl].first { !$0.isEmpty } ?? ""
    }

    private var isServed: Bool { !entry.remoteId.isEmpty && AppModel.shared.server(entry.serverId)?.isMediaServer == true }

    /// A server's item plays through its server, which knows the place.
    func play(_ session: PlayerSession) {
        guard isServed else { session.play(file: raw); return }
        Task { do { session.play(try await Backend.shared.msItem(entry.serverId, id: entry.remoteId)) } catch { Toast.error(error.localizedDescription) } }
    }

    var info: MediaInfoTarget {
        guard isServed else { return .file(raw) }
        var i = raw.serverItem
        (i.id, i.serverId, i.name) = (entry.remoteId, entry.serverId, title)
        return .item(i)
    }

    /// Its page on the server, with the server's people and episodes.
    func open(_ router: Router) {
        guard isServed else { router.push(.file(raw)); return }
        Task { do { router.push(.item(try await Backend.shared.msItem(entry.serverId, id: entry.remoteId))) } catch { Toast.error(error.localizedDescription) } }
    }
}

struct HistoryMenu: View {
    let look: HistoryLook
    let remove: () -> Void
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    var body: some View {
        Button { look.play(session) } label: { Label(L(look.isDone ? "common.play" : "detail.resume"), icon: .play) }
        if !look.raw.isAudio { Button { Task { await Tickets.shared.offer(TicketSource(look.entry)) } } label: { Label(L("ticket.make"), icon: .ticket) } }
        if !look.raw.isAudio {
            Button { look.open(router) } label: { Label(L("home.openPage"), icon: .info) }
            InfoButton(look.info)
        }
        Section { Button(role: .destructive, action: remove) { Label(L("history.removeFromHistory"), icon: .trash) } }
    }
}

private struct HistoryRow: View {
    let entry: API.HistoryEntry
    let remove: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(PlayerSession.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let h = HistoryLook(entry)
        Button { h.raw.isAudio ? h.play(session) : h.open(router) } label: {
            HStack(spacing: 14) {
                Artwork(image: h.image, shape: .thumb, icon: h.raw.isAudio ? .music : .film, progress: h.isDone ? 0 : h.progress, watched: h.isDone, radius: Radius.thumb).frame(width: type.isAccessibilitySize ? 84 : 112)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: h.title).font(.system(.subheadline, weight: .medium)).foregroundStyle(.ink1).lineLimit(2)
                    if !h.episode.isEmpty { Text(verbatim: h.episode).font(.footnote).foregroundStyle(.ink2).lineLimit(1) }
                    HStack(spacing: 10) {
                        Text(verbatim: h.rest)
                        if let s = model.server(entry.serverId) { Text(verbatim: s.displayName) }
                    }
                    .font(.caption).foregroundStyle(.ink3).lineLimit(1).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .accessibilityElement(children: .combine)
        .overlay(alignment: .leading) {
            if !h.raw.isAudio {
                Button { h.play(session) } label: { PlayMark().frame(width: type.isAccessibilitySize ? 84 : 112, height: 62).contentShape(.rect) }
                    .buttonStyle(PressStyle(scale: 0.88)).accessibilityLabel(L("detail.playAria", ["title": h.title])).accessibilityIdentifier("history.play")
            }
        }
        .contextMenu { HistoryMenu(look: h, remove: remove) }
    }
}

/// Favourites of the files and of every media server, as a wall.
struct FavoritesScreen: View {
    @Environment(AppModel.self) private var model
    @State private var served: [String: [API.MSItem]] = [:]
    @State private var hasLoaded = false
    @State private var errors: [String] = []

    var body: some View {
        let live = MediaServers.shared
        let tiles = HomeContent.interleaved(model.mediaServers.map { (served[$0.id] ?? []).map(live.live).filter(\.favorite) }).map(Tile.server) + HomeContent.files(model.favoriteIds)
        let films = tiles.filter { !$0.isEpisode }, episodes = tiles.filter(\.isEpisode)
        Group {
            if tiles.isEmpty, hasLoaded, errors.isEmpty { EmptyState(.heart, L("favorites.emptyTitle")) } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(errors, id: \.self) { ErrorLine($0).padding(.horizontal, Space.l) }
                        if tiles.isEmpty, !hasLoaded { GridSkeleton() }
                        if !films.isEmpty { PosterGrid(items: films) { TileCard(tile: $0, space: "favorites") } }
                        if !episodes.isEmpty { Shelf(L("common.episode"), .thumb, items: episodes) { TileCard(tile: $0, shape: .thumb, space: "favorites") } }
                    }
                    .padding(.vertical, Space.m)
                }
                .refreshable { await load() }
            }
        }
        .navigationTitle(L("nav.favorites")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        await LibraryStore.shared.load()
        var failed: [String] = []
        for s in model.mediaServers {
            var q = API.MSQuery()
            (q.filters, q.recursive, q.types, q.sortBy, q.limit) = (["favorite"], true, ["Movie", "Series", "Episode", "BoxSet"], "name", 500)
            do {
                let l = try await MediaServers.shared.items(s.id, q).items
                if l != served[s.id] { withMotion(.fade) { served[s.id] = l } }
            } catch is CancellationError { return } catch { failed.append("\(s.displayName): \(error.localizedDescription)") }
        }
        withMotion(.fade) { hasLoaded = true; errors = failed }
    }
}

extension Tile { fileprivate var isEpisode: Bool { if case .server(let i) = self { i.isEpisode } else { false } } }
