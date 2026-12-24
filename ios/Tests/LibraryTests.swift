import PlayerEngine
import SwiftUI
import XCTest
@testable import MyPlayerGO

/// The matcher against the desktop's own examples
/// (frontend/src/lib/search/test/match.test.ts).
final class SearchMatchTests: XCTestCase {
    private func score(_ q: String, _ f: [SearchField], year: Int = 0, season: Int = 0, episode: Int = 0, reads: Bool = false) -> Float {
        let v = Vocabulary(), d = PreparedDoc(f, year: year, season: season, episode: episode, readsNumbers: reads, vocabulary: v), query = SearchQuery(q)
        return SearchMatch.score(d, query, SearchMatch.Distances(query, v))
    }
    private func hits(_ q: String, _ title: String, year: Int = 0) -> Bool { score(q, [.title(title)], year: year) > 0 }

    func testFolding() {
        for (a, b) in [("ＡＢＣ１２３", "abc123"), ("Amélie Poulain", "amelie poulain"), ("星際穿越", "星际穿越"), ("Dune.Part.Two.2024.2160p", "dune part two 2024 2160p"),
                       ("Schindler's List", "schindlers list"), ("沙丘：第二部", "沙丘 第二部"), ("Ⅱ", "ii")] { XCTAssertEqual(SearchText.fold(a), b) }
    }

    func testPinyin() {
        for q in ["xjcy", "xingjichuanyue", "xingjcy", "cy", "xjc", "XJCY"] { XCTAssertTrue(hits(q, "星际穿越"), q) }
        for q in ["x", "xjcz"] { XCTAssertFalse(hits(q, "星际穿越"), q) }
        for (q, t) in [("changan", "长安十二时辰"), ("casesc", "长安十二时辰"), ("chongqing", "重庆森林"), ("sq2", "沙丘2"), ("hkrw", "駭客任務")] { XCTAssertTrue(hits(q, t), q) }
    }

    func testScriptsWidthAndCase() {
        for (q, t) in [("星際穿越", "星际穿越"), ("骇客任务", "駭客任務"), ("後天", "后天"), ("ＤＵＮＥ", "Dune"), ("dUnE", "DUNE")] { XCTAssertTrue(hits(q, t), q) }
    }

    func testYears() {
        XCTAssertTrue(hits("沙丘 2024", "沙丘2", year: 2024))
        XCTAssertFalse(hits("沙丘 2021", "沙丘2", year: 2024))
        XCTAssertTrue(hits("2024", "沙丘2", year: 2024))
        XCTAssertGreaterThan(score("dune 2021", [SearchField("Dune.2021.2160p.mkv", 1)]), 0)
        XCTAssertTrue(hits("2049", "银翼杀手2049", year: 2017))
    }

    func testSeasonsAndEpisodes() {
        let f = [SearchField("Breaking.Bad.S02E04.1080p.BluRay.mkv", 1, fuzzy: true)]
        for q in ["s02e04", "breaking bad s02e04", "S2E4", "2x04", "第2季第4集", "第二季", "bad s02", "e04"] { XCTAssertGreaterThan(score(q, f, reads: true), 0, q) }
        XCTAssertEqual(score("s02e05", f, reads: true), 0)
        XCTAssertEqual(SearchText.seasonEpisode(SearchText.fold("沙丘 第二季 第十二集")).episode, 12)
        let e = [SearchField("无间道", 1), SearchField("绝命毒师", 0.5, context: true)]
        XCTAssertGreaterThan(score("绝命毒师 s01e03", e, season: 1, episode: 3), 0)
        XCTAssertEqual(score("绝命毒师", e, season: 1, episode: 3), 0)
    }

    func testTypos() {
        for (q, t) in [("interstelar", "Interstellar"), ("intersteller", "Interstellar"), ("godfater", "The Godfather"), ("matrx", "The Matrix"), ("incpetion", "Inception"), ("interstl", "Interstellar")] { XCTAssertTrue(hits(q, t), q) }
        XCTAssertFalse(hits("zzzzzz", "Interstellar"))
        XCTAssertFalse(hits("dino", "Dune"))
        XCTAssertEqual(SearchMatch.distance(Array("kitten".utf16), Array("sitting".utf16), most: 3), 3)
        XCTAssertFalse(hits("an", "Planet Earth"))
        XCTAssertTrue(hits("an", "An American Tail"))
    }

