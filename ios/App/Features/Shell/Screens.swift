import SwiftUI

/// What each tab and route shows: one line each, filled in by the feature
/// that has the screen. A tab shows once it is in `tabs`.
enum Screens {
    static let tabs: Set<AppTab> = [.home, .library, .files, .live, .search]

    @ViewBuilder static func tab(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeScreen()
        case .library: MineScreen()
        case .files: SourcesScreen()
        case .live: LiveScreen()
        case .search: SearchScreen()
        case .server(let id): route(.server(id))
        case .folder(let id): route(.shortcut(id, path: ""))
        }
    }

    @ViewBuilder static func route(_ route: Route) -> some View {
        switch route {
        case .server(let id): if AppModel.shared.server(id)?.isMediaServer == true { ServerHomeScreen(id: id) } else { BrowserScreen(.server(id), path: "") }
        case .folder(let id, let path): BrowserScreen(.server(id), path: path)
        case .shortcut(let id, let path): BrowserScreen(.shortcut(id), path: path)
        case .library(let id, let item, let genre): if id.isEmpty { FolderWallScreen(id: item.id, name: item.name) } else { ServerWallScreen(item, genre: genre) }
        case .item(let i): ServerItemScreen(item: i)
        case .person(let server, let id, let name): PersonScreen(server: server, id: id, name: name)
        case .file(let i), .picked(let i): FileItemScreen(item: i, isPicked: route == .picked(i))
        case .history: HistoryScreen()
        case .favorites: FavoritesScreen()
        case .downloads: DownloadsScreen()
        case .tickets: TicketWalletScreen()
        case .servers: SourcesScreen()
        }
    }

    @ViewBuilder static func sheet(_ sheet: SheetRoute) -> some View {
        switch sheet {
        case .addServer: AddSourceSheet()
        case .editServer(let id): EditServerSheet(id: id)
        case .speedTest(let t): SpeedTestSheet(target: t)
        case .mediaInfo(let t): MediaInfoSheet(target: t)
        }
    }
}

extension Screens {
    // The debug build can fill the tabs with pages of the gallery (`-shell-demo`).
    #if DEBUG
    static var shown: Set<AppTab> { ShellDemo.isOn ? [.home, .library, .files, .live, .search] : tabs }
    @ViewBuilder static func content(_ t: AppTab) -> some View { if ShellDemo.isOn { ShellDemo(tab: t) } else { tab(t) } }
    @ViewBuilder static func destination(_ r: Route) -> some View { if ShellDemo.isOn { ShellDemo.Detail(route: r) } else { route(r) } }
    #else
    static var shown: Set<AppTab> { tabs }
    static func content(_ t: AppTab) -> some View { tab(t) }
    static func destination(_ r: Route) -> some View { route(r) }
    #endif
}
