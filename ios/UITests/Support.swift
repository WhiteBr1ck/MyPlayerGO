import XCTest

/// The test lab's folder on this Mac: TEST_RUNNER_LAB, else `ios/build/lab`.
let labFolder = ProcessInfo.processInfo.environment["LAB"] ?? URL(filePath: #filePath).appending(path: "../../build/lab").standardized.path

/// Pictures go to the folder named by TEST_RUNNER_SHOTS (seen here as SHOTS)
/// and into the test's results.
extension XCTestCase {
    @MainActor func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        if let dir = ProcessInfo.processInfo.environment["SHOTS"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(filePath: dir).appending(path: name + ".png"))
        }
        let a = XCTAttachment(screenshot: shot)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    @MainActor func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }
}

extension XCUIElement {
    /// Below the fold of a lazy list it isn't there yet.
    @MainActor @discardableResult
    func found(in app: XCUIApplication, _ seconds: Double = 30, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let end = Date.now.addingTimeInterval(seconds)
        while !waitForExistence(timeout: 4), Date.now < end { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(exists, "\(self) isn't in the list", file: file, line: line)
        for _ in 0..<4 where !isHittable { app.swipeUp(velocity: .slow) }
        return self
    }

    @MainActor @discardableResult
    func appear(_ seconds: Double = 10, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(waitForExistence(timeout: seconds), "\(self) didn't appear", file: file, line: line)
        return self
    }

    /// Once it stands still: a tap during a transition is lost.
    @MainActor @discardableResult
    func settled() -> XCUIElement {
        var last = frame
        for _ in 0..<20 {
            usleep(150_000)
            if frame == last { usleep(250_000); return self }
            last = frame
        }
        return self
    }

    /// A film's row or card: its page, and there 播放.
    @MainActor func playFromItsPage(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let play = app.buttons["detail.play"].firstMatch
        tap(until: play, file: file, line: line)
        play.tap(until: app.descendants(matching: .any)["player.picture"].firstMatch, file: file, line: line)
    }

    /// Taps until `next` is there: right after a sheet has gone a tap may be lost.
    @MainActor func tap(until next: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<4 {
            if exists { settled().tap() }
            if next.waitForExistence(timeout: 4) { return }
        }
        XCTFail("\(next) didn't appear", file: file, line: line)
    }
}
