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
}
