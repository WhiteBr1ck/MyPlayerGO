import XCTest

/// Pictures, stills, lyrics and Traditional Chinese.
@MainActor final class CatchUpTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// A folder of photos: in the list, and close together; one opens, the
    /// next comes by a swipe, near by a double tap, and it goes back.
    func testPicturesOfAFolder() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        app.cells["row.照片"].firstMatch.found(in: app).tap()
        app.cells["row.2024 夏天"].firstMatch.appear(20).settled().tap()
        let first = app.cells["row.IMG_1001.jpg"].firstMatch.appear(20)
        sleep(2); snap("pictures-list")
        first.settled().tap()
        any(app, "picture.shown").appear(15)
        let title = app.staticTexts["picture.title"].appear(5)
        sleep(2); snap("picture-first")
        XCTAssertEqual(title.label, "IMG_1001.jpg")
        XCTAssertEqual(app.staticTexts["picture.place"].label, "1 / 6")
        app.swipeLeft(velocity: .fast)
        sleep(2); snap("picture-second")
        XCTAssertEqual(title.label, "IMG_1002.jpg")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).doubleTap()
        sleep(2); snap("picture-near")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        sleep(1)
        any(app, "picture.turn").tap()
        sleep(1); snap("picture-turned")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1); snap("picture-alone")
        XCTAssertFalse(any(app, "picture.close").isHittable)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
        any(app, "picture.share").tap()
        sleep(3); snap("picture-share")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        sleep(2)
        any(app, "picture.close").appear(8).tap()
        XCTAssertTrue(any(app, "picture.shown").waitForNonExistence(timeout: 6))
        sleep(1); snap("pictures-back")
        // Close together, and pulled down.
        app.buttons["更多"].firstMatch.tap()
        app.buttons["海报"].firstMatch.appear(5).tap()
        let tile = app.buttons["picture.IMG_1004.jpg"].firstMatch.appear(10)
        sleep(2); snap("pictures-grid")
        tile.settled().tap()
        any(app, "picture.shown").appear(10); sleep(1)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(any(app, "picture.shown").waitForNonExistence(timeout: 6), "pulling down doesn't close it")
        tile.appear(5)
    }

    /// 剧照 of a media server's film and of a file.
    func testStills() {
        for (lab, show) in [("Jellyfin", "lab-jellyfin/星际穿越"), ("SMB", "files:Inception")] {
            let app = launch(["-fresh", "-lab", lab, "-home", "-AppleLanguages", "(zh-Hans)", "-show", show])
            app.buttons["detail.play"].firstMatch.appear(60)
            let one = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'picture.剧照'")).firstMatch
            for _ in 0..<14 where !(one.exists && one.isHittable) { app.swipeUp(velocity: .slow); sleep(2) }
            XCTAssertTrue(one.exists, "no stills of \(show)")
            sleep(2); snap("stills-\(lab)")
            one.settled().tap()
            any(app, "picture.shown").appear(20)
            sleep(5); snap("stills-\(lab)-open")
            XCTAssertTrue(app.staticTexts["picture.title"].label.hasPrefix("剧照"))
            any(app, "picture.close").tap()
            XCTAssertTrue(any(app, "picture.shown").waitForNonExistence(timeout: 6))
        }
    }

    /// The words of a song: they follow it, a line is a way there, and the
    /// button puts the cover back.
    func testLyrics() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        for r in ["音乐", "回环乐队", "127.0.0.1 (2024)"] { app.cells["row." + r].firstMatch.found(in: app).settled().tap() }
        app.cells["row.01 本机.flac"].firstMatch.appear(20).settled().tap()
        let board = any(app, "player.lyrics.board").appear(30)
        sleep(4); snap("lyrics")
        let lines = board.buttons
        XCTAssertGreaterThan(lines.count, 3)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2); snap("lyrics-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        board.swipeUp(velocity: .slow)
        sleep(1); snap("lyrics-looking")
        sleep(6); snap("lyrics-back")
        let close = any(app, "player.close").frame, play = any(app, "player.play").frame
        any(app, "player.lyrics").tap()
        XCTAssertTrue(board.waitForNonExistence(timeout: 4))
        sleep(1); snap("lyrics-off")
        XCTAssertEqual(any(app, "player.close").frame.minY, close.minY, accuracy: 1, "the page is higher than the screen")
        XCTAssertEqual(any(app, "player.play").frame.midY, play.midY, accuracy: 4, "the buttons jump")
        any(app, "player.lyrics").tap()
        board.appear(8)
    }

    /// Every page's texts, and what the backend says, in Traditional Chinese.
    func testTraditional() {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-home", "-AppleLanguages", "(zh-Hant-TW)"])
        app.buttons.matching(NSPredicate(format: "label == '播放'")).firstMatch.appear(60)
        sleep(5); snap("tw-home")
        app.staticTexts["繼續觀看"].firstMatch.found(in: app)
        app.terminate()
        for page in ["appearance", "playback", "library", "subtitles", "about"] {
            let app = launch(["-lab", "none", "-AppleLanguages", "(zh-Hant-TW)", "-open", "myplayergo://settings/" + page])
            app.navigationBars.firstMatch.appear(20); sleep(2); snap("tw-settings-" + page)
            app.terminate()
        }
    }
}
