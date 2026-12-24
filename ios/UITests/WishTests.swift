import XCTest

/// The owner's third list (23 December). Needs the lab.
@MainActor
final class WishTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func has(_ t: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", t) }
    private func controls(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let b = any(app, id)
        for _ in 0..<5 where !(b.exists && b.isHittable) { any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); _ = b.waitForExistence(timeout: 2) }
        return b
    }
    nonisolated private func lab(_ query: String) {
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:18700/fail?" + query)!) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 5)
    }

    /// Letting go of the line gives the buttons back at once, on a slow net too.
    func testScrubOnASlowNet() {
        defer { lab("proto=webdav&mode=ok") }
        // Not faster than the film from the start, else all of it is here before the drag.
        lab("proto=webdav&mode=slow&kbps=70000")
        let app = launch(["-player-demo", "-player-server", "WebDAV", "-player-file", "测试/HDR/Test Jellyfin 4K HEVC HDR10 50M.mp4", "-player-zh", "-player-glass", "-player-script", "speed"])
        any(app, "player.picture").appear(40); sleep(2)
        lab("proto=webdav&mode=slow&kbps=4000")
        let line = controls(app, "player.scrubber")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.1, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5)), withVelocity: 300, thenHoldForDuration: 2)
        snap("scrub-released")
        XCTAssertTrue(app.buttons["player.back"].isHittable, "the buttons are gone after the drag")
        XCTAssertTrue(app.buttons["player.speed"].isHittable)
        sleep(1); snap("scrub-waits"); sleep(2); snap("scrub-waits-2")
        XCTAssertFalse(app.buttons["player.play"].exists, "nothing waits: the film was here already")
        lab("proto=webdav&mode=ok")
        sleep(6); XCTAssertTrue(controls(app, "player.play").waitForExistence(timeout: 15), "it doesn't go on"); snap("scrub-plays")
    }

    /// What is left, and how long it is in all.
    func testTimeAtEndAndRing() {
        let app = launch(["-player-demo", "buffering", "-player-zh", "-player-glass", "-player-landscape", "-player-script", "speed"])
        any(app, "player.picture").appear(20); sleep(4); snap("ring")
        let t = controls(app, "player.time"), was = t.label
        t.tap(); sleep(1); snap("time-total")
        XCTAssertNotEqual(any(app, "player.time").label, was)
        XCTAssertFalse(app.buttons["player.play"].exists && app.buttons["player.play"].isHittable, "a button lies under the ring")
    }

    func testGesturePage() {
        let app = launch(["-fresh", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://settings/playback"])
        any(app, "prefs.gestures").appear(30).tap()
        any(app, "gesture.picture").appear(); sleep(1); snap("gestures-1")
        app.buttons["gesture.part.right"].tap(); sleep(1)
        any(app, "gesture.doubleTap").tap(); app.buttons["快进"].firstMatch.appear().tap(); sleep(1); snap("gestures-2")
        app.buttons["gesture.part.left"].tap(); sleep(1)
        any(app, "gesture.slide").tap(); app.buttons["无"].firstMatch.appear().tap(); sleep(1); snap("gestures-3")
        app.swipeUp(); sleep(1); snap("gestures-4")
        let reset = any(app, "gesture.reset"); for _ in 0..<4 where !(reset.exists && reset.isHittable) { app.swipeUp() }
        reset.tap(); app.swipeDown(); app.swipeDown(); sleep(1); snap("gestures-5")
    }

    /// Pinned folders come first; history, favourites and downloads are shelves.
    func testMine() {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://library"])
        any(app, "board.history").appear(30); sleep(2); snap("mine-empty")
        app.buttons["媒体库"].firstMatch.tap(); app.cells["row.Lab SMB"].appear(20).tap()
        for n in ["电影", "动漫", "测试"] {
            app.cells["row." + n].appear(20).press(forDuration: 1); app.buttons["固定到我的"].firstMatch.appear().tap(); sleep(1)
        }
        app.cells["row.测试"].tap(); app.cells["row.格式"].appear(20).tap(); app.cells["row.H264 AAC 1080p24.mp4"].appear(20).playFromItsPage(app)
        any(app, "player.picture").appear(20); sleep(7); controls(app, "player.close").tap(); sleep(2)
        app.buttons["mini.close"].firstMatch.tap(); sleep(1)
        app.buttons["我的"].firstMatch.tap(); sleep(3); snap("mine-full")
        any(app, "pin.电影").appear().tap(); any(app, "folder.search").appear(20); snap("mine-pin-open")
    }

    /// An actor on a file's page: what Jellyfin has of them, and the files.
    func testActorOfAFile() {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "files:银翼杀手"])
        app.buttons["detail.play"].firstMatch.appear(90)
        let face = app.buttons.matching(has("高斯林")).firstMatch.found(in: app, 60)
        face.settled().tap()
        app.buttons.matching(has("2049")).firstMatch.appear(30); sleep(3); snap("actor")
        XCTAssertFalse(app.searchFields.firstMatch.exists, "it went to the search")
    }

    /// The small player goes, and the page stays as high as it was.
    func testPageKeepsItsHeight() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)"])
        let shelf = app.staticTexts["继续观看"].firstMatch.appear(60); sleep(3)
        let before = shelf.frame.minY; snap("height-before")
        app.buttons["card.play"].firstMatch.tap()
        any(app, "player.picture").appear(20); sleep(4); controls(app, "player.close").tap(); sleep(2)
        let with = shelf.frame.minY; snap("height-with")
        app.buttons["mini.close"].firstMatch.tap(); sleep(2)
        snap("height-after")
        XCTAssertEqual(with, before, accuracy: 1); XCTAssertEqual(shelf.frame.minY, before, accuracy: 1)
    }

    /// Another episode glides into the page.
    func testEpisodeGlides() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/绝命毒师"])
        app.buttons["detail.play"].firstMatch.appear(60); sleep(2); app.swipeUp(); sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '1. '")).firstMatch.appear(20).tap()
        app.staticTexts["第 1 季第 1 集"].firstMatch.appear(15); sleep(3)
        let two = app.buttons.matching(has("2. ")).firstMatch
        for _ in 0..<3 where !(two.exists && two.isHittable) { app.swipeUp(velocity: .slow) }
        two.settled().tap()
        app.staticTexts["第 1 季第 2 集"].firstMatch.appear(5); sleep(2); snap("glide-2")
        XCTAssertTrue(app.buttons["detail.play"].firstMatch.isHittable, "it isn't at its top")
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        XCTAssertFalse(app.staticTexts["第 1 季第 1 集"].exists)
    }
}
