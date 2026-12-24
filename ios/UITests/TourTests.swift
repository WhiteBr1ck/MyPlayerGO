import XCTest

/// Walks through the app with the lab's servers and takes a picture of every
/// stop (TEST_RUNNER_SHOTS): for looking at it, and for the owner.
@MainActor
final class TourTests: XCTestCase {
    override func setUp() { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    /// Chinese, or English with TEST_RUNNER_TOUR_LANG=en.
    private var language: [String] {
        let en = ProcessInfo.processInfo.environment["TOUR_LANG"] == "en"
        return ["-AppleLanguages", en ? "(en)" : "(zh-Hans)", "-AppleLocale", en ? "en_US" : "zh_CN"]
    }

    func testTour() {
        let app = launch(["-fresh", "-lab", "SMB,Jellyfin", "-home"] + language)
        let poster = app.buttons.matching(NSPredicate(format: "label CONTAINS '2049'")).firstMatch
        app.buttons.matching(NSPredicate(format: "label IN {'播放', 'Play'}")).firstMatch.appear(60)
        sleep(6)
        snap("01-home")
        // Where it stands depends on what the lab's server has going on.
        poster.found(in: app, 40)
        app.swipeUp(); sleep(2); snap("02-home-down")
        go(app, "library"); sleep(4); snap("05-library")
        go(app, "files"); app.cells["row.Lab Jellyfin"].appear().tap()
        sleep(6); snap("06-jellyfin")
        app.swipeUp(); sleep(2); snap("07-jellyfin-down")
        go(app, "settings"); snap("08-settings")
    }

    func testFilm() {
        let app = launch(["-fresh", "-lab", "SMB", "-home"] + language)
        let posters = app.buttons.matching(NSPredicate(format: "label CONTAINS '2049'"))
        posters.firstMatch.appear(60)
        sleep(6)
        if !posters.allElementsBoundByIndex.contains(where: \.isHittable) { app.swipeUp(velocity: .slow); sleep(2) }
        guard let poster = posters.allElementsBoundByIndex.first(where: \.isHittable) else { return XCTFail("no poster to press") }
        poster.tap()
        sleep(4); snap("03-film")
        app.swipeUp(); sleep(1); snap("04-film-down")
    }

    /// By the app's own links: the tab bar may be small after scrolling.
    private func go(_ app: XCUIApplication, _ place: String) {
        app.open(URL(string: "myplayergo://" + place)!)
        sleep(3)
    }
}
