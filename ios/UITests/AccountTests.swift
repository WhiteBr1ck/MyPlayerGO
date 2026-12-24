import XCTest

/// The phone's side of accounts. `ios/testlab/sync-test.sh` plays the PC in
/// between: it runs the `testPhone…` ones in its own order.
@MainActor
final class AccountTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private var lab: String { ProcessInfo.processInfo.environment["PROTO"] ?? "WebDAV" }
    private var folder: String { "labsync-" + lab }

    private func start(_ arguments: [String]) -> XCUIApplication {
        let app = launch(["-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://settings/account"] + arguments)
        app.navigationBars["账号与同步"].firstMatch.appear(30)
        return app
    }

    /// The row called `id`, scrolled to.
    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let e = app.descendants(matching: .any)[id].firstMatch
        for _ in 0..<6 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        return e.appear()
    }

    /// Off at first; the first account gets a name and a picture, a second one
    /// starts anew, back to the first, the second goes.
    func testLocalAccounts() {
        let app = start(["-fresh"])
        snap("account-none")
        app.buttons["account.create"].appear().tap()
        let name = app.textFields["account.name"].appear()
        sleep(1)
        snap("account-create")
        name.tap(); name.press(forDuration: 1.1)
        if app.menuItems["全选"].waitForExistence(timeout: 2) { app.menuItems["全选"].tap() }
        name.typeText("Anna Lab")
        XCTAssertEqual(app.textFields["account.username"].value as? String, "Anna_Lab")
        app.buttons["🍿"].firstMatch.tap()
        snap("account-create-filled")
        app.buttons["account.save"].tap()
        app.staticTexts["Anna Lab"].firstMatch.appear()
        sleep(1)
        snap("account-local")
        row(app, "account.add").tap()
        app.textFields["account.name"].appear()
        snap("account-add")
        app.buttons["account.save"].tap()
        let first = row(app, "account.row.Anna Lab")
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertFalse(first.isSelected, "the new account isn't the active one")
        first.tap()
        let end = Date.now.addingTimeInterval(20)
        while !first.isSelected, Date.now < end { usleep(300_000) }
        XCTAssertTrue(first.isSelected, "didn't switch back")
        snap("account-two")
    }

    // MARK: With the PC

    /// A fresh phone finds the PC's account on the server and becomes it.
    func testPhoneSignsIn() {
        let app = start(["-fresh", "-lab", lab])
        app.buttons["account.signIn"].appear().tap()
        app.buttons["sync.server.Lab " + lab].appear().settled()
        snap("sync-servers")
        app.buttons["sync.server.Lab " + lab].tap()
        let f = app.buttons["sync.folder." + folder].appear(20)
        snap("sync-folders")
        for _ in 0..<6 where !f.isHittable { app.swipeUp() }
        f.tap()
        let anna = app.buttons["sync.account.anna"].appear(20)
        sleep(1)
        snap("sync-accounts")
        anna.tap()
        let pass = app.secureTextFields["sync.password"].appear()
        pass.tap(); pass.typeText("wrong pass")
        app.buttons["account.signInBtn"].tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '密码'  AND label CONTAINS '不'")).firstMatch.appear(20)
        snap("sync-wrong-password")
        pass.tap(); pass.press(forDuration: 1)
        pass.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 14) + "geheim7")
        app.buttons["account.signInBtn"].tap()
        app.staticTexts["from the PC"].firstMatch.appear(60)
        sleep(1)
        snap("sync-signed-in")
    }

    /// A phone with things of its own takes the PC's account beside them: the
    /// account can sync, so it has the server its folder is on.
    func testPhoneAddsAsNew() {
        let app = start(["-fresh", "-lab", lab + ",Jellyfin"])
        app.buttons["account.signIn"].appear().tap()
        app.buttons["sync.server.Lab " + lab].appear().settled().tap()
        let f = app.buttons["sync.folder." + folder].appear(20)
        for _ in 0..<6 where !f.isHittable { app.swipeUp() }
        f.tap()
        app.buttons["sync.account.anna"].appear(20).settled().tap()
        let pass = app.secureTextFields["sync.password"].appear()
        pass.tap(); pass.typeText("geheim7")
        app.buttons["account.signInBtn"].tap()
        app.buttons["account.addAsNew"].appear(30).settled().tap()
        app.staticTexts["from the PC"].firstMatch.appear(60)
        XCTAssertTrue(app.descendants(matching: .any)["account.sync"].firstMatch.appear().label.contains("今天"), "never synced")
        snap("sync-as-new")
    }

    /// Watches a film of the server and leaves the app. Nothing opens it again:
    /// the PC has to find the place.
    func testPhoneWatchesAndLeaves() {
        let app = launch(["-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-" + lab.lowercased()])
        let tests = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(40)
        let formats = app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch
        for _ in 0..<4 where !tests.isHittable { app.swipeUp(velocity: .slow) }
        tests.tap(until: formats)
        let film = app.cells["row.H264 AAC 1080p24.mp4"]
        formats.tap(until: film)
        film.playFromItsPage(app)
        sleep(14)
        // The server stops answering just before the app is put away.
        if let hangs = ProcessInfo.processInfo.environment["HANG"], !hangs.isEmpty { _ = try? Data(contentsOf: URL(string: "http://127.0.0.1:18700/fail?proto=\(hangs)&mode=hang")!) }
        XCUIDevice.shared.press(.home)
        // Nothing opens it again from here on.
        sleep(12)
    }

    /// This phone's own account goes into a folder that has one of its name:
    /// asked first and merged, stopped, then saved under another name.
    func testPhoneJoinsAndSavesAsNew() {
        let app = start(["-fresh", "-lab", lab])
        app.buttons["account.create"].appear().tap()
        let name = app.textFields["account.name"].appear()
        name.tap(); name.press(forDuration: 1.1)
        if app.menuItems["全选"].waitForExistence(timeout: 2) { app.menuItems["全选"].tap() }
        name.typeText("anna")
        app.buttons["account.save"].tap()
        app.staticTexts["anna"].firstMatch.appear(20)
        func toFolder() {
            row(app, "account.enable").tap()
            app.buttons["sync.server.Lab " + lab].appear().settled().tap()
            let f = app.buttons["sync.folder." + folder].appear(20)
            for _ in 0..<6 where !f.isHittable { app.swipeUp() }
            f.tap()
            app.buttons["sync.use"].appear(20).settled().tap()
            app.buttons["account.merge"].appear(20)
        }
        toFolder()
        sleep(1)
        snap("sync-conflict")
        app.buttons["account.merge"].tap()
        app.staticTexts["from the PC"].firstMatch.appear(60)
        app.descendants(matching: .any)["account.sync"].firstMatch.appear()
        snap("sync-merged")
        row(app, "account.stop").settled().tap()
        app.buttons.matching(NSPredicate(format: "label == '停止云同步' AND identifier != 'account.stop'")).firstMatch.appear().settled().tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.sync"].firstMatch.waitForNonExistence(timeout: 10))
        toFolder()
        app.buttons["account.saveAsNew"].tap()
        XCTAssertEqual(app.textFields["sync.username"].appear().value as? String, "anna_2")
        app.buttons["account.saveAsNewConfirm"].tap()
        app.descendants(matching: .any)["account.sync"].firstMatch.appear(40)
    }

    /// The pages with an account that syncs, for looking at them: nothing changes.
    func testPages() {
        let size = ProcessInfo.processInfo.environment["TEXT"] ?? ""
        let name = (ProcessInfo.processInfo.environment["NAME"] ?? "") + "account-"
        let app = start(size.isEmpty ? [] : ["-UIPreferredContentSizeCategoryName", size])
        app.descendants(matching: .any)["account.sync"].firstMatch.appear(20)
        sleep(2)
        snap(name + "cloud")
        row(app, "account.password").tap()
        app.navigationBars["更改账户密码"].firstMatch.appear()
        sleep(1)
        snap(name + "password")
        app.navigationBars["更改账户密码"].buttons.firstMatch.tap()
        row(app, "account.location").settled().tap()
        app.navigationBars["更改同步位置"].firstMatch.appear()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sync.server.'")).firstMatch.appear().settled().tap()
        app.buttons["sync.use"].appear(20)
        sleep(1)
        snap(name + "move")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars["更改同步位置"].buttons.firstMatch.settled().tap()
        row(app, "account.edit")
        app.navigationBars["账号与同步"].buttons.firstMatch.tap()
        app.navigationBars["设置"].firstMatch.appear()
        sleep(1)
        snap(name + "settings")
    }

    /// Leaves and comes back five times in a row.
    func testPhoneLeavesOften() {
        let app = start([])
        app.descendants(matching: .any)["account.sync"].firstMatch.appear(20)
        for _ in 0..<5 {
            XCUIDevice.shared.press(.home)
            usleep(400_000)
            app.activate()
            usleep(500_000)
        }
        app.descendants(matching: .any)["account.sync"].firstMatch.appear(20)
        sleep(6)
        snap("sync-after-leaving")
        XCUIDevice.shared.press(.home)
        sleep(8)
    }

    /// 立即同步, on the page.
    func testPhoneSyncsNow() {
        let app = start([])
        let sync = app.descendants(matching: .any)["account.sync"].firstMatch.appear(20)
        sync.tap()
        sleep(8)
        snap(ProcessInfo.processInfo.environment["PICTURE"] ?? "sync-now")
    }
}

