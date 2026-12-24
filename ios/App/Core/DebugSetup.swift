#if DEBUG
import Foundation

/// For tests and pictures, only in debug builds:
///   -fresh            starts with an empty data folder
///   -lab [SMB,…]      adds the servers of ios/testlab (all, or the ones named)
///                     IPTV adds the lab's channels
///   -home             shows the lab's folders of films and series on the home page, and the media servers' libraries
///   -guide            the first run's guide comes as in a release build; with any
///                     other argument alone it stays away
///   -show <server>/<name>   opens the page of that film, series or library of a media server;
///                     files:<name> of a film or show made of files, history, favorites, library
enum DebugSetup {
    static var isFresh: Bool { CommandLine.arguments.contains("-fresh") }

    /// Every test starts with arguments, and wants the app and not its guide.
    static var keepsGuideAway: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        let own = CommandLine.arguments.dropFirst().filter { a in a.hasPrefix("-") && !["-Apple", "-NS", "-UI"].contains { a.hasPrefix($0) } }
        return !own.isEmpty && !own.contains("-guide")
    }

    static func clear() throws {
        guard isFresh else { return }
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        for d in ["data", "player"] { try? FileManager.default.removeItem(at: base.appending(path: d)) }
        try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "library"))
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
    }

    static func servers() async throws {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-lab") else { return }
        let named = i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1].split(separator: ",").map(String.init) : ["SMB", "WebDAV", "NFS", "SFTP", "FTP", "Jellyfin"]
        for p in named {
            if p == "IPTV" {
                var tv = API.Source()
                (tv.name, tv.url) = ("Lab IPTV", args.firstIndex(of: "-live-url").map { args[$0 + 1] } ?? "http://127.0.0.1:18800/playlist.m3u")
                if try await Backend.shared.iptvGetData().sources.isEmpty { _ = try await Backend.shared.iptvSaveSource(tv) }
                continue
            }
            var s = API.MountServer()
            (s.id, s.name, s.protocol, s.host, s.username, s.password) = ("lab-" + p.lowercased(), "Lab " + p, p, "127.0.0.1", "test", "test123")
            switch p {
            case "SMB": (s.port, s.path) = (18445, "/media")
            case "WebDAV": (s.port, s.path, s.scheme) = (18080, "/dav", "http")
            case "NFS": (s.port, s.mountPort, s.path) = (12049, 12049, "/media")
            case "SFTP": (s.port, s.path) = (12022, "/media")
            case "FTP": (s.port, s.scheme) = (12021, "ftp")
            case "Jellyfin": (s.port, s.scheme) = (18096, "http")
            case "Emby": (s.port, s.scheme) = (18196, "http")
            case "Plex": (s.port, s.scheme, s.password) = (13240, "http", "lab-plex-token")
            default: continue
            }
            if args.contains("-home"), ["SMB", "NFS"].contains(p) { s.libraryPaths = ["/电影", "/剧集", "/动漫"] }
            s = try await Backend.shared.upsertServer(s)
            if args.contains("-home"), ["Jellyfin", "Emby", "Plex"].contains(p), let h = try? await Backend.shared.msHome(s.id) {
                s.libraryPaths = h.views.filter { $0.collectionType != "homevideos" }.map { "/" + $0.id }
                _ = try await Backend.shared.upsertServer(s)
            }
        }
    }

    private static var hasShown = false

    /// `-show`: straight to a page, once the data is there.
    static func show() async {
        guard !hasShown else { return }
        hasShown = true
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-show"), i + 1 < args.count else { return }
        let what = args[i + 1], router = Router.shared
        switch what {
        case "history": router.go(.library, .history)
        case "favorites": router.go(.library, .favorites)
        case "library": router.go(.library)
        case "browse": router.go(.files)
        case "live": await LiveStore.shared.show()
        case let f where f.hasPrefix("files:"):
            await LibraryStore.shared.load()
            for _ in 0..<40 {
                let name = String(f.dropFirst(6))
                if let w = LibraryStore.shared.shelves.lazy.flatMap(\.works).first(where: { $0.sample.path.contains(name) || $0.folders.contains { $0.path.contains(name) } }) { router.go(.home, .file(w.routeItem)); return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        default:
            let parts = what.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return }
            if let v = try? await Backend.shared.msHome(parts[0]).views.first(where: { $0.name == parts[1] }) { router.go(.home, .library(server: parts[0], item: v)); return }
            var q = API.MSQuery()
            (q.search, q.recursive, q.types) = (parts[1], true, ["Movie", "Series", "Episode", "BoxSet", "MusicAlbum", "MusicArtist"])
            if let f = try? await Backend.shared.msItems(parts[0], q: q).items.first { router.go(.home, .item(f)) }
        }
    }
}
#endif
