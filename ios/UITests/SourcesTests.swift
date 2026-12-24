import XCTest

@MainActor
final class SourcesTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Without a source the home has one button, which adds one.
    private func add(_ app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label IN {'添加媒体来源', 'Add Source'}")).firstMatch.appear(20).tap(until: app.buttons["add.SMB"])
    }

    /// Adds the lab's SMB server by hand, browses it and comes back.
    func testAddAndBrowseSMB() {
        let app = launch(["-fresh"])
        add(app)
        app.buttons["add.SMB"].appear()
        snap("add-source")
        app.buttons["add.SMB"].tap()
        let host = app.textFields["server.host"].appear()
        host.tap(); host.typeText("127.0.0.1")
        app.textFields["server.port"].tap(); app.textFields["server.port"].typeText("18445")
        app.textFields["server.path"].tap(); app.textFields["server.path"].typeText("media")
        app.textFields["server.user"].tap(); app.textFields["server.user"].typeText("test")
        app.secureTextFields["server.password"].tap(); app.secureTextFields["server.password"].typeText("test123\n")
        app.descendants(matching: .any)["server.ok"].firstMatch.appear(20)
        snap("server-tested")
        app.buttons["server.save"].tap()
        let folder = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(20)
        snap("browse-root")
        let format = app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch
        folder.tap(until: format)
        format.tap(until: app.cells["row.H264 AAC 1080p24.mp4"])
        snap("browse-files")
        app.navigationBars.buttons.firstMatch.tap()
    }

    func testWrongPassword() {
        let app = launch(["-fresh"])
        add(app)
        app.buttons["add.SMB"].appear().tap()
        let host = app.textFields["server.host"].appear()
        host.tap(); host.typeText("127.0.0.1")
        app.textFields["server.port"].tap(); app.textFields["server.port"].typeText("18445")
        app.textFields["server.user"].tap(); app.textFields["server.user"].typeText("test")
        app.secureTextFields["server.password"].tap(); app.secureTextFields["server.password"].typeText("wrong\n")
        app.descendants(matching: .any)["server.failed"].firstMatch.appear(20)
        snap("server-failed")
    }

    /// Films copied over the cable (`scripts/copy-films.sh`): their folder is
    /// offered, a film plays, after a restart too. Needs 测试片 in the app's
    /// documents: TEST_RUNNER_FILMS=1 says it is there.
    func testFilmsFromTheCable() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FILMS"] == "1", "no films in the app's folder")
        let app = launch(["-fresh", "-AppleLanguages", "(zh-Hans)"])
        add(app)
        app.buttons["add.SMB"].appear()
        app.swipeUp()
        let folder = app.buttons["add.copied.测试片"].appear().settled()
        snap("cable-1-add")
        folder.tap()
        let hdr = app.cells.containing(NSPredicate(format: "label CONTAINS 'HDR'")).firstMatch.appear(20)
        snap("cable-3-folder")
        plays(app, hdr, "cable-4-plays")
        app.terminate()
        let again = launch(["-open", "myplayergo://files", "-AppleLanguages", "(zh-Hans)"])
        again.buttons.containing(NSPredicate(format: "label CONTAINS '测试片'")).firstMatch.appear(20).tap()
        plays(again, again.buttons.containing(NSPredicate(format: "label CONTAINS 'HDR'")).firstMatch.appear(20), "cable-5-again")
    }

    private func plays(_ app: XCUIApplication, _ folder: XCUIElement, _ name: String) {
        let film = app.cells["row.Dolby Vision P8.1 2160p.mp4"]
        folder.tap(until: film)
        film.playFromItsPage(app)
        sleep(8)
        snap(name)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '重试' OR label CONTAINS '损坏'")).firstMatch.exists, "it doesn't play")
    }
}
