import XCTest

/// The bar of a phone, and the way between it and the player. Needs the lab.
@MainActor
final class BarTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func isWide(_ app: XCUIApplication) -> Bool { let f = app.windows.firstMatch.frame; return f.width > f.height }
    private func waits(_ what: String, _ seconds: Double = 6, _ test: () -> Bool) {
        let end = Date.now.addingTimeInterval(seconds)
        while !test(), Date.now < end { usleep(150_000) }
        XCTAssertTrue(test(), what)
    }
    private func close(_ app: XCUIApplication) { press(app, "player.close") }
    /// The controls go by themselves.
    private func press(_ app: XCUIApplication, _ id: String) {
        let b = app.buttons[id]
        for _ in 0..<4 where !(b.exists && b.isHittable) { any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); _ = b.waitForExistence(timeout: 2) }
        b.tap()
    }

    func testTabs() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.staticTexts["继续观看"].firstMatch.appear(60)
        sleep(4); snap("bar-home")
        for (n, id) in [("我的", "library"), ("媒体库", "files"), ("搜索", "search")] {
            app.tabBars.buttons[n].firstMatch.appear().tap(); sleep(3); snap("bar-" + id)
        }
        XCTAssertFalse(app.tabBars.staticTexts["媒体库"].exists, "names under the icons")
        app.tabBars.buttons["媒体库"].firstMatch.tap()
        app.cells["row.Lab Jellyfin"].appear()
        let server = app.cells["row.Lab SMB"].appear()
        server.swipeLeft(); sleep(1); snap("bar-swipe")
        app.buttons["编辑连接"].firstMatch.appear(); server.swipeRight(); sleep(1)
        server.tap()
        app.descendants(matching: .any)["folder.search"].firstMatch.appear()
        snap("bar-folder")
    }

    /// A row held and moved: it keeps its round corners, and stays where it was put.
    func testDragRowAndAddSheet() throws {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://files"])
        let first = app.cells["row.Lab SMB"].appear(30), second = app.cells["row.Lab Jellyfin"].appear(30)
        let wasFirst = first.frame.minY < second.frame.minY
        let (upper, lower) = wasFirst ? (first, second) : (second, first)
        sleep(1)
        upper.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 1, thenDragTo: lower.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 1.6)), withVelocity: 60, thenHoldForDuration: 2)
        sleep(1); snap("drag-after")
        XCTAssertNotEqual(first.frame.minY < second.frame.minY, wasFirst, "the row went back")
        app.buttons["sources.add"].firstMatch.appear().tap()
        app.buttons["add.Jellyfin"].firstMatch.appear(10); sleep(1); snap("add-top")
        app.swipeUp(velocity: .slow); sleep(1); snap("add-scrolled")
    }

    /// The tab that is open, touched again: its start, then the top.
    func testTabAgain() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin,Emby", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://files"])
        app.cells["row.Lab SMB"].appear(30).tap()
        app.descendants(matching: .any)["folder.search"].firstMatch.appear(20); sleep(1)
        app.tabBars.buttons["媒体库"].firstMatch.tap()
        app.cells["row.Lab SMB"].appear(8)
        app.tabBars.buttons["主页"].firstMatch.tap()
        app.staticTexts["继续观看"].firstMatch.appear(60); sleep(2)
        let library = app.buttons["home.library"].firstMatch.appear(), top = library.frame.minY
        app.swipeUp(); app.swipeUp(); sleep(1); snap("again-small")
        app.tabBars.buttons["主页"].firstMatch.tap(); sleep(2); app.tabBars.buttons["主页"].firstMatch.tap(); sleep(2)
        snap("again-top")
        XCTAssertEqual(library.frame.minY, top, accuracy: 2)
    }

    /// The iPad's sidebar has the servers too, and they open in it.
    func testSidebar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.staticTexts["继续观看"].firstMatch.appear(60)
        sleep(2)
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS '边栏' OR identifier CONTAINS[c] 'sidebar'")).firstMatch.appear().tap()
        sleep(2); snap("sidebar")
        let server = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Lab SMB'")).firstMatch.appear(8)
        server.tap(); sleep(4); snap("sidebar-server")
        app.descendants(matching: .any)["folder.search"].firstMatch.appear(20)
        // Another one of the same group, and back to a tab.
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS '边栏' OR identifier CONTAINS[c] 'sidebar'")).firstMatch.appear().tap(); sleep(2)
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Lab Jellyfin'")).firstMatch.appear(8).tap(); sleep(5); snap("sidebar-other")
        XCTAssertFalse(app.descendants(matching: .any)["folder.search"].firstMatch.exists, "the first server is still there")
        app.staticTexts["继续观看"].firstMatch.appear(30)
    }

    /// The hero goes round: past the last page comes the first again.
    func testHeroGoesRound() throws {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin,Emby", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.staticTexts["继续观看"].firstMatch.appear(60)
        sleep(6); snap("hero-1")
        let at = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.25))
        let dots = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '第' AND label CONTAINS '1'")).firstMatch
        _ = dots.exists
        at.press(forDuration: 0.05, thenDragTo: to); sleep(2); snap("hero-2")
        for _ in 0..<8 { at.press(forDuration: 0.03, thenDragTo: to); sleep(1) }
        snap("hero-round")
        to.press(forDuration: 0.05, thenDragTo: at); sleep(2); snap("hero-back")
        app.buttons["home.library"].firstMatch.appear().tap(); sleep(1); snap("hero-menu")
        app.buttons.matching(NSPredicate(format: "label == 'Lab Emby'")).firstMatch.appear().tap(); sleep(6); snap("hero-emby")
    }

    /// What a folder says of its films.
    func testFolderRows() throws {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        app.cells["row.测试"].appear(30).tap(); app.cells["row.HDR"].appear(20).tap()
        app.cells["row.Dolby Vision P5 2160p.mkv"].appear(20)
        sleep(8); snap("folder-rows")
        let f = app.descendants(matching: .any)["folder.search"].firstMatch.appear(); f.tap(); f.typeText("P8"); sleep(2); snap("folder-search")
        XCTAssertFalse(app.cells["row.Dolby Vision P5 2160p.mkv"].exists)
        app.cells["row.Dolby Vision P8.1 2160p.mp4"].appear()
    }

    /// A wide film turns itself, goes back upright into the bar, and out of it
    /// again. The bar goes with a swipe to the side.
    func testFilmTurnsAndComesBack() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        let folder = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(30)
        let format = app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch
        folder.tap(until: format)
        let file = app.cells["row.H264 AAC 1080p24.mp4"]
        format.tap(until: file)
        sleep(1)
        file.playFromItsPage(app)
        any(app, "player.picture").appear(15)
        waits("the film stays upright") { isWide(app) }
        sleep(4); snap("bar-wide")
        press(app, "player.rotate")
        waits("the button doesn't turn it") { !isWide(app) }
        sleep(1)
        press(app, "player.rotate")
        waits("the button doesn't turn it back") { isWide(app) }
        sleep(1)
        close(app)
        waits("the pages stay on their side") { !isWide(app) }
        sleep(2); snap("bar-mini")
        app.buttons["mini.open"].appear().tap()
        waits("opened from the bar it stays upright") { isWide(app) }
        sleep(2)
        close(app)
        waits("the pages stay on their side") { !isWide(app) }
        sleep(2)
        let bar = app.buttons["mini.open"].appear()
        let at = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: 30, dy: 0)))
        sleep(1)
        XCTAssertTrue(bar.exists && bar.isHittable, "a small push closes it")
        at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: 170, dy: 6)))
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "a swipe to the side doesn't close it")
        sleep(1); snap("bar-gone")
    }

    /// Another episode takes the page's place: one step back is the series.
    /// The film made small waits.
    func testEpisodesSwitchInPlaceAndSmallIsPaused() throws {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/绝命毒师"])
        app.buttons["detail.play"].firstMatch.appear(60)
        sleep(3); app.swipeUp(); sleep(1)
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '1. '")).firstMatch.appear(20)
        first.tap(); sleep(3); snap("episode-1")
        let code = app.staticTexts["第 1 季第 1 集"].firstMatch.appear(15)
        let other = app.buttons.matching(NSPredicate(format: "label CONTAINS '2. '")).firstMatch
        for _ in 0..<4 where !(other.exists && other.isHittable) { app.swipeUp() }
        other.tap(); sleep(3)
        for _ in 0..<3 { app.swipeDown() }
        snap("episode-2")
        app.staticTexts["第 1 季第 2 集"].firstMatch.appear(10)
        XCTAssertFalse(code.exists)
        app.buttons["detail.play"].firstMatch.tap()
        any(app, "player.picture").appear(20); sleep(4)
        close(app); sleep(2)
        app.buttons["播放"].firstMatch.appear(8)
        XCTAssertFalse(app.buttons["暂停"].firstMatch.exists, "it goes on while small")
        snap("episode-small")
        app.buttons["mini.close"].tap(); sleep(1)
        app.navigationBars.buttons.firstMatch.tap(); sleep(2); snap("episode-back")
        XCTAssertFalse(app.staticTexts["第 1 季第 1 集"].exists, "the other episode is under it")
        XCTAssertFalse(app.staticTexts["第 1 季第 2 集"].exists)
    }

    /// One that was filmed upright stands.
    func testTallFilmStands() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launch(["-player-demo", "-player-file", "测试/画面/竖屏 1080x1920.mp4"])
        any(app, "player.picture").appear(30)
        sleep(6)
        XCTAssertFalse(isWide(app))
        snap("bar-tall")
    }
}
