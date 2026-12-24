import XCTest

@MainActor
final class LiveTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private static let lab = "http://127.0.0.1:18800"

    private func start(_ more: [String] = [], lab: Bool = true) -> XCUIApplication {
        launch(["-fresh"] + (lab ? ["-lab", "IPTV"] : []) + ["-AppleLanguages", "(zh-Hans)"] + more)
    }

    private func openLive(_ app: XCUIApplication) {
        let tab = app.tabBars.buttons["直播"].firstMatch
        (tab.waitForExistence(timeout: 20) ? tab : app.buttons["直播"].firstMatch.appear()).tap()
        channel(app, "实验一台").appear(20)
    }

    private func channel(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.descendants(matching: .any)["channel." + name].firstMatch }

    /// A playlist by its address, from the sheet for sources; a wrong one first.
    func testAddPlaylist() {
        let app = start(lab: false)
        XCTAssertFalse(app.tabBars.buttons["直播"].exists, "the tab shows without a playlist")
        app.buttons["添加媒体来源"].firstMatch.appear(20).tap()
        let row = app.buttons["add.IPTV"].found(in: app, 40)
        while !row.isHittable { app.swipeUp(velocity: .slow) }
        let field = app.descendants(matching: .any)["live.address"].firstMatch
        row.tap(until: field)
        snap("live-add-empty")
        field.tap(); field.typeText("127.0.0.1:18800/nothing.m3u")
        app.buttons["live.save"].tap()
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS '没有内容'")).firstMatch.appear(20)
        snap("live-add-error")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.9)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40) + Self.lab + "/playlist.m3u")
        snap("live-add")
        app.buttons["live.save"].tap()
        channel(app, "实验一台").appear(20)
        sleep(2)
        snap("live-added")
    }

    /// Every list, the search, a favourite, the guide, both looks.
    func testLists() {
        let app = start(["-live.look", "list"])
        openLive(app)
        sleep(2)
        snap("live-list")
        channel(app, "实验新闻").swipeRight()
        sleep(1)
        snap("live-swipe")
        app.buttons.matching(NSPredicate(format: "label == '收藏' AND identifier != 'group.收藏'")).firstMatch.tap()
        app.buttons["group.收藏"].tap()
        channel(app, "实验新闻").appear()
        XCTAssertFalse(channel(app, "实验一台").exists)
        snap("live-favorites")
        app.buttons["group.最近观看"].tap()
        app.staticTexts["还没有看过的频道"].appear()
        snap("live-recent-empty")
        app.buttons["group.综合"].tap()
        channel(app, "实验 TS 直连").appear()
        XCTAssertFalse(channel(app, "实验新闻").exists)
        snap("live-group")
        app.buttons["group.综合"].swipeRight()
        app.buttons["group.全部频道"].settled().tap()
        channel(app, "实验新闻").appear()
        app.buttons["guide.实验一台"].firstMatch.tap()
        app.descendants(matching: .any)["programme.now"].firstMatch.appear()
        sleep(1)
        snap("live-channel-guide")
        app.navigationBars.buttons["关闭"].firstMatch.tap()
        app.buttons["live.guide"].tap()
        sleep(2)
        snap("live-guide")
        app.buttons["live.guide"].tap()
        channel(app, "实验一台").appear()
        let search = app.searchFields.firstMatch
        // An iPad held upright has a button for it.
        if !search.exists { app.navigationBars.buttons["搜索"].firstMatch.tap() }
        search.appear().tap()
        search.typeText("syxw")
        channel(app, "实验新闻").appear()
        XCTAssertFalse(channel(app, "实验一台").exists)
        snap("live-search")
        search.typeText("zzz")
        app.staticTexts["没有找到「syxwzzz」"].appear()
        snap("live-search-none")
    }

    /// Plays with a picture, closes to the mini player, and is marked in the list.
    func testPlays() {
        let app = start()
        openLive(app)
        app.buttons["group.综合"].tap()
        channel(app, "实验一台").appear().settled().tap()
        let picture = app.descendants(matching: .any)["player.picture"].firstMatch.appear(25)
        XCTAssertTrue(shows(within: 40), "the picture stays black")
        snap("live-plays")
        func reveal() { if !app.buttons["player.close"].firstMatch.exists { picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap() } }
        reveal()
        sleep(1)
        snap("live-player-bar")
        // Down the group it was picked in: a swipe to the left.
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.28)).press(forDuration: 0.02, thenDragTo: picture.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.28)))
        sleep(2)
        reveal()
        app.staticTexts["实验二台"].firstMatch.appear(15)
        XCTAssertTrue(shows(within: 40), "the next channel stays black")
        snap("live-next")
        reveal()
        app.buttons["player.close"].firstMatch.appear().tap()
        let row = channel(app, "实验二台").appear()
        XCTAssertTrue(row.isSelected, "the channel that plays isn't marked")
        sleep(1)
        snap("live-marked")
    }

    /// 12000 channels: there at once, searched as one types, scrolled without waiting.
    func testThousands() throws {
        let file = URL.temporaryDirectory.appending(path: "many.m3u")
        var text = "#EXTM3U\n"
        let kinds = ["新闻", "体育", "电影", "少儿", "音乐", "纪录", "生活", "财经"]
        for i in 1...12000 {
            let g = i % 120
            text += "#EXTINF:-1 tvg-id=\"c\(i)\" tvg-logo=\"\(Self.lab)/logo/\(["lab1", "lab2", "news", "movie", "sports", "kids", "ts", "none"][i % 8]).jpg?\(i)\" group-title=\"\(kinds[g % 8]) \(g + 1)\",\(kinds[g % 8])频道 \(i)\n\(Self.lab)/hls/lab1/index.m3u8?\(i)\n"
        }
        try text.write(to: file, atomically: true, encoding: .utf8)
        let app = start(["-live-url", file.path])
        (app.tabBars.buttons["直播"].firstMatch.appear(40)).tap()
        channel(app, "体育频道 1").appear(20)
        snap("live-many")
        for _ in 0..<6 { app.swipeUp(velocity: 6000) }
        snap("live-many-fast")
        app.buttons["live.groups"].appear().tap()
        sleep(1)
        snap("live-many-groups")
        app.navigationBars.buttons["关闭"].firstMatch.tap()
        // Far down the list the search is still there.
        let search = app.searchFields.firstMatch
        search.appear().settled().tap()
        search.typeText("dyy")
        search.typeText(XCUIKeyboardKey.delete.rawValue + "pd 11994")
        channel(app, "电影频道 11994").appear(3)
        snap("live-many-search")
        try? FileManager.default.removeItem(at: file)
    }

    /// The time grid: sideways through the day, a programme to come, and one that is on.
    func testGrid() {
        let app = start(["-live.guide", "YES"])
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let tab = app.tabBars.buttons["直播"].firstMatch
        (tab.waitForExistence(timeout: 20) ? tab : app.buttons["直播"].firstMatch.appear()).tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let row = app.buttons["grid.实验一台"].firstMatch.appear(20)
        sleep(2)
        snap("live-grid-start")
        let left = row.frame.minX
        app.scrollViews.element(boundBy: app.scrollViews.count - 1).swipeLeft()
        sleep(1)
        snap("live-grid-later")
        XCTAssertEqual(row.frame.minX, left, accuracy: 2, "the channels don't stay at the left")
        let seen = CGRect(x: row.frame.maxX + 10, y: 60, width: app.frame.width - row.frame.maxX - 40, height: app.frame.height - 120)
        let later = app.buttons.matching(NSPredicate(format: "label CONTAINS '电视剧：端口之恋'")).allElementsBoundByIndex.first { seen.contains(CGPoint(x: $0.frame.minX + 20, y: $0.frame.midY)) }
        XCTAssertNotNil(later)
        later?.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 20, dy: 0)).tap()
        app.buttons["观看"].firstMatch.appear()
        sleep(1)
        snap("live-programme")
        XCTAssertTrue(isPad || app.frame.width > app.frame.height)
    }

    func testLargeText() {
        let app = start(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        openLive(app)
        sleep(2)
        snap("live-large")
        app.buttons["live.guide"].tap()
        sleep(1)
        snap("live-large-guide")
    }

    /// The menu bar's keys, with a keyboard.
    func testKeys() throws {
        let app = start(["-live.look", "list"])
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        openLive(app)
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(channel(app, "实验新闻").waitForNonExistence(timeout: 5), "⌘1")
        app.typeKey("f", modifierFlags: .command)
        app.searchFields.firstMatch.appear()
        snap("keys-find")
        app.typeKey(",", modifierFlags: .command)
        app.navigationBars["设置"].firstMatch.appear()
        snap("keys-settings")
        app.typeKey("n", modifierFlags: .command)
        app.navigationBars["添加媒体来源"].firstMatch.appear()
        app.typeKey("4", modifierFlags: .command)
        XCTAssertTrue(app.navigationBars["添加媒体来源"].firstMatch.waitForNonExistence(timeout: 5), "⌘4 leaves the sheet open")
        // What plays: small, and stopped.
        if app.buttons["关闭"].firstMatch.exists { app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: []) }
        let row = channel(app, "实验新闻").appear()
        row.tap()
        app.descendants(matching: .any)["player.picture"].firstMatch.appear(25)
        XCTAssertTrue(shows(within: 40))
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any)["player.picture"].firstMatch.waitForNonExistence(timeout: 8), "⌘2 stays in the player")
        app.typeKey("l", modifierFlags: .command)
        app.descendants(matching: .any)["player.picture"].firstMatch.appear()
        snap("keys-player")
        app.typeKey(".", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any)["player.picture"].firstMatch.waitForNonExistence(timeout: 8), "⌘. doesn't stop")
    }

    /// Something else than black in the middle of the screen.
    private func shows(within seconds: Double) -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if let i = XCUIScreen.main.screenshot().image.cgImage {
                var px = [UInt8](repeating: 0, count: 16 * 16 * 4)
                let c = CGContext(data: &px, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                if let mid = i.cropping(to: CGRect(x: i.width / 4, y: i.height * 2 / 5, width: i.width / 2, height: i.height / 5)) {
                    c?.draw(mid, in: CGRect(x: 0, y: 0, width: 16, height: 16))
                    if stride(from: 0, to: px.count, by: 4).filter({ px[$0] > 40 || px[$0 + 1] > 40 || px[$0 + 2] > 40 }).count > 60 { return true }
                }
            }
            usleep(700_000)
        }
        return false
    }

    /// Playlists: the list, editing, removing. The tab goes with the last one.
    func testRemovePlaylist() {
        let app = start()
        openLive(app)
        app.buttons["live.more"].tap()
        snap("live-menu")
        app.buttons["播放列表"].firstMatch.appear().tap()
        let row = app.buttons["source.Lab IPTV"].appear()
        sleep(1)
        snap("live-playlists")
        row.tap()
        app.descendants(matching: .any)["live.address"].firstMatch.appear()
        sleep(1)
        snap("live-edit")
        let delete = app.buttons["live.delete"].firstMatch
        for _ in 0..<5 where !(delete.exists && delete.isHittable) { app.swipeUp() }
        delete.tap()
        app.buttons["删除"].firstMatch.appear().settled().tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10))
        sleep(1)
        snap("live-removed")
    }
}
