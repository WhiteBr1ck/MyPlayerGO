import XCTest

/// Pictures of what the owner looks at closely, and the ways to it.
@MainActor
final class LookTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    override func tearDown() { XCUIDevice.shared.appearance = .light }
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func label(_ t: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", t) }

    /// Every page of the hero, light and dark.
    func testHero() {
        for dark in [false, true] {
            XCUIDevice.shared.appearance = dark ? .dark : .light
            let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)"])
            app.staticTexts["继续观看"].firstMatch.appear(60); sleep(3)
            for n in 0..<8 {
                snap("hero-\(dark ? "dark" : "light")-\(n)")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.2)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)))
                sleep(2)
            }
        }
    }

    /// Films of files: their wide pictures with lettering, one without a match,
    /// in 继续观看, in the history and in 我的.
    func testOwnPictures() {
        let app = launch(["-fresh", "-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:银翼杀手"])
        app.buttons["detail.play"].firstMatch.appear(90)
        // The matching and its pictures come from the net.
        sleep(100)
        for (n, film) in ["银翼杀手", "疯狂的麦克斯", "庆余年"].enumerated() {
            if n > 0 { app.terminate(); app.launchArguments = ["-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:" + film]; app.launch() }
            app.buttons["detail.play"].firstMatch.appear(90).settled(); sleep(6)
            app.buttons["detail.play"].firstMatch.tap()
            any(app, "player.picture").appear(25); sleep(9)
            for _ in 0..<4 where !(app.buttons["player.close"].exists && app.buttons["player.close"].isHittable) { any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); usleep(600_000) }
            app.buttons["player.close"].tap(); sleep(2)
        }
        app.terminate(); app.launchArguments = ["-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)"]; app.launch()
        app.staticTexts["继续观看"].firstMatch.appear(60); sleep(5); snap("own-home")
        app.buttons["我的"].firstMatch.tap(); any(app, "board.history").appear(15); sleep(3); snap("own-mine")
        any(app, "board.history").tap(); sleep(3); snap("own-history")
    }

    /// 抽片: a short pull changes nothing, a long one draws a film; again
    /// draws another, beside it closes, its poster opens its page.
    func testFilmPull() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.buttons.matching(label("播放")).firstMatch.appear(60); sleep(9)
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)), poster = app.buttons["filmpull.poster"].firstMatch
        func pull(_ y: CGFloat, _ x: CGFloat = 0.5) { top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)), withVelocity: 500, thenHoldForDuration: 0.8) }
        pull(0.4)
        XCTAssertFalse(poster.waitForExistence(timeout: 4), "a short pull drew one")
        pull(0.82, 0.7)
        poster.appear(8); sleep(1); snap("filmpull")
        let first = poster.label
        app.buttons["filmpull.again"].firstMatch.tap(); sleep(1)
        poster.appear(8); sleep(1); snap("filmpull-again")
        XCTAssertNotEqual(poster.label, first)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        XCTAssertTrue(poster.waitForNonExistence(timeout: 4)); sleep(4)
        pull(0.82)
        poster.appear(8).settled(); let name = poster.label
        poster.tap()
        app.buttons["detail.play"].firstMatch.appear(15); sleep(2); snap("filmpull-page")
        XCTAssertTrue(app.staticTexts[name].firstMatch.exists || app.otherElements[name].firstMatch.exists, name)
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        XCTAssertFalse(poster.exists)
        app.buttons.matching(label("播放")).firstMatch.appear(5)
    }

    /// The film's page: ratings side by side, media information in one panel
    /// however many tracks there are, all of them behind it.
    func testDetailPage() {
        for film in ["银翼杀手2049", "星际穿越"] {
            let app = launch(["-fresh", "-lab", "Jellyfin", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/" + film])
            app.buttons["detail.play"].firstMatch.appear(60)
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Jellyfin '")).firstMatch.waitForExistence(timeout: 20), "no rating")
            // The choice of sound and subtitles stands in the badges' line.
            let subtitles = app.buttons["detail.subtitles"].firstMatch.appear(20), play = app.buttons["detail.play"].firstMatch
            XCTAssertLessThan(subtitles.frame.maxY, play.frame.minY + 1)
            sleep(2); snap("page-top-" + film)
            let info = app.buttons["detail.mediainfo"].firstMatch
            for n in 0..<8 where !(info.exists && info.isHittable) { app.swipeUp(velocity: 900); sleep(1); snap("page-\(film)-\(n)") }
            app.swipeUp(); sleep(1); snap("page-info-" + film)
            info.tap()
            any(app, "mediainfo").appear(8); sleep(1); snap("page-sheet-" + film)
        }
    }

    /// A film opened before it is matched: 播放 stands still while title,
    /// lettering, facts and ratings come.
    func testPlayStandsStill() {
        let app = launch(["-fresh", "-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:千与千寻"])
        let play = app.buttons["detail.play"].firstMatch.appear(60).settled(), first = play.frame
        snap("still-first")
        let rated = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'TMDB ' OR label BEGINSWITH 'Bangumi '")).firstMatch
        XCTAssertTrue(rated.waitForExistence(timeout: 60), "never matched")
        sleep(3); snap("still-last")
        XCTAssertEqual(play.frame.minY, first.minY, accuracy: 1)
    }

    /// Holding a folder or a film on a server offers 测速, which measures it.
    func testSpeedByHolding() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        let folder = app.cells["row.测试"].appear(30)
        XCTAssertTrue(app.descendants(matching: .any)["folder.search"].firstMatch.isHittable)
        folder.press(forDuration: 1.2)
        app.buttons["测速"].firstMatch.appear(); snap("hold-folder")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap(); sleep(1)
        folder.tap(); app.cells["row.格式"].appear(20).tap()
        let film = app.cells["row.H264 AAC 1080p24.mp4"].appear(20); sleep(1); snap("folder-top")
        film.press(forDuration: 1.2); snap("hold-film")
        app.buttons["测速"].firstMatch.appear().tap()
        app.staticTexts.matching(label("MB/s")).firstMatch.appear(30); snap("hold-speed")
        app.navigationBars.buttons["关闭"].firstMatch.tap(); sleep(1)
        app.swipeUp(velocity: .slow); sleep(1); snap("folder-scrolled")
        XCTAssertTrue(app.descendants(matching: .any)["folder.search"].firstMatch.isHittable, "the search field went with the page")
    }

    /// For a film of it: into folders and back, and a word typed.
    func testFolderSearchOnFilm() {
        if ProcessInfo.processInfo.environment["DARK"] == "1" { XCUIDevice.shared.appearance = .dark }
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://files"])
        app.cells["row.Lab SMB"].appear(30); sleep(2)
        app.cells["row.Lab SMB"].tap(); app.cells["row.测试"].appear(20); sleep(2)
        app.cells["row.测试"].tap(); app.cells["row.格式"].appear(20); sleep(2)
        app.cells["row.格式"].tap(); app.cells["row.H264 AAC 1080p24.mp4"].appear(20); sleep(2)
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        let f = app.descendants(matching: .any)["folder.search"].firstMatch.appear(); f.tap(); sleep(2); f.typeText("电"); sleep(2); snap("search-typed")
        XCTAssertTrue(app.cells["row.电影"].exists); XCTAssertFalse(app.cells["row.测试"].exists)
        app.buttons["关闭"].firstMatch.exists ? app.buttons["关闭"].firstMatch.tap() : app.buttons["取消"].firstMatch.tap(); sleep(2)
        XCTAssertTrue(app.cells["row.测试"].waitForExistence(timeout: 5))
    }
}
