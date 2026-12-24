import XCTest

/// 观影票根, 票夹, 测速 and the home's styles. Needs the lab.
@MainActor
final class TicketTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func has(_ t: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", t) }

    /// Passes of a few films, from their pages; stars, a line, a colour; the
    /// wallet, one out of it, and away with it.
    func testMakesPassesAndKeepsThem() {
        for (n, film) in ["银翼杀手2049", "星际穿越", "布达佩斯", "疯狂的麦克斯"].enumerated() {
            let app = launch((n == 0 ? ["-fresh"] : []) + ["-lab", "Jellyfin", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/" + film])
            app.buttons["detail.play"].firstMatch.appear(60).settled()
            app.buttons["更多"].firstMatch.appear().tap()
            app.buttons["生成观影票根"].firstMatch.appear().tap()
            any(app, "ticket.pass").appear(20); sleep(2)
            if n == 0 { snap("pass-new") }
            if n < 2 {
                let stars = any(app, "ticket.stars"); for _ in 0..<4 where !stars.isHittable { app.swipeUp(velocity: .slow) }
                stars.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5)).tap()
                let line = any(app, "ticket.review"); for _ in 0..<4 where !(line.exists && line.isHittable) { app.swipeUp(velocity: .slow) }
                line.settled().tap(); if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { line.tap(); sleep(1) }
                snap("pass-writes"); line.typeText("Worth the big screen\n"); sleep(1)
                if n == 0 { snap("pass-words") }
            }
            let add = any(app, "ticket.add"); for _ in 0..<4 where !add.isHittable { app.swipeUp(velocity: .slow) }
            add.tap(); XCTAssertTrue(add.waitForNonExistence(timeout: 8), "it wasn't added"); sleep(1)
            if n == 0 { app.swipeDown(velocity: .slow); sleep(1); snap("pass-kept") }
        }
        let app = launch(["-lab", "Jellyfin", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://library"])
        app.descendants(matching: .any)["ticket.银翼杀手2049"].firstMatch.appear(30); sleep(3); snap("wallet-shelf")
        any(app, "board.tickets").tap()
        let pass = app.cells["pass.银翼杀手2049"].firstMatch.appear(20); sleep(3); snap("wallet")
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        any(app, "ticket.pass").appear(10); sleep(2); snap("wallet-open")
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        XCTAssertTrue(app.navigationBars["票夹"].exists, "the wallet closed too")
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); any(app, "ticket.pass").appear(10); sleep(1)
        let delete = any(app, "ticket.delete"); for _ in 0..<5 where !(delete.exists && delete.isHittable) { app.swipeUp(velocity: .slow) }
        snap("wallet-open-below")
        delete.tap(); app.buttons["删除票根"].firstMatch.appear().tap()
        XCTAssertTrue(pass.waitForNonExistence(timeout: 10), "it is still there"); sleep(1); snap("wallet-less")
        XCTAssertTrue(app.navigationBars["票夹"].exists, "the wallet went with it")
    }

    /// Near its end the player offers one, and the film plays on.
    func testOfferedInThePlayer() {
        let app = launch(["-player-demo", "-player-file", "测试/格式/票根 11 分钟.mp4", "-player-zh", "-player-glass", "-player-script", "to:0,1,rate:2,45,to:632,2,rate:1"])
        any(app, "player.picture").appear(40)
        let offer = app.buttons["player.ticket"].firstMatch.appear(90); snap("offer")
        offer.tap()
        app.buttons.matching(has("已收入票夹")).firstMatch.appear(10); snap("offer-made")
    }

    /// Closed after the end it is offered as one leaves.
    func testOfferedOnLeaving() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        app.cells["row.测试"].appear(30).tap(); app.cells["row.格式"].appear(20).tap()
        let film = app.cells["row.票根 11 分钟.mp4"].firstMatch
        for _ in 0..<8 where !(film.exists && film.isHittable) { app.swipeUp() }
        film.playFromItsPage(app)
        let picture = any(app, "player.picture").appear(20); sleep(3)
        func controls(_ id: String) -> XCUIElement { let b = any(app, id); for _ in 0..<5 where !(b.exists && b.isHittable) { picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); _ = b.waitForExistence(timeout: 2) }; return b }
        controls("player.speed").tap(); app.buttons["player.speed.2"].firstMatch.appear().tap(); sleep(1)
        any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        sleep(40)
        let line = controls("player.scrubber")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap(); sleep(4)
        controls("player.close").tap(); sleep(2)
        app.buttons["mini.close"].firstMatch.appear().tap()
        any(app, "ticket.pass").appear(12); sleep(2); snap("leaving")
        XCTAssertTrue(app.navigationBars["观影完成"].exists)
    }

    func testSpeed() {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://files"])
        let row = app.cells["row.Lab SMB"].appear(30); sleep(1)
        row.swipeLeft(); sleep(1); snap("speed-swipe")
        app.buttons["测速"].firstMatch.appear().tap()
        sleep(5); snap("speed-runs")
        let again = any(app, "speed.again"); let end = Date.now.addingTimeInterval(30)
        while !again.isEnabled, Date.now < end { sleep(1) }
        XCTAssertTrue(again.isEnabled); sleep(1); snap("speed-done")
        XCTAssertFalse(app.staticTexts["—"].exists, "nothing was measured")
    }

    func testHomeStyles() {
        for s in ["media", "welcome"] {
            let app = launch(["-fresh", "-lab", "SMB,Jellyfin,Emby", "-home", "-AppleLanguages", "(zh-Hans)", "-homeStyle", s])
            if s == "media" { app.staticTexts["我的媒体"].firstMatch.appear(60) } else { app.buttons["添加文件夹"].firstMatch.appear(60) }
            sleep(6); snap("home-" + s)
            app.swipeUp(); sleep(2); snap("home-\(s)-2")
        }
        let app = launch(["-fresh", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://settings/appearance"])
        app.buttons["欢迎页"].firstMatch.appear(30); snap("home-choice"); app.buttons["欢迎页"].firstMatch.tap(); sleep(1)
        app.navigationBars.buttons.firstMatch.tap(); sleep(1); app.navigationBars.buttons.firstMatch.tap(); sleep(2); snap("home-chosen")
        app.buttons["连接服务器"].firstMatch.appear(10)
    }
}
