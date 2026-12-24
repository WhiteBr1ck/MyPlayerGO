import XCTest
import PlayerEngine
@testable import MyPlayerGO

/// Films that follow each other quickly: none lends the next its position,
/// none starts after it was closed. With the fake engine.
@MainActor
final class SwitchingTests: XCTestCase {
    static let engine = FakePlaybackEngine()
    static let session = PlayerSession(engine: SwitchingTests.engine)
    var session: PlayerSession { Self.session }
    var engine: FakePlaybackEngine { Self.engine }

    override func setUp() async throws {
        try await Lab.requireRunning()
        continueAfterFailure = true
        engine.script = .init()
        engine.script.loadingTime = .milliseconds(100)
        try await Backend.shared.saveHistory([])
    }
    override func tearDown() async throws {
        await Lab.control("proto=smb&mode=ok"); await Lab.control("proto=webdav&mode=ok")
        session.close(); try await Task.sleep(for: .seconds(1))
    }

    func films(_ proto: String = "SMB", _ folder: String = "测试/格式") async throws -> [API.MediaItem] {
        let server = try await Backend.shared.upsertServer(Lab.server(proto))
        var path = "/"
        for part in folder.split(separator: "/") {
            let l = try await Backend.shared.listDirectory(server.id, path: path)
            path = try XCTUnwrap(l.entries.first { $0.name == part }).path
        }
        return try await Backend.shared.listDirectory(server.id, path: path).entries.compactMap(\.media)
    }
    func history() async throws -> [API.HistoryEntry] { try await Backend.shared.getState().history }
    func say(_ s: String) { print("SWITCH \(name): \(s)") }

    /// A at 40 minutes, 下一集 twice in a row: what does the history say of the one in between?
    func testA_NextNextWritesHistoryOfTheSkipped() async throws {
        let l = Array(try await films().prefix(3))
        session.play(l[0], in: l, fromStart: true)
        try await until("A") { self.engine.state == .playing }
        await engine.seek(to: 2400)
        try await Task.sleep(for: .seconds(1.2))
        
        session.playNext()
        for _ in 0..<200 where session.request?.displayPath != l[1].path { try await Task.sleep(for: .milliseconds(5)) }
        
        for h in try await history() { say("then \(h.path) pos \(h.positionSec)") }
        session.playNext()
        try await until("C") { self.session.request?.displayPath == l[2].path && self.engine.state == .playing }
        try await Task.sleep(for: .seconds(1))
        for h in try await history() { say("history \(h.path) pos \(h.positionSec) of \(h.durationSec)") }
        let b = try await history().first { $0.path == l[1].path }
        XCTAssertNil(b, "B was never seen, history has it at \(b?.positionSec ?? 0)")
    }

    /// The same, but the second film hangs while it opens and is closed.
    func testB_CloseWhileOpeningWritesAsPosition() async throws {
        let l = Array(try await films().prefix(2))
        session.play(l[0], in: l, fromStart: true)
        try await until("A") { self.engine.state == .playing }
        await engine.seek(to: 6000)
        try await Task.sleep(for: .seconds(1.2))
        await Lab.control("proto=smb&mode=hang")
        session.playNext()
        try await until("B asked for") { self.session.request?.displayPath == l[1].path }
        try await Task.sleep(for: .seconds(2))
        say("while B opens: engine \(engine.state), its film \(engine.request?.title ?? "-"), session \(session.title)")
        
        session.close()
        await Lab.control("proto=smb&mode=ok")
        try await Task.sleep(for: .seconds(2))
        for h in try await history() { say("history \(h.path) pos \(h.positionSec) of \(h.durationSec)") }
        let b = try await history().first { $0.path == l[1].path }
        XCTAssertNil(b, "B was never seen, history has it at \(b?.positionSec ?? 0)")
    }

