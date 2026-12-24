import XCTest

/// What has a page shows it before it plays, and says what it is without playing.
@MainActor
final class PageFirstTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func close(_ app: XCUIApplication) {
        let b = app.buttons["player.close"]
        for _ in 0..<4 where !(b.exists && b.isHittable) { any(app, "player.picture").tap(); usleep(500_000) }
        b.tap()
    }

    /// A film in a folder: its page, its media information, then the player,
    /// with the folder's next one after it. In the history the page again, and
    /// the mark on the picture plays.
    func testFileInFolder() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        let folder = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(30)
        let format = app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch
        folder.tap(until: format)
        let file = app.cells["row.H264 AAC 1080p24.mp4"]
        format.tap(until: file)
        file.press(forDuration: 1.2)
        app.buttons["媒体信息"].firstMatch.appear().tap()
        app.staticTexts["MPEG-4 Part 14 (MP4)"].firstMatch.appear(15); sleep(2); snap("info-file")
        let size = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '1920 × 1080' OR value CONTAINS '1920 × 1080'")).firstMatch
        app.swipeUp(); size.appear(15); snap("info-file-2")
        app.navigationBars["媒体信息"].buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(any(app, "mediainfo").waitForNonExistence(timeout: 5)); sleep(1)
        file.settled().tap()
        let play = app.buttons["detail.play"].firstMatch.appear()
        XCTAssertFalse(any(app, "player.picture").waitForExistence(timeout: 2), "it plays at once")
        sleep(2); snap("page-file")
        play.tap()
        any(app, "player.picture").appear(15); sleep(6)
        any(app, "player.picture").tap(); sleep(1); snap("page-player")
        close(app); sleep(2)
        app.terminate()
        let again = launch(["-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://history"])
        let mark = again.buttons["history.play"].firstMatch.appear(20)
        sleep(1); snap("page-history")
        // The words of the row; the first cell is the day's name.
        again.buttons.matching(NSPredicate(format: "label BEGINSWITH 'H264'")).firstMatch.appear().coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        again.buttons["detail.play"].firstMatch.appear()
        XCTAssertFalse(any(again, "player.picture").exists)
        again.navigationBars.buttons.firstMatch.tap()
        mark.appear().settled().tap()
        any(again, "player.picture").appear(15)
    }

    /// The subtitle files a media server has beside a film: on its page, chosen
    /// there, and in the player.
    func testServedSubtitles() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/Arrival"])
        let subs = any(app, "detail.subtitles").appear(60)
        sleep(1); subs.tap(); sleep(1); snap("subs-page")
        let one = app.buttons.matching(NSPredicate(format: "label CONTAINS '外挂' OR label CONTAINS '外部'")).firstMatch.appear()
        one.tap(); sleep(1)
        app.buttons["detail.play"].firstMatch.tap()
        any(app, "player.picture").appear(20); sleep(8); snap("subs-film")
        any(app, "player.picture").tap()
        app.buttons["player.card.subtitles"].firstMatch.exists ? app.buttons["player.card.subtitles"].firstMatch.tap() : ()
        sleep(1); snap("subs-card")
    }

    /// The home page up and down; Documents/meter.txt says how it went.
    func testHomeScrolls() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-meter", "-AppleLanguages", "(zh-Hans)"])
        app.collectionViews["home"].firstMatch.appear(60); sleep(8)
        for _ in 0..<3 {
            for _ in 0..<4 { app.swipeUp(velocity: .default); usleep(400_000) }
            for _ in 0..<5 { app.swipeDown(velocity: .default); usleep(400_000) }
        }
        sleep(5)
    }
}
