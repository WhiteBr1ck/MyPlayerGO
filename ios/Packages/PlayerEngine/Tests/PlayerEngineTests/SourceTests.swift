import XCTest
@testable import PlayerEngine

final class SourceTests: EngineTestCase {
    /// A cancel at any moment of a read ends that read, and the next one works.
    func testCancelRaces() async throws {
        let url = try Clips.url("h264-aac.mkv")
        await Task.detached {
            let source = TestSource(url)
            let lease = SourceLease(source)
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            defer { buffer.deallocate() }
            var worst = 0.0
            for i in 0..<400 {
                let reader = SourceReader(lease: lease, mayBeDisc: false)
                source.shared.with { $0.stuck = true }
                let begun = DispatchSemaphore(value: 0)
                Thread.detachNewThread {
                    begun.signal()
                    usleep(UInt32(i % 40) * 10)
                    reader.cancel()
                    // An engine that is done with a reader closes it.
                    reader.close()
                }
                begun.wait()
                let at = Date()
                let n = reader.read(buffer, size: 4096)
                worst = max(worst, Date().timeIntervalSince(at))
                XCTAssertLessThan(n, 0)
                source.shared.with { $0.stuck = false }
                let next = SourceReader(lease: lease, mayBeDisc: false)
                XCTAssertEqual(next.read(buffer, size: 4096), 4096, "round \(i)")
                XCTAssertEqual(next.seek(offset: 0, whence: 65536), source.size)
            }
            print("MEASURE cancel: 400 races, slowest \(Int(worst * 1000)) ms")
            XCTAssertLessThan(worst, 1)
            lease.retire()
            XCTAssertEqual(source.shared.with { [$0.closed, $0.misuse] }, [1, 0])
            XCTAssertLessThan(SourceReader(lease: lease, mayBeDisc: false).read(buffer, size: 16), 0)
        }.value
    }

    func testReaderCursor() throws {
        let lease = SourceLease(TestSource(try Clips.url("s.srt")))
        let reader = SourceReader(lease: lease, mayBeDisc: false)
        let size = lease.size
        XCTAssertEqual(reader.seek(offset: -4, whence: SEEK_END), size - 4)
        XCTAssertEqual(reader.seek(offset: 0, whence: SEEK_CUR), size - 4)
        XCTAssertEqual(reader.seek(offset: -1, whence: SEEK_SET), -1)
        XCTAssertEqual(reader.seek(offset: 0, whence: SEEK_CUR), size - 4)
        reader.close()
        XCTAssertEqual(reader.seek(offset: 0, whence: SEEK_SET), -1)
        lease.retire()
    }

    func testStopWhileStuckInOpen() async throws { try await stopWhileStuck() }

    func testStopWhileEngineIsStuckInOpen() async throws {
        engine.looksForAV1 = false
        defer { engine.looksForAV1 = true }
        try await stopWhileStuck()
    }