    /// However a film is left, the history has the place where it was left,
    /// not the one saved last.
    func testK_LeavingKeepsThePlace() async throws {
        let l = Array(try await films().prefix(2))
        for next in [false, true] {
            try await Backend.shared.saveHistory([])
            session.play(l[0], in: l, fromStart: true)
            try await until("A") { self.engine.state == .playing }
            try await Task.sleep(for: .seconds(1.2))
            await engine.seek(to: 2400)
            if next { session.playNext() } else { session.close() }
            try await Task.sleep(for: .seconds(1.5))
            let at = try await history().first { $0.path == l[0].path }?.positionSec ?? 0
            XCTAssertEqual(at, 2400, accuracy: 3, next ? "by the next one" : "by closing")
        }
    }

    /// A film ends: it stays, or the next one follows, as set. A song stops where that is set.
    func testL_WhatFollows() async throws {
        let model = AppModel.shared, was = model.settings
        defer { model.settings = was }
        let l = Array(try await films().prefix(2)), songs = Array(try await films("SMB", "音乐/回环乐队/127.0.0.1 (2024)").filter(\.isAudio).prefix(2))
        engine.script.duration = 20
        session.repeats = .off
        func ends(_ list: [API.MediaItem]) async throws -> String? {
            session.play(list[0], in: list, fromStart: true)
            try await until("the first") { self.engine.state == .playing }
            try await Task.sleep(for: .seconds(1))
            await engine.seek(to: 18.5)
            try await Task.sleep(for: .seconds(3.5))
            let now = session.item?.path
            session.close(); try await Task.sleep(for: .seconds(1))
            return now
        }
        model.settings.endAction = "pause"
        for on in [false, true] {
            model.settings.autoNext = on
            let now = try await ends(l)
            XCTAssertEqual(now, l[on ? 1 : 0].path, "autoNext \(on)")
        }
        for how in ["stop", "next"] {
            model.settings.musicEnd = how
            let now = try await ends(songs)
            XCTAssertEqual(now, songs[how == "next" ? 1 : 0].path, "musicEnd \(how)")
        }
    }

    /// Closing before the backend has answered: does the film start all the same?
    func testC_CloseAtOnce() async throws {
        let l = Array(try await films().prefix(1))
        for ms in [0, 2, 5, 10, 20, 40] {
            session.play(l[0], fromStart: true)
            try await Task.sleep(for: .milliseconds(ms))
            session.close()
            try await Task.sleep(for: .seconds(2.5))
            say("closed after \(ms) ms: active \(session.isActive), presented \(session.isPresented), engine \(engine.state), title '\(session.title)'")
            XCTAssertFalse(session.isActive, "after \(ms) ms")
            session.close(); try await Task.sleep(for: .seconds(1))
        }
    }

    /// A song ends: the next one, not the one after it.
    func testD_SongEnds() async throws {
        let one = try await films("SMB", "音乐/回环乐队/127.0.0.1 (2024)")
        let all = one.filter(\.isAudio)
        say("songs \(all.map(\.title))")
        let l = Array(all.prefix(4))
        try XCTSkipIf(l.count < 4)
        engine.script.duration = 20
        session.repeats = .off
        session.play(l[0], in: l, fromStart: true)
        try await until("A") { self.engine.state == .playing }
        try await Task.sleep(for: .seconds(1))
        var seen: [String] = []
        await engine.seek(to: 18.5)
        for _ in 0..<250 {
            try await Task.sleep(for: .milliseconds(10))
            if let t = session.item?.path, seen.last != t { seen.append(t) }
        }
        say("played: \(seen.map { ($0 as NSString).lastPathComponent })")
        XCTAssertEqual(session.item?.path, l[1].path)
        // 单曲循环
        session.close(); try await Task.sleep(for: .seconds(1))
        session.repeats = .one
        session.play(l[0], in: l, fromStart: true)
        try await until("A") { self.engine.state == .playing }
        try await Task.sleep(for: .seconds(1))
        await engine.seek(to: 18.5)
        try await Task.sleep(for: .seconds(3))
        say("repeat one, now: \(((session.item?.path ?? "-") as NSString).lastPathComponent)")
        XCTAssertEqual(session.item?.path, l[0].path)
        session.repeats = .off
    }