    func testFieldsAndRanking() {
        let film = [SearchField("星际穿越", 1, pinyin: true), SearchField("Interstellar", 0.85, fuzzy: true), SearchField("Christopher Nolan", 0.6, fuzzy: true), SearchField("马修·麦康纳", 0.6, pinyin: true)]
        for q in ["nolan", "麦康纳", "mkn", "interstellar nolan 2014"] { XCTAssertGreaterThan(score(q, film, year: 2014), 0, q) }
        XCTAssertEqual(score("nolan 2015", film, year: 2014), 0)
        let exact = score("dune", [.title("Dune")]), longer = score("dune", [.title("Dune: Part Two")]), path = score("dune", [SearchField("x", 1), SearchField("/movies/dune/x.mkv", 0.3)])
        XCTAssertGreaterThan(exact, longer); XCTAssertGreaterThan(longer, path)
        XCTAssertGreaterThan(score("星际", [.title("星际穿越")]), score("xj", [.title("星际穿越")]))
    }

    func testHighlighting() {
        func marks(_ t: String, _ q: String) -> [Range<Int>] { SearchMatch.highlight(t, SearchQuery(q)) }
        XCTAssertEqual(marks("星際穿越 Interstellar", "xjcy"), [0..<4])
        XCTAssertEqual(marks("Interstellar", "inter"), [0..<5])
        XCTAssertEqual(marks("ＤＵＮＥ", "dune"), [0..<4])
        XCTAssertEqual(marks("Dune Part Two", "two dune"), [0..<4, 10..<13])
        XCTAssertEqual(marks("Dune (2021)", "2021"), [6..<10])
        XCTAssertEqual(marks("Severance.S02E04.2160p.mkv", "severance s02e04"), [0..<9, 10..<16])
        XCTAssertEqual(marks("沙丘 第4集", "第4集"), [3..<6])
        XCTAssertEqual(marks("The Godfather", "godfater"), [4..<13])
    }

    /// 30 000 names: an answer in less than 100 ms, also in a debug build.
    func testSpeed() {
        let words = ["dune", "interstellar", "matrix", "breaking", "bad", "house", "dragon", "planet", "earth", "blade", "runner", "arrival", "sicario", "heat"]
        let cjk = ["星际穿越", "沙丘", "三体", "流浪地球", "让子弹飞", "霸王别姬", "活着", "无间道", "重庆森林", "花样年华"]
        var seed: UInt32 = 7
        func next(_ n: Int) -> Int { seed = seed &* 1664525 &+ 1013904223; return Int(seed >> 8) % n }
        let v = Vocabulary()
        let docs = (0..<30_000).map { _ in
            PreparedDoc([.title("\(words[next(14)]).\(words[next(14)]).\(cjk[next(10)]).S0\(next(9))E\(10 + next(80)).\(2000 + next(25)).2160p.mkv"), SearchField("/share/media/\(words[next(14)])", 0.3)], readsNumbers: true, vocabulary: v)
        }
        for q in ["星际", "xjcy", "interstelar", "dune 2024", "s02e14", "breaking bad s03e20", "zzzz"] {
            let query = SearchQuery(q), t = ContinuousClock.now
            let m = SearchMatch.Distances(query, v)
            var n = 0
            for d in docs where SearchMatch.score(d, query, m) > 0 { n += 1 }
            let ms = Double((ContinuousClock.now - t).components.attoseconds) / 1e15
            print("measured \"\(q)\": \(n) hits in \(String(format: "%.1f", ms)) ms")
            XCTAssertLessThan(ms, 100, q)
        }
    }
}

final class WorksTests: XCTestCase {
    private func file(_ path: String, show: String = "", season: Bool = false, at: Int = 0) -> API.MediaItem {
        var i = API.MediaItem()
        (i.id, i.path, i.serverId, i.showPath, i.showSeason, i.modTime, i.isRealFile) = (path, path, "s", show, season, at, true)
        return i
    }

