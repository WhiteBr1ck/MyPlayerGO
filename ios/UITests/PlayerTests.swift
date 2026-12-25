import XCTest

/// The player over films of the test lab (ios/testlab/lab.sh start) and, for
/// what needs no film, over the one that isn't there.
@MainActor
final class PlayerTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The controls go by themselves after 3 s: a tap brings them back.
    @discardableResult
    private func controls(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let play = app.buttons["player.play"]
        for _ in 0..<5 {
            if play.exists, play.isHittable { return play }
            any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap()
            if play.waitForExistence(timeout: 2) { return play }
        }
        XCTFail("no controls", file: file, line: line)
        return play
    }

    /// Seconds played, as the scrubber tells VoiceOver.
    private func position(_ app: XCUIApplication) -> Int {
        controls(app)
        let text = any(app, "player.scrubber").value as? String ?? ""
        guard let r = text.range(of: #"[0-9:]+"#, options: .regularExpression) else { return -1 }
        return text[r].split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
    }

    private func film(_ path: String, _ more: [String] = []) -> XCUIApplication {
        let app = launch(["-player-demo", "-player-file", path] + more)
        any(app, "player.picture").appear(20)
        let end = Date.now.addingTimeInterval(25)
        while position(app) < 1, Date.now < end { usleep(300_000) }
        XCTAssertGreaterThan(position(app), 0, "it doesn't play")
        return app
    }

    func testPlaysFromServerScrubsAndCloses() {
        let app = launch(["-fresh", "-lab", "SMB", "-open", "myplayergo://server/lab-smb"])
        let folder = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(25)
        let format = app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch
        folder.tap(until: format)
        let file = app.cells["row.H264 AAC 1080p24.mp4"]
        format.tap(until: file)
        file.playFromItsPage(app)
        let end = Date.now.addingTimeInterval(20)
        while position(app) < 1, Date.now < end { usleep(300_000) }
        let before = position(app)
        XCTAssertGreaterThan(before, 0)
        controls(app).tap()
        let stopped = position(app)
        sleep(2)
        XCTAssertLessThanOrEqual(abs(position(app) - stopped), 1, "paused, yet the time goes on")
        snap("player-paused")
        let line = any(app, "player.scrubber")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.1, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        sleep(2)
        XCTAssertGreaterThan(position(app), stopped + 8, "the line didn't move the film")
        controls(app)
        app.buttons["player.close"].tap()
        XCTAssertTrue(any(app, "player.picture").waitForNonExistence(timeout: 6), "it didn't close")
        snap("player-closed")
    }

    func testSpeedSubtitlesAndLock() {
        let app = film("测试/字幕/多音轨多字幕.mkv")
        controls(app)
        app.buttons["player.speed"].tap()
        app.buttons["player.speed.1.5"].appear().tap()
        XCTAssertEqual(app.staticTexts["player.speed.value"].label, "1.5×")
        app.buttons["player.speed.1"].tap()
        any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(app.buttons["player.speed.1"].waitForNonExistence(timeout: 4), "the card didn't close")

        controls(app)
        app.buttons["player.subtitles"].tap()
        let off = app.buttons["player.subtitle.off"].appear()
        let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.subtitle.' AND identifier != 'player.subtitle.off' AND NOT (identifier BEGINSWITH 'player.subtitles')"))
        XCTAssertGreaterThan(other.count, 0)
        other.element(boundBy: 0).settled().tap()
        XCTAssertTrue(other.element(boundBy: 0).isSelected)
        off.tap()
        XCTAssertTrue(off.isSelected)
        snap("player-subtitles")
        any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()

        // The controls may go between looking for the button and pressing it:
        // then the finger brought them back instead.
        for _ in 0..<4 {
            _ = app.buttons["player.play"].waitForNonExistence(timeout: 6) // fresh ones stay for three seconds
            controls(app)
            let lock = app.buttons["player.lock"].firstMatch
            guard lock.exists else { continue }
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: lock.frame.midX, dy: lock.frame.midY)).tap()
            if app.buttons["player.play"].waitForNonExistence(timeout: 2.5) { break }
        }
        // The disc stays for a moment only, and reading a wide screen takes long.
        let unlock = app.buttons["player.unlock"]
        for _ in 0..<5 where !unlock.exists {
            any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            if unlock.waitForExistence(timeout: 2) { break }
        }
        XCTAssertFalse(app.buttons["player.play"].exists, "locked, yet the controls came")
        unlock.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["player.play"].appear()
    }

    func testTurnsAndComesBackFromBackground() {
        let app = film("测试/格式/H264 AAC 1080p24.mp4")
        let window = any(app, "player.picture")
        controls(app)
        if app.buttons["player.rotate"].exists {
            // A wide film turned by itself.
            XCTAssertGreaterThan(window.frame.width, window.frame.height, "it didn't turn")
            snap("player-landscape")
            app.buttons["player.rotate"].tap()
            sleep(2)
            XCTAssertLessThan(window.frame.width, window.frame.height)
        } else {
            // An iPad turns with the device alone.
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            controls(app)
            XCTAssertGreaterThan(window.frame.width, window.frame.height, "it didn't turn")
            snap("player-pad-landscape")
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }
        XCTAssertFalse(app.buttons["Player"].exists, "the app behind the player can be reached")
        let before = position(app)
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        any(app, "player.picture").appear()
        sleep(2)
        let play = controls(app)
        XCTAssertGreaterThanOrEqual(position(app), before)
        if play.label == "Play" || play.label == "播放" { controls(app).tap() }
        let now = position(app)
        sleep(4)
        XCTAssertGreaterThan(position(app), now, "it doesn't go on after the background")
    }

    func testGestures() {
        let app = launch(["-player-demo", "-player-at", "1500", "-player-paused"])
        let picture = any(app, "player.picture").appear(20)
        XCTAssertEqual(position(app), 1500, accuracy: 6)
        sleep(1)
        // As it comes two taps play and pause, wherever they are.
        for x in [0.9, 0.1] {
            let was = controls(app).label
            picture.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.3)).doubleTap()
            sleep(1)
            XCTAssertNotEqual(controls(app).label, was, "two taps at \(x) don't change it")
        }
        let after = position(app)
        XCTAssertEqual(after, 1503, accuracy: 9, "two taps moved the film")
        // Quick taps on the disc add up.
        controls(app)
        let back = app.buttons["player.back"]
        back.tap(); back.tap(); back.tap()
        sleep(2)
        XCTAssertEqual(position(app), after - 30, accuracy: 7)
        snap("player-gestures")
        // Down in the middle puts the player away.
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(picture.waitForNonExistence(timeout: 6), "the pull didn't close it")
        app.buttons["Player"].tap()
        picture.appear()
    }
}