/// Subtitle translation is simply there: what it needs comes at its first use.
@MainActor
final class TranslationTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Up to the page of the translation, over a film with an English subtitle beside it.
    private func openCard(feed: String?, folders: [String] = ["测试", "字幕"], film name: String = "外挂 GBK 与 Big5.mp4") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fresh", "-lab", "WebDAV", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-webdav"]
        if let feed { app.launchEnvironment["MPG_EXTENSIONS_FEED"] = feed }
        app.launch()
        let film = app.cells["row." + name]
        for (n, f) in folders.enumerated() {
            let here = app.cells.containing(NSPredicate(format: "label CONTAINS %@", f)).firstMatch
            if n == 0 { app.navigationBars["Lab WebDAV"].firstMatch.appear(40) }
            _ = here.waitForExistence(timeout: 6)
            for _ in 0..<5 where !(here.exists && here.isHittable) { app.swipeUp(velocity: .slow) }
            here.tap(until: n + 1 < folders.count ? app.cells.containing(NSPredicate(format: "label CONTAINS %@", folders[n + 1])).firstMatch : film)
        }
        film.tap()
        let picture = any(app, "player.picture").appear(40)
        sleep(6)
        let button = app.buttons["player.subtitles"].firstMatch
        for _ in 0..<5 where !button.exists { picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); _ = button.waitForExistence(timeout: 2) }
        button.tap()
        app.buttons["player.subtitle.off"].appear()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.subtitle.' AND (label CONTAINS '英' OR label CONTAINS 'en')")).firstMatch.appear().settled().tap()
        let translate = any(app, "player.subtitles.translate").appear()
        for _ in 0..<4 where !translate.isHittable { app.swipeUp(velocity: .slow) }
        translate.tap()
        return app
    }

    func testWithoutANetwork() {
        let app = openCard(feed: "http://127.0.0.1:1/extensions.json")
        any(app, "player.translate.start").appear().tap()
        app.staticTexts["需要先下载一次数据，请检查网络后重试"].appear(30)
        snap("translate-no-network")
        XCTAssertTrue(any(app, "player.translate.start").isEnabled)
    }

    /// Needs the internet: the catalogue and Microsoft's service.
    func testTranslates() {
        let app = openCard(feed: nil)
        any(app, "player.translate.start").appear().tap()
        snap("translate-started")
        app.staticTexts["翻译完成"].appear(120)
        snap("translate-done")
    }

    /// A subtitle from a source on the net over an earlier one: one of them
    /// stays in the list. Needs the internet.
    func testOnlineSubtitleOverAnother() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LONG"] == "1")
        let app = openCard(feed: nil)
        any(app, "player.translate.start").appear()
        app.buttons["返回"].firstMatch.exists ? app.buttons["返回"].firstMatch.tap() : app.buttons["翻译字幕"].firstMatch.tap()
        let tracks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.subtitle.' AND NOT identifier BEGINSWITH 'player.subtitles'"))
        app.buttons["player.subtitle.off"].appear()
        let before = tracks.count
        any(app, "player.subtitles.online").appear().tap()
        let field = app.searchFields.firstMatch.appear(20)
        field.tap()
        field.typeText("Inception\n")
        let hits = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'inception'"))
        XCTAssertTrue(hits.element(boundBy: 1).waitForExistence(timeout: 60), "fewer than two found")
        sleep(3)
        snap("online-found")
        for i in 0..<2 {
            hits.element(boundBy: i).tap()
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS '使用'")).firstMatch.appear(40)
            sleep(3)
            snap("online-used-\(i)")
        }
        // The search first, then the sheet.
        for _ in 0..<2 where app.searchFields.firstMatch.exists { app.buttons["关闭"].firstMatch.settled().tap(); sleep(1) }
        let button = app.buttons["player.subtitles"].firstMatch
        for _ in 0..<5 where !button.exists && !app.buttons["player.subtitle.off"].exists { any(app, "player.picture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); _ = button.waitForExistence(timeout: 2) }
        if !app.buttons["player.subtitle.off"].exists { button.tap() }
        app.buttons["player.subtitle.off"].appear()
        sleep(1)
        snap("online-tracks")
        XCTAssertEqual(tracks.count, before + 1, "both stay in the list")
    }

    /// Hundreds of lines come in many pieces, each read anew by the player.
    /// (ios/testlab: labsync-sub/Long.mp4 with Long.en.srt; skipped without it.)
    func testTranslatesALongOne() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LONG"] == "1")
        let app = openCard(feed: nil, folders: ["labsync-sub"], film: ProcessInfo.processInfo.environment["FILM"] ?? "Long.mp4")
        any(app, "player.translate.start").appear().tap()
        app.staticTexts["翻译完成"].appear(240)
        sleep(9)
        snap("translate-long-done")
    }
}
