import XCTest
@testable import MyPlayerGO

/// Emby and Jellyfin of the lab: what a detail page needs arrives.
final class ServerTests: XCTestCase {
    /// A home comes in parts: at the end every library has its size, and every
    /// one that shows new things its row, in the libraries' order.
    @MainActor func testHomeComesWhole() async throws {
        try await Lab.requireRunning()
        for (proto, port) in [("Emby", 18196), ("Jellyfin", 18096)] {
            var s = Lab.server("Jellyfin")
            (s.id, s.name, s.protocol, s.port) = ("parts-\(proto.lowercased())", proto, proto, port)
            let server = try await Backend.shared.upsertServer(s)
            let top = try await Backend.shared.msHome(server.id)
            XCTAssertTrue(top.needCounts, proto)
            var want = Set(top.latest.map(\.view.id))
            let rest = try await Backend.shared.msLatest(server.id, ids: top.pending)
            for (id, l) in zip(top.pending, rest) where !l.isEmpty { want.insert(id) }
            let home = MediaServers.shared.home(server.id)
            await MediaServers.shared.refresh(server.id, all: true)
            for _ in 0..<100 where home.value?.views.contains(where: { $0.itemCount > 0 }) != true { try await Task.sleep(for: .milliseconds(100)) }
            let v = try XCTUnwrap(home.value)
            XCTAssertEqual(Set(v.latest.map(\.view.id)), want, proto)
            XCTAssertEqual(v.latest.map(\.view.id), v.views.map(\.id).filter(want.contains), "\(proto): the order")
            XCTAssertGreaterThan(v.views.first { $0.collectionType == "movies" }?.itemCount ?? 0, 5, proto)
            // Asked for once more: only the top comes, and nothing is lost.
            await MediaServers.shared.refresh(server.id)
            XCTAssertEqual(home.value?.latest.map(\.view.id), v.latest.map(\.view.id), proto)
            XCTAssertEqual(home.value?.views.map(\.itemCount), v.views.map(\.itemCount), proto)
            await MediaServers.shared.refreshContinue(server.id)
            XCTAssertEqual(home.value?.latest.map(\.view.id), v.latest.map(\.view.id), proto)
            print("PROOF \(proto): \(top.latest.count) rows at once, \(top.pending.count) later, \(v.latest.count) in all")
        }
    }

    func testDetailsOfEveryFilm() async throws {
        try await Lab.requireRunning()
        for (proto, port) in [("Emby", 18196), ("Jellyfin", 18096)] {
            var s = Lab.server("Jellyfin")
            (s.id, s.protocol, s.port) = ("lab-\(proto.lowercased())", proto, port)
            let server = try await Backend.shared.upsertServer(s)
            var q = API.MSQuery()
            q.types = ["Movie"]; q.recursive = true; q.limit = 40
            let page = try await Backend.shared.msItems(server.id, q: q)
            XCTAssertGreaterThan(page.items.count, 5, proto)
            for f in page.items.prefix(12) {
                let d = try await Backend.shared.mediaServerDetail(server.id, itemID: f.id)
                XCTAssertFalse(d.name.isEmpty, proto)
                XCTAssertFalse(d.sources.isEmpty, "\(proto) \(f.name)")
            }
            print("PROOF \(proto): \(page.items.count) films, their details read")
        }
    }

    /// Every usual format is read from a share, whole and small (testlab/make-pictures.sh).
    @MainActor func testPictureFormats() async throws {
        try await Lab.requireRunning()
        let server = try await Backend.shared.upsertServer(Lab.server("SMB"))
        AppModel.shared.receive(try await Backend.shared.getState())
        var l = try await Backend.shared.listDirectory(server.id, path: "/")
        for part in ["照片", "格式 #1 + 50%"] {
            guard let e = l.entries.first(where: { $0.name == part }) else { throw XCTSkip("no \(part)") }
            l = try await Backend.shared.listDirectory(server.id, path: e.path)
        }
        let all = l.images.compactMap(Picture.init)
        XCTAssertEqual(Set(all.map { ($0.title as NSString).pathExtension }), ["jpg", "png", "gif", "heic", "avif", "tiff", "bmp"])
        for p in all {
            let file = try await PictureFiles.file(of: p)
            let f = try XCTUnwrap(PictureFiles.facts(file), p.title)
            XCTAssertEqual([f.size.width, f.size.height], p.title.hasPrefix("lies") ? [240, 320] : [320, 240], p.title)
            XCTAssertEqual(f.moves, p.title.hasSuffix(".gif"), p.title)
            let whole = await PictureFiles.image(file, pixels: nil)
            XCTAssertEqual(whole.map { $0.size.width * $0.scale }, f.size.width, p.title)
            let small = await ImageStore.shared.load(p.thumb, pixels: 120)
            XCTAssertNotNil(small, "\(p.title): no small copy")
        }
    }

