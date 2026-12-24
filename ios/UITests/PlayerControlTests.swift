import XCTest

/// What the player does with keys, several fingers, channels, music and
/// files it is given. Films and channels of the test lab.
@MainActor
final class PlayerControlTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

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

    private func position(_ app: XCUIApplication) -> Int {
        controls(app)
        let text = any(app, "player.scrubber").value as? String ?? ""
        guard let r = text.range(of: #"[0-9:]+"#, options: .regularExpression) else { return -1 }
        return text[r].split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
    }

    /// The film that isn't there, standing at 1500 s.
    private func still(_ more: [String] = []) -> XCUIApplication {
        let app = launch(["-player-demo", "-player-at", "1500", "-player-paused"] + more)
        any(app, "player.picture").appear(30)
        XCTAssertEqual(position(app), 1500, accuracy: 6)
        sleep(1)
        return app
    }

    private func film(_ path: String, _ more: [String] = []) -> XCUIApplication {
        let app = launch(["-player-demo", "-player-file", path] + more)
        any(app, "player.picture").appear(30)
        let end = Date.now.addingTimeInterval(30)
        while position(app) < 1, Date.now < end { usleep(300_000) }
        XCTAssertGreaterThan(position(app), 0, "it doesn't play")
        return app
    }

    private func isPlaying(_ app: XCUIApplication) -> Bool { ["Pause", "暂停"].contains(controls(app).label) }

    /// Without bringing the controls up: an iPad keeps them beside a card.
    private func isShownAsPlaying(_ app: XCUIApplication) -> Bool { ["Pause", "暂停"].contains(app.buttons["player.play"].label) }

    /// What an audit found goes beside the pictures: a test's own output is lost.
    private func note(_ name: String, _ lines: [String]) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(toFile: dir + "/audit-\(isPad ? "pad" : "phone")-\(name).txt", atomically: true, encoding: .utf8)
    }

    // MARK: Keys

    func testKeys() throws {
        try XCTSkipUnless(isPad)
        let app = still()
        app.typeKey(.rightArrow, modifierFlags: []); sleep(2)
        XCTAssertEqual(position(app), 1510, accuracy: 3, "right arrow")
        app.typeKey(.leftArrow, modifierFlags: []); sleep(2)
        XCTAssertEqual(position(app), 1500, accuracy: 3, "left arrow")
        app.typeKey("l", modifierFlags: []); sleep(2)
        XCTAssertEqual(position(app), 1510, accuracy: 3, "L")
        app.typeKey("j", modifierFlags: []); sleep(2)
        XCTAssertEqual(position(app), 1500, accuracy: 3, "J")
        app.typeKey("k", modifierFlags: []); sleep(1)
        XCTAssertTrue(isPlaying(app), "K")
        app.typeKey(" ", modifierFlags: []); sleep(1)
        XCTAssertFalse(isPlaying(app), "space")
        app.typeKey("5", modifierFlags: []); sleep(2)
        let half = position(app)
        app.typeKey("0", modifierFlags: []); sleep(2)
        XCTAssertLessThan(position(app), 5, "0 is the start")
        XCTAssertGreaterThan(half, 1600, "5 is the middle")
        controls(app)
        app.buttons["player.speed"].tap()
        app.buttons["player.speed.1"].appear()
        sleep(1)
        let before = isShownAsPlaying(app)
        app.typeKey(" ", modifierFlags: []); sleep(1)
        XCTAssertNotEqual(isShownAsPlaying(app), before, "space while a card is open")
        app.typeKey(" ", modifierFlags: []); sleep(1)
        // Esc can't be tried here: XCTest's never arrives at the app's window.
    }

    /// Letters typed into a field of a card or a sheet are text.
    func testKeysAreTextInFields() throws {
        let app = still()
        controls(app)
        app.buttons["player.danmaku"].tap()
        let field = app.textFields.firstMatch
        if !field.waitForExistence(timeout: 4) {
            // A server is known already: the field is on its page.
            app.buttons.matching(NSPredicate(format: "label IN {'弹幕服务器', 'Danmaku Server', 'Comment Server'}")).firstMatch.tap()
        }
        field.appear().tap()
        sleep(1)
        let old = field.value as? String ?? ""
        for k in ["j", "k", "l", "m", "5", "c"] { app.typeKey(XCUIKeyboardKey(rawValue: k), modifierFlags: []) }
        sleep(1)
        XCTAssertTrue((field.value as? String ?? "").contains("jklm5c"), "typed \(field.value ?? "") after \(old)")
    }

    // MARK: Fingers

    /// The tap of two fingers itself can't be tried: XCTest finds no place for it.
    func testPinchFillsAndPlaysOn() {
        let app = film("测试/格式/H264 AAC 1080p24.mp4")
        let picture = any(app, "player.picture")
        picture.pinch(withScale: 1.8, velocity: 2)
        sleep(1)
        snap("pinch-fill")
        XCTAssertTrue(isPlaying(app), "two fingers apart paused it")
        controls(app); app.buttons["player.more"].tap()
        app.buttons.matching(NSPredicate(format: "label IN {'画面', 'Picture'}")).firstMatch.appear().tap()
        let fill = app.buttons.matching(NSPredicate(format: "label IN {'裁切填满', 'Fill'}")).firstMatch.appear()
        XCTAssertTrue(fill.isSelected, "two fingers apart fill the screen")
        XCTAssertTrue(isShownAsPlaying(app) || !app.buttons["player.play"].exists, "paused by the menu")
        any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        sleep(1)
        picture.pinch(withScale: 0.7, velocity: -1)
        sleep(1)
        XCTAssertTrue(isPlaying(app), "a pinch isn't a tap of two fingers")
        snap("pinch-fit")
    }

    /// The controls go by themselves, but not from under an open menu.
    func testMenuOutlastsTheControls() {
        let app = film("测试/格式/H264 AAC 1080p24.mp4")
        controls(app)
        app.buttons["player.more"].tap()
        let entry = app.buttons.matching(NSPredicate(format: "label IN {'画面', 'Picture'}")).firstMatch.appear()
        sleep(6)
        XCTAssertTrue(entry.exists, "the menu went with the controls")
        snap("menu-stays")
        entry.tap()
        any(app, "player.card").appear()
        any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertTrue(app.buttons["player.play"].waitForNonExistence(timeout: 9), "then they go after all")
    }

    func testSwipesForVolumeAndBrightness() {
        let app = film("测试/格式/H264 AAC 1080p24.mp4", ["-player-landscape"])
        sleep(2)
        let p = any(app, "player.picture")
        for x in [0.1, 0.9] {
            p.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.7)).press(forDuration: 0.05, thenDragTo: p.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.3)), withVelocity: .slow, thenHoldForDuration: 0.6)
        }
        XCTAssertTrue(p.exists, "a swipe at the side closed the player")
        // Held, then slid: another speed, and back to the old one.
        p.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).press(forDuration: 1.2, thenDragTo: p.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 1)
        controls(app)
        app.buttons["player.speed"].tap()
        XCTAssertEqual(app.staticTexts["player.speed.value"].appear().label, "1×", "the speed from before the hold")
    }

    // MARK: Channels

    func testChannels() {
        let app = launch(["-player-demo", "-player-channel", "1"])
        let p = any(app, "player.picture").appear(30)
        sleep(8)
        controls(app)
        let title = app.staticTexts["player.title"].appear().label
        snap("live-first")
        p.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.35)).press(forDuration: 0.05, thenDragTo: p.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.35)), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(6)
        controls(app)
        XCTAssertNotEqual(app.staticTexts["player.title"].label, title, "a swipe shows the next channel")
        snap("live-next")
        p.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.35)).press(forDuration: 0.05, thenDragTo: p.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.35)), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(6)
        controls(app)
        XCTAssertEqual(app.staticTexts["player.title"].label, title)
    }

    // MARK: Several films

    /// Another one while the first plays in the mini player.
    func testAnotherFilmWhileOneIsMinimised() {
        let app = launch(["-fresh", "-lab", "SMB", "-open", "myplayergo://server/lab-smb"])
        let folder = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(30)
        let format = app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch
        folder.tap(until: format)
        let first = app.cells["row.AV1 8bit 1080p24.mkv"], second = app.cells["row.H264 AAC 1080p24.mp4"]
        format.tap(until: first)
        first.playFromItsPage(app)
        sleep(5)
        controls(app); app.buttons["player.close"].tap()
        XCTAssertTrue(any(app, "player.picture").waitForNonExistence(timeout: 6))
        sleep(2)
        snap("mini-first")
        app.navigationBars.buttons.firstMatch.tap()
        second.playFromItsPage(app)
        let end = Date.now.addingTimeInterval(25)
        while position(app) < 1, Date.now < end { usleep(300_000) }
        XCTAssertGreaterThan(position(app), 0, "the second one doesn't play")
        XCTAssertLessThan(position(app), 30)
        XCTAssertFalse(app.staticTexts["player.title"].label.contains("AV1"), "the first one's title")
        snap("mini-second")
    }

    /// The next episode in the player, and from the mini player.
    func testNextEpisodeOfASeries() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-show", "lab-jellyfin/绝命毒师"])
        app.buttons["detail.play"].appear(40).tap(until: any(app, "player.picture"))
        let end = Date.now.addingTimeInterval(25)
        while position(app) < 2, Date.now < end { usleep(300_000) }
        sleep(2)
        let next = app.buttons.matching(NSPredicate(format: "label IN {'下一集', 'Next Episode'}")).firstMatch
        controls(app)
        snap("title-logo")
        let before = app.staticTexts.allElementsBoundByIndex.map(\.label)
        next.appear().tap()
        sleep(5)
        controls(app)
        XCTAssertNotEqual(app.staticTexts.allElementsBoundByIndex.map(\.label), before)
        XCTAssertGreaterThan(position(app), 0, "the next one doesn't play")
        controls(app); app.buttons["player.close"].tap()
        XCTAssertTrue(any(app, "player.picture").waitForNonExistence(timeout: 6))
        sleep(1)
        let mini = app.buttons.matching(NSPredicate(format: "label IN {'下一个', 'Next'}")).firstMatch.appear()
        mini.tap()
        for _ in 0..<12 { XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label IN {'暂停', 'Pause', '播放', 'Play'}")).firstMatch.exists, "the mini player went away"); usleep(150_000) }
        snap("mini-next")
    }

    func testRotatesWithACardOpen() {
        let app = still()
        controls(app)
        app.buttons["player.subtitles"].tap()
        app.buttons["player.subtitle.off"].appear()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        let card = any(app, "player.card").appear(), all = any(app, "player.picture").frame
        XCTAssertTrue(all.insetBy(dx: -1, dy: -1).contains(card.frame), "the card \(card.frame) leaves the screen \(all)")
        snap("card-turned")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(any(app, "player.picture").frame.insetBy(dx: -1, dy: -1).contains(card.frame))
        app.buttons["player.subtitle.off"].tap()
    }

    // MARK: VoiceOver

    func testAudit() throws {
        let app = still()
        controls(app)
        var found: [String] = []
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .elementDetection]) { i in
            found.append("\(i.compactDescription) \(i.element?.identifier ?? "") \(i.element?.label ?? "") \(i.element?.frame ?? .zero)")
            return true
        }
        note("player", found)
        for card in ["speed", "audio", "subtitles", "danmaku"] {
            controls(app)
            app.buttons["player.\(card)"].tap()
            any(app, "player.card").appear()
            sleep(1)
            found = []
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .textClipped]) { i in
                found.append("\(i.compactDescription) \(i.element?.identifier ?? "") \(i.element?.label ?? "") \(i.element?.frame ?? .zero)")
                return true
            }
            note(card, found)
            any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            sleep(1)
        }
    }
}