    /// Two season folders of one show are one poster, with the seasons in order.
    func testSeasonsInFoldersOfTheirOwn() {
        let files = [file("/tv/Show.S02/Show.S02E01.mkv", show: "/tv/Show.S02", season: true, at: 9), file("/tv/Show.S01/Show.S01E02.mkv", show: "/tv/Show.S01", season: true), file("/tv/Show.S01/Show.S01E01.mkv", show: "/tv/Show.S01", season: true)]
        let m = Dictionary(uniqueKeysWithValues: files.map { f in
            (Works.fileKey(f), Match(key: "tmdb|1", isShow: true, season: f.path.contains("S02") ? 2 : 1, episode: f.path.contains("E02") ? 2 : 1))
        })
        let w = Works.group(files, matches: m)
        XCTAssertEqual(w.count, 1)
        XCTAssertEqual(w[0].folders.map(\.path), ["/tv/Show.S01", "/tv/Show.S02"])
        XCTAssertEqual(w[0].files.map(\.path), [files[2], files[1], files[0]].map(\.path))
        XCTAssertEqual(w[0].added, 9)
        // Without a match each folder stands for itself.
        XCTAssertEqual(Works.group(files, matches: [:]).count, 2)
    }

    func testVersionsOfAFilm() {
        let files = [file("/m/Dune.2160p.mkv"), file("/m/Dune.1080p.mkv"), file("/m/Heat.mkv")]
        let m = [Works.fileKey(files[0]): Match(key: "tmdb|2", isShow: false), Works.fileKey(files[1]): Match(key: "tmdb|2", isShow: false)]
        let w = Works.group(files, matches: m)
        XCTAssertEqual(w.map(\.files.count), [2, 1])
        XCTAssertFalse(w[0].isShow)
    }

    func testNames() {
        func names(_ l: [(name: String, server: String, path: String)]) -> [String] { Works.named(l) { "\($0)（\($1)）" } }
        XCTAssertEqual(names([("电影", "NAS", "/a"), ("剧集", "NAS", "/b")]), ["电影", "剧集"])
        XCTAssertEqual(names([("电影", "NAS", "/a"), ("电影", "Mac", "/b")]), ["电影（NAS）", "电影（Mac）"])
        XCTAssertEqual(names([("电影", "NAS", "/a/电影"), ("电影", "NAS", "/b/电影")]), ["电影（NAS /a/电影）", "电影（NAS /b/电影）"])
    }

    /// A server that doesn't answer keeps its films, unless its folder was taken off.
    @MainActor
    func testServersThatAreAway() {
        var a = file("/m/a.mkv"), b = file("/n/b.mkv"), c = file("/o/c.mkv")
        (a.serverId, a.libraryPath) = ("nas", "/m"); (b.serverId, b.libraryPath) = ("nas", "/n"); (c.serverId, c.libraryPath) = ("mac", "/o")
        var nas = API.MountServer(), mac = API.MountServer()
        (nas.id, nas.libraryPaths) = ("nas", ["/m"]); (mac.id, mac.libraryPaths) = ("mac", ["/o"])
        func left(_ found: [API.MediaItem], _ away: Set<String>) -> [String] { LibraryStore.joined(found, keeping: [a, b, c], of: away, servers: [nas, mac]).map(\.path) }
        XCTAssertEqual(left([c], ["nas"]), ["/o/c.mkv", "/m/a.mkv"])
        XCTAssertEqual(left([c], []), ["/o/c.mkv"], "deleted there")
        XCTAssertEqual(left([a, c], ["nas"]), ["/m/a.mkv", "/o/c.mkv"])
    }

    func testVersionNames() {
        XCTAssertEqual(MediaNames.distinct(["4K", "1080P"], [["MKV"], ["MKV"]]), ["4K", "1080P"])
        XCTAssertEqual(MediaNames.distinct(["1080P", "1080P", "4K"], [["ISO"], ["BDMV"], ["MKV"]]), ["1080P ISO", "1080P BDMV", "4K"])
        XCTAssertEqual(MediaNames.distinct(["1080P", "1080P"], [["MKV", "4 GB"], ["MKV", "9 GB"]]), ["1080P MKV 4 GB", "1080P MKV 9 GB"])
    }

