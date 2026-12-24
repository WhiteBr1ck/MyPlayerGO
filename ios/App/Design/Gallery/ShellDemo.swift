#if DEBUG
import SwiftUI

/// Drawn films in the shell's tabs, to look at the shell (`-shell-demo`).
struct ShellDemo: View {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-shell-demo")
    let tab: AppTab
    @Environment(Router.self) private var router

    private struct Film: Identifiable { let id: Int; var title: String { ["流浪地球 2", "Dune: Part Two", "千与千寻", "花样年华", "Oppenheimer", "卧虎藏龙"][id % 6] } }
    private let films = (0..<60).map(Film.init)

    private var title: String {
        switch tab {
        case .home: L("shell.home"); case .library: L("shell.mine"); case .files: L("common.library"); case .live: L("shell.live"); case .search: L("common.search")
        case .server(let s): s; case .folder(let s): s
        }
    }

    var body: some View {
        @Bindable var router = router
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if tab == .home {
                    Shelf(L("home.continueWatching"), .thumb, items: films.prefix(8)) { f in ThumbCard(f.title, subtitle: "S1 E\(f.id + 1)", image: SampleArt.still(f.id), progress: 0.3) {} }
                    Shelf(L("common.movie"), items: films.prefix(12), more: {}) { card($0, "row") }
                }
                PosterGrid(items: films, image: { SampleArt.poster($0.id) }) { card($0, "wall") }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle(title)
        .searchable(if: tab == .search, text: $router.query)
    }

    private func card(_ f: Film, _ place: String) -> some View {
        PosterCard(f.title, subtitle: "\(2000 + f.id)", image: SampleArt.poster(f.id), zoom: "\(place)/\(f.id)") {
            var i = API.MSItem(); i.id = "\(f.id)"; i.name = f.title; i.posterUrl = SampleArt.poster(f.id)
            router.push(.item(i), zoom: "\(place)/\(f.id)")
        }
    }

    struct Detail: View {
        let route: Route
        var body: some View {
            if case .item(let i) = route {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        RemoteImage(i.posterUrl).aspectRatio(2 / 3, contentMode: .fit)
                        VStack(alignment: .leading, spacing: 14) {
                            Text(verbatim: i.name).font(.display)
                            BadgeRow([.init(.resolution, "4K"), .dolbyVision, .atmos])
                            PrimaryButton(L("common.play"), icon: .play, wide: true) {}
                        }
                        .padding(20)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }
        }
    }
}

private extension View {
    @ViewBuilder func searchable(if on: Bool, text: Binding<String>) -> some View { if on { searchable(text: text) } else { self } }
}
#endif
