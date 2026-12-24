import SwiftUI

/// The artists of a music library, above its albums.
struct ArtistsShelf: View {
    let library: API.MSItem
    @State private var artists: [API.MSItem] = []
    @Environment(Router.self) private var router
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if !artists.isEmpty {
                SectionTitle(L("library.artists")).padding(.horizontal, Space.margin(.compact))
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(artists) { a in PersonFace(person: .init(id: a.id, name: a.name, role: "", image: a.posterUrl, route: .item(a)), side: 92) }
                    }
                }
                .contentMargins(.horizontal, Space.margin(.compact), for: .scrollContent)
                .scrollIndicators(.hidden).scrollClipDisabled()
                SectionTitle(L("library.albums")).padding(.horizontal, Space.margin(.compact)).padding(.top, 10)
            }
        }
        .task {
            guard artists.isEmpty else { return }
            var q = API.MSQuery()
            (q.parentId, q.types, q.recursive, q.sortBy, q.limit) = (library.id, ["MusicArtist"], true, "name", 200)
            if let p = try? await MediaServers.shared.items(library.serverId, q) { withMotion(.fade) { artists = p.items } }
        }
    }
}

/// An album: cover, tracks, all of it after each other.
struct AlbumScreen: View {
    let item: API.MSItem
    @State private var tracks: [API.MSItem] = []
    @State private var error: String?
    @Environment(PlayerSession.self) private var session
    @Environment(\.accent) private var accent
    init(_ i: API.MSItem) { item = i }

    var body: some View {
        let i = MediaServers.shared.live(item)
        let discs = Dictionary(grouping: tracks) { max(1, $0.parentIndex) }.sorted { $0.key < $1.key }
        DetailPage(title: i.name, backdrop: "", poster: i.posterUrl, icon: .album, cover: .square, refresh: { await load() }) { l in
            FactLine(facts: [i.year > 0 ? String(i.year) : "", tracks.isEmpty ? "" : L("library.tracks", ["count": tracks.count]), Clock.runtime(tracks.reduce(0) { $0 + $1.runtimeSec })], centered: !l.isWide)
            ActionRow(fills: !l.isWide) {
                PlayButton(title: L("common.play"), wide: !l.isWide) { play(tracks.first) }
            } discs: {
                RoundButton(.shuffle, L("library.shuffle")) { if let t = tracks.randomElement() { play(t); session.setShuffled(true) } }
                HeartButton(isOn: i.favorite) { MediaServers.shared.setFavorite(i, !i.favorite) }
            }
        } content: { l in
            if let error { ErrorLine(error).padding(.horizontal, l.margin) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(discs, id: \.key) { disc, list in
                    if discs.count > 1 { Text(verbatim: L("library.disc", ["n": disc])).font(.section).foregroundStyle(.ink1).padding(.top, 18).padding(.bottom, 6) }
                    ForEach(list) { t in TrackLine(track: t, isPlaying: session.item?.remoteId == t.id) { play(t) } }
                }
            }
            .padding(.horizontal, l.margin)
        }
        .task { await load() }
    }

    private func play(_ t: API.MSItem?) {
        guard let m = t?.playItem else { return }
        session.play(m, in: tracks.compactMap(\.playItem))
    }

    private func load() async {
        var q = API.MSQuery()
        (q.parentId, q.types, q.recursive, q.limit, q.sortBy) = (item.id, ["Audio"], true, 500, "name")
        do {
            let p = try await MediaServers.shared.items(item.serverId, q)
            let sorted = p.items.sorted { ($0.parentIndex, $0.index) < ($1.parentIndex, $1.index) }
            if sorted != tracks { withMotion(.fade) { tracks = sorted } }
        } catch is CancellationError {} catch { if tracks.isEmpty { withMotion(.fade) { self.error = error.localizedDescription } } }
    }
}

private struct TrackLine: View {
    let track: API.MSItem
    let isPlaying: Bool
    let play: () -> Void
    var body: some View {
        Button(action: play) {
            HStack(spacing: 14) {
                ZStack {
                    if isPlaying { Icon(.audioLines, size: 18).foregroundStyle(.ink1).blurFade() } else { Text(verbatim: track.index > 0 ? "\(track.index)" : "").monospacedDigit().foregroundStyle(.ink3).blurFade() }
                }
                .frame(width: 28)
                Text(verbatim: track.name).foregroundStyle(.ink1).fontWeight(isPlaying ? .semibold : .regular).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if track.runtimeSec > 0 { Text(verbatim: Clock.short(track.runtimeSec)).font(.footnote).monospacedDigit().foregroundStyle(.ink3) }
            }
            .font(.callout).padding(.vertical, 12).contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 0.5).padding(.leading, 42) }
        .motion(.quick, value: isPlaying)
        .accessibilityElement(children: .combine)
    }
}

struct ArtistScreen: View {
    let item: API.MSItem
    @State private var albums: [API.MSItem] = []
    init(_ i: API.MSItem) { item = i }
    var body: some View {
        DetailPage(title: item.name, backdrop: item.backdropUrl, poster: item.posterUrl.isEmpty ? albums.first { !$0.posterUrl.isEmpty }?.posterUrl ?? "" : item.posterUrl, logo: item.logoUrl, icon: .micVocal, cover: .square, refresh: { await load() }) { l in
            FactLine(facts: [albums.isEmpty ? "" : L("ms.libItems", ["count": albums.count])], centered: !l.isWide)
        } content: { l in
            Story(tagline: "", text: item.overview, layout: l)
            PosterGrid(.square, items: albums) { ServerCard(item: $0, shape: .square, space: "artist") }
        }
        .task { await load() }
    }
    private func load() async {
        var q = API.MSQuery()
        (q.parentId, q.types, q.recursive, q.limit, q.sortBy, q.sortOrder) = (item.id, ["MusicAlbum"], true, 200, "premiere", "desc")
        if let p = try? await MediaServers.shared.items(item.serverId, q), p.items != albums { withMotion(.fade) { albums = p.items } }
    }
}