    func testErrorsForPeople() {
        XCTAssertEqual("主机拒绝连接，端口 1 未开放（Post \"http://h:1/U\": dial tcp h:1: connect: connection refused）".withoutTrace, "主机拒绝连接，端口 1 未开放")
        XCTAssertEqual("登录失败（401）".withoutTrace, "登录失败（401）")
    }

    func testAddressOfAnImage() {
        XCTAssertEqual(API.MSSource.image("http://h/Videos/85/stream?static=true&MediaSourceId=1"), "http://h/Videos/85/stream.iso?static=true&MediaSourceId=1")
        XCTAssertEqual(API.MSSource.image("http://h/library/parts/3/file.iso?X-Plex-Token=a"), "http://h/library/parts/3/file.iso?X-Plex-Token=a")
    }

    @MainActor
    func testWhosePosterWins() {
        var i = file("/m/a.mkv"), m = API.MetaView()
        (i.title, i.posterUrl, m.posterUrl, m.title) = ("沙丘 (2021)", "beside", "source", "沙丘")
        XCTAssertEqual(i.dressed(with: m).posterUrl, "beside")
        m.custom = true
        XCTAssertEqual(i.dressed(with: m).posterUrl, "source", "the user's own")
        m.posterUrl = ""
        XCTAssertEqual(i.dressed(with: m).posterUrl, "beside")
        XCTAssertEqual(i.dressed(with: nil).title, "沙丘"); XCTAssertEqual(i.dressed(with: nil).year, 2021)
        XCTAssertEqual(API.MediaItem.split("银翼杀手2049 (2017)").year, 2017)
        XCTAssertEqual(API.MediaItem.split("2012").title, "2012")
    }

    func testFeaturesOfNames() {
        var i = API.MediaItem()
        i.path = "/m/Dune.2021.2160p.UHD.BluRay.DV.HDR10.TrueHD.7.1.Atmos.mkv"
        XCTAssertEqual(MediaNames.features(ofFile: i).map(\.label), ["4K", "VISION", "ATMOS", "7.1"])
        i.path = "/m/Breaking.Bad.S01E01.Pilot.1080p.BluRay.x264.DD5.1.mkv"
        XCTAssertEqual(MediaNames.features(ofFile: i).map(\.label), ["1080P", "DIGITAL", "5.1"])
        i.path = "/m/Advice.mkv"
        XCTAssertEqual(MediaNames.features(ofFile: i), [])
    }

    func testHistoryDays() {
        let now = Date.now
        func entry(_ days: Double) -> API.HistoryEntry { var h = API.HistoryEntry(); h.path = "\(days)"; h.playedAt = Int((now.timeIntervalSince1970 - days * 86_400) * 1000); return h }
        Language.shared.code = .chinese
        let d = HistoryScreen.days([entry(1), entry(0), entry(400)], now: now)
        XCTAssertEqual(d.count, 3)
        XCTAssertEqual(d[0].label, "今天"); XCTAssertEqual(d[1].label, "昨天")
    }
}