    /// A on a slow server, then B on a quick one.
    func testE_SlowAThenB() async throws {
        let slow = try await Backend.shared.upsertServer(Lab.server("Jellyfin"))
        var q = API.MSQuery(); q.recursive = true; q.types = ["Movie"]; q.limit = 3
        let found = try await Backend.shared.msItems(slow.id, q: q).items.first?.playItem
        let a = try XCTUnwrap(found)
        let b = try await films()[0]
        // Jellyfin itself can't be slowed: the first call is held back by a stopped path instead.
        for wait in [0, 1, 3, 8, 15] {
            session.play(a, fromStart: true)
            try await Task.sleep(for: .milliseconds(wait))
            session.play(b, fromStart: true)
            try await Task.sleep(for: .seconds(3))
            say("A then B after \(wait) ms: item '\(session.item?.title ?? "-")', request '\(session.request?.title ?? "-")', engine '\(engine.request?.title ?? "-")'")
            XCTAssertEqual(session.request?.displayPath, b.path)
            session.close(); try await Task.sleep(for: .seconds(1))
        }
    }

    /// B can't be opened, 重试: where does it start?
    func testF_RetryAfterFailedOpening() async throws {
        let l = Array(try await films().prefix(2))
        session.play(l[0], in: l, fromStart: true)
        try await until("A") { self.engine.state == .playing }
        await engine.seek(to: 3000)
        var gone = l[1]; gone.path = gone.path + ".gone"; gone.id = "gone"
        session.play(gone, fromStart: true)
        try await until("problem", 40) { self.session.problem != nil }
        say("problem shown, engine \(engine.state) at \(engine.currentPosition) with '\(engine.request?.title ?? "-")'")
        XCTAssertNotEqual(engine.state, .playing, "A goes on under B's error")
        session.retry()
        try await until("asked again", 20) { self.session.request?.startSec ?? 0 > 0 || self.session.problem != nil }
        say("retry starts at \(session.request?.startSec ?? -1)")
        XCTAssertEqual(session.request?.startSec ?? 0, 0)
    }

    /// B fails to open after A was at 50 minutes, and is closed.
    func testI_FailedThenClosed() async throws {
        let l = Array(try await films().prefix(1))
        session.play(l[0], in: l, fromStart: true)
        try await until("A") { self.engine.state == .playing }
        await engine.seek(to: 6050)
        try await Task.sleep(for: .seconds(1))
        var gone = l[0]; gone.path = gone.path + ".gone.mkv"; gone.id = "gone"
        session.play(gone, fromStart: true)
        try await until("problem", 40) { self.session.problem != nil }
        try await Task.sleep(for: .seconds(1.2))
        session.close()
        try await Task.sleep(for: .seconds(1.5))
        for h in try await history() { say("history \(h.path) pos \(h.positionSec) of \(h.durationSec)") }
        let s = try await Backend.shared.getState()
        say("watched: \(s.watched)")
        let b = try await history().first { $0.path == gone.path }
        XCTAssertNil(b)
    }
}


/// The same with the engine that ships.
@MainActor
final class SwitchingRealTests: XCTestCase {
    static let session = PlayerSession(engine: try! AetherPlaybackEngine())
    var session: PlayerSession { Self.session }
    var engine: any PlaybackEngine { session.engine }
    func say(_ s: String) { print("SWITCH \(name): \(s)") }
    override func setUp() async throws {
        try await Lab.requireRunning(); continueAfterFailure = true; engine.volume = 0
        try await Backend.shared.saveHistory([])
        show(PlayerSurface(engine: engine).ignoresSafeArea().background(.black))
    }
    override func tearDown() async throws { session.close(); try await Task.sleep(for: .seconds(1)) }
    func two() async throws -> [API.MediaItem] {
        let server = try await Backend.shared.upsertServer(Lab.server("SMB"))
        var l: [API.MediaItem] = []
        for n in ["H264 AAC 1080p24.mp4", "HEVC 8bit PCM 1080p25.mov", "MPEG2 AC3 1080i50.ts"] { l.append(try await Lab.find(n, in: "测试/格式", on: server)) }
        return l
    }

