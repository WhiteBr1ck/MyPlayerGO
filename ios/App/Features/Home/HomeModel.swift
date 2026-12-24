import SwiftUI

/// Something on a shelf, from a server or from files.
enum Tile: Identifiable, Hashable {
    case server(API.MSItem), work(Work)
    var id: String { switch self { case .server(let i): i.serverId + "/" + i.id; case .work(let w): w.id } }
}

struct TileCard: View {
    let tile: Tile
    var shape: CardShape = .poster
    let space: String
    var body: some View {
        switch tile {
        case .server(let i): ServerCard(item: i, shape: shape, space: space)
        case .work(let w): WorkCard(work: w, shape: shape, space: space)
        }
    }
}

/// A library on the home page, or one that could be.
struct HomeShelf: Identifiable, Hashable {
    enum Source: Hashable { case server(API.MSItem), files(LibraryStore.Shelf) }
    var id: String
    var name: String
    /// The server's name, when there are several.
    var place = ""
    var source: Source

    var icon: IconName { switch source { case .server(let v): v.icon; case .files(let s): s.shortcut.isEmpty ? .folder : .smartphone } }
    var shape: CardShape { if case .server(let v) = source { v.collectionType == "music" ? .square : v.collectionType == "homevideos" ? .thumb : .poster } else { .poster } }
    var tiles: [Tile] {
        switch source {
        case .server(let v): MediaServers.shared.newest(v).map(Tile.server)
        case .files(let s): s.works.prefix(40).map(Tile.work)
        }
    }
    var route: Route { switch source { case .server(let v): .library(server: v.serverId, item: v); case .files(let s): .files(s) } }
}

extension Route {
    /// The wall of a folder's films.
    static func files(_ s: LibraryStore.Shelf) -> Route {
        var i = API.MSItem()
        (i.type, i.id, i.name) = ("files", s.id, s.name)
        return .library(server: "", item: i)
    }
}

/// What the home page shows, put together from the stores.
enum HomeContent {
    /// The media server the home shows: the one chosen last, else the first.
    static func current(_ model: AppModel) -> API.MountServer? {
        model.mediaServers.first { $0.id == HomeLayout.shared.server } ?? model.mediaServers.first
    }

    /// Every library the user added, in their order.
    static func shelves(_ model: AppModel, layout: HomeLayout = .shared) -> [HomeShelf] {
        layout.arranged(libraries(model).filter { isAdded($0, model) }) { $0.id }
    }

    /// Every library there is: what the servers have, and the folders.
    static func libraries(_ model: AppModel) -> [HomeShelf] {
        // The libraries of the chosen server come first.
        let now = isMerged ? nil : current(model)?.id, servers = model.mediaServers.filter { $0.id == now } + model.mediaServers.filter { $0.id != now }
        var out: [HomeShelf] = []
        for s in servers {
            for v in MediaServers.shared.home(s.id).value?.views ?? [] {
                out.append(HomeShelf(id: "server|\(s.id)|\(v.id)", name: v.name, place: s.displayName, source: .server(v)))
            }
        }
        out += LibraryStore.shared.shelves.map { HomeShelf(id: $0.id, name: $0.name, place: model.server($0.server)?.displayName ?? "", source: .files($0)) }
        return out
    }

    static func isAdded(_ s: HomeShelf, _ model: AppModel) -> Bool {
        if case .server(let v) = s.source { isMerged || isCurrent(v, model) || model.isOnHome(v.serverId, "/" + v.id) } else { true }
    }

    /// Of the chosen server: there by itself, and hidden rather than removed.
    static func isCurrent(_ v: API.MSItem, _ model: AppModel) -> Bool { isMerged || v.serverId == current(model)?.id }

    /// 媒体中心: every server at once.
    static var isMerged: Bool { Preferences.shared.homeStyle == .media }

    static func resume(_ model: AppModel) -> [API.MSItem] { interleaved(model.mediaServers.map { MediaServers.shared.home($0.id).value?.resume.map(MediaServers.shared.live) ?? [] }) }
    static func nextUp(_ model: AppModel) -> [API.MSItem] {
        interleaved((isMerged ? model.mediaServers : [current(model)].compactMap { $0 }).map { MediaServers.shared.home($0.id).value?.nextUp.map(MediaServers.shared.live).filter { !$0.played && $0.progress == 0 } ?? [] })
    }

    static func goOn(_ model: AppModel) -> [ContinueEntry] {
        _ = LibraryStore.shared.matchVersion
        return Array(Continue.entries(history: model.history, library: .shared, resume: resume(model), servers: model.servers, dismissed: HomeLayout.shared.dismissed).prefix(24))
    }

    static func favorites(_ model: AppModel) -> [Tile] {
        let served = interleaved(model.mediaServers.map { MediaServers.shared.home($0.id).value?.favorites.map(MediaServers.shared.live).filter(\.favorite) ?? [] })
        return served.map(Tile.server) + files(model.favoriteIds)
    }

    /// Favourites among the files: each film or show once.
    static func files(_ ids: Set<String>) -> [Tile] {
        guard !ids.isEmpty else { return [] }
        var seen = Set<String>(), out: [Tile] = []
        for s in LibraryStore.shared.shelves { for w in s.works where w.files.contains(where: { ids.contains($0.id) }) && seen.insert(w.id).inserted { out.append(.work(w)) } }
        return out
    }

    /// Takes turns: each server's first, then each one's second …
    static func interleaved<T>(_ lists: [[T]]) -> [T] {
        var out: [T] = []
        for i in 0..<(lists.map(\.count).max() ?? 0) { for l in lists where i < l.count { out.append(l[i]) } }
        return out
    }
}
