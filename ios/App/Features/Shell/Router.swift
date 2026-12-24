import Foundation
import Observation
import SwiftUI

enum AppTab: Hashable {
    case home, library, files, live, search
    /// In the iPad's sidebar.
    case server(String), folder(String)
}

/// A place in a tab. What each one shows is in `Screens.swift`.
enum Route: Hashable {
    /// A server's start page (media server) or root folder (file server).
    case server(String)
    /// A folder on a file server; `path` as the backend writes it.
    case folder(server: String, path: String)
    /// A folder on this device.
    case shortcut(String, path: String)
    /// A library of a media server, or a genre in it.
    case library(server: String, item: API.MSItem, genre: String = "")
    /// A film, series, season or album of a media server. What the list knows of
    /// it shows at once.
    case item(API.MSItem)
    case person(server: String, id: String, name: String)
    /// A film or series put together from files.
    case file(API.MediaItem)
    /// The page of this very file, picked in its folder: not of the version
    /// that was seen last.
    case picked(API.MediaItem)
    case history, favorites, downloads, servers, tickets
}

enum SheetRoute: Identifiable, Hashable {
    case addServer
    case editServer(String)
    case speedTest(SpeedTarget)
    case mediaInfo(MediaInfoTarget)
    var id: Self { self }
}

/// Where the app is. Every feature pushes here:
/// `@Environment(Router.self) var router` … `router.push(.item(film), zoom: "films/\(film.id)")`.
@Observable
final class Router {
    static let shared = Router()

    /// A route and the picture it grew out of.
    struct Entry: Hashable { var route: Route; var zoom: String?; var id = UUID() }
    /// Pages whose content was exchanged since they opened.
    private var exchanged: [UUID: Route] = [:]
    /// What a page shows now.
    func now(_ e: Entry) -> Route { exchanged[e.id] ?? e.route }

    var tab = AppTab.home
    var paths: [AppTab: [Entry]] = [:]
    var sheet: SheetRoute?
    var showsSettings = false
    var settingsPath: [SettingsPage] = []
    /// The row a page of the settings scrolls to.
    @ObservationIgnored var settingsFocus: String?
    /// How many pages with something to play are on the screen, and the menu
    /// bar's word to play it.
    var pagesToPlay = 0
    var playAsked = 0
    /// What the search field holds.
    var query = ""

    /// Plays a file or address; set by the app when the player is there.
    @ObservationIgnored var play: ((_ path: String, _ title: String) -> Void)? {
        didSet { if let u = waiting, play != nil { waiting = nil; open(url: u) } }
    }
    @ObservationIgnored var addSubtitle: ((URL) -> Bool)?
    @ObservationIgnored private var waiting: URL?
    /// The file another app handed over stays readable while it plays.
    @ObservationIgnored private var opened: URL?

    func path(of tab: AppTab) -> Binding<[Entry]> {
        Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 }
    }

    /// Which tabs show now; the shell keeps it. Nothing goes to one that doesn't.
    @ObservationIgnored var isShown: (AppTab) -> Bool = { _ in true }

    /// `tab`, or the first one there is.
    private func place(_ tab: AppTab) -> AppTab { isShown(tab) ? tab : [.home, .library, .files, .search, .live].first(where: isShown) ?? tab }

    /// Leaves a tab that is gone (直播 without its last source, a removed server).
    func settle() { let t = place(tab); if t != tab { tab = t } }

    /// Shows `route` in the current tab. `zoom` is the id of its `zoomSource`.
    func push(_ route: Route, zoom: String? = nil) {
        settle()
        if let e = paths[tab]?.last, Self.isAnother(route, of: now(e)) {
            // Another episode comes into the page that is open: one step back is the series.
            exchanged = exchanged.filter { k, _ in paths.values.contains { $0.contains { $0.id == k } } }
            withMotion(.layout) { exchanged[e.id] = route }
            return
        }
        paths[tab, default: []].append(Entry(route: route, zoom: zoom))
    }

    private static func isAnother(_ new: Route, of open: Route) -> Bool {
        switch (new, open) {
        case (.item(let a), .item(let b)): return a.isEpisode && b.isEpisode
        case (.file(let a), .file(let b)), (.file(let a), .picked(let b)):
            guard a.kind != Work.showKind, b.kind != Work.showKind, a.path != b.path, let w = LibraryStore.shared.work(of: a), w.isShow else { return false }
            return LibraryStore.shared.work(of: b)?.id == w.id
        default: return false
        }
    }

    func pop() { if paths[tab]?.isEmpty == false { paths[tab]!.removeLast() } }

    /// To a tab, at its start or at `route`.
    func go(_ wanted: AppTab, _ route: Route? = nil) {
        let tab = place(wanted == .library && route.map(isAmongFiles) == true ? .files : wanted)
        paths[tab] = route.map { [Entry(route: $0)] } ?? []
        self.tab = tab
        showsSettings = false
        sheet = nil
    }

    /// What was added has a tab of its own, 媒体库.
    private func isAmongFiles(_ r: Route) -> Bool {
        switch r {
        case .server, .folder, .shortcut, .servers: true
        default: false
        }
    }

    func openSettings(_ page: SettingsPage? = nil) {
        settingsPath = page.map { [$0] } ?? []
        showsSettings = true
    }

    // MARK: From outside

    /// `myplayergo://settings/subtitles`, `…://server/<id>`,
    /// `…://search?q=…`, `…://play?url=https://…`, and files of other apps.
    func open(url: URL) {
        // A link may start the app: it waits until the backend is there.
        guard play != nil else { waiting = url; return }
        if url.isFileURL { openFile(url); return }
        guard url.scheme == "myplayergo" else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let rest = url.pathComponents.filter { $0 != "/" }
        switch url.host() {
        case "home": go(.home)
        case "library": go(.library)
        case "files": go(.files)
        case "search": self.query = query.first { $0.name == "q" }?.value ?? ""; go(.search)
        case "settings": openSettings(rest.first.flatMap { SettingsPage(rawValue: $0) })
        case "server": if let id = rest.first { go(.library, .server(id)) }
        case "history": go(.library, .history)
        case "favorites": go(.library, .favorites)
        case "downloads": go(.library, .downloads)
        case "tickets": go(.library, .tickets)
        case "play":
            // Only addresses of the net: a web page may not point into the device.
            guard let s = query.first(where: { $0.name == "url" })?.value, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased()) else { return }
            play?(s, query.first { $0.name == "title" }?.value ?? "")
        default: break
        }
    }

    private func openFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        if ["srt", "vtt", "ass", "ssa"].contains(url.pathExtension.lowercased()) {
            if addSubtitle?(url) != true {
                if access { url.stopAccessingSecurityScopedResource() }
                Toast.error(L("shell.subtitleNeedsVideo"))
            }
            return
        }
        opened?.stopAccessingSecurityScopedResource()
        opened = access ? url : nil
        OpenedFiles.shared.remember(url)
        play?(url.path, "")
    }
}
