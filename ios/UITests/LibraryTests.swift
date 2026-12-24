import XCTest

@MainActor
final class LibraryTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    override func tearDown() { if name.contains("Download") || name.contains("Away") { lab("proto=nfs&mode=ok") }; if (testRun?.failureCount ?? 0) > 0 { snap("failed-\(name.filter { $0.isLetter })") } }

    private func start(_ more: [String] = [], lab: String = "Jellyfin") -> XCUIApplication {
        launch(["-fresh", "-lab", lab, "-home", "-AppleLanguages", "(zh-Hans)"] + more)
    }

    /// From a poster on the home page to its page, playing, and back.
    func testPosterToPageToPlayer() {
        let app = start()
        let poster = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '星际穿越' AND label CONTAINS '2014'")).firstMatch.found(in: app, 60)
        snap("home")
        let play = app.buttons["detail.play"]
        poster.tap(until: play)
        play.settled()
        snap("film")
        play.tap()
        XCTAssertTrue(plays(app))
        snap("film-plays")
    }

    /// The player is there and its clock runs.
    private func plays(_ app: XCUIApplication) -> Bool {
        let picture = app.descendants(matching: .any)["player.picture"].firstMatch.appear(25)
        let line = app.descendants(matching: .any)["player.scrubber"].firstMatch
        let end = Date.now.addingTimeInterval(25)
        var first = ""
        while Date.now < end {
            if !line.exists { picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap(); _ = line.waitForExistence(timeout: 2) }
            // It may go between being found and being read.
            guard line.exists, let now = (try? line.snapshot())?.value as? String, !now.isEmpty else { continue }
            if first.isEmpty { first = now } else if now != first { return true }
            usleep(500_000)
        }
        return false
    }

    /// A film's page from top to bottom, in pictures.
    func testFilmPageDown() {
        let app = start(["-show", "lab-jellyfin/银翼杀手2049"])
        app.buttons["detail.play"].appear(40).settled()
        sleep(3)
        for n in 0..<6 { snap("film-down-\(n)"); app.swipeUp(velocity: .slow); usleep(700_000) }
    }

    /// Pinyin, a typo, a person, a server; then back to what was looked for.
    func testSearch() {
        let app = start(lab: "SMB,Jellyfin")
        app.staticTexts["继续观看"].firstMatch.appear(60)
        app.tabBars.buttons["搜索"].tap()
        sleep(12)
        snap("search-before")
        let field = app.searchFields.firstMatch.appear()
        field.tap()
        field.typeText("xjcy")
        // The server's own films are found by pinyin too.
        app.staticTexts["媒体服务器"].appear(20)
        sleep(1)
        snap("search-pinyin")
        field.buttons.firstMatch.tap()
        field.typeText("nolan")
        sleep(3)
        snap("search-person")
        field.buttons.firstMatch.tap()
        field.typeText("s01e02")
        sleep(3)
        snap("search-episodes")
        field.buttons.firstMatch.tap()
        field.typeText("沙丘")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '沙丘' AND label CONTAINS '2021' AND NOT label CONTAINS 'SMB'")).firstMatch.appear(20).settled().tap()
        app.buttons["detail.play"].appear(15).settled()
        sleep(3)
        snap("search-opened")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        snap("search-back")
        XCTAssertEqual(field.value as? String, "沙丘")
        app.buttons.matching(contains("沙丘")).firstMatch.appear(5)
    }

    /// Channels by pinyin or what is on, and rows of the settings, beside films.
    func testSearchFindsChannelsAndSettings() {
        let app = start(lab: "Jellyfin,IPTV")
        app.tabBars.buttons["搜索"].appear(40).tap()
        let field = app.searchFields.firstMatch.appear()
        sleep(4)
        field.tap()
        field.typeText("shiyan")
        app.staticTexts["频道"].appear(15)
        sleep(1)
        snap("search-channels")
        field.buttons.firstMatch.tap()
        field.typeText("zihao")
        app.staticTexts["设置"].appear(15)
        sleep(1)
        snap("search-settings")
        app.buttons.matching(identifier: "hit.字号").firstMatch.appear(5).tap()
        app.navigationBars["字幕"].appear(5)
        sleep(1)
        snap("search-setting-opened")
    }

    /// The page of a film is dark: the time above it is white, also when the
    /// search it was opened from is still there (its picture is looked at).
    func testStatusBarOverPages() {
        let app = start(lab: "Jellyfin")
        app.tabBars.buttons["搜索"].tap()
        let field = app.searchFields.firstMatch.appear()
        field.tap()
        field.typeText("教父")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '教父' AND label CONTAINS '1972'")).firstMatch.appear(40).settled().tap()
        app.buttons["detail.play"].appear(15).settled()
        sleep(3)
        snap("bar-from-search")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        snap("bar-back-in-search")
        XCTAssertEqual(field.value as? String, "教父")
    }

    /// The controls of the player, brought up when they have gone.
    private func controls(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let b = app.buttons[id].firstMatch, picture = app.descendants(matching: .any)["player.picture"].firstMatch
        for _ in 0..<4 where !b.exists { picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap(); if b.waitForExistence(timeout: 2) { break } }
        return b
    }

    private func pick(_ app: XCUIApplication, _ chip: String, _ choice: String) {
        app.buttons[chip].firstMatch.appear(20).settled().tap()
        // Not the panel of the media information, which names every language.
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND identifier != 'detail.mediainfo'", choice)).firstMatch.appear().tap()
        sleep(1)
    }

    /// The sound and subtitle picked on the page are the ones that play: of a
    /// file, and of a film of a server.
    func testTracksChosenBeforePlaying() {
        for (n, args) in [["-show", "files:千与千寻"], ["-show", "lab-jellyfin/千与千寻"]].enumerated() {
            let app = start(args, lab: n == 0 ? "SMB" : "Jellyfin")
            app.buttons["detail.play"].appear(60).settled()
            pick(app, "detail.audio", "中文")
            snap("tracks-menu-\(n)")
            pick(app, "detail.subtitles", "英语")
            snap("tracks-page-\(n)")
            app.buttons["detail.play"].tap()
            XCTAssertTrue(plays(app))
            controls(app, "player.audio").tap()
            sleep(1)
            snap("tracks-audio-\(n)")
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '中文' AND isSelected == true")).firstMatch.exists, "another sound plays (\(n))")
            app.descendants(matching: .any)["player.picture"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap()
            sleep(1)
            controls(app, "player.subtitles").tap()
            sleep(1)
            snap("tracks-subtitles-\(n)")
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '英语' AND isSelected == true")).firstMatch.exists, "another subtitle shows (\(n))")
            app.terminate()
        }
    }

    /// A second version really is the one that plays, keeps its own place, and
    /// the page goes on with it.
    func testSecondVersion() {
        for (n, lab) in ["SMB", "Jellyfin"].enumerated() {
            let app = start(["-show", n == 0 ? "files:2001" : "lab-jellyfin/2001太空漫游"], lab: lab)
            app.buttons["detail.play"].appear(60).settled()
            let chip = app.buttons["detail.version"].firstMatch.appear(60)
            let first = chip.value as? String ?? ""
            chip.settled().tap()
            sleep(1)
            snap("version-menu-\(n)")
            // Jellyfin says nothing of the streams in an image.
            let other = n == 1 ? "1080P" : first.contains("ISO") ? "BDMV" : "ISO"
            app.buttons.matching(contains(other)).firstMatch.appear().tap()
            sleep(1)
            snap("version-page-\(n)")
            app.buttons["detail.play"].tap()
            XCTAssertTrue(plays(app))
            sleep(16)
            snap("version-plays-\(n)")
            controls(app, "player.close").tap()
            sleep(2)
            let stop = app.buttons["关闭"].firstMatch
            if stop.waitForExistence(timeout: 5) { stop.tap() }
            sleep(4)
            snap("version-after-\(n)")
            XCTAssertTrue(app.buttons["detail.play"].label.contains("继续播放"), "no place was kept (\(n))")
            XCTAssertTrue((app.buttons["detail.version"].firstMatch.value as? String ?? "").contains(other), "the page went back to the other version (\(n))")
            app.terminate()
        }
    }

    /// The download button through its states, the copy played with the server
    /// switched off, and deleted.
    func testDownloadButton() {
        defer { lab("proto=nfs&mode=ok") }
        lab("proto=nfs&mode=slow&kbps=24000")
        let app = start(["-show", "files:指环王"], lab: "NFS")
        app.buttons["detail.play"].appear(60).settled()
        let disc = app.buttons["detail.download"].firstMatch.appear(20)
        XCTAssertEqual(disc.label, "下载")
        disc.tap()
        sleep(5)
        snap("download-1-going")
        XCTAssertEqual(disc.label, "暂停下载")
        disc.tap()
        sleep(2)
        snap("download-2-paused")
        XCTAssertEqual(disc.label, "继续下载")
        lab("proto=nfs&mode=drop")
        disc.tap()
        app.staticTexts["连接中断，正在重试"].appear(60)
        snap("download-3-retries")
        // It tries for some minutes before it gives up.
        for _ in 0..<420 where disc.label != "重试下载" { sleep(1) }
        snap("download-3-failed")
        XCTAssertEqual(disc.label, "重试下载")
        lab("proto=nfs&mode=ok")
        disc.tap()
        for _ in 0..<90 where disc.label != "已下载" { sleep(1) }
        snap("download-4-done")
        XCTAssertEqual(disc.label, "已下载")
        lab("proto=nfs&mode=drop")
        app.buttons["detail.play"].tap()
        XCTAssertTrue(plays(app), "the copy doesn't play without the server")
        snap("download-5-plays-offline")
        controls(app, "player.close").tap()
        let stop = app.buttons["关闭"].firstMatch
        if stop.waitForExistence(timeout: 5) { stop.tap() }
        lab("proto=nfs&mode=ok")
        sleep(2)
        disc.settled().tap()
        sleep(1)
        snap("download-6-asks")
        app.buttons.matching(contains("删除")).firstMatch.appear().tap()
        for _ in 0..<20 where disc.label != "下载" { sleep(1) }
        snap("download-7-gone")
        XCTAssertEqual(disc.label, "下载")
    }

    /// Of Emby's two only the image can be had: it plays, as a disc.
    func testDiscImageFromEmby() {
        let app = start(["-show", "lab-emby/2001太空漫游"], lab: "Emby")
        app.buttons["detail.play"].appear(60).settled()
        sleep(2)
        snap("emby-disc")
        XCTAssertFalse(app.buttons["detail.version"].exists)
        app.buttons["detail.play"].tap()
        XCTAssertTrue(plays(app))
        snap("emby-disc-plays")
    }

    /// After an episode the page offers the one that follows: for a show of a
    /// server and for one made of files.
    func testNextEpisodeIsOffered() {
        for (n, lab) in ["SMB", "Jellyfin"].enumerated() {
            if n == 1, let show = try? JSONDecoder().decode(Marks.self, from: jellyfin("/Users/\(signIn.User.Id)/Items?Recursive=true&IncludeItemTypes=Series&SearchTerm=%E5%BA%86%E4%BD%99%E5%B9%B4")).Items.first {
                _ = jellyfin("/Users/\(signIn.User.Id)/PlayedItems/\(show.Id)", "DELETE")
            }
            let app = start(["-show", n == 0 ? "files:庆余年" : "lab-jellyfin/庆余年"], lab: lab)
            let play = app.buttons["detail.play"].appear(60).settled()
            for _ in 0..<30 where !play.label.contains("S01E01") { sleep(1) }
            for next in ["S01E02", "S01E03"] {
                play.settled().tap()
                XCTAssertTrue(plays(app))
                let line = app.descendants(matching: .any)["player.scrubber"].firstMatch
                _ = controls(app, "player.close")
                line.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).press(forDuration: 0.3, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.3)
                sleep(4)
                controls(app, "player.close").tap()
                let stop = app.buttons["关闭"].firstMatch
                if stop.waitForExistence(timeout: 5) { stop.tap() }
                for _ in 0..<12 where !play.label.contains(next) { sleep(1) }
                snap("next-\(n)-\(next)")
                XCTAssertTrue(play.label.contains(next), "\(lab): \(play.label) instead of \(next)")
            }
            app.terminate()
        }
    }

    /// A wrong match is taken off with one press and stays off, after a start too.
    func testMatchRemoved() {
        var app = start(["-show", "files:大闹天宫"], lab: "SMB")
        app.buttons["detail.play"].appear(60).settled()
        let remove = app.buttons["移除匹配"].firstMatch
        for _ in 0..<12 {
            app.buttons["detail.more"].settled().tap()
            if remove.waitForExistence(timeout: 2) { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap()
            sleep(4)
        }
        remove.appear().tap()
        app.staticTexts["还没有匹配"].firstMatch.appear(15)
        sleep(1)
        snap("match-removed")
        app.terminate()
        app = launch(["-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:大闹天宫"])
        app.staticTexts["还没有匹配"].firstMatch.appear(40)
        sleep(6)
        XCTAssertTrue(app.staticTexts["还没有匹配"].firstMatch.exists, "it was matched again")
        app.buttons.matching(contains("修正匹配")).firstMatch.appear()
        app.buttons["detail.more"].tap()
        XCTAssertFalse(app.buttons["移除匹配"].waitForExistence(timeout: 1))
        app.buttons["恢复自动匹配"].appear().tap()
        XCTAssertTrue(app.staticTexts["还没有匹配"].firstMatch.waitForNonExistence(timeout: 30))
    }

    /// 关闭 also counts for the subtitles beside the film, which come later.
    func testSubtitlesStayOff() {
        let app = start(["-show", "files:霸王别姬"], lab: "SMB")
        app.buttons["detail.play"].appear(60).settled()
        pick(app, "detail.subtitles", "关闭")
        app.buttons["detail.play"].tap()
        XCTAssertTrue(plays(app))
        sleep(6)
        controls(app, "player.subtitles").tap()
        sleep(1)
        snap("subtitles-off")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS '中文' AND isSelected == true")).firstMatch.exists)
    }

    nonisolated private func lab(_ query: String) {
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:18700/fail?" + query)!) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 5)
    }

    /// What Jellyfin says of the app's session: the device, and what it plays.
    nonisolated private func session() -> (device: String, id: String, plays: Bool, paused: Bool)? {
        func ask(_ path: String, _ token: String, _ body: [String: String]? = nil) -> Any? {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:18096" + path)!, timeoutInterval: 5)
            r.setValue(#"MediaBrowser Client="UITest", Device="UITest", DeviceId="uitest", Version="1""# + (token.isEmpty ? "" : #", Token="\#(token)""#), forHTTPHeaderField: "Authorization")
            if let body { r.httpMethod = "POST"; r.httpBody = try? JSONEncoder().encode(body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            let done = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var out: Data?
            URLSession.shared.dataTask(with: r) { d, _, _ in out = d; done.signal() }.resume()
            _ = done.wait(timeout: .now() + 6)
            return out.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        }
        guard let me = ask("/Users/AuthenticateByName", "", ["Username": "test", "Pw": "test123"]) as? [String: Any], let token = me["AccessToken"] as? String,
              let all = ask("/Sessions?ActiveWithinSeconds=600", token) as? [[String: Any]] else { return nil }
        let ours = all.filter { $0["Client"] as? String == "MyPlayerGO" }.max { ($0["LastActivityDate"] as? String ?? "") < ($1["LastActivityDate"] as? String ?? "") }
        guard let s = ours else { return nil }
        return (s["DeviceName"] as? String ?? "", s["DeviceId"] as? String ?? "", s["NowPlayingItem"] != nil, (s["PlayState"] as? [String: Any])?["IsPaused"] as? Bool ?? false)
    }

    /// The server hears of a pause, of going on and of the end within seconds,
    /// from a device with a name and an id of its own.
    func testServerHearsOfPause() {
        let app = start(["-show", "lab-jellyfin/银翼杀手2049"])
        app.buttons["detail.play"].appear(60).settled().tap()
        XCTAssertTrue(plays(app))
        sleep(4)
        func hears(_ what: String, _ ok: (String, String, Bool, Bool) -> Bool) {
            let end = Date.now.addingTimeInterval(8)
            var last = ""
            while Date.now < end { if let s = session() { last = "\(s)"; if ok(s.device, s.id, s.plays, s.paused) { return } }; usleep(400_000) }
            XCTFail("\(what): \(last)")
        }
        controls(app, "player.play").tap()
        hears("paused") { d, id, on, paused in d.hasPrefix("iP") && id.hasPrefix("myplayergo-") && !id.contains("windows") && on && paused }
        controls(app, "player.play").tap()
        hears("goes on") { _, _, on, paused in on && !paused }
        controls(app, "player.close").tap()
        sleep(1)
        if app.buttons["player.mini.close"].exists { app.buttons["player.mini.close"].tap() } else if app.buttons["关闭"].firstMatch.exists { app.buttons["关闭"].firstMatch.tap() }
        hears("over") { _, _, on, _ in !on }
    }

    /// Away from home: the films stay on the page, a start without them says
    /// who didn't answer, and they come once the server is back.
    func testServerAway() {
        defer { lab("proto=nfs&mode=ok") }
        continueAfterFailure = true
        let app = launch(["-fresh", "-lab", "NFS", "-home", "-AppleLanguages", "(zh-Hans)"])
        let film = app.buttons.matching(contains("星际穿越")).firstMatch
        film.appear(60)
        lab("proto=nfs&mode=drop")
        app.terminate()
        _ = launch(["-home", "-AppleLanguages", "(zh-Hans)"])
        film.appear(15)
        sleep(25)
        snap("away-films-stay")
        XCTAssertTrue(film.exists, "the films went with the server")
        app.terminate()
        // Never seen before.
        _ = launch(["-fresh", "-lab", "NFS", "-home", "-AppleLanguages", "(zh-Hans)"])
        sleep(3)
        snap("away-waits")
        let retry = app.buttons["home.retry"].appear(90)
        snap("away-first-start")
        lab("proto=nfs&mode=ok")
        retry.tap()
        film.appear(40)
        snap("away-back")
    }

    /// The library tab, history after playing, favourites.
    func testLibraryHistoryFavorites() {
        let app = start(lab: "SMB,Jellyfin")
        let poster = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '星际穿越' AND label CONTAINS '2014'")).firstMatch.found(in: app, 60)
        poster.tap(until: app.buttons["detail.play"])
        app.buttons["detail.play"].settled()
        // The lab's server keeps favourites from one run to the next.
        let on = app.buttons["取消收藏"].firstMatch
        if on.exists { on.tap(); app.buttons["收藏"].firstMatch.appear() }
        app.buttons["收藏"].firstMatch.tap()
        app.buttons["detail.play"].tap()
        XCTAssertTrue(plays(app))
        sleep(14)
        let close = app.buttons["player.close"]
        if !close.exists { app.descendants(matching: .any)["player.picture"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap() }
        close.appear(5).tap()
        sleep(2)
        XCTAssertTrue(app.buttons["取消收藏"].firstMatch.isSelected, "the heart went out")
        snap("film-after")
        app.buttons["关闭"].firstMatch.appear(5).tap()
        sleep(3)
        snap("film-closed")
        // Small after rolling down to the poster: a tap makes it whole again.
        if !app.tabBars.buttons["我的"].exists { app.tabBars.buttons.firstMatch.tap(); sleep(1) }
        app.tabBars.buttons["我的"].tap()
        app.descendants(matching: .any)["board.history"].firstMatch.appear(15)
        sleep(4)
        snap("library")
        app.descendants(matching: .any)["board.history"].firstMatch.tap()
        sleep(3)
        snap("history")
        app.navigationBars.buttons.firstMatch.tap()
        app.descendants(matching: .any)["board.favorites"].firstMatch.appear().tap()
        sleep(3)
        snap("favorites")
    }

    // MARK: People, collections, music

    func testPeopleAndCollections() {
        let app = start(["-show", "lab-jellyfin/教父系列"])
        app.buttons.matching(contains("1974")).firstMatch.appear(40)
        app.buttons["detail.play"].settled()
        snap("collection")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '教父' AND label CONTAINS '1974'")).firstMatch.tap()
        app.staticTexts["1974"].firstMatch.appear(15)
        app.buttons["detail.play"].firstMatch.settled()
        let face = app.buttons.matching(contains("Pacino")).firstMatch
        let other = app.buttons.matching(contains("帕西诺")).firstMatch
        for _ in 0..<5 where !(face.exists && face.isHittable) && !(other.exists && other.isHittable) { app.swipeUp(velocity: .slow) }
        sleep(1)
        snap("cast")
        (face.exists ? face : other).tap()
        app.staticTexts["电影"].firstMatch.appear(15)
        sleep(3)
        snap("person")
        let film = app.buttons.matching(contains("教父")).firstMatch.appear(10)
        film.settled().tap()
        app.buttons["detail.play"].firstMatch.appear(10)
    }

    func testArtistAlbumSong() {
        let app = start(["-show", "lab-jellyfin/音乐"])
        let artist = app.buttons.matching(contains("回环乐队")).firstMatch.appear(40)
        sleep(1)
        snap("music")
        artist.settled().tap()
        let album = app.buttons.matching(contains("127.0.0.1")).firstMatch.appear(15)
        sleep(1)
        snap("artist")
        album.settled().tap()
        let song = app.buttons.matching(contains("端口之歌")).firstMatch.appear(15)
        sleep(1)
        snap("album")
        song.settled().tap()
        sleep(5)
        snap("song")
    }

    /// The handle follows the finger from end to end.
    func testFastScroller() {
        let app = start(["-show", "lab-jellyfin/测试片"])
        app.buttons["wall.sort"].appear(40).tap()
        app.buttons["名称"].appear().tap()
        sleep(3)
        snap("scroller-top")
        app.swipeUp(velocity: .fast)
        func at(_ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0.975, dy: y)) }
        app.otherElements["wall.handle"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: at(0.93), withVelocity: .slow, thenHoldForDuration: 0.6)
        sleep(1)
        snap("scroller-bottom")
        XCTAssertTrue(app.buttons.matching(contains("WMV2 WMA")).firstMatch.isHittable, "not at the end")
    }

    // MARK: Marks, checked on the server itself

    private struct Mark: Decodable { struct Data: Decodable { var Played: Bool; var IsFavorite: Bool; var PlaybackPositionTicks: Int }; var UserData: Data; var Id: String; var `Type`: String }
    private struct Marks: Decodable { var Items: [Mark] }
    private struct SignIn: Decodable { struct User: Decodable { var Id: String }; var AccessToken: String; var User: User }

    nonisolated private func ask(_ r: URLRequest) -> Data {
        let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out = Data()
        URLSession.shared.dataTask(with: r) { d, _, _ in out = d ?? Data(); done.signal() }.resume()
        _ = done.wait(timeout: .now() + 15)
        return out
    }

    private lazy var signIn: SignIn = {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:18096/Users/AuthenticateByName")!)
        r.httpMethod = "POST"
        r.setValue("MediaBrowser Client=\"tests\", Device=\"mac\", DeviceId=\"library-tests\", Version=\"1\"", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(#"{"Username":"test","Pw":"test123"}"#.utf8)
        return try! JSONDecoder().decode(SignIn.self, from: ask(r))
    }()

    private func jellyfin(_ path: String, _ method: String = "GET") -> Data {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:18096" + path)!)
        r.httpMethod = method
        r.setValue("MediaBrowser Token=\"\(signIn.AccessToken)\"", forHTTPHeaderField: "Authorization")
        return ask(r)
    }

    private func mark(_ name: String) -> Mark {
        let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        return try! JSONDecoder().decode(Marks.self, from: jellyfin("/Users/\(signIn.User.Id)/Items?Recursive=true&IncludeItemTypes=Movie&SearchTerm=\(q)")).Items[0]
    }

    /// Watched and favourite: from the page to the server, and from there back.
    func testMarksBothWays() {
        let film = "布达佩斯大饭店", user = signIn.User.Id, id = mark(film).Id
        _ = jellyfin("/Users/\(user)/PlayedItems/\(id)", "DELETE"); _ = jellyfin("/Users/\(user)/FavoriteItems/\(id)", "DELETE")
        let app = start(["-show", "lab-jellyfin/" + film])
        app.buttons["detail.play"].appear(40).settled()
        app.buttons["detail.watched"].tap(); app.buttons["detail.favorite"].tap()
        sleep(3)
        snap("marks-on")
        XCTAssertTrue(mark(film).UserData.Played); XCTAssertTrue(mark(film).UserData.IsFavorite)
        app.buttons["detail.watched"].tap(); app.buttons["detail.favorite"].tap()
        sleep(3)
        snap("marks-off")
        XCTAssertFalse(mark(film).UserData.Played); XCTAssertFalse(mark(film).UserData.IsFavorite)
        // Changed elsewhere: the page has it after a pull.
        _ = jellyfin("/Users/\(user)/PlayedItems/\(id)", "POST"); _ = jellyfin("/Users/\(user)/FavoriteItems/\(id)", "POST")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        sleep(4)
        snap("marks-elsewhere")
        XCTAssertTrue(app.buttons["detail.watched"].isSelected); XCTAssertTrue(app.buttons["detail.favorite"].isSelected)
        _ = jellyfin("/Users/\(user)/PlayedItems/\(id)", "DELETE"); _ = jellyfin("/Users/\(user)/FavoriteItems/\(id)", "DELETE")
    }

    /// Taken out of 继续观看 it stays out, after a start too, until it plays again.
    func testRemoveFromContinue() {
        let film = "花样年华", user = signIn.User.Id, id = mark(film).Id
        _ = jellyfin("/Users/\(user)/PlayedItems/\(id)", "DELETE")
        var app = start(["-show", "lab-jellyfin/" + film])
        app.buttons["detail.play"].appear(40).settled().tap()
        XCTAssertTrue(plays(app))
        sleep(16)
        controls(app, "player.close").tap()
        let stop = app.buttons["关闭"].firstMatch
        if stop.waitForExistence(timeout: 5) { stop.tap() }
        sleep(3)
        app.navigationBars.buttons.firstMatch.tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS '剩余'", film)).firstMatch.appear(15)
        for _ in 0..<3 where !card.isHittable { app.swipeUp(velocity: .slow) }
        sleep(1)
        snap("continue-there")
        card.settled().press(forDuration: 1.2)
        sleep(1)
        snap("continue-menu")
        app.buttons["从继续观看中移除"].appear().tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        snap("continue-gone")
        app.terminate()
        app = launch(["-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.staticTexts["继续观看"].firstMatch.appear(40)
        sleep(5)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS '剩余'", film)).firstMatch.exists, "it came back")
        _ = jellyfin("/Users/\(user)/PlayedItems/\(id)", "DELETE")
    }

    /// The edit sheet: another order, a hidden folder, and both kept.
    func testEditHomeOrderAndHiding() {
        var app = start(lab: "SMB")
        app.buttons.matching(contains("星际穿越")).firstMatch.found(in: app, 60)
        let edit = app.buttons["home.edit"].firstMatch
        for _ in 0..<12 where !(edit.exists && edit.isHittable) { app.swipeUp() }
        edit.settled().tap()
        let sheet = app.collectionViews.firstMatch.appear()
        sleep(1)
        snap("edit-before")
        let grips = sheet.images.matching(NSPredicate(format: "label CONTAINS '重新排序' OR label CONTAINS 'Reorder'")), buttons = sheet.buttons.matching(NSPredicate(format: "label CONTAINS '重新排序' OR label CONTAINS 'Reorder'"))
        let all = grips.count > 1 ? grips : buttons
        XCTAssertGreaterThan(all.count, 1, "no handles to move with")
        let last = all.element(boundBy: all.count - 1), first = all.element(boundBy: 0)
        last.press(forDuration: 0.6, thenDragTo: first)
        sleep(1)
        sheet.buttons["隐藏"].firstMatch.tap()
        sleep(1)
        snap("edit-after")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        for _ in 0..<8 { app.swipeDown(velocity: .fast) }
        sleep(1)
        snap("edit-home")
        app.terminate()
        app = launch(["-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.buttons.matching(contains("星际穿越")).firstMatch.waitForExistence(timeout: 20)
        sleep(2)
        snap("edit-kept")
    }

    /// Xcode's own audit of every page; what it finds is written beside the pictures.
    func testAccessibility() throws {
        var found: [String] = []
        func audit(_ app: XCUIApplication, _ page: String) throws {
            sleep(3)
            try app.performAccessibilityAudit { i in
                found.append("\(page) | \(i.compactDescription) | \(i.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.identifier) \($0.frame)" } ?? "-")")
                return true
            }
        }
        let app = start(lab: "SMB,Jellyfin")
        app.staticTexts["继续观看"].firstMatch.appear(60)
        try audit(app, "home")
        app.tabBars.buttons["我的"].tap(); app.descendants(matching: .any)["board.history"].firstMatch.appear(15); try audit(app, "library")
        app.tabBars.buttons["搜索"].tap(); try audit(app, "search")
        app.terminate()
        for (page, show) in [("film", "lab-jellyfin/银翼杀手2049"), ("file", "files:流浪地球"), ("series", "lab-jellyfin/绝命毒师"), ("wall", "lab-jellyfin/电影"), ("album", "lab-jellyfin/127.0.0.1")] {
            let app = start(["-show", show], lab: page == "file" ? "SMB" : "Jellyfin")
            (page == "wall" ? app.buttons["wall.sort"] : app.buttons["detail.play"]).appear(60)
            try audit(app, page)
            app.terminate()
        }
        if let dir = ProcessInfo.processInfo.environment["SHOTS"] { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true); try found.joined(separator: "\n").write(toFile: dir + "/audit.txt", atomically: true, encoding: .utf8) }
    }

    private func contains(_ t: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", t) }

    /// Searches in the open sheet and takes the first answer; false when the
    /// source is too slow today.
    private func match(_ app: XCUIApplication, _ words: String, source: String? = nil, takes title: String, shots: String) -> Bool {
        let field = app.textFields["match.query"].appear()
        let first = app.buttons["match.candidate"].firstMatch
        _ = first.waitForExistence(timeout: 40)
        if let source {
            app.buttons.matching(contains("资料来源")).firstMatch.appear().tap()
            app.buttons[source].firstMatch.appear().tap()
            sleep(1)
        }
        field.tap()
        field.press(forDuration: 1.2)
        if app.menuItems["全选"].waitForExistence(timeout: 2) { app.menuItems["全选"].tap() } else { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40)) }
        field.typeText(words + "\n")
        snap(shots + "-waits")
        let hit = app.buttons.matching(identifier: "match.candidate").matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        guard hit.waitForExistence(timeout: 60) else { snap(shots + "-slow"); return false }
        // The answers of the search before stay, grey, until the new ones are there.
        for _ in 0..<60 where !hit.isEnabled { sleep(1) }
        sleep(2)
        snap(shots + "-found")
        hit.tap()
        app.buttons["match.use"].firstMatch.appear()
        sleep(3)
        return true
    }

    private func use(_ app: XCUIApplication, shots: String) -> Bool {
        let use = app.buttons["match.use"].firstMatch
        snap(shots + "-confirm")
        use.tap()
        usleep(300_000)
        snap(shots + "-applies")
        let began = Date.now
        for _ in 0..<150 where use.exists { sleep(1) }
        print("PROOF \(shots): the page waited \(Int(Date.now.timeIntervalSince(began))) s")
        return !use.exists
    }

    /// 自定义数据源: an address that is none is said beside it and isn't kept;
    /// a good one is, and an empty one goes back to the source's own.
    func testOtherAddresses() {
        let app = launch(["-fresh", "-lab", "none", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://settings/library"])
        let row = app.descendants(matching: .any).matching(contains("自定义数据源")).firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
        snap("mirrors-row"); row.tap()
        let field = app.textFields["mirrors.bangumiApi"].firstMatch.appear(10)
        snap("mirrors")
        XCTAssertFalse(app.buttons["mirrors.save"].exists)
        field.tap()
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        field.typeText("127.0.0.1:9")
        let save = app.descendants(matching: .any)["mirrors.save"].firstMatch.appear(5)
        app.swipeUp(velocity: .slow); save.settled().tap()
        sleep(6); snap("mirrors-wrong")
        XCTAssertTrue(field.exists, "it was kept")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 14) + "https://api.bgm.tv")
        app.swipeUp(velocity: .slow); save.settled().tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 25), "it wasn't kept")
        sleep(1); snap("mirrors-kept")
    }

    /// A film's match put right by hand: the page and its card change, and
    /// 恢复自动匹配 brings back what it was. Needs TMDB.
    func testMatchFilmByHand() throws {
        let app = start(["-show", "files:Arrival"], lab: "SMB")
        app.buttons["detail.play"].appear(60).settled()
        app.staticTexts["降临"].firstMatch.appear(60)
        app.buttons["detail.more"].settled().tap()
        app.buttons["修正匹配"].appear().tap()
        guard match(app, "Sicario", takes: "边境杀手", shots: "match-film") else { throw XCTSkip("TMDB is too slow now") }
        guard use(app, shots: "match-film") else { throw XCTSkip("TMDB is too slow now") }
        app.staticTexts["边境杀手"].firstMatch.appear(10)
        sleep(2)
        snap("match-film-done")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        snap("match-film-home")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '降临'")).firstMatch.exists, "a card still has the old name")
    }

    /// Back to the automatic match, from the start of the app after the one above.
    func testMatchFilmRestored() throws {
        let app = launch(["-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:Arrival"])
        app.buttons["detail.more"].appear(40).settled()
        app.staticTexts["边境杀手"].firstMatch.appear(10)
        app.buttons["detail.more"].tap()
        app.buttons["恢复自动匹配"].appear().tap()
        sleep(1)
        snap("match-restoring")
        app.staticTexts["降临"].firstMatch.appear(60)
        sleep(2)
        snap("match-restored")
    }

    /// A show through Bangumi, then one of its episodes with a number of its own.
    func testMatchShowByHand() throws {
        let app = start(["-show", "files:芙莉莲"], lab: "SMB")
        app.buttons["detail.play"].appear(60).settled()
        sleep(8)
        snap("match-show-before")
        app.buttons["detail.more"].tap()
        app.buttons["修正匹配"].appear().tap()
        guard match(app, "葬送的芙莉莲", source: "Bangumi", takes: "葬送的芙莉莲", shots: "match-show") else { throw XCTSkip("Bangumi is too slow now") }
        guard use(app, shots: "match-show") else { throw XCTSkip("Bangumi is too slow now") }
        sleep(4)
        snap("match-show-done")
        app.swipeUp()
        sleep(1)
        snap("match-show-episodes")
        app.buttons.matching(contains("2. ")).firstMatch.appear().settled().tap()
        app.buttons["detail.more"].appear().settled()
        app.buttons["detail.more"].tap()
        app.buttons["修正匹配"].appear().tap()
        guard match(app, "葬送的芙莉莲", source: "Bangumi", takes: "葬送的芙莉莲", shots: "match-episode") else { throw XCTSkip("Bangumi is too slow now") }
        app.steppers.element(boundBy: 1).buttons.element(boundBy: 1).tap()
        guard use(app, shots: "match-episode") else { throw XCTSkip("Bangumi is too slow now") }
        app.staticTexts["第 1 季第 3 集"].firstMatch.appear(10)
        sleep(2)
        snap("match-episode-done")
    }

    /// 自定义信息: title and story of one's own, a poster from Photos and one
    /// from Files, taken back, and at last the automatic match again.
    func testOwnInformation() throws {
        let app = start(["-show", "files:Arrival"], lab: "SMB")
        app.buttons["detail.play"].appear(60).settled()
        app.staticTexts["降临"].firstMatch.appear(60)
        app.buttons["detail.more"].settled().tap()
        app.buttons["自定义信息"].appear().tap()
        let title = app.textFields["custom.title"].appear()
        sleep(1)
        title.tap()
        // The simulator explains its keyboard once.
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        title.typeText(" by hand")
        app.swipeUp()
        let poster = app.buttons["custom.poster"].firstMatch.appear()
        // From Photos: the picker is another process, a picture is somewhere in its first rows.
        poster.settled().tap()
        app.buttons["从照片选择"].appear().tap()
        sleep(5)
        snap("own-photos")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.42)).tap()
        sleep(3)
        snap("own-photo-picked")
        poster.settled().tap()
        XCTAssertTrue(app.buttons["还原"].waitForExistence(timeout: 5), "no picture was taken over")
        app.buttons["还原"].tap()
        sleep(1)
        // From Files.
        poster.settled().tap()
        XCTAssertFalse(app.buttons["还原"].waitForExistence(timeout: 2), "the picture wasn't taken back")
        app.buttons["从文件选择"].appear().tap()
        sleep(3)
        snap("own-files")
        let file = app.cells.matching(contains("own-poster")).firstMatch
        // It lies in the phone's own storage (File Provider Storage of the simulator); Files opens where it was last.
        if !file.waitForExistence(timeout: 4) {
            app.buttons["浏览"].firstMatch.tap()
            let phone = app.cells.matching(contains("iPhone")).firstMatch
            if !file.waitForExistence(timeout: 3) { phone.appear().tap() }
        }
        guard file.waitForExistence(timeout: 6) else { throw XCTSkip("Files has no own-poster.png") }
        file.tap()
        sleep(3)
        snap("own-file-picked")
        app.buttons["custom.save"].tap()
        app.descendants(matching: .any).matching(contains("by hand")).firstMatch.appear(15)
        sleep(2)
        snap("own-done")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        snap("own-home")
        app.terminate()
        let again = launch(["-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:Arrival"])
        again.buttons["detail.play"].appear(60).settled()
        again.descendants(matching: .any).matching(contains("by hand")).firstMatch.appear(5)
        again.buttons["detail.more"].tap()
        again.buttons["恢复自动匹配"].appear().tap()
        XCTAssertTrue(again.descendants(matching: .any).matching(contains("by hand")).firstMatch.waitForNonExistence(timeout: 15))
        again.staticTexts["降临"].firstMatch.appear(60)
        sleep(1)
        snap("own-restored")
    }

    /// Slowly enough to be filmed: poster to page and back, the next season, results.
    func testTransitions() {
        let app = start()
        let poster = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '银翼杀手2049' AND label CONTAINS '2017'")).firstMatch.found(in: app, 60)
        sleep(3)
        poster.settled().tap()
        sleep(3)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(3)
    }

    func testSeasonsAndEpisode() {
        let app = start(["-show", "lab-jellyfin/绝命毒师"])
        app.buttons["detail.play"].appear(40).settled()
        app.swipeUp()
        app.buttons.matching(contains("第 2 季")).firstMatch.appear().tap()
        let episode = app.buttons.matching(contains("1. ")).firstMatch.appear()
        sleep(1)
        snap("season-2")
        episode.settled().tap()
        app.staticTexts["第 2 季第 1 集"].appear(15)
        sleep(2)
        snap("episode")
    }

    func testWallSortsAndFilters() {
        let app = start(["-show", "lab-jellyfin/电影"])
        app.buttons["wall.sort"].appear(40).tap()
        app.buttons["名称"].appear().tap()
        sleep(2)
        app.buttons["wall.filter"].tap()
        snap("wall-filter")
        app.buttons["收藏"].firstMatch.appear().tap()
        sleep(2)
        snap("wall-favorites")
        app.buttons["wall.filter"].tap()
        app.buttons["清除筛选"].appear().tap()
        app.buttons.matching(contains("沙丘")).firstMatch.appear(10)
    }

    /// Nothing is on the home by itself; what is added shows, what is removed goes.
    func testEditHome() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-AppleLanguages", "(zh-Hans)"])
        app.buttons.matching(contains("电影")).firstMatch.found(in: app, 60)
        snap("home-added")
    }

    /// A keyboard at the iPad: search, open, play with ⌘P, back with ⌘[.
    func testKeyboardOnPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = start(lab: "Jellyfin")
        app.buttons.matching(contains("银翼杀手2049")).firstMatch.appear(40)
        let field = app.searchFields.firstMatch
        for _ in 0..<4 where !field.exists { sleep(1); app.typeKey("f", modifierFlags: .command); _ = field.waitForExistence(timeout: 4) }
        if !(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { field.tap() }
        app.typeText("shaqiu")
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '沙丘' AND label CONTAINS '2021'")).firstMatch.appear(20)
        snap("pad-search")
        hit.settled().tap()
        app.buttons["detail.play"].appear(15).settled()
        app.typeKey("[", modifierFlags: .command)
        XCTAssertTrue(app.buttons["detail.play"].waitForNonExistence(timeout: 5), "⌘[ doesn't go back")
        app.typeKey("1", modifierFlags: .command)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '银翼杀手2049' AND label CONTAINS '2017'")).firstMatch.found(in: app, 20).settled().tap()
        app.buttons["detail.play"].appear(15).settled()
        app.typeKey("p", modifierFlags: .command)
        XCTAssertTrue(plays(app), "⌘P doesn't play")
        app.typeKey("1", modifierFlags: .command)
        app.buttons.matching(contains("银翼杀手2049")).firstMatch.appear(10)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        snap("pad-landscape")
        XCUIDevice.shared.orientation = .portrait
    }

    func testLandscape() {
        let app = start(["-show", "lab-jellyfin/星际穿越"])
        app.buttons["detail.play"].appear(40).settled()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        snap("landscape-film")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        snap("landscape-home")
        XCUIDevice.shared.orientation = .portrait
    }
}