/// A wall of 5000 films with pictures of their own, flown through.
@MainActor
final class WallTests: XCTestCase {
    private final class Frames: NSObject {
        var gaps: [Double] = []
        private var last = 0.0
        private var link: CADisplayLink?
        func start() { gaps = []; last = 0; link = CADisplayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common) }
        func stop() { link?.invalidate(); link = nil }
        @objc private func tick(_ l: CADisplayLink) { if last > 0 { gaps.append((l.timestamp - last) * 1000) }; last = l.timestamp }
    }

    private func pictures() throws -> [String] {
        let dir = URL.temporaryDirectory.appending(path: "wall"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try (0..<120).map { n in
            let f = dir.appending(path: "\(n).jpg")
            let image = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 720), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { c in
                UIColor(hue: CGFloat(n) / 120, saturation: 0.6, brightness: 0.7, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 480, height: 720))
                for k in 0..<200 { UIColor(white: CGFloat(k % 10) / 10, alpha: 0.3).setFill(); c.fill(CGRect(x: (k * 37) % 480, y: (k * 91) % 720, width: 40, height: 30)) }
            }
            try image.jpegData(compressionQuality: 0.9)!.write(to: f)
            return f.path
        }
    }

    private func wall(_ total: Int, asked: @escaping (Int) -> Void = { _ in }) throws -> WallModel {
        let art = try pictures()
        var v = API.MSItem()
        (v.id, v.serverId, v.type, v.collectionType, v.name) = ("wall-test", "wall-test", "CollectionFolder", "movies", "5000")
        return WallModel(v) { q in
            asked(q.start)
            try await Task.sleep(for: .milliseconds(60))
            var p = API.MSPage()
            p.total = total
            p.items = (q.start..<min(total, q.start + q.limit)).map { n in
                var i = API.MSItem()
                (i.id, i.serverId, i.type, i.name, i.year, i.posterUrl) = ("\(n)", "wall-test", "Movie", "Film \(n)", 1950 + n % 75, art[n % art.count] + "?")
                i.posterUrl = art[n % art.count]
                return i
            }
            return p
        }
    }

    func testFliesThroughFiveThousand() async throws {
        var pages = Set<Int>()
        let w = try wall(5000) { pages.insert($0) }
        show(NavigationStack { WallScroll(wall: w) { EmptyView() } }.environment(Router()).environment(AppModel.shared))
        await w.start()
        try await until("the wall") { w.spots.count == 5000 }
        try await Task.sleep(for: .seconds(1))
        let scroll = try XCTUnwrap(Self.scrollView())
        let frames = Frames(), top = scroll.contentOffset.y
        var y = top
        frames.start()
        // Five seconds at the speed of a hard flick.
        let end = Date.now.addingTimeInterval(5)
        while Date.now < end { y += 48; scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false); try await Task.sleep(for: .milliseconds(8)) }
        frames.stop()
        let g = frames.gaps.sorted(), lost = g.reduce(0) { $0 + max(0, $1 - 17.5) }
        print("measured wall: \(g.count) frames, \(Int(y - top)) pt, median \(String(format: "%.1f", g[g.count / 2])) ms, 99 % \(String(format: "%.1f", g[g.count * 99 / 100])) ms, longest \(String(format: "%.1f", g.last!)) ms, hitches \(String(format: "%.1f", lost / 5)) ms per second, pages \(pages.count)")
        XCTAssertGreaterThan(y - top, 8000)
        // To the very end: the page there is asked for, the ones between aren't.
        pages = []
        scroll.setContentOffset(CGPoint(x: 0, y: scroll.contentSize.height - scroll.bounds.height), animated: false)
        try await until("the last films") { w.spots.last?.item != nil }
        XCTAssertLessThan(pages.count, 6)
        XCTAssertEqual(w.spots.count, 5000)
    }

    /// A film in two versions stands once, wherever the second one comes.
    func testTwinsStandOnce() async throws {
        var v = API.MSItem()
        (v.id, v.serverId, v.type, v.collectionType) = ("twins", "twins", "CollectionFolder", "movies")
        let w = WallModel(v) { q in
            var p = API.MSPage()
            p.total = 3
            p.items = [("a", "Dune"), ("b", "Heat"), ("c", "Dune")].map { id, name in var i = API.MSItem(); (i.id, i.serverId, i.type, i.name, i.year) = (id, "twins", "Movie", name, 2021); return i }
            return p
        }
        await w.start()
        XCTAssertEqual(w.spots.compactMap(\.item?.id), ["a", "b"])
    }

    private static func scrollView() -> UIScrollView? {
        func find(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView, s.contentSize.height > 5000 { return s }
            for x in v.subviews { if let s = find(x) { return s } }
            return nil
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.lazy.compactMap(find).first
    }
}

/// Files say what they are, without being played: read over SMB as the page
/// of a film reads them.
@MainActor
final class FileDetailsTests: XCTestCase {
    private static let session = PlayerSession(engine: FakePlaybackEngine())

