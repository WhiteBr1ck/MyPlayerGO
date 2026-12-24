import UIKit
import XCTest
@testable import MyPlayerGO

@MainActor
final class AccountTests: XCTestCase {
    override func setUp() { Language.shared.code = .chinese }

    func testUsernamesAsTheBackendKeepsThem() {
        XCTAssertEqual(AccountText.username("  Anna Lab! "), "Anna_Lab")
        XCTAssertEqual(AccountText.username("深夜的 海獭"), "深夜的_海獭")
        XCTAssertEqual(AccountText.username("-_-"), "")
        XCTAssertEqual(AccountText.username(String(repeating: "a", count: 60)).count, 40)
    }

    /// 192 pixels, the middle of the picture, small enough to travel.
    func testAvatars() throws {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 600), format: f).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
            UIColor.blue.setFill(); c.fill(CGRect(x: 300, y: 0, width: 600, height: 600))
        }
        let a = try XCTUnwrap(AccountText.avatar(try XCTUnwrap(wide.pngData())))
        let head = "data:image/jpeg;base64,"
        XCTAssertTrue(a.hasPrefix(head))
        let d = try XCTUnwrap(Data(base64Encoded: String(a.dropFirst(head.count)))), i = try XCTUnwrap(UIImage(data: d))
        XCTAssertEqual(i.size, CGSize(width: 192, height: 192))
        XCTAssertLessThan(d.count, 40_000)
        // Blue to the edges: the red sides are cut off.
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(try XCTUnwrap(i.cgImage?.cropping(to: CGRect(x: 2, y: 90, width: 4, height: 4))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertTrue(px[2] > 200 && px[0] < 60, "\(px)")
        XCTAssertNil(AccountText.avatar(Data("no picture".utf8)))
    }

    func testLocations() {
        var s = API.MountServer(); (s.id, s.name) = ("a", "NAS")
        XCTAssertEqual(AccountText.location(.init(server: "a", folder: "/MyPlayerGO/"), [s]), "NAS › /MyPlayerGO")
        XCTAssertTrue(API.LocalProfile(server: "a", folder: "/").hasSyncLocation)
        XCTAssertFalse(API.LocalProfile(server: "a", folder: "/").isCloud)
        XCTAssertNil(API.LocalProfile().syncedAt)
    }

    /// The backend writes the time of the phone, not UTC.
    func testBackendHasTheTimeZone() async throws {
        XCTAssertEqual(Backend.zone, TimeZone.current.identifier)
        for z in ["Asia/Shanghai", "America/New_York", "Nowhere/Land"] { try await Backend.shared.run("HostSetTimeZone", [z]) }
        try await Backend.shared.run("HostSetTimeZone", [Backend.zone])
    }

    /// The network changes in the middle of a sync that nobody asked for: no
    /// error on the page, and it is done again by itself. Asked for, the error shows.
    func testASyncCutOffIsRepeated() async throws {
        try await Lab.requireRunning()
        let model = AppModel.shared, accounts = Accounts.shared
        try await model.load()
        let home = model.activeProfileId, wasOn = model.settings.accountEnabled
        var dav = Lab.server("WebDAV"); dav.id = "cut-dav"
        var me = API.LocalProfile(); (me.name, me.username) = ("Cut", "cut")
        try await accounts.create(me, isFirst: false, copiesSettings: true)
        let mine = model.activeProfileId
        XCTAssertNotEqual(mine, home)
        do {
            _ = try await Backend.shared.upsertServer(dav)
            try await Backend.shared.serverMakeFolder("cut-dav", path: "/labsync-cut")
            model.receive(try await Backend.shared.accountCloudEnable(.init(server: "cut-dav", folder: "/labsync-cut"), mode: "new", username: ""))
            XCTAssertEqual(model.profile?.syncError, "")
            XCTAssertNotNil(model.profile?.syncedAt)
            // The time is the phone's own.
            let f = DateFormatter(); (f.locale, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm")
            let at = try XCTUnwrap(f.date(from: model.profile?.lastSynced ?? ""))
            XCTAssertLessThan(abs(at.timeIntervalSinceNow), 130, model.profile?.lastSynced ?? "")

            // Something to send, on a server that hangs.
            try await model.setFavorite("cut-1", true)
            await Lab.control("proto=webdav&mode=hang")
            var shown: [String] = []
            accounts.leaving(after: [])
            try await until("it syncs", 5) { accounts.isSyncing }
            try await Task.sleep(for: .milliseconds(1500))
            XCTAssertTrue(accounts.isSyncing, "the server didn't hang")
            let cut = Date.now
            try await Backend.shared.hostNetworkChanged()
            try await until("it notices", 60) { accounts.isRetrying }
            print("measured: a cut sync is noticed after \(-cut.timeIntervalSinceNow) s")
            XCTAssertFalse(try XCTUnwrap(model.profile).syncError.isEmpty && !accounts.isRetrying)
            await Lab.control("proto=webdav&mode=ok")
            try await until("it is done again", 60) {
                if let p = model.profile, !accounts.error(of: p).isEmpty { shown.append(p.syncError) }
                return !accounts.isSyncing && !accounts.isRetrying && model.profile?.syncError == ""
            }
            XCTAssertEqual(shown, [])
            XCTAssertGreaterThan(-cut.timeIntervalSinceNow, 3.5, "it wasn't the repeated one")

            // Leaving six times in a row: one runs, one waits, no more.
            var count = 0
            let counter = Task { for await _ in Backend.shared.events(API.Events.accountSynced) { count += 1 } }
            try await Task.sleep(for: .milliseconds(50))
            await Lab.control("proto=webdav&mode=slow&kbps=40")
            for _ in 0..<6 { accounts.leaving(after: []); try await Task.sleep(for: .milliseconds(30)) }
            try await until("they are done", 40) { !accounts.isSyncing }
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertFalse(accounts.isSyncing)
            XCTAssertEqual(count, 2)
            counter.cancel()
            await Lab.control("proto=webdav&mode=ok")
            let there = try await Backend.shared.accountListRemote(.init(server: "cut-dav", folder: "/labsync-cut"))
            XCTAssertEqual(there.map(\.username), ["cut"])

            // 立即同步 says at once what is wrong.
            await Lab.control("proto=webdav&mode=drop")
            do { try await accounts.syncNow(); XCTFail("no error") } catch {}
            XCTAssertFalse(accounts.error(of: try XCTUnwrap(model.profile)).isEmpty)
            await Lab.control("proto=webdav&mode=ok")
            try await accounts.syncNow()
            XCTAssertEqual(accounts.error(of: try XCTUnwrap(model.profile)), "")
        } catch { XCTFail("\(error)") }
        await Lab.control("proto=webdav&mode=ok")
        try await accounts.remove(mine, withCloud: true)
        XCTAssertEqual(model.activeProfileId, home)
        if !wasOn { model.settings.accountEnabled = false; await model.saveNow() }
    }

    func testAWrongExtensionErrorIsPlain() {
        XCTAssertEqual(Extensions.plain("读取扩展列表失败：Get \"https://x\": dial tcp: lookup x: no such host"), L("live.needsNetwork"))
        XCTAssertEqual(Extensions.plain("文件校验失败，请重试"), "文件校验失败，请重试")
    }
}

final class LiveIndexTests: XCTestCase {
    private func channel(_ n: Int, _ name: String, _ group: String, now: String? = nil, stop: Int = 0) -> API.ChannelView {
        var c = API.ChannelView()
        (c.id, c.sourceId, c.number, c.name, c.group) = ("c\(n)", "s", n, name, group)
        if let now { var p = API.Programme(); (p.title, p.start, p.stop) = (now, 0, stop); c.now = p }
        return c
    }

    func testGroupsAndSearch() {
        let i = LiveIndex([channel(1, "湖南卫视", "卫视;综艺", now: "天天向上", stop: 5000), channel(2, "CCTV-1 综合", "央视", now: "新闻", stop: 3000), channel(12, "Café TV", "")])
        XCTAssertEqual(i.groups["s"]?.map(\.name), ["卫视", "综艺", "央视", ""])
        XCTAssertEqual(i.members["grp:s\u{0}综艺"], [0])
        XCTAssertEqual(i.firstEnd, Date(ms: 3000))
        for q in ["hnws", "hunan", "湖南", "天天", "卫视 天天"] { XCTAssertEqual(i.find(q).map(\.id), ["c1"], q) }
        XCTAssertEqual(i.find("cafe").map(\.id), ["c12"])
        XCTAssertEqual(i.find("1").first?.id, "c1", "the number comes first")
        XCTAssertTrue(i.find("nothing").isEmpty)
    }

    func testWhatIsOnMovesOnByItself() {
        var c = channel(1, "a", "", now: "one", stop: 1000)
        var n = API.Programme(); (n.title, n.start, n.stop) = ("two", 1000, 2000); c.next = n
        XCTAssertEqual(c.onAir(at: Date(ms: 500)).now?.title, "one")
        XCTAssertEqual(c.onAir(at: Date(ms: 1500)).now?.title, "two")
        XCTAssertNil(c.onAir(at: Date(ms: 1500)).next)
        XCTAssertNil(c.onAir(at: Date(ms: 2500)).now)
    }

    func testAHugeListIsQuick() {
        let all = (0..<20000).map { channel($0, "频道 \($0)", "组 \($0 % 200)", now: "节目 \($0)", stop: 9000) }
        let t = Date.now, i = LiveIndex(all), made = -t.timeIntervalSinceNow, u = Date.now
        XCTAssertEqual(i.find("pd 19999").count, 1)
        print("measured: index of 20000 channels \(made) s, search \(-u.timeIntervalSinceNow) s")
        XCTAssertLessThan(made, 4)
    }

    func testErrorsInPlainWords() {
        for (raw, key) in [("Get \"http://x\": dial tcp: lookup x: no such host", "live.err.host"), ("dial tcp 127.0.0.1:1: connect: connection refused", "live.err.refused"),
                           ("HTTP 404 Not Found", "live.err.missing"), ("HTTP 403 Forbidden", "live.err.denied"), ("no channels in playlist", "live.err.noChannels"),
                           ("context deadline exceeded", "live.err.timeout"), ("open /x.m3u: no such file or directory", "live.err.file")] {
            XCTAssertEqual(LiveError.plain(raw), L(key), raw)
        }
        XCTAssertEqual(LiveError.plain("HTTP 503 Service Unavailable"), L("live.err.status", ["code": "503"]))
    }
}
