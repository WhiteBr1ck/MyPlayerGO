import XCTest

@MainActor
final class LaunchTests: XCTestCase {
    func testLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    }

    /// A word that wasn't typed: the row of scopes doesn't lie on the first
    /// heading, and it chooses.
    func testSearchByLink() {
        continueAfterFailure = false
        let app = launch(["-fresh", "-lab", "SMB", "-home", "-AppleLanguages", "(zh-Hans)"])
        app.buttons.matching(NSPredicate(format: "label CONTAINS '2049'")).firstMatch.appear(60)
        app.open(URL(string: "myplayergo://search?q=2049")!)
        let poster = app.scrollViews["search.results"].buttons.matching(NSPredicate(format: "label CONTAINS '2049'")).firstMatch.appear(20)
        sleep(3)
        snap("search-link")
        let scope = app.buttons["scope.all"].firstMatch.appear()
        XCTAssertGreaterThan(poster.frame.minY - scope.frame.maxY, 30, "no room for the heading")
        // Still so after scrolling and coming back.
        app.swipeUp(); app.swipeDown(); app.swipeDown(); sleep(1)
        XCTAssertGreaterThan(poster.frame.minY - scope.frame.maxY, 30)
        app.buttons["scope.online"].tap()
        XCTAssertTrue(app.buttons["scope.online"].isSelected)
        app.scrollViews["search.results"].buttons.firstMatch.appear(20) // "2049" isn't only a year
        sleep(2); snap("search-online")
    }
}
