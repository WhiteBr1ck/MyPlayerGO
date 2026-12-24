import XCTest
@testable import PlayerEngine

@MainActor
final class ThumbnailTests: XCTestCase {
    private let image: CGImage = {
        let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }()

    /// Many at once, as a finger that moves: none hangs, one loads at a time, the last
    /// one gets its still.
    func testManyRequestsAtOnce() async throws {
        let provider = ThumbnailProvider()
        var loads = 0, atOnce = 0, most = 0
        provider.loader = { [image] position, _ in
            loads += 1
            atOnce += 1
            most = max(most, atOnce)
            try? await Task.sleep(for: .milliseconds(10))
            atOnce -= 1
            return Still(image: image, position: position)
        }
        for round in 0..<20 {
            let base = Double(round * 1000)
            let all = (0..<8).map { i in Task { await provider.still(at: base + Double(i) * 10) } }
            let last = await all[7].value
            XCTAssertEqual(last?.position, base + 70)
            for task in all { _ = await task.value }
        }
        XCTAssertEqual(most, 1)
        XCTAssertLessThanOrEqual(loads, 60, "what was passed over isn't loaded")
    }

    /// One that finishes without ever suspending, and a film that ends meanwhile.
    func testImmediateAndReset() async {
        let provider = ThumbnailProvider()
        provider.loader = { [image] position, _ in Still(image: image, position: position) }
        async let a = provider.still(at: 10)
        async let b = provider.still(at: 20)
        async let c = provider.still(at: 30)
        let stills = await [a, b, c]
        XCTAssertTrue(stills.contains { $0 != nil })

        provider.loader = { [image] position, _ in
            try? await Task.sleep(for: .milliseconds(50))
            return Still(image: image, position: position)
        }
        let old = Task { await provider.still(at: 100) }
        try? await Task.sleep(for: .milliseconds(10))
        let waiting = Task { await provider.still(at: 200) }
        try? await Task.sleep(for: .milliseconds(10))
        provider.reset()
        let new = await provider.still(at: 300)
        XCTAssertEqual(new?.position, 300)
        let gone = await [old.value, waiting.value]
        XCTAssertTrue(gone.allSatisfy { $0 == nil })
        XCTAssertNil(provider.cached(near: 100))
    }
}
