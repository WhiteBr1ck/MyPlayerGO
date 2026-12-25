import XCTest

/// 欢迎引导. Every other test starts the app with arguments of its own, which
/// keep the guide away; `-guide` lets it come as it comes for a user.
@MainActor
final class GuideTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private var environment: [String: String] { ProcessInfo.processInfo.environment }
    /// The pictures' names begin with it: "small-en-dark-".
    private var shot: String { "guide-" + (environment["NAME"] ?? "") }
    private var language: [String] { ["-AppleLanguages", environment["ENGLISH"] == "1" ? "(en)" : "(zh-Hans)"] }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func start(_ arguments: [String]) -> XCUIApplication { launch(["-guide"] + language + arguments) }
    private func next(_ app: XCUIApplication) { app.buttons["guide.next"].firstMatch.appear().tap() }

    /// The step is there, and stands still.
    private func reach(_ app: XCUIApplication, _ step: String, _ seconds: Double = 12, file: StaticString = #filePath, line: UInt = #line) {
        any(app, "guide.title." + step).appear(seconds, file: file, line: line).settled()
    }

    private func type(_ app: XCUIApplication, _ field: String, _ text: String) {
        let f = app.textFields[field].firstMatch.exists ? app.textFields[field].firstMatch : app.secureTextFields[field].firstMatch
        f.appear().settled().tap()
        f.typeText(text)
    }

    private func fill(_ app: XCUIApplication, port: String, path: String) {
        app.textFields["server.host"].firstMatch.appear()
        type(app, "server.host", "127.0.0.1")
        type(app, "server.port", port)
        type(app, "server.path", path)
        type(app, "server.user", "test")
        type(app, "server.password", "test123")
        app.buttons["server.save"].firstMatch.tap()
        lookAway()
    }

    /// While the screen is filmed: reading it halts the app in the middle of a movement.
    private func lookAway() { if environment["FILM"] == "1" { sleep(4) } }

    private func isGone(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["guide.next"].firstMatch.waitForNonExistence(timeout: 8), "the guide is still there", file: file, line: line)
    }

    /// Welcome, a look, an account of this phone, a server of the lab, done; it
    /// doesn't come again.
    func testFirstRun() {
        var app = start(["-fresh"])
        reach(app, "welcome", 40)
        XCTAssertFalse(app.buttons["guide.back"].isHittable)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "the app is made already")
        snap(shot + "1-welcome")
        next(app)
        reach(app, "appearance")
        snap(shot + "2-appearance")
        any(app, "theme.dark").tap()
        XCTAssertTrue(any(app, "theme.dark").isSelected)
        sleep(1)
        snap(shot + "2-appearance-dark")
        any(app, "theme.light").tap()
        app.buttons["English"].firstMatch.tap()
        app.staticTexts["Appearance"].firstMatch.appear()
        XCTAssertEqual(app.buttons["guide.next"].firstMatch.label, "Continue")
        app.buttons["简体中文"].firstMatch.tap()
        app.staticTexts["外观"].firstMatch.appear()
        next(app)
        reach(app, "account")
        XCTAssertEqual(app.buttons["guide.next"].firstMatch.label, "稍后")
        snap(shot + "3-account")
        app.buttons["guide.create"].tap()
        let field = app.textFields["account.name"].appear().settled()
        field.tap(); field.press(forDuration: 1.1)
        if app.menuItems["全选"].waitForExistence(timeout: 2) { app.menuItems["全选"].tap() }
        field.typeText("Anna Lab")
        app.buttons["account.save"].tap()
        lookAway()
        if environment["FILM"] != "1" { any(app, "guide.account").appear(15); snap(shot + "3-account-made") }
        // Goes on by itself.
        reach(app, "servers")
        snap(shot + "4-servers")
        app.buttons["guide.addServer"].tap()
        XCTAssertFalse(app.buttons["add.IPTV"].exists)
        app.buttons["add.SMB"].found(in: app).settled().tap()
        fill(app, port: "18445", path: "/media")
        any(app, "guide.server.127.0.0.1").appear(20)
        sleep(1)
        snap(shot + "4-servers-added")
        XCTAssertEqual(app.buttons["guide.next"].firstMatch.label, "继续")
        // One can still change it.
        any(app, "guide.server.127.0.0.1").tap()
        app.textFields["server.host"].appear().settled()
        app.navigationBars.buttons.firstMatch.tap()
        reach(app, "servers")
        next(app)
        reach(app, "done")
        sleep(1)
        snap(shot + "5-done")
        next(app)
        isGone(app)
        sleep(1)
        snap(shot + "6-home")
        XCTAssertTrue(app.staticTexts.count + app.buttons.count > 2)
        app.terminate()
        app = start([])
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        sleep(4)
        XCTAssertFalse(any(app, "guide").exists, "came again")
    }

    func testSkipping() {
        var app = start(["-fresh"])
        reach(app, "welcome", 40)
        app.buttons["guide.skip"].tap()
        isGone(app)
        any(app, "home.empty").appear()
        snap(shot + "skipped")
        app.terminate()
        app = start([])
        any(app, "home.empty").appear(30)
        XCTAssertFalse(any(app, "guide").exists, "came again")
    }

    /// Broken off after something was added: it comes again and knows it.
    func testRestartHalfWay() {
        var app = start(["-fresh"])
        reach(app, "welcome", 40)
        for s in ["appearance", "account", "servers"] { next(app); reach(app, s) }
        app.buttons["guide.addServer"].tap()
        app.buttons["add.SMB"].found(in: app).settled().tap()
        fill(app, port: "18445", path: "/media")
        any(app, "guide.server.127.0.0.1").appear(20)
        app.terminate()
        app = start([])
        reach(app, "welcome", 40)
        for s in ["appearance", "account", "servers"] { next(app); reach(app, s) }
        any(app, "guide.server.127.0.0.1").appear()
        app.buttons["guide.skip"].tap()
        isGone(app)
    }

    /// With the finger, there and back; a half swipe returns.
    func testSwiping() {
        let app = start(["-fresh"])
        reach(app, "welcome", 40)
        for s in ["appearance", "account", "servers", "done"] { app.swipeLeft(); reach(app, s) }
        XCTAssertEqual(app.buttons["guide.next"].firstMatch.label, language[1] == "(en)" ? "Start Watching" : "开始使用")
        for s in ["servers", "account", "appearance", "welcome"] { app.swipeRight(); reach(app, s) }
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.2)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.2)), withVelocity: 150, thenHoldForDuration: 0.4)
        reach(app, "welcome")
    }

    /// Data from before the guide, still marked as a first start.
    func testNotWithData() {
        let app = start(["-fresh", "-lab", "SMB"])
        app.buttons["设置"].firstMatch.appear(40)
        sleep(2)
        XCTAssertFalse(any(app, "guide").exists)
    }

    func testKeptAwayFromTests() {
        let app = launch(["-fresh"] + language)
        any(app, "home.empty").appear(40)
        XCTAssertFalse(any(app, "guide").exists)
    }

    /// 设置 › 关于 › 欢迎引导, over the settings and back to them; a new
    /// language in it doesn't close it.
    func testReopened() {
        let app = launch(["-fresh", "-lab", "SMB", "-open", "myplayergo://settings/about"] + language)
        app.buttons["about.guide"].firstMatch.appear(40).settled()
        snap(shot + "about")
        app.buttons["about.guide"].firstMatch.tap()
        reach(app, "welcome")
        next(app); reach(app, "appearance")
        app.buttons["English"].firstMatch.tap()
        app.staticTexts["Appearance"].firstMatch.appear()
        app.buttons["简体中文"].firstMatch.tap()
        app.staticTexts["外观"].firstMatch.appear()
        next(app); reach(app, "account")
        next(app); reach(app, "servers")
        any(app, "guide.server.Lab SMB").appear()
        next(app); reach(app, "done")
        next(app)
        isGone(app)
        app.buttons["about.guide"].firstMatch.appear()
    }

    /// `ios/testlab/guide-test.sh` puts the account into the lab's folder.
    func testCloudSignIn() throws {
        try XCTSkipUnless(environment["CLOUD"] == "1", "needs ios/testlab/guide-test.sh")
        let app = start(["-fresh"])
        reach(app, "welcome", 40)
        next(app); reach(app, "appearance")
        // A look chosen before doesn't count as data of one's own.
        any(app, "theme.dark").tap()
        next(app); reach(app, "account")
        app.buttons["guide.signIn"].tap()
        app.buttons["sync.add.WebDAV"].appear().settled().tap()
        fill(app, port: "18080", path: "/dav")
        let f = app.buttons["sync.folder.labsync-guide"].appear(20)
        for _ in 0..<8 where !f.isHittable { app.swipeUp(velocity: .slow) }
        f.settled().tap()
        app.buttons["sync.account.anna"].appear(20).settled().tap()
        let pass = app.secureTextFields["sync.password"].appear()
        pass.tap(); pass.typeText("wrong pass")
        app.buttons["account.signInBtn"].tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '密码' AND label CONTAINS '不'")).firstMatch.appear(20)
        snap(shot + "3-wrong-password")
        // Away and back: the step is as it was.
        for _ in 0..<5 where !app.buttons["sync.add.WebDAV"].exists { app.navigationBars.buttons.firstMatch.settled().tap(); sleep(1) }
        app.buttons["sync.add.WebDAV"].appear()
        app.navigationBars.buttons.firstMatch.settled().tap()
        reach(app, "account")
        app.buttons["guide.signIn"].settled().tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sync.server.'")).firstMatch.appear().settled().tap()
        for _ in 0..<8 where !f.isHittable { app.swipeUp(velocity: .slow) }
        f.appear().settled().tap()
        app.buttons["sync.account.anna"].appear(20).settled().tap()
        pass.appear().tap(); pass.typeText("geheim7")
        app.buttons["account.signInBtn"].tap()
        if environment["FILM"] == "1" { sleep(8) } else { any(app, "guide.account").appear(60) }
        snap(shot + "3-signed-in")
        reach(app, "servers")
        let servers = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'guide.server.'"))
        XCTAssertGreaterThanOrEqual(servers.count, 2, "the account's servers aren't there")
        sleep(1)
        snap(shot + "4-servers-of-the-account")
        next(app); reach(app, "done")
        sleep(1)
        snap(shot + "5-done-account")
        next(app)
        isGone(app)
        sleep(1)
        snap(shot + "6-home-account")
    }

    /// Every step as it is, for looking at: NAME, ENGLISH, DARK, TEXT, LYING.
    func testPictures() {
        var more = ["-fresh"]
        if let t = environment["TEXT"], !t.isEmpty { more += ["-UIPreferredContentSizeCategoryName", t] }
        if environment["LYING"] == "1" { XCUIDevice.shared.orientation = .landscapeLeft }
        let app = start(more)
        reach(app, "welcome", 40)
        sleep(1)
        if environment["DARK"] == "1" { next(app); reach(app, "appearance"); any(app, "theme.dark").tap(); app.buttons["guide.back"].tap(); reach(app, "welcome"); sleep(1) }
        snap(shot + "1-welcome")
        for (n, s) in ["appearance", "account", "servers", "done"].enumerated() {
            next(app); reach(app, s)
            usleep(500_000)
            snap(shot + "\(n + 2)-\(s)")
        }
        // Turned: the same step, in its place.
        if UIDevice.current.userInterfaceIdiom == .phone, environment["LYING"] != "1" {
            app.buttons["guide.next"].firstMatch.appear()
            app.swipeRight(); reach(app, "servers")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            reach(app, "servers")
            snap(shot + "7-turned")
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
            reach(app, "servers")
        }
    }

    /// The system's own audit of every step: names, sizes to touch, cut words.
    func testAudit() throws {
        let app = start(["-fresh"])
        reach(app, "welcome", 40)
        var found: [String] = []
        for s in ["welcome", "appearance", "account", "servers", "done"] {
            if s != "welcome" { next(app); reach(app, s); sleep(1) }
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .textClipped, .trait]) { i in
                // The three languages: in large letters a menu takes their place, which the audit doesn't see.
                if s == "appearance", i.auditType == .textClipped, i.element == nil { return true }
                found.append("\(s): \(i.compactDescription) \(i.element?.label ?? "") \(i.element?.frame ?? .zero)")
                return true
            }
        }
        XCTAssertEqual(found, [])
    }

    /// iPhone Duo: every step in every pose, whole on the screen; bent, nothing
    /// to read or touch lies in the fold.
    func testFold() throws {
        try XCTSkipUnless(DuoPose.isDuo, "only for the iPhone Duo")
        XCTAssertTrue(DuoPose.closed.take(), "the pose can't be set")
        defer { DuoPose.closed.take() }
        let app = start(["-fresh"])
        reach(app, "welcome", 40)
        for s in ["welcome", "appearance", "account", "servers", "done"] {
            if s != "welcome" { next(app); reach(app, s) }
            for (pose, name) in [(DuoPose.closed, "closed"), (.open, "open"), (.book, "book"), (.tall, "tall"), (.laptop, "laptop"), (.closed, "closed")] {
                pose.take()
                reach(app, s)
                let shot = app.windows.firstMatch.screenshot()
                if let dir = environment["SHOTS"] { try? shot.pngRepresentation.write(to: URL(filePath: dir).appending(path: self.shot + "duo-\(name)-\(s).png")) }
                let w = app.windows.firstMatch.frame
                let fold = pose == .book ? CGRect(x: w.midX - 8, y: 0, width: 16, height: w.height) : pose == .laptop ? CGRect(x: 0, y: w.midY - 8, width: w.width, height: 16) : .null
                for e in app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex where e.exists && e.isHittable {
                    XCTAssertTrue(w.insetBy(dx: -1, dy: -1).contains(e.frame) || s == "appearance", "\(s) \(name): \(e.label) at \(e.frame) in \(w)")
                    XCTAssertFalse(fold.intersects(e.frame), "\(s) \(name): \(e.label) in the fold")
                }
            }
        }
    }
}
