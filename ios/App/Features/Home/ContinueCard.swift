import SwiftUI

/// One of 继续观看: its page, and a mark that goes on at once.
struct ContinueCard: View {
    let entry: ContinueEntry
    @Environment(PlayerSession.self) private var session
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model

    var body: some View {
        let zoom = "continue/" + entry.id
        switch entry.content {
        case .server(let raw):
            let i = MediaServers.shared.live(raw)
            card(i.cardTitle, i.isEpisode ? i.episodeLabel : "", i.wideImage.isEmpty ? i.posterUrl : i.wideImage, zoom) { session.play(i) } open: { router.push(.item(i), zoom: zoom) } menu: {
                Button { session.play(i) } label: { Label(L("detail.resume"), icon: .play) }
                Button { session.play(i, fromStart: true) } label: { Label(L("detail.fromStart"), icon: .rotateCcw) }
                Button { router.push(.item(i), zoom: zoom) } label: { Label(L("home.openPage"), icon: .info) }
                InfoButton(.item(i))
                Section {
                    Button { MediaServers.shared.setPlayed(i, true) } label: { Label(L("ms.markPlayed"), icon: .eye) }
                    remove
                }
            }
        case .file(let raw):
            let i = MetaStore.shared.dressed(raw)
            let m = MetaStore.shared.known(raw)
            let isEpisode = m?.kind == "tv" && model.settings.showScrapedTitle
            let work = LibraryStore.shared.work(of: raw)
            card(isEpisode ? m!.title : i.title, i.episodeLabel, i.backdropUrl.isEmpty ? i.posterUrl : i.backdropUrl, logo: m?.wideLogo ?? "", zoom) { session.play(file: raw) } open: { router.push(.file(raw), zoom: zoom) } menu: {
                Button { session.play(file: raw) } label: { Label(L(entry.isNext ? "common.play" : "detail.resume"), icon: .play) }
                if !entry.isNext { Button { session.play(file: raw, fromStart: true) } label: { Label(L("detail.fromStart"), icon: .rotateCcw) } }
                Button { router.push(.file(work?.routeItem ?? raw), zoom: zoom) } label: { Label(L("home.openPage"), icon: .info) }
                InfoButton(.file(raw))
                Section {
                    Button { model.setWatched([raw], true) } label: { Label(L("ms.markPlayed"), icon: .eye) }
                    remove
                }
            }
        }
    }

    private var remove: some View {
        Button(role: .destructive) { withMotion(.layout) { HomeLayout.shared.dismiss(entry.id) } } label: { Label(L("home.removeFromContinue"), icon: .x) }
    }

    private func card(_ title: String, _ episode: String, _ image: String, logo: String = "", _ zoom: String, play: @escaping () -> Void, open: @escaping () -> Void, @ViewBuilder menu: () -> some View) -> some View {
        let rest = entry.isNext ? L("home.nextEpisode") : entry.left > 0 ? Clock.left(entry.left) : ""
        return MediaCard(.thumb, title, subtitle: [episode, rest].filter { !$0.isEmpty }.joined(separator: "  "),
                         artwork: Artwork(image: image, progress: entry.progress, logo: logo), zoom: zoom, play: play, action: open, menu: menu)
            .hoverEffect(.lift)
    }
}