    func testNextNext() async throws {
        let l = try await two()
        session.play(l[0], in: l, fromStart: true)
        try await until("A", 30) { self.engine.state == .playing }
        await engine.seek(to: 12)
        try await Task.sleep(for: .seconds(1.2))
        session.playNext()
        for _ in 0..<400 where session.request?.displayPath != l[1].path { try await Task.sleep(for: .milliseconds(5)) }
        session.playNext()
        try await until("C", 30) { self.session.request?.displayPath == l[2].path && self.engine.state == .playing }
        try await Task.sleep(for: .seconds(1))
        let h = try await Backend.shared.getState().history
        for e in h { say("history \((e.path as NSString).lastPathComponent) \(e.positionSec) of \(e.durationSec)") }
        XCTAssertNil(h.first { $0.path == l[1].path })
    }

    func testRetry() async throws {
        let l = try await two()
        session.play(l[0], in: l, fromStart: true)
        try await until("A", 30) { self.engine.state == .playing }
        await engine.seek(to: 12)
        var gone = l[1]; gone.path += ".gone.mov"; gone.id = "gone"
        session.play(gone, fromStart: true)
        try await until("problem", 40) { self.session.problem != nil }
        let t = engine.currentPosition
        try await Task.sleep(for: .seconds(1))
        say("under the error: \(engine.state), \(t) -> \(engine.currentPosition)")
        XCTAssertNotEqual(engine.state, .playing)
        session.retry()
        try await Task.sleep(for: .seconds(1))
        say("retry starts at \(session.request?.startSec ?? -1)")
        XCTAssertEqual(session.request?.startSec ?? 0, 0)
    }

    func testSongs() async throws {
        let server = try await Backend.shared.upsertServer(Lab.server("SMB"))
        var l: [API.MediaItem] = []
        for n in ["01 本机.flac", "02 端口之歌.flac", "03 握手.flac"] { l.append(try await Lab.find(n, in: "音乐/回环乐队/127.0.0.1 (2024)", on: server)) }
        session.repeats = .off
        session.play(l[0], in: l, fromStart: true)
        try await until("A", 30) { self.engine.state == .playing }
        try await Task.sleep(for: .seconds(1))
        await engine.seek(to: 57)
        var seen: [String] = []
        for _ in 0..<700 {
            try await Task.sleep(for: .milliseconds(10))
            if let t = session.item?.path, seen.last != t { seen.append(t) }
        }
        say("played: \(seen.map { ($0 as NSString).lastPathComponent })")
        XCTAssertEqual(session.item?.path, l[1].path)
    }

    /// Opened again at another place (重试, 从头播放, a place chosen): is it that place?
    func testSameFilmAtAnotherPlace() async throws {
        let l = try await two()
        session.play(l[0], in: l, fromStart: true)
        try await until("A", 30) { self.engine.state == .playing }
        var got: [String] = []
        for to in [20.0, 40.0, 10.0, 30.0] {
            session.play(l[0], in: l, at: to)
            try await Task.sleep(for: .seconds(2.5))
            got.append("\(Int(to)) -> asked \(session.request?.startSec ?? -1), at \(String(format: "%.1f", engine.currentPosition))")
            XCTAssertEqual(session.request?.startSec ?? -1, to)
        }
        say(got.joined(separator: "; "))
        await engine.seek(to: 45)
        session.retry()
        try await Task.sleep(for: .seconds(2))
        say("retry at 45 -> \(String(format: "%.1f", engine.currentPosition))")
        XCTAssertGreaterThan(engine.currentPosition, 43)
    }
}
