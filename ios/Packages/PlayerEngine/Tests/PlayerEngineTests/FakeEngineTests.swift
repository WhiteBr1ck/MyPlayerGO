import XCTest
@testable import PlayerEngine

@MainActor
final class FakeEngineTests: XCTestCase {
    func testClockTracksAndEnd() async throws {
        var script = FakePlaybackEngine.Script()
        script.duration = 12
        script.loadingTime = .milliseconds(40)
        script.clockSpeed = 4
        let engine = FakePlaybackEngine(script: script)
        var request = PlaybackRequest(source: .file(URL(fileURLWithPath: "/none.mkv")), title: "None")
        request.audio = .languages(["jpn"])
        request.subtitle = .languages(["zho"])
        try await engine.load(request)
        XCTAssertEqual(engine.state, .playing)
        XCTAssertEqual(engine.selectedAudioTrack, 3)
        XCTAssertEqual(engine.selectedSubtitleTrack, 5)
        await engine.seek(to: 5)
        XCTAssertEqual(engine.subtitles.visible.count, 1)
        engine.subtitleDelay = 1.2
        XCTAssertEqual(engine.subtitles.visible.count, 0, "at 5 s the line that starts at 4.5 is 1.2 s late")
        try await Task.sleep(for: .seconds(2.5))
        XCTAssertEqual(engine.state, .ended)
        engine.play()
        XCTAssertEqual(engine.state, .playing)
        engine.stop()
        XCTAssertEqual(engine.state, .idle)
    }

    func testFailure() async {
        var script = FakePlaybackEngine.Script()
        script.loadingTime = .milliseconds(4)
        script.failure = PlaybackFailure(.sourceRefused, httpStatus: 403)
        let engine = FakePlaybackEngine(script: script)
        do {
            try await engine.load(PlaybackRequest(source: .file(URL(fileURLWithPath: "/none.mkv"))))
            XCTFail("must throw")
        } catch { XCTAssertEqual((error as? PlaybackFailure)?.httpStatus, 403) }
        XCTAssertEqual(engine.state, .failed(script.failure!))
    }
}