    private func stopWhileStuck() async throws {
        let (request, shared) = try request("h264-aac.mkv")
        shared.with { $0.stuck = true }
        let load = Task { try await engine.load(request) }
        await pause(0.5)
        XCTAssertTrue(engine.state.isWaiting)
        let begun = Date()
        engine.stop()
        do {
            try await load.value
            XCTFail("must not succeed")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertLessThan(Date().timeIntervalSince(begun), 2)
        XCTAssertEqual(engine.state, .idle)
        await wait("every source closed", within: 3) { shared.with { $0.opened == $0.closed } }
        XCTAssertEqual(shared.with { $0.misuse }, 0)
    }

    func testLoadReplacesLoad() async throws {
        engine.looksForAV1 = false
        defer { engine.looksForAV1 = true }
        let (first, stuck) = try request("h264-aac.mkv")
        stuck.with { $0.stuck = true }
        let load = Task { try await engine.load(first) }
        await pause(0.3)
        let (second, _) = try request("h264-aac.ts")
        try await engine.load(second)
        await wait("motion of the second") { engine.state == .playing && engine.currentPosition > 0.3 }
        do {
            try await load.value
            XCTFail("must not succeed")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(engine.request?.title, "h264-aac.ts")
        await wait("the first closed", within: 3) { stuck.with { $0.opened == $0.closed } }
    }

    func testFailsAtOpen() async throws {
        let (request, shared) = try request("h264-aac.mkv")
        shared.with { $0.failure = -5 }
        do {
            try await engine.load(request)
            XCTFail("must throw")
        } catch {
            XCTAssertEqual((error as? PlaybackFailure)?.code, .sourceReadFailed)
            XCTAssertEqual((error as? PlaybackFailure)?.sourceCode, -5)
        }
        guard case .failed(let failure) = engine.state else { return XCTFail("\(engine.state)") }
        XCTAssertEqual(failure.code, .sourceReadFailed)
        // Once more, now that it works again.
        shared.with { $0.failure = nil }
        try await engine.reload()
        await wait("motion") { engine.currentPosition > 0.3 }
    }

    func testNoMedia() async throws {
        let (request, _) = try request("chapters.txt")
        do {
            try await engine.load(request)
            XCTFail("must throw")
        } catch { XCTAssertEqual((error as? PlaybackFailure)?.code, .unsupportedFormat, "\(error)") }
    }

    /// Breaks while it plays: a failure with the code of the source, and no hang.
    func testFailsWhilePlaying() async throws {
        for name in ["h264-aac.mkv", "h264-aac.ts"] {
            var (request, shared) = try request(name)
            request.buffer = .seconds(16)
            try await engine.load(request)
            await wait("motion") { engine.currentPosition > 0.5 }
            shared.with { $0.failure = -54 }
            // Out of what is buffered at once.
            let seek = Task { await engine.seek(to: 50) }
            let begun = Date()
            await wait("the failure of \(name)", within: 45) { if case .failed = engine.state { true } else { false } }
            print("MEASURE failure \(name) (\(engine.engine.videoRoute)): after \(String(format: "%.1f", Date().timeIntervalSince(begun))) s, \(engine.state)")
            guard case .failed(let failure) = engine.state else { return }
            XCTAssertEqual(failure.code, .sourceReadFailed)
            XCTAssertEqual(failure.sourceCode, -54)
            _ = await seek.value
            // Another try goes on where it was going.
            shared.with { $0.failure = nil }
            engine.play()
            await wait("motion again") { engine.state == .playing && engine.currentPosition > 1 }
        }
    }

    func testDiscFolder() async throws {
        let folder = LocalDiscFolder(url: try Clips.url("disc"))
        XCTAssertEqual(folder.files.map(\.path), ["BDMV/PLAYLIST/00001.mpls", "BDMV/STREAM/00001.m2ts"])
        try await engine.load(PlaybackRequest(source: .discFolder(folder)))
        await wait("motion") { engine.state == .playing && engine.currentPosition > 0.5 }
        XCTAssertEqual(engine.discTitles.map(\.playlist), ["00001.mpls"])
        XCTAssertEqual(engine.selectedDiscTitle, 0)
        XCTAssertEqual(engine.chapters.map { $0.start.rounded() }, [0, 30])
        XCTAssertEqual(engine.timeline.duration, 60, accuracy: 0.5)
        await engine.seek(to: engine.chapters[1])
        await wait("the chapter") { (29.9..<33).contains(engine.currentPosition) && engine.state == .playing }
        engine.pause()
        await wait("the pause") { engine.state == .paused }
        let picture = await pictureTime() ?? -1
        print("MEASURE disc: \(engine.engine.videoRoute), position \(engine.currentPosition), picture \(picture)")
        XCTAssertEqual(picture, engine.currentPosition, accuracy: 0.25)
    }

    func testAV1IsRefusedInTheSimulator() async throws {
        let (request, _) = try request("av1-10bit.mkv")
        #if targetEnvironment(simulator)
        do {
            try await engine.load(request)
            XCTFail("must throw")
        } catch { XCTAssertEqual((error as? PlaybackFailure)?.code, .simulatorCannotDecode, "\(error)") }
        #endif
    }

    func testFiftyFilms() async throws {
        let names = ["h264-aac.mkv", "h264-aac.ts", "hevc10-ac3.mkv", "h264-aac.mp4", "h264-dts.mkv"]
        var shareds: [TestSource.Shared] = []
        func once(_ i: Int) async throws {
            var (request, shared) = try request(names[i % names.count])
            request.subtitle = .languages(["eng"])
            shareds.append(shared)
            try await engine.load(request)
            await wait("the picture") { engine.hasPicture }
            engine.beginScrub()
            engine.moveScrub(to: 30)
            await pause(0.15)
            await engine.endScrub(commit: i % 2 == 0)
            engine.stop()
        }
        for i in 0..<10 { try await once(i) }
        await pause(3)
        let before = Self.footprint()
        let threads = Self.threads()
        for i in 0..<50 { try await once(i) }
        await pause(3)
        let after = Self.footprint()
        print("MEASURE 50 films: \(before) MB -> \(after) MB, threads \(threads) -> \(Self.threads())")
        XCTAssertLessThan(after - before, 40)
        XCTAssertEqual(shareds.filter { $0.with { $0.opened != $0.closed || $0.misuse != 0 } }.count, 0, "sources left open")
    }

    static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return ok == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }

    static func threads() -> Int {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return 0 }
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)), vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        return Int(count)
    }
}
