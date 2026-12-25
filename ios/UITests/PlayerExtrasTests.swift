import XCTest

/// Screenshot, music queue, 弹幕, online subtitles, a link, a channel that
/// drops. Needs the test lab; online subtitles need the net.
@MainActor
final class PlayerExtrasTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func button(_ app: XCUIApplication, _ names: String...) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label IN %@", names)).firstMatch }
    private func text(_ app: XCUIApplication, containing all: String...) -> XCUIElement {
        app.staticTexts.matching(NSCompoundPredicate(orPredicateWithSubpredicates: all.map { NSPredicate(format: "label CONTAINS %@", $0) })).firstMatch
    }

    private func controls(_ app: XCUIApplication) {
        let play = app.buttons["player.play"]
        for _ in 0..<5 {
            if play.exists, play.isHittable { return }
            any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap()
            if play.waitForExistence(timeout: 2) { return }
        }
        XCTFail("no controls")
    }

    private func film(_ path: String, _ more: [String] = []) -> XCUIApplication {
        let app = launch(["-player-demo", "-player-file", path] + more)
        any(app, "player.picture").appear(30)
        sleep(4)
        return app
    }

    /// The small window: by its button, and by itself when the app is left.
    /// The simulator has it on the iPad only.
    func testPictureInPicture() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "no picture in picture in an iPhone's simulator")
        // Not the demo: the app itself hears that it is left.
        let app = launch(["-fresh", "-lab", "SMB", "-home", "-startsPiPOnLeaving", "YES", "-AppleLanguages", "(zh-Hans)", "-show", "files:千与千寻"])
        app.buttons["detail.play"].appear(60).tap()
        any(app, "player.picture").appear(30)
        sleep(4)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for byButton in [false, true] {
            controls(app)
            let time = "\(any(app, "player.scrubber").value ?? "")"
            let pip = button(app, "画中画", "Picture in Picture").appear()
            if byButton { pip.tap(); sleep(2) }
            XCUIDevice.shared.press(.home)
            sleep(8)
            snap("pip-home-\(byButton)")
            XCTAssertTrue(board.exists)
            app.activate()
            sleep(3)
            controls(app)
            snap("pip-back-\(byButton)")
            // It went on while the app was away. Where the picture is only the
            // pictures show: the system's window isn't among the elements.
            func seconds(_ t: String) -> Int { t.filter { $0.isNumber || $0 == ":" }.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) } }
            let now = "\(any(app, "player.scrubber").value ?? "")"
            XCTAssertGreaterThan(seconds(now) - seconds(time), 8, "\(time) … \(now)")
            print("PIP", byButton, time, any(app, "player.scrubber").value ?? "")
            XCTAssertFalse(any(app, "player.problem").exists)
        }
    }

    func testScreenshot() {
        let app = film("测试/格式/H264 AAC 1080p24.mp4")
        // Upright: on its side reading the screen takes the test tool longer
        // than the words stay.
        controls(app)
        if app.buttons["player.rotate"].exists { app.buttons["player.rotate"].tap(); sleep(2) }
        controls(app); app.buttons["player.more"].tap()
        button(app, "截图", "Screenshot").appear().tap()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard"), alert = board.alerts.firstMatch
        // Asked only once: later the words come at once, and go.
        let saved = text(app, containing: "截图已存到相册", "Screenshot saved")
        if !saved.exists, !saved.waitForExistence(timeout: 2) {
            XCTAssertTrue(alert.exists, "neither the question nor the words")
            snap("photos-alert"); alert.buttons.element(boundBy: alert.buttons.count - 1).tap()
            saved.appear(8)
        }
        snap("photos-saved")
    }

    func testMusicQueue() throws {
        // The simulator reads the lab's files on this Mac.
        let path = labFolder + "/media/音乐/回环乐队/127.0.0.1 (2024)/01 本机.flac"
        let app = launch(["-player-demo", "-player-path", path])
        let title = app.staticTexts["player.title"].appear(30), first = title.label
        sleep(2)
        app.buttons["player.shuffle"].tap()
        XCTAssertTrue(app.buttons["player.shuffle"].isSelected)
        XCTAssertEqual(title.label, first, "what plays goes on")
        button(app, "下一部", "Next").tap(); sleep(3)
        XCTAssertNotEqual(title.label, first)
        app.buttons["player.shuffle"].tap()
        XCTAssertFalse(app.buttons["player.shuffle"].isSelected)
        let again = app.buttons["player.repeat"]
        var seen = [again.label]
        for _ in 0..<3 { again.tap(); usleep(400_000); seen.append(again.label) }
        XCTAssertEqual(Set(seen).count, 3); XCTAssertEqual(seen.first, seen.last)
        app.buttons["player.episodes"].tap()
        any(app, "player.card").appear()
        snap("music-queue")
    }

    func testPicksComments() {
        let app = film("剧集/庆余年 (2019)/Season 1/庆余年.S01E01.1080p.WEB-DL.H265.AAC.mkv", ["-player-script", "danmaku,2"])
        sleep(3)
        controls(app); app.buttons["player.danmaku"].tap()
        app.buttons["player.danmaku.change"].appear().settled().tap()
        let show = app.cells.buttons.firstMatch.appear(12)
        snap("comments-search")
        show.settled().tap()
        sleep(2)
        snap("comments-episodes")
        app.cells.buttons.element(boundBy: 1).appear(12).tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForNonExistence(timeout: 8), "the sheet stays after a choice")
        sleep(3)
        controls(app); app.buttons["player.danmaku"].tap()
        let count = text(app, containing: "条弹幕", " comments").appear(8)
        snap("comments-loaded")
        XCTAssertNotNil(count.label.rangeOfCharacter(from: .decimalDigits), count.label)
    }

    /// Controls that are there already may go under the tap: fresh ones stay for three seconds.
    private func openSubtitles(_ app: XCUIApplication) {
        let b = app.buttons["player.subtitles"].firstMatch, card = any(app, "player.card")
        _ = app.buttons["player.play"].waitForNonExistence(timeout: 6)
        controls(app)
        b.tap()
        card.appear()
    }

    func testAppliesOnlineSubtitle() throws {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-show", "lab-jellyfin/星际穿越"])
        app.buttons["detail.play"].appear(40).tap(until: any(app, "player.picture"))
        sleep(5)
        openSubtitles(app)
        app.buttons["player.subtitles.online"].settled()
        if !app.buttons["player.subtitles.online"].isHittable { any(app, "player.card").swipeUp() }
        app.buttons["player.subtitles.online"].tap()
        let save = button(app, "保存", "Save")
        try XCTSkipUnless(save.waitForExistence(timeout: 25), "nothing found, or no net")
        snap("online-found")
        save.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.5)).tap()
        text(app, containing: "使用中", "In Use").appear(20)
        snap("online-applied")
        button(app, "关闭", "Close").tap()
        sleep(1)
        openSubtitles(app); sleep(1)
        snap("online-in-list")
        XCTAssertFalse(app.buttons["player.subtitle.off"].isSelected)
    }

    /// Kept over a restart, shown while they come, played from the phone.
    func testDownloads() {
        func into(_ app: XCUIApplication, _ names: [String], file: String) {
            for n in names { app.cells.containing(NSPredicate(format: "label CONTAINS %@", n)).firstMatch.found(in: app).settled().tap() }
            app.cells["row." + file].appear(20).settled().press(forDuration: 1)
            button(app, "下载", "Download").appear().tap()
            sleep(4)
        }
        into(launch(["-fresh", "-lab", "SMB", "-open", "myplayergo://server/lab-smb"]), ["测试", "格式"], file: "H264 AAC 1080p24.mp4")
        into(launch(["-lab", "SMB", "-open", "myplayergo://server/lab-smb"]), ["电影", "星际穿越"], file: "Interstellar.2014.2160p.UHD.BluRay.REMUX.HDR.HEVC.80Mbps.mkv")
        let app = launch(["-open", "myplayergo://downloads"])
        let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'download.'")).firstMatch.appear(20)
        sleep(2)
        snap("downloads")
        // The large one isn't needed any more.
        let coming = app.cells.containing(NSPredicate(format: "label CONTAINS '星际' OR label CONTAINS 'Interstellar'")).firstMatch
        if coming.exists { coming.swipeLeft(); button(app, "取消下载", "Cancel Download").appear().tap() }
        done.settled().tap()
        any(app, "player.picture").appear(15)
        sleep(4)
        controls(app)
        XCTAssertFalse(any(app, "player.problem").exists)
        app.buttons["player.close"].tap()
    }

    /// The server goes away in the middle: the row says that it tries again.
    func testDownloadSaysThatItTriesAgain() {
        addTeardownBlock { @MainActor in self.lab("ok", "ftp") }
        let app = launch(["-fresh", "-lab", "FTP", "-open", "myplayergo://server/lab-ftp"])
        for n in ["电影", "星际穿越"] { app.cells.containing(NSPredicate(format: "label CONTAINS %@", n)).firstMatch.found(in: app).settled().tap() }
        app.cells["row.Interstellar.2014.2160p.UHD.BluRay.REMUX.HDR.HEVC.80Mbps.mkv"].appear(20).settled().press(forDuration: 1)
        let load = button(app, "下载", "Download").appear()
        lab("slow&kbps=80000", "ftp")
        load.tap()
        sleep(2)
        let list = launch(["-open", "myplayergo://downloads"])
        sleep(4)
        lab("drop", "ftp")
        text(list, containing: "正在重试", "retrying", "Retrying").appear(60)
        snap("downloads-retrying")
        lab("ok", "ftp")
        XCTAssertTrue(text(list, containing: "正在重试", "retrying", "Retrying").waitForNonExistence(timeout: 90), "it goes on")
        snap("downloads-again")
    }

    /// Needs the net, the first time for its data as well.
    func testTranslatesASubtitle() {
        let app = film("测试/字幕/多音轨多字幕.mkv")
        controls(app); app.buttons["player.subtitles"].tap()
        any(app, "player.card").appear()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.subtitle.' AND label BEGINSWITH 'English'")).firstMatch.settled().tap()
        let page = app.buttons["player.subtitles.translate"]
        for _ in 0..<3 where !page.isHittable { any(app, "player.card").swipeUp() }
        page.tap()
        app.buttons["player.translate.start"].appear().tap()
        sleep(2)
        snap("translate-running")
        text(app, containing: "翻译完成", "已完成", "Translated", "Done").appear(90)
        snap("translate-done")
    }

    func testLinkByHand() {
        let app = launch(["-fresh"])
        button(app, "添加媒体来源", "Add Source").appear(30).tap()
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS '打开链接' OR label CONTAINS 'Open a Link'")).firstMatch
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        row.tap()
        let field = app.alerts.textFields.firstMatch.appear()
        field.tap(); field.typeText("http://127.0.0.1:18800/hls/lab1/index.m3u8")
        app.alerts.buttons.element(boundBy: 1).tap()
        any(app, "player.picture").appear(15)
        sleep(8)
        snap("link")
        XCTAssertFalse(any(app, "player.problem").exists)
    }

    // MARK: Channels

    private func lab(_ mode: String, _ proto: String = "iptv") {
        let done = expectation(description: mode)
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:18700/fail?proto=\(proto)&mode=\(mode)")!) { _, _, _ in done.fulfill() }.resume()
        wait(for: [done], timeout: 5)
    }

    func testChannelDropsAndComesBack() {
        let app = launch(["-player-demo", "-player-channel", "1"])
        any(app, "player.picture").appear(30)
        sleep(6)
        addTeardownBlock { @MainActor in self.lab("ok") }
        lab("drop")
        let lost = text(app, containing: "正在重新连接", "Reconnecting", "信号中断", "Signal lost")
        let end = Date.now.addingTimeInterval(60)
        // While it waits there is the ring and no play button.
        while !lost.exists, Date.now < end {
            if !app.buttons["player.close"].exists { any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap() }
            usleep(500_000)
        }
        XCTAssertTrue(lost.exists, "nothing says that the channel is gone")
        snap("live-lost")
        lab("ok")
        let back = Date.now.addingTimeInterval(60)
        while lost.exists || !app.buttons["player.play"].exists, Date.now < back {
            if !app.buttons["player.close"].exists { any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap() }
            usleep(500_000)
        }
        controls(app)
        XCTAssertFalse(lost.exists, "it doesn't come back")
        snap("live-again")
    }

    func testRewindsAChannel() {
        let app = launch(["-player-demo", "-player-channel", "1"])
        let picture = any(app, "player.picture").appear(30)
        sleep(50)
        controls(app)
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "value BEGINSWITH '−'")).firstMatch.appear(10)
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.2, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
        let back = app.buttons["player.live.back"].appear(10)
        snap("live-rewound")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 12), "still behind")
        XCTAssertTrue(picture.exists)
        snap("live-now")
    }
}
