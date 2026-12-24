import XCTest
@testable import PlayerEngine

/// 200 random seeks per container, paused; after each the clock and the number in the
/// picture have to say the same as what was asked for.
final class SeekTests: EngineTestCase {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (state ^ (state >> 29)) &* 0xBF58476D1CE4E5B9
        }
    }

    private func seeks(_ name: String, count: Int = 200) async throws {
        var (request, shared) = try request(name)
        request.startsPlaying = false
        try await engine.load(request)
        await wait("the picture") { engine.hasPicture }
        var random = Seeded(state: 42)
        var missed: [String] = []
        var noPicture = 0
        var worst = 0.0
        var times: [Double] = []
        for i in 0..<count {
            let target = Double.random(in: 0..<(Clips.duration - 1), using: &random)
            let begun = Date()
            let landed = await engine.seek(to: target)
            times.append(Date().timeIntervalSince(begun))
            if !landed { missed.append("\(i): \(target) did not land") }
            let clock = engine.currentPosition
            // Without an index the engine's clock gains 0.083 s with some seeks. At the
            // second time the film is opened again, so it is never more than this.
            let tolerance = name.hasSuffix(".ts") ? 0.22 : 0.1
            if abs(clock - target) > 0.1 { missed.append("\(i): \(target) clock \(clock)") }
            guard let picture = await pictureTime() else { noPicture += 1; continue }
            worst = max(worst, abs(picture - target))
            if abs(picture - target) > tolerance { missed.append("\(i): \(target) picture \(picture)") }
        }
        times.sort()
        print("MEASURE seeks \(name) (\(engine.engine.videoRoute)): \(count), wrong \(missed.count), picture at most \(String(format: "%.3f", worst)) s off, no picture \(noPicture),",
              String(format: "median %.0f ms, 95%% %.0f ms, longest %.0f ms", times[count / 2] * 1000,
                     times[count * 95 / 100] * 1000, times[count - 1] * 1000))
        XCTAssertEqual(missed.prefix(12), [])
        XCTAssertLessThan(noPicture, count / 20)
        XCTAssertEqual(shared.with { $0.misuse }, 0)
        // It still plays.
        engine.play()
        let from = engine.currentPosition
        await wait("motion after the seeks") { engine.currentPosition > from + 0.3 || engine.state == .ended }
    }

    func testMatroskaH264() async throws { try await seeks("h264-aac.mkv") }
    func testMatroskaHEVC10() async throws { try await seeks("hevc10-ac3.mkv") }
    func testMP4() async throws { try await seeks("h264-aac.mp4") }
    func testTS() async throws { try await seeks("h264-aac.ts") }
    func testMatroskaWithoutIndex() async throws { try await seeks("h264-nocues.mkv") }
    func testVP9() async throws { try await seeks("vp9-opus.webm") }

    func testSeekWhilePlaying() async throws {
        for name in ["h264-aac.mkv", "h264-aac.ts"] {
            let (request, _) = try request(name)
            try await engine.load(request)
            await wait("motion") { engine.currentPosition > 0.3 }
            for target in [30.0, 5, 50, 12.3] {
                let landed = await engine.seek(to: target)
                XCTAssertTrue(landed, "\(name) \(target)")
                await wait("motion from \(target)") { engine.state == .playing && engine.currentPosition > target + 0.3 }
                XCTAssertLessThan(engine.currentPosition, target + 3)
            }
        }
    }

    func testKeyframes() async throws {
        for name in ["h264-aac.mkv", "h264-aac.ts"] {
            var (request, _) = try request(name)
            request.startsPlaying = false
            try await engine.load(request)
            await wait("the picture") { engine.hasPicture }
            await engine.seek(to: 21)
            let back = await engine.step(to: .previous)
            let further = await engine.step(to: .previous)
            let forth = await engine.step(to: .next)
            print("MEASURE keyframes \(name) (\(engine.engine.videoRoute)): 21 -> \(back ?? -1) -> \(further ?? -1) -> \(forth ?? -1)")
            XCTAssertEqual(back ?? -1, 20, accuracy: 0.05)
            XCTAssertEqual(further ?? -1, 18, accuracy: 0.05)
            XCTAssertEqual(forth ?? -1, 20, accuracy: 0.05)
            let picture = await pictureTime()
            XCTAssertEqual(picture ?? -1, 20, accuracy: 0.05)
        }
    }

    func testEndAndReplay() async throws {
        for name in ["h264-aac.mkv", "h264-aac.ts"] {
            let (request, _) = try request(name, at: Clips.duration - 2)
            try await engine.load(request)
            await wait("the end of \(name)", within: 12) { engine.state == .ended }
            XCTAssertFalse(engine.wantsToPlay)
            engine.play()
            await wait("the start again") { engine.state == .playing && (0.2..<5).contains(engine.currentPosition) }
        }
    }
}
