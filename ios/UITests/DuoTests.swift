import XCTest

/// The simulated iPhone Duo in its poses. The hinge and the way it is held are
/// set as Device Hub sets them: through the input service the simulated sensors
/// listen to. Nothing of it is in the app.
@MainActor
enum DuoPose {
    case closed, closedLeft, open, book, tall, laptop

    private var state: (hinge: Float, held: String) {
        switch self {
        case .closed: (0, "portrait")
        case .closedLeft: (0, "landscape-left")
        case .open: (180, "portrait")
        case .book: (110, "portrait")
        case .tall: (180, "landscape-left")
        case .laptop: (110, "landscape-left")
        }
    }

    static var isDuo: Bool { ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4" }

    /// False: this system has no such service.
    @discardableResult func take() -> Bool {
        guard let s = Sensor.shared else { return false }
        s.send(["source": "orientation-picker-control", "type": "enum", "value": state.held])
        usleep(400_000)
        s.send(["source": "hinge-slider-control", "type": "range", "value": state.hinge])
        usleep(2_200_000)
        return true
    }

    @objc private final class Answers: NSObject {
        @objc(propertyForKey:forService:) func property(_ key: String, _ service: AnyObject) -> Any? {
            switch key {
            case "DeviceUsagePage", "PrimaryUsagePage": 0xff61
            case "DeviceUsage", "PrimaryUsage": 0x5b
            case "DeviceUsagePairs": [["DeviceUsagePage": 0xff61, "DeviceUsage": 0x5b]]
            case "Product": "MyPlayerGO tests"
            case "Transport": "Virtual"
            case "VendorID", "ProductID", "LocationID": 1
            default: nil
            }
        }
        @objc(setProperty:forKey:forService:) func set(_ value: Any?, _ key: String, _ service: AnyObject) -> Bool { true }
        @objc(copyEventMatching:forService:) func copy(_ matching: Any?, _ service: AnyObject) -> Any? { nil }
        @objc(setOutputEvent:forService:) func output(_ event: AnyObject, _ service: AnyObject) -> Bool { false }
        @objc(notification:withProperty:forService:) func note(_ type: Int, _ property: Any?, _ service: AnyObject) {}
    }

    private final class Sensor {
        static let shared = Sensor()
        private typealias Make = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, UnsafePointer<UInt8>, CFIndex, UInt32) -> Unmanaged<AnyObject>?
        private typealias Write = @convention(c) (CFTypeRef, CFOptionFlags) -> Unmanaged<CFData>?
        private typealias Dispatch = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
        private let service: NSObject, answers = Answers(), make: Make, write: Write

        private init?() {
            guard let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW), dlopen("/System/Library/PrivateFrameworks/HID.framework/HID", RTLD_NOW) != nil,
                  let m = dlsym(io, "IOHIDEventCreateVendorDefinedEvent"), let w = dlsym(io, "IOCFSerialize"),
                  let kind = NSClassFromString("HIDVirtualEventService") as? NSObject.Type else { return nil }
            (make, write, service) = (unsafeBitCast(m, to: Make.self), unsafeBitCast(w, to: Write.self), kind.init())
            service.perform(NSSelectorFromString("setDelegate:"), with: answers)
            service.perform(NSSelectorFromString("setDispatchQueue:"), with: DispatchQueue(label: "duo.pose"))
            let gone: @convention(block) () -> Void = {}
            service.perform(NSSelectorFromString("setCancelHandler:"), with: gone)
            service.perform(NSSelectorFromString("activate"))
            sleep(1)
        }

        func send(_ what: [String: Any]) {
            guard let data = write(what as CFDictionary, 1)?.takeRetainedValue() as Data? else { return }
            let event = data.withUnsafeBytes { make(nil, mach_absolute_time(), 0xff61, 0x5b, 0, $0.bindMemory(to: UInt8.self).baseAddress!, data.count, 0) }
            guard let event = event?.takeRetainedValue() else { return }
            let name = NSSelectorFromString("dispatchEvent:")
            _ = unsafeBitCast(service.method(for: name), to: Dispatch.self)(service, name, event)
        }
    }
}