    override func setUp() async throws { try await Lab.requireRunning() }

    private func item(_ name: String, in folder: String, _ proto: String = "SMB") async throws -> API.MediaItem {
        try await Lab.find(name, in: folder, on: try await Backend.shared.upsertServer(Lab.server(proto)))
    }

    func testDynamicRange() async throws {
        let wanted: [(String, String, String)] = [
            ("Dolby Vision P5 2160p.mkv", "Dolby Vision Profile 5", "VISION 5"), ("Dolby Vision P5 2160p.mp4", "Dolby Vision Profile 5", "VISION 5"),
            ("Dolby Vision P7 MEL 2160p.mkv", "Dolby Vision Profile 7 MEL", "VISION 7 MEL"), ("Dolby Vision P7 FEL 2160p.mkv", "Dolby Vision Profile 7 FEL", "VISION 7 FEL"),
            ("Dolby Vision P8.1 2160p.mkv", "Dolby Vision Profile 8.1", "VISION 8.1"), ("Dolby Vision P8.4 2160p.mp4", "Dolby Vision Profile 8.4", "VISION 8.4"),
            ("HDR10+ 2160p.mkv", "HDR10+", "HDR10+"), ("HLG 2160p.mp4", "HLG", "HLG"), ("Test Jellyfin 4K HEVC HDR10 50M.mp4", "HDR10", "HDR10"),
        ]
        for (name, range, badge) in wanted {
            let i = try await item(name, in: "测试/HDR"), t = Date.now
            let d = try await FileDetails.probe(i)
            print("measured \(name): \(Int(Date.now.timeIntervalSince(t) * 1000)) ms, \(d.video.map(PlaybackText.dynamicRange) ?? "-"), \(d.audio.map(PlaybackText.audio))")
            XCTAssertEqual(d.video.map(PlaybackText.dynamicRange), range, name)
            XCTAssertEqual(Array(Feature.of(d, name: "x").map(\.label).prefix(2)), ["4K", badge], name)
            XCTAssertGreaterThan(d.duration, 25, name)
            XCTAssertGreaterThan(d.fileSize ?? 0, 1000, name)
        }
    }

    func testSound() async throws {
        let wanted = ["EAC3 Atmos 7.1.mkv": "Dolby Digital Plus (E-AC-3) + Dolby Atmos", "TrueHD Atmos 7.1.mkv": "Dolby TrueHD + Dolby Atmos", "TrueHD 5.1.mkv": "Dolby TrueHD", "DTS X 7.1.4.mkv": "DTS:X",
                      "DTS-HD MA 7.1.mkv": "DTS-HD Master Audio", "EAC3 5.1.mkv": "Dolby Digital Plus (E-AC-3)", "AC3 5.1.mkv": "Dolby Digital (AC-3)", "FLAC 7.1 24bit.mkv": "FLAC"]
        for (name, sound) in wanted {
            let d = try await FileDetails.probe(try await item(name, in: "测试/音频"))
            XCTAssertEqual(d.audio.map(PlaybackText.audio), [sound], name)
        }
        let d = try await FileDetails.probe(try await item("多音轨多字幕.mkv", in: "测试/字幕"))
        XCTAssertEqual(d.audio.map { PlaybackText.audio($0) }, ["DTS", "Dolby Digital (AC-3)", "AAC", "FLAC"])
        XCTAssertEqual(d.audio.map(\.language), ["jpn", "chi", "chi", "eng"])
        XCTAssertEqual(d.subtitles.count, 5)
        XCTAssertTrue(d.subtitles.contains(where: \.isForced))
    }

