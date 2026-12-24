import AVFoundation
import UIKit
import XCTest
@testable import PlayerEngine

/// The clips of `Tests/make-clips.sh`.
enum Clips {
    /// `ios/build`, where everything big is unless it is said to be elsewhere.
    static let build = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../../build").standardized
    static let folder: URL = {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["MPG_CLIPS"] { return URL(fileURLWithPath: path) }
        return build.appendingPathComponent("clips")
    }()

    static func url(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("\(name) is missing: run Tests/make-clips.sh")
        }
        return url
    }

    static let duration = 60.0
    static let fps = 24.0
}

/// A file that can be slow, get stuck or break, and that notices misuse.
final class TestSource: ByteSource, @unchecked Sendable {
    final class Shared: @unchecked Sendable {
        let lock = NSLock()
        var opened = 0, closed = 0, reads = 0, cancels = 0, misuse = 0
        var delay: TimeInterval = 0
        /// Every read from now on gives this.
        var failure: Int?
        /// Every read from now on waits until cancelled.
        var stuck = false
        func with<T>(_ body: (Shared) -> T) -> T { lock.withLock { body(self) } }
    }

    let shared: Shared
    private let file: FileByteSource
    private let url: URL
    private let condition = NSCondition()
    private var waiting = false
    private var woken = false
    private var closed = false
    private var reading = false

    init(_ url: URL, shared: Shared = Shared()) {
        self.url = url
        self.shared = shared
        file = FileByteSource(url: url)!
        shared.with { $0.opened += 1 }
    }

    var size: Int64 { file.size }

    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) -> Int {
        condition.lock()
        if reading || closed || Thread.isMainThread { shared.with { $0.misuse += 1 } }
        reading = true
        condition.unlock()
        defer { condition.withLock { reading = false } }
        let (delay, failure) = shared.with { s in s.reads += 1; return (s.delay, s.failure) }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        if let failure { return failure }
        // Only a read that already waits here is woken, as with a socket.
        condition.lock()
        woken = false
        waiting = true
        while shared.with({ $0.stuck }), !woken { condition.wait(until: Date().addingTimeInterval(0.05)) }
        waiting = false
        let cancelled = woken
        condition.unlock()
        return cancelled ? -125 : file.read(into: buffer, at: offset)
    }

    func cancel() {
        shared.with { $0.cancels += 1 }
        condition.withLock {
            if waiting { woken = true }
            condition.broadcast()
        }
    }

    func close() {
        condition.withLock {
            if closed || reading { shared.with { $0.misuse += 1 } }
            closed = true
        }
        shared.with { $0.closed += 1 }
        file.close()
    }

    func makeIndependent() -> (any ByteSource)? { TestSource(url, shared: shared) }
}

@MainActor
class EngineTestCase: XCTestCase {
    /// One for all tests, as in the app.
    static let engine = try! AetherPlaybackEngine()
    var engine: AetherPlaybackEngine { Self.engine }
    private static let window: UIWindow = {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        return window
    }()
    private(set) var surface: PlayerSurfaceView!

    override func setUp() async throws {
        if let path = ProcessInfo.processInfo.environment["MPG_LOG"], AetherPlaybackEngine.logHandler == nil {
            FileManager.default.createFile(atPath: path, contents: nil)
            let file = FileHandle(forWritingAtPath: path)!
            let queue = DispatchQueue(label: "log")
            AetherPlaybackEngine.logHandler = { line in
                queue.async { file.write(Data("\(Date().timeIntervalSince1970) \(line)\n".utf8)) }
            }
        }
        engine.isMuted = false
        surface = PlayerSurfaceView(frame: Self.window.bounds)
        Self.window.addSubview(surface)
        surface.connect(to: engine)
    }

    override func tearDown() async throws {
        engine.stop()
        surface.connect(to: nil)
        surface.removeFromSuperview()
    }

    func request(_ name: String, at start: Double = 0) throws -> (PlaybackRequest, TestSource.Shared) {
        let source = TestSource(try Clips.url(name))
        return (PlaybackRequest(source: .bytes(source, name: name), title: name, startPosition: start), source.shared)
    }

    @discardableResult
    func wait(_ what: String, within seconds: Double = 10, file: StaticString = #filePath, line: UInt = #line,
              until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end {
                XCTFail("waited \(seconds) s for: \(what); state \(engine.state) at \(engine.currentPosition)", file: file, line: line)
                return false
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// The time of the picture on the screen, by the bars in it.
    func pictureTime() async -> Double? {
        guard let image = await engine.captureFrame() else { return nil }
        return Self.frameNumber(image).map { Double($0) / Clips.fps }
    }

    static func frameNumber(_ image: CGImage) -> Int? {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h)
        guard let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let row = h * 20 / 360
        var number = 0
        for bit in 0..<16 where pixels[row * w + (bit * 2 + 1) * w / 32] > 128 { number |= 1 << bit }
        return number
    }
}