@MainActor
final class DuoTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        try XCTSkipUnless(DuoPose.isDuo, "only for the iPhone Duo")
        XCTAssertTrue(DuoPose.closed.take(), "the pose can't be set")
    }
    override func tearDown() async throws { if DuoPose.isDuo { DuoPose.closed.take() } }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// Where the fold is, from the middle of the window.
    private func fold(_ app: XCUIApplication) -> CGRect {
        let w = app.windows.firstMatch.frame
        return w.width > w.height ? CGRect(x: w.midX - 20, y: 0, width: 40, height: w.height) : CGRect(x: 0, y: w.midY - 20, width: w.width, height: 40)
    }
    private func film() -> XCUIApplication {
        let app = launch(["-lab", "none", "-player-demo", "film", "-player-zh", "-player-paused"])
        app.buttons["player.play"].firstMatch.appear(20)
        return app
    }

    /// The window as it is, on whichever screen.
    private func look(_ app: XCUIApplication, _ name: String) {
        let shot = app.windows.firstMatch.screenshot()
        if let dir = ProcessInfo.processInfo.environment["SHOTS"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(filePath: dir).appending(path: name + ".png"))
        }
        let a = XCTAttachment(screenshot: shot)
        (a.name, a.lifetime) = (name, .keepAlways)
        add(a)
    }

    private let controls = ["player.close", "player.more", "player.back", "player.play", "player.forward", "player.scrubber", "player.time", "player.lock",
                            "player.speed", "player.audio", "player.subtitles", "player.danmaku", "player.chapters", "player.statistics.toggle"]

    /// Every control is there in every pose, whole on the screen and out of the
    /// fold: beside it in a book, below it on a table.
    func testControlsAndFold() {
        let app = film()
        for (pose, name) in [(DuoPose.closed, "closed"), (.open, "open"), (.book, "book"), (.tall, "tall"), (.laptop, "laptop"), (.closed, "closed-again")] {
            pose.take()
            if !app.buttons["player.play"].firstMatch.exists { any(app, "player.picture").tap(); sleep(1) }
            look(app, "player-" + name)
            let window = app.windows.firstMatch.frame, fold = fold(app)
            for id in controls {
                let e = any(app, id)
                XCTAssertTrue(e.exists, "\(name): no \(id)")
                XCTAssertTrue(window.contains(e.frame), "\(name): \(id) at \(e.frame) in \(window)")
                if pose == .book { XCTAssertGreaterThanOrEqual(e.frame.minX, fold.maxX, "\(name): \(id)") }
                if pose == .laptop { XCTAssertGreaterThanOrEqual(e.frame.minY, fold.maxY, "\(name): \(id)") }
            }
            // Only the outer screen can be turned by the app.
            XCTAssertEqual(app.buttons["player.rotate"].exists, pose == .closed, name)
        }
    }

    /// Closed from the table at once: the layout has to come to an end, or the
    /// system waits for the app and the outer screen stays dark.
    func testClosingFromTheTable() {
        let app = film()
        for _ in 0..<3 {
            DuoPose.laptop.take()
            XCTAssertGreaterThan(app.windows.firstMatch.frame.height, 900)
            DuoPose.closed.take()
            XCTAssertLessThan(max(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height), 700, "it hangs on the inner screen")
        }
    }

    /// Music: every button whole on the screen and out of the fold.
    func testMusicAndFold() throws {
        let song = labFolder + "/media/音乐/回环乐队/127.0.0.1 (2024)/01 本机.flac"
        try XCTSkipUnless(FileManager.default.fileExists(atPath: song), "the lab's music isn't there")
        let app = launch(["-player-demo", "-player-path", song])
        app.buttons["player.play"].firstMatch.appear(20)
        for (pose, name) in [(DuoPose.closed, "closed"), (.closedLeft, "closedleft"), (.open, "open"), (.book, "book"), (.tall, "tall"), (.laptop, "laptop")] {
            pose.take()
            look(app, "music-" + name)
            let window = app.windows.firstMatch.frame, fold = fold(app)
            for id in ["player.close", "player.play", "player.shuffle", "player.repeat", "player.speed", "player.more"] {
                let e = any(app, id)
                XCTAssertTrue(e.exists && window.contains(e.frame), "\(name): \(id) at \(e.frame) in \(window)")
                if id == "player.close" { continue }
                if pose == .book { XCTAssertGreaterThanOrEqual(e.frame.minX, fold.maxX, "\(name): \(id)") }
                if pose == .laptop { XCTAssertGreaterThanOrEqual(e.frame.minY, fold.maxY, "\(name): \(id)") }
            }
        }
    }

    /// An open card moves with its button and keeps out of the fold.
    func testCardAndFold() {
        let app = film()
        DuoPose.open.take()
        any(app, "player.subtitles").tap()
        let card = any(app, "player.card").appear()
        for (pose, name) in [(DuoPose.book, "book"), (.laptop, "laptop"), (.tall, "tall"), (.closed, "closed")] {
            pose.take()
            XCTAssertTrue(card.exists, "\(name): the card is gone")
            look(app, "card-" + name)
            if pose == .book { XCTAssertGreaterThanOrEqual(card.frame.minX, fold(app).maxX) }
            if pose == .laptop { XCTAssertGreaterThanOrEqual(card.frame.minY, fold(app).maxY) }
            XCTAssertTrue(app.windows.firstMatch.frame.contains(card.frame), "\(name): \(card.frame)")
        }
        // Beside the card: it lies on the middle.
        any(app, "player.card.close").coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 4))
    }

    /// A film of a server goes on while the phone is opened and closed; made
    /// small, the bar is there on both screens and leads back.
    func testFilmGoesOn() throws {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/Arrival"])
        app.buttons["detail.play"].firstMatch.appear(60).settled().tap()
        any(app, "player.picture").appear(20)
        sleep(5)
        func seconds() -> Double {
            if !any(app, "player.time").exists { any(app, "player.picture").tap() }
            let e = any(app, "player.time").appear()
            let t = (e.value as? String ?? "").split(separator: ":").compactMap { Double($0) }
            return t.reduce(0) { $0 * 60 + $1 }
        }
        let began = Date.now
        // Its length comes a moment after the picture.
        var left = seconds()
        for _ in 0..<20 where left == 0 && Date.now.timeIntervalSince(began) < 60 { sleep(1); left = seconds() }
        // XCTest at times waits a minute and longer for the app's animations, and the film lasts a minute and a half.
        try XCTSkipIf(left == 0 && Date.now.timeIntervalSince(began) > 60, "the film was over before XCTest went on")
        XCTAssertGreaterThan(left, 0)
        for (pose, name) in [(DuoPose.open, "open"), (.book, "book"), (.laptop, "laptop"), (.closed, "closed")] {
            pose.take()
            let now = seconds()
            // It lasts a minute and a half: on a busy Mac it may be over.
            if now == 0, Date.now.timeIntervalSince(began) > 60 { break }
            XCTAssertLessThan(now, left, "\(name): it stands still")
            left = now
            look(app, "film-" + name)
        }
        DuoPose.open.take()
        if !app.buttons["player.close"].exists { any(app, "player.picture").tap() }
        app.buttons["player.close"].tap()
        let bar = any(app, "mini.open").appear()
        for (pose, name) in [(DuoPose.open, "open"), (.tall, "tall"), (.closed, "closed"), (.closedLeft, "closedleft")] {
            pose.take()
            XCTAssertTrue(bar.exists && bar.isHittable, "\(name): no small player")
            XCTAssertTrue(app.buttons["detail.play"].firstMatch.exists, "\(name): another page")
            look(app, "mini-" + name)
        }
        bar.tap()
        any(app, "player.picture").appear()
    }

    /// The film lies on its side on the outer screen; back on the pages the
    /// phone is as it was, also when it was opened in between.
    func testTurning() {
        let app = launch(["-fresh", "-lab", "Jellyfin", "-home", "-AppleLanguages", "(zh-Hans)", "-show", "lab-jellyfin/Arrival"])
        let play = app.buttons["detail.play"].firstMatch.appear(60)
        func isWide() -> Bool { sleep(2); let f = app.windows.firstMatch.frame; return f.width > f.height }
        XCTAssertFalse(isWide())
        play.settled().tap()
        any(app, "player.picture").appear(20)
        XCTAssertTrue(isWide(), "the film stands")
        // Held upright the inner screen is upright, whatever was asked for before.
        DuoPose.tall.take()
        XCTAssertFalse(isWide(), "the inner screen kept lying")
        DuoPose.closed.take()
        XCTAssertTrue(isWide(), "the film stands after closing")
        if !app.buttons["player.close"].exists { any(app, "player.picture").tap() }
        app.buttons["player.close"].tap()
        play.appear()
        XCTAssertFalse(isWide(), "the pages kept lying")
    }

    /// The page and the place in its list outlast opening and closing.
    func testListKeepsItsPlace() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        let folder = app.cells.containing(NSPredicate(format: "label CONTAINS '测试'")).firstMatch.appear(30)
        folder.tap(until: app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch)
        app.cells.containing(NSPredicate(format: "label CONTAINS '格式'")).firstMatch.tap(until: app.cells["row.H264 AAC 1080p24.mp4"])
        app.swipeUp(); sleep(1)
        let seen = app.cells.allElementsBoundByIndex.filter { $0.isHittable && $0.identifier.hasPrefix("row.") }
        let one = app.cells[seen[seen.count / 2].identifier]
        for (pose, name) in [(DuoPose.open, "open"), (.tall, "tall"), (.closed, "closed")] {
            pose.take()
            look(app, "list-" + name)
            XCTAssertTrue(one.exists && one.isHittable, "\(name): the list has moved away from \(one)")
        }
    }

    /// So does a sheet, at the page of it that is open.
    func testSheetStays() {
        let again = launch(["-fresh", "-lab", "none", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://settings/subtitles"])
        let title = again.staticTexts["字幕"].firstMatch.appear(30)
        for (pose, name) in [(DuoPose.open, "open"), (.book, "book"), (.laptop, "laptop"), (.closed, "closed")] {
            pose.take()
            XCTAssertTrue(title.exists, "\(name): the sheet is gone")
            look(again, "sheet-" + name)
        }
    }

    /// The actions of a folder are in the system's own overflow menu at the side.
    func testFolderMenu() {
        let app = launch(["-fresh", "-lab", "SMB", "-AppleLanguages", "(zh-Hans)", "-open", "myplayergo://server/lab-smb"])
        app.cells.firstMatch.appear(30)
        for (pose, name) in [(DuoPose.closed, "closed"), (.open, "open"), (.tall, "tall")] {
            pose.take()
            let more = app.navigationBars.buttons["更多"].firstMatch.exists ? app.navigationBars.buttons["更多"].firstMatch : app.buttons.matching(NSPredicate(format: "label IN {'更多', 'More'}")).firstMatch
            more.appear().tap()
            app.buttons["编辑连接"].firstMatch.appear()
            look(app, "menu-" + name)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).tap(); sleep(1)
        }
    }

    /// The home and a server's page: the picture fills the page in every pose,
    /// also after many turns; the words' buttons are whole and out of the fold.
    func testHomeAndServerPage() {
        for (page, args) in [("home", ["-home"]), ("server", ["-open", "myplayergo://server/lab-jellyfin"])] {
            let app = launch(["-fresh", "-lab", "Jellyfin", "-AppleLanguages", "(zh-Hans)"] + args)
            let play = app.buttons.matching(NSPredicate(format: "label == '播放'")).firstMatch.appear(60)
            sleep(3)
            for (pose, name) in [(DuoPose.closed, "closed"), (.open, "open"), (.book, "book"), (.tall, "tall"), (.laptop, "laptop"), (.closedLeft, "closedleft"), (.open, "open-again"), (.closed, "closed-again")] {
                pose.take()
                sleep(1); look(app, page + "-" + name)
                let window = app.windows.firstMatch.frame, fold = fold(app)
                XCTAssertTrue(play.exists && play.isHittable && window.contains(play.frame), "\(page) \(name): 播放 at \(play.frame) in \(window)")
                if pose == .book { XCTAssertLessThanOrEqual(play.frame.maxX, fold.minX, "\(page): in the fold") }
                if pose == .laptop { XCTAssertFalse(play.frame.intersects(fold), "\(page): in the fold") }
            }
        }
    }

    /// Pictures of the other pages, in English and dark; in each the page stays.
    func testOtherPagesInEnglish() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        func go(_ name: String, _ lab: String, _ args: [String], waits: (XCUIApplication) -> XCUIElement) {
            let app = launch(["-fresh", "-lab", lab, "-AppleLanguages", "(en)"] + args)
            let there = waits(app).appear(60)
            sleep(3)
            for (pose, at) in [(DuoPose.closed, "closed"), (.open, "open"), (.book, "book"), (.tall, "tall")] {
                pose.take()
                look(app, "en-" + name + "-" + at)
                XCTAssertTrue(there.exists, "\(name) \(at): another page")
            }
            DuoPose.closed.take()
        }
        go("wall", "Jellyfin", ["-home", "-show", "lab-jellyfin/电影"]) { $0.buttons["wall.sort"].firstMatch }
        go("film", "Jellyfin", ["-home", "-show", "lab-jellyfin/Arrival"]) { $0.buttons["detail.play"].firstMatch }
        go("live", "IPTV", ["-show", "live"]) { $0.descendants(matching: .any)["channel.实验一台"].firstMatch }
        go("mine", "Jellyfin", ["-open", "myplayergo://library"]) { $0.descendants(matching: .any)["board.history"].firstMatch }
        go("settings", "none", ["-open", "myplayergo://settings/playback"]) { $0.descendants(matching: .any)["prefs.gestures"].firstMatch }
        go("match", "SMB", ["-home", "-show", "files:Arrival"]) { app in
            app.buttons["detail.more"].firstMatch.appear(60).settled().tap()
            app.buttons["Fix Match"].firstMatch.appear().tap()
            return app.textFields["match.query"].firstMatch
        }
    }
}
