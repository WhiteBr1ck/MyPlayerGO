import XCTest
@testable import PlayerEngine

final class PlaybackTests: EngineTestCase {
    private func play(_ name: String) async throws {
        let (request, shared) = try request(name)
        let begun = Date()
        try await engine.load(request)
        await wait("the picture") { engine.hasPicture }
        await wait("motion") { engine.state == .playing && engine.currentPosition > 0.5 }
        print("CLIP \(name): moving after \(String(format: "%.2f", Date().timeIntervalSince(begun))) s,",
              "path \(engine.statistics?.path.rawValue ?? "-"), audio \(engine.engine.audioDelivery)")
        XCTAssertEqual(engine.timeline.duration, Clips.duration, accuracy: 0.2)
        XCTAssertEqual(shared.with { $0.misuse }, 0)
    }

    func testMatroskaH264() async throws { try await play("h264-aac.mkv") }
    func testMatroskaHEVC10() async throws { try await play("hevc10-ac3.mkv") }
    func testMP4() async throws { try await play("h264-aac.mp4") }
    func testTS() async throws { try await play("h264-aac.ts") }
    func testDTS() async throws { try await play("h264-dts.mkv") }
    func testVP9() async throws { try await play("vp9-opus.webm") }
}