    /// A film of 4 GB, one with picture subtitles, discs, and what is broken.
    func testFilmsDiscsAndBrokenFiles() async throws {
        for (name, folder, badges) in [
            ("Interstellar.2014.2160p.UHD.BluRay.REMUX.HDR.HEVC.80Mbps.mkv", "电影/星际穿越 (2014)", ["4K", "HDR10", "TrueHD", "5.1"]),
            ("流浪地球.The.Wandering.Earth.2019.2160p.UHD.BluRay.HDR10.HEVC.TrueHD.5.1.mkv", "电影/流浪地球 (2019)", ["4K", "HDR10", "TrueHD", "5.1"]),
            ("Inception.2010.2160p.WEB-DL.HDR10Plus.HEVC.DDP5.1.mkv", "电影/Inception (2010)", ["4K", "HDR10+", "DIGITAL+", "5.1"]),
            ("Mad.Max.Fury.Road.2015.2160p.UHD.BluRay.DV.HEVC.iso", "电影/疯狂的麦克斯：狂暴之路 (2015)", ["4K"]),
        ] {
            let i = try await item(name, in: folder), t = Date.now
            let d = try await FileDetails.probe(i)
            let said = Feature.of(d, name: "x").map(\.label)
            print("measured \(name): \(Int(Date.now.timeIntervalSince(t) * 1000)) ms, \(said), \(d.duration) s, \(d.subtitles.count) subtitles")
            XCTAssertEqual(Array(said.prefix(badges.count)), badges, name)
        }
        let server = try await Backend.shared.upsertServer(Lab.server("SMB"))
        let disc = try await Lab.find("银翼杀手2049 (2017)", in: "电影", on: server)
        let d = try await FileDetails.probe(disc)
        print("measured disc folder: \(Feature.of(d, name: "x").map(\.label)), \(d.duration) s")
        XCTAssertEqual(d.video?.width, 3840)
        for name in ["不是视频.mkv", "截断的 没有 moov.mp4", "空文件.mp4"] {
            let i = try await item(name, in: "测试/损坏")
            do { let d = try await FileDetails.probe(i); XCTAssertNil(d.video, name) } catch { XCTAssertTrue(error is PlaybackFailure || error is Backend.Failure, "\(name): \(error)") }
        }
        let cut = try await FileDetails.probe(try await item("截断的 60%.mkv", in: "测试/损坏"))
        XCTAssertEqual(cut.video?.width, 1920)
        XCTAssertLessThanOrEqual(MPGOpenFiles(), 1, "a reader was left open")
    }

