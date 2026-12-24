import Foundation
import Network
import XCTest
@testable import PlayerEngine

/// A server for one file, on this machine only.
final class FileServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "server", attributes: .concurrent)
    private let lock = NSLock()
    private var _agents: Set<String> = []
    private let data: Data
    private let status: Int
    private(set) var url: URL!

    var agents: Set<String> { lock.withLock { _agents } }

    init(_ file: URL, status: Int = 200) async throws {
        data = try Data(contentsOf: file, options: .mappedIfSafe)
        self.status = status
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.serve(connection, Data())
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { if case .ready = $0 { done.resume() } }
            listener.start(queue: queue)
        }
        listener.stateUpdateHandler = nil
        url = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/\(file.lastPathComponent)")
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection, _ had: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] more, _, end, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = had + (more ?? Data())
            guard let stop = all.range(of: Data("\r\n\r\n".utf8)) else {
                return end ? connection.cancel() : self.serve(connection, all)
            }
            let lines = String(decoding: all[..<stop.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 { headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces) }
            }
            self.lock.withLock { _ = self._agents.insert(headers["user-agent"] ?? "") }
            guard self.status == 200 else {
                let answer = "HTTP/1.1 \(self.status) No\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                return connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
            var range = 0..<self.data.count
            var head = "HTTP/1.1 200 OK\r\n"
            if let asked = headers["range"]?.dropFirst("bytes=".count).split(separator: "-", omittingEmptySubsequences: false),
               let from = asked.first.flatMap({ Int($0) }), from < self.data.count {
                let to = asked.count > 1 ? Int(asked[1]) ?? self.data.count - 1 : self.data.count - 1
                range = from..<min(to + 1, self.data.count)
                head = "HTTP/1.1 206 Partial\r\nContent-Range: bytes \(from)-\(range.upperBound - 1)/\(self.data.count)\r\n"
            }
            head += "Accept-Ranges: bytes\r\nContent-Length: \(range.count)\r\nConnection: close\r\n\r\n"
            let body = lines[0].hasPrefix("HEAD") ? Data() : self.data.subdata(in: range)
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

final class NetworkTests: EngineTestCase {
    func testURL() async throws {
        let server = try await FileServer(try Clips.url("h264-aac.mkv"))
        defer { server.stop() }
        var request = PlaybackRequest(source: .url(server.url, userAgent: "MyPlayerGO/1"), startPosition: 30)
        request.audio = .languages(["ja"])
        try await engine.load(request)
        await wait("motion") { engine.state == .playing && engine.currentPosition > 30.5 }
        XCTAssertEqual(server.agents, ["MyPlayerGO/1"], "every request, side readers too")
        XCTAssertEqual(engine.selectedAudioTrack, engine.audioTracks.last?.id)
        await engine.seek(to: 5)
        await wait("motion from 5") { (5.3..<8).contains(engine.currentPosition) }
    }

    func testRefusals() async throws {
        for (status, code) in [(403, PlaybackFailure.Code.sourceRefused), (404, .sourceRefused), (429, .sourceRateLimited)] {
            let server = try await FileServer(try Clips.url("h264-aac.mkv"), status: status)
            defer { server.stop() }
            let begun = Date()
            defer { print("MEASURE refusal \(status): after \(String(format: "%.1f", Date().timeIntervalSince(begun))) s") }
            do {
                try await engine.load(PlaybackRequest(source: .url(server.url)))
                XCTFail("must throw")
            } catch {
                let failure = error as? PlaybackFailure
                XCTAssertEqual(failure?.code, code, "\(status): \(error)")
                XCTAssertEqual(failure?.httpStatus, status)
            }
        }
    }

    func testNobodyThere() async throws {
        let server = try await FileServer(try Clips.url("s.srt"))
        let url = server.url!
        server.stop()
        await pause(0.2)
        do {
            try await engine.load(PlaybackRequest(source: .url(url)))
            XCTFail("must throw")
        } catch { XCTAssertEqual((error as? PlaybackFailure)?.code, .sourceUnreachable, "\(error)") }
    }
}

/// Whatever the test library has: it opens, moves, seeks and says what it is.
final class LibraryTests: EngineTestCase {
    func testAll() async throws {
        let lab = ProcessInfo.processInfo.environment["LAB"].map { URL(fileURLWithPath: $0) } ?? Clips.build.appendingPathComponent("lab")
        let folder = lab.appendingPathComponent("media/测试/格式")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.path < $1.path }
        try XCTSkipIf(files.isEmpty, "no library")
        for file in files {
            let name = file.lastPathComponent
            do {
                let begun = Date()
                try await engine.load(PlaybackRequest(source: .file(file)))
                await wait("motion of \(name)") { engine.currentPosition > 0.5 }
                let started = Date().timeIntervalSince(begun)
                let target = engine.timeline.duration / 2
                let landed = await engine.seek(to: target)
                await wait("motion of \(name) from \(target)") { engine.currentPosition > target + 0.3 }
                let v = engine.details?.video, a = engine.details?.audio.first
                print("MEASURE \(name): \(String(format: "%.1f", started)) s, seek \(landed),",
                      "\(engine.details?.container.map { "\($0)" } ?? "-") \(v.map { "\($0.codec) \($0.width)x\($0.height) \($0.frameRate ?? 0) \($0.bitDepth ?? 0) bit \($0.dynamicRange) \($0.scan.map { "\($0)" } ?? "?")" } ?? "-")",
                      "| \(a.map { "\($0.codec) \($0.channels)" } ?? "-") | \(engine.engine.videoRoute) \(engine.engine.activeVideoDecoder ?? "-") \(engine.engine.activeAudioDecoder ?? "-")")
            } catch { print("MEASURE \(name): \((error as? PlaybackFailure)?.code.rawValue ?? "\(error)")") }
        }
    }
}