    /// What a PC set and this app doesn't show is still there after the phone saved.
    @MainActor func testKeepsWhatAPCSet() async throws {
        let backend = Backend.shared, model = AppModel.shared
        var s = Lab.server("WebDAV")
        (s.id, s.reqRate, s.reqParallel, s.rescan) = ("lab-kept", 2.5, 3, "24h")
        _ = try await backend.upsertServer(s)
        var set = try await backend.getState().settings
        let before = set
        (set.sidebarMain, set.sidebarHide, set.welcomeRecentOff) = (["library", "home"], ["live"], true)
        try await backend.saveSettings(set)
        model.receive(try await backend.getState())
        // The app's own ways of saving.
        var list = model.servers
        let i = try XCTUnwrap(list.firstIndex { $0.id == "lab-kept" })
        list[i].libraryPaths = ["/电影"]
        try await model.saveServers(list)
        model.settings.seekShortSec = model.settings.seekShortSec == 5 ? 6 : 5
        await model.saveNow()
        let now = try await backend.getState()
        let kept = try XCTUnwrap(now.servers.first { $0.id == "lab-kept" })
        XCTAssertEqual(kept.libraryPaths, ["/电影"])
        XCTAssertEqual(kept.reqRate, 2.5); XCTAssertEqual(kept.reqParallel, 3); XCTAssertEqual(kept.rescan, "24h")
        XCTAssertEqual(now.settings.sidebarMain, ["library", "home"]); XCTAssertEqual(now.settings.sidebarHide, ["live"]); XCTAssertTrue(now.settings.welcomeRecentOff)
        try await model.saveServers(now.servers.filter { $0.id != "lab-kept" })
        try await backend.saveSettings(before)
        model.receive(try await backend.getState())
    }

    /// Pulling down reads a server whose folders aren't due yet; a launch doesn't.
    @MainActor func testUserRefreshReadsAnew() async throws {
        try await Lab.requireRunning()
        let folder = URL(filePath: ProcessInfo.processInfo.environment["LAB"] ?? "/nowhere").appending(path: "media/重读")
        guard FileManager.default.isWritableFile(atPath: folder.deletingLastPathComponent().path) else { throw XCTSkip("the lab's folder isn't here") }
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(count: 1000).write(to: folder.appending(path: "First.2001.mkv"))
        var s = Lab.server("WebDAV")
        (s.id, s.rescan, s.libraryPaths) = ("lab-rescan", "manual", ["/重读"])
        let server = try await Backend.shared.upsertServer(s)
        func names(_ l: [API.MediaItem]) -> Set<String> { Set(l.filter { $0.serverId == server.id }.map { ($0.path.removingPercentEncoding! as NSString).lastPathComponent }) }
        let first = names(try await Backend.shared.scanAllSources())
        XCTAssertEqual(first, ["First.2001.mkv"])
        try Data(count: 1000).write(to: folder.appending(path: "Second.2002.mkv"))
        let launch = names(try await Backend.shared.scanAllSources())
        XCTAssertEqual(launch, ["First.2001.mkv"], "read again though it isn't due")
        AppModel.shared.receive(try await Backend.shared.getState())
        await LibraryStore.shared.scan(byUser: true)
        XCTAssertEqual(names(LibraryStore.shared.items), ["First.2001.mkv", "Second.2002.mkv"])
        try await AppModel.shared.saveServers(AppModel.shared.servers.filter { $0.id != server.id })
    }

    /// In no folder a picture stands among the films.
    func testPicturesStayOut() async throws {
        try await Lab.requireRunning()
        for proto in ["SMB", "WebDAV", "NFS", "SFTP", "FTP"] {
            let server = try await Backend.shared.upsertServer(Lab.server(proto))
            for (folder, holds) in [(["照片", "2024 夏天"], 0), (["电影", "Arrival (2016)"], 1)] {
                var l = try await Backend.shared.listDirectory(server.id, path: "/")
                if !l.entries.contains(where: { $0.name == folder[0] }), let share = l.entries.first(where: { $0.kind == "share" }) {
                    l = try await Backend.shared.listDirectory(server.id, path: share.path)
                }
                for part in folder {
                    let e = try XCTUnwrap(l.entries.first { $0.name == part }, "\(proto): no \(part) in \(l.entries.map(\.name))")
                    l = try await Backend.shared.listDirectory(server.id, path: e.path)
                }
                XCTAssertFalse(l.entries.contains { $0.kind == "image" || $0.name.hasSuffix(".jpg") }, "\(proto) \(folder)")
                XCTAssertGreaterThanOrEqual(l.entries.count, holds, "\(proto) \(folder)")
                if holds == 0 { XCTAssertEqual(l.entries.count, 0, "\(proto) \(folder)") }
            }
        }
    }
}