    /// Bytes that come slowly: an answer in time, with what is known by then.
    func testLimits() async throws {
        let i = try await item("多音轨多字幕.mkv", in: "测试/字幕")
        let source = try await Task.detached { try GoByteSource.open(server: i.serverId, path: i.path) }.value
        let slow = SlowSource(source, delay: 0.25), t = Date.now
        let d = try? await MediaProbe.details(of: .bytes(slow, name: "a.mkv"), limits: .init(seconds: 2))
        print("measured slow: \(Date.now.timeIntervalSince(t)) s, \(d?.audio.count ?? -1) tracks")
        XCTAssertLessThan(Date.now.timeIntervalSince(t), 4)
        XCTAssertTrue(slow.isClosed)

        // Cancelled while a read waits.
        let stuck = SlowSource(try await Task.detached { try GoByteSource.open(server: i.serverId, path: i.path) }.value, delay: 60)
        let work = Task { try await MediaProbe.details(of: .bytes(stuck, name: "a.mkv")) }
        try await Task.sleep(for: .milliseconds(300))
        let c = Date.now
        work.cancel()
        do { _ = try await work.value; XCTFail("it went on") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertLessThan(Date.now.timeIntervalSince(c), 1)
        XCTAssertTrue(stuck.isClosed)
    }

    /// Kept for the next start, read again once the file is another one, and
    /// never beside a film that opens.
    func testKeptAndPolite() async throws {
        let store = FileDetails(), session = Self.session
        var reads = 0
        store.read = { _ in reads += 1; var d = MediaDetails(container: .matroska, duration: 60, fileSize: 1000); d.audio = [AudioTrack(id: 1, codec: .other("ac4")), AudioTrack(id: 2, codec: .trueHD, objectAudio: .dolbyAtmos)]
            d.video = VideoDetails(codec: .hevc, width: 3840, height: 2160, dynamicRange: .dolbyVision, dolbyVision: .init(profile: 7, compatibilityID: 6, enhancementLayer: .fel)); return d }
        var i = API.MediaItem()
        (i.id, i.path, i.serverId, i.isRealFile, i.sizeBytes, i.modTime) = ("x", "smb://h/\(UUID()).mkv", "s", true, 1000, 5)
        await store.load([i], beside: session)
        XCTAssertEqual(reads, 1)
        let first = store.slot(for: i).details
        try await Task.sleep(for: .milliseconds(300))
        store.forget()
        XCTAssertEqual(store.slot(for: i).details, first, "the same after a start")
        await store.load([i], beside: session)
        XCTAssertEqual(reads, 1)
        i.sizeBytes = 2000
        await store.load([i], beside: session)
        XCTAssertEqual(reads, 2, "another file at the same place")

        // A film is opened meanwhile.
        var film = i; film.path = "/film.mkv"; film.id = "film"
        var cancelled = 0
        store.read = { _ in do { try await Task.sleep(for: .seconds(1)) } catch { cancelled += 1; throw CancellationError() }; reads += 1; return MediaDetails() }
        i.path += "2"
        let work = Task { await store.load([i], beside: session) }
        try await Task.sleep(for: .milliseconds(200))
        session.play(film)
        try await until("the probe making way", 3) { cancelled == 1 }
        XCTAssertEqual(reads, 2)
        session.close()
        await work.value
        XCTAssertEqual(reads, 3, "it went on afterwards")
    }
}

/// Another source, slower.
private final class SlowSource: ByteSource, @unchecked Sendable {
    private let source: any ByteSource, delay: Double
    private let gate = NSCondition()
    private var woken = false
    private(set) var isClosed = false
    init(_ s: any ByteSource, delay: Double) { source = s; self.delay = delay }
    var size: Int64 { source.size }
    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) -> Int {
        gate.lock()
        woken = false
        _ = gate.wait(until: Date.now.addingTimeInterval(delay))
        let w = woken
        gate.unlock()
        return w ? -1 : source.read(into: UnsafeMutableRawBufferPointer(rebasing: buffer.prefix(32 << 10)), at: offset)
    }
    func cancel() { gate.lock(); woken = true; gate.broadcast(); gate.unlock() }
    func close() { isClosed = true; source.close() }
    func makeIndependent() -> (any ByteSource)? { nil }
}

/// A film taken along: it plays with its server switched off. This one has a
/// disc's mark in the middle of its picture, which the engine once fell for.
@MainActor
final class CopyTests: XCTestCase {
    func testCopyPlaysWithoutTheServer() async throws {
        try await Lab.requireRunning()
        let session = PlayerSession(engine: try AetherPlaybackEngine())
        session.engine.volume = 0
        show(PlayerSurface(engine: session.engine).ignoresSafeArea().background(.black))
        let server = try await Backend.shared.upsertServer(Lab.server("NFS"))
        let film = try await Lab.find("The.Lord.of.the.Rings.The.Fellowship.of.the.Ring.2001.1080p.HEVC.AAC.mp4", in: "电影/指环王1：护戒使者 (2001)", on: server)
        if let old = Downloads.shared.item(for: film) { try await Backend.shared.downloadDelete(old.id) }
        try await Downloads.shared.start([API.DownloadRequest(film)])
        try await until("the copy", 60) { Downloads.shared.item(for: film)?.state == "done" }
        let copy = try XCTUnwrap(Downloads.shared.item(for: film))
        await Lab.control("proto=nfs&mode=drop")
        session.play(film, fromStart: true)
        try? await until("the copy playing", 25) { session.problem != nil || session.engine.state == .playing && session.engine.currentPosition > 1 }
        let problem = session.problem, position = session.engine.currentPosition
        let details = try? await FileDetails.probe(film)
        await Lab.control("proto=nfs&mode=ok")
        XCTAssertNil(problem)
        XCTAssertGreaterThan(position, 1)
        XCTAssertEqual(details?.video?.width, 1920, "its page can't read it without the server")
        session.close()
        try await Backend.shared.downloadDelete(copy.id)
        try await until("it gone") { !FileManager.default.fileExists(atPath: copy.localPath) }
    }
}
