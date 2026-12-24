import PlayerEngine
import XCTest
@testable import MyPlayerGO

@MainActor
final class SleepTimerTests: XCTestCase {
    private func playing() async throws -> (PlayerUI, FakePlaybackEngine) {
        let e = FakePlaybackEngine()
        try await e.load(PlaybackRequest(source: .file(URL(filePath: "/dev/null")), title: "Film", startPosition: 100))
        e.play(); e.volume = 0.8
        return (PlayerUI(session: PlayerSession(engine: e)), e)
    }

    func testGoesQuietThenPauses() async throws {
        let (ui, e) = try await playing()
        ui.setSleep(.minutes(0))
        XCTAssertEqual(ui.sleep, .minutes(0))
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertLessThan(e.volume, 0.7); XCTAssertTrue(e.wantsToPlay)
        try await Task.sleep(for: .seconds(4.5))
        XCTAssertFalse(e.wantsToPlay)
        XCTAssertEqual(e.volume, 0.8, accuracy: 0.001, "as loud as before, for the next time")
        XCTAssertNil(ui.sleep)
    }

    func testSwitchedOffWhileItGoesQuiet() async throws {
        let (ui, e) = try await playing()
        ui.setSleep(.minutes(0))
        try await Task.sleep(for: .seconds(2))
        ui.setSleep(nil)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(e.wantsToPlay, "it paused although it was switched off")
        XCTAssertEqual(e.volume, 0.8, accuracy: 0.001)
    }

    func testEndOfThisTitleCountsOnce() async throws {
        let (ui, _) = try await playing()
        ui.setSleep(.end)
        XCTAssertEqual(ui.sleep, .end); XCTAssertTrue(ui.session.stopsAfterThis)
        ui.session.stopsAfterThis = false
        XCTAssertNil(ui.sleep)
    }
}
