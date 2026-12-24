import SwiftUI

/// A film, series, episode or album of a media server, in the shape of its
/// row. A press opens its page; in 继续观看 it plays.
struct ServerCard: View {
    let item: API.MSItem
    var shape: CardShape = .poster
    /// Where the card stands: the zoom needs a place of its own.
    let space: String
    /// Episodes among their own: number and title instead of the series.
    var amongEpisodes = false
    @Environment(Router.self) private var router

    private var zoom: String { "\(space)/\(item.serverId)/\(item.id)" }

    var body: some View {
        let i = MediaServers.shared.live(item)
        let title = amongEpisodes ? (i.index > 0 ? "\(i.index). \(i.name)" : i.name) : i.cardTitle
        MediaCard(shape, title, subtitle: amongEpisodes ? Clock.runtime(i.runtimeSec) : i.cardSubtitle,
                  artwork: Artwork(image: shape == .thumb ? (i.wideImage.isEmpty ? i.posterUrl : i.wideImage) : i.posterUrl, icon: i.icon,
                                   progress: i.progress, watched: i.played, count: i.isFolder && !i.played ? i.unplayedCount : 0),
                  zoom: zoom) { router.push(.item(i), zoom: zoom) } menu: { ServerMenu(item: i, zoom: zoom) }
            .hoverEffect(.lift)
    }
}

extension API.MSItem {
    var icon: IconName {
        switch type {
        case "Series", "Season", "Episode": .tv
        case "BoxSet": .layers
        case "MusicAlbum": .album
        case "MusicArtist": .micVocal
        case "Audio": .music
        case "Person": .user
        default:
            switch collectionType { case "tvshows": .tv; case "music": .music; case "boxsets": .layers; case "homevideos": .video; default: .film }
        }
    }
}

/// What can be done with an item of a media server.
struct ServerMenu: View {
    let item: API.MSItem
    var zoom: String?
    /// On the item's own page there is no way to it.
    var opens = true
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        let i = MediaServers.shared.live(item)
        if i.isPlayable {
            Button { session.play(i) } label: { Label(L(i.progress > 0 ? "detail.resume" : i.type == "Series" ? "ms.playNextEp" : "common.play"), icon: .play) }
            if i.progress > 0 { Button { session.play(i, fromStart: true) } label: { Label(L("detail.fromStart"), icon: .rotateCcw) } }
        }
        if opens { Button { router.push(.item(i), zoom: zoom) } label: { Label(L("home.openPage"), icon: .info) } }
        if i.isPlayable, i.type != "Series", i.type != "Season", !i.isMusic { InfoButton(.item(i)) }
        if i.isEpisode, !i.seriesId.isEmpty { Button { router.push(.item(i.series)) } label: { Label(L("detail.goToSeries"), icon: .tv) } }
        Section {
            if !i.isMusic { Button { MediaServers.shared.setPlayed(i, !i.played) } label: { Label(L(i.played ? "ms.markUnplayed" : "ms.markPlayed"), icon: i.played ? .eyeOff : .eye) } }
            Button { MediaServers.shared.setFavorite(i, !i.favorite) } label: { Label(L(i.favorite ? "detail.unfavorite" : "detail.favorite"), icon: i.favorite ? .heartMinus : .heart) }
            if let m = i.playItem, !i.isMusic { Button { model.download([m]) } label: { Label(L("common.download"), icon: .download) } }
        }
    }
}

extension API.MSItem {
    /// The series of an episode or season, as far as the episode tells it.
    var series: API.MSItem {
        var s = API.MSItem()
        (s.id, s.serverId, s.type, s.name) = (seriesId, serverId, "Series", seriesName.isEmpty ? name : seriesName)
        (s.logoUrl, s.backdropUrl, s.seasonId) = (logoUrl, isEpisode ? backdropUrl : "", type == "Season" ? id : seasonId)
        return s
    }
}

/// A film or show made of files.
struct WorkCard: View {
    let work: Work
    var shape: CardShape = .poster
    let space: String
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale

    var body: some View {
        let sample = work.sample
        let meta = MetaStore.shared.slot(for: sample).meta
        let zoom = space + "/" + work.id
        let look = WorkLook(work, meta: meta, cover: work.folders.first.flatMap { FolderCovers.shared.slot(.init(kind: $0.kind, id: $0.id), $0.path).cover?.posterUrl })
        let seen = work.isShow ? work.files.count { model.isWatched($0) } : 0
        MediaCard(shape, look.title, subtitle: look.subtitle,
                  artwork: Artwork(image: shape == .thumb ? look.wide : look.poster, icon: work.isShow ? .tv : .film,
                                   progress: work.isShow ? 0 : watching(sample), watched: work.isShow ? seen == work.files.count : model.isWatched(sample),
                                   count: work.isShow ? work.files.count - seen : 0, logo: shape == .thumb ? look.logo : ""),
                  zoom: zoom) { router.push(.file(work.routeItem), zoom: zoom) } menu: { WorkMenu(work: work, zoom: zoom) }
            .hoverEffect(.lift)
            .onAppear { if let f = work.folders.first { FolderCovers.shared.want(.init(kind: f.kind, id: f.id), f.path) } }
    }

    private func watching(_ i: API.MediaItem) -> Double {
        let p = model.progress(of: i)
        return p > 0.02 && p < Continue.done ? p : 0
    }
}

/// Title and pictures of a work.
struct WorkLook {
    var title: String, subtitle: String, poster: String, wide: String
    /// The lettering on `wide`.
    var logo = ""

    init(_ w: Work, meta: API.MetaView?, cover: String?) {
        let i = w.sample.dressed(with: meta)
        let own = AppModel.shared.settings.showScrapedTitle
        logo = meta?.wideLogo ?? ""
        if w.isShow {
            let folder = w.folders.first
            title = own && meta?.kind == "tv" && !(meta?.title.isEmpty ?? true) ? meta!.title : folder?.name ?? i.title
            subtitle = L("detail.series.episodesCount", ["count": w.files.count])
            poster = [meta?.custom == true ? meta!.posterUrl : "", cover ?? "", meta?.posterUrl ?? "", w.sample.posterUrl].first { !$0.isEmpty } ?? ""
            wide = [meta?.backdropUrl ?? "", w.sample.backdropUrl].first { !$0.isEmpty } ?? poster
        } else {
            title = i.title
            subtitle = i.year > 0 ? String(i.year) : ""
            poster = i.posterUrl
            wide = i.backdropUrl.isEmpty ? i.posterUrl : i.backdropUrl
        }
    }
}

struct WorkMenu: View {
    let work: Work
    var zoom: String?
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        let next = work.isShow ? model.nextEpisode(work.files) : work.sample
        let all = work.files.allSatisfy { model.isWatched($0) }
        Button { session.play(file: next, in: work.isShow ? work.files : []) } label: { Label(L("common.play"), icon: .play) }
        Button { router.push(.file(work.routeItem), zoom: zoom) } label: { Label(L("home.openPage"), icon: .info) }
        if !work.isShow { InfoButton(.file(work.sample)) }
        Section {
            Button { model.setWatched(work.files, !all) } label: { Label(L(all ? "ms.markUnplayed" : "ms.markPlayed"), icon: all ? .eyeOff : .eye) }
            let fav = model.isFavorite(work.sample.id)
            Button { model.toggleFavorite(work.sample.id) } label: { Label(L(fav ? "detail.unfavorite" : "detail.favorite"), icon: fav ? .heartMinus : .heart) }
            if model.canDownload(work.sample) { Button { model.download(work.isShow ? work.files : [work.sample]) } label: { Label(L("common.download"), icon: .download) } }
        }
    }
}

extension AppModel {
    /// The episode to go on with: the one left half way last, else the one
    /// after the last watched, else the first.
    func nextEpisode(_ files: [API.MediaItem]) -> API.MediaItem {
        let at = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        if let h = history.filter({ at[$0.path] != nil && $0.durationSec > 0 && $0.positionSec > $0.durationSec * 0.02 && $0.positionSec < $0.durationSec * Continue.done }).max(by: { $0.playedAt < $1.playedAt }) { return at[h.path]! }
        guard let last = files.lastIndex(where: { isWatched($0) || progress(of: $0) >= Continue.done }), last + 1 < files.count else { return files.first ?? API.MediaItem() }
        return files[last + 1]
    }
}
