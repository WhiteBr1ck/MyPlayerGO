import AVFoundation
import XCTest
@testable import PlayerEngine

final class TrackTests: EngineTestCase {
    /// The tone that is really playing: 440 Hz on the first track, 880 on the second.
    private func tone() async -> Double? {
        let stream = engine.engine.installAudioTap()
        defer { engine.engine.removeAudioTap() }
        guard engine.engine.audioTapHasDeliverySource else { return nil }
        var crossings = 0, samples = 0
        var last: Float = 0
        let end = Date().addingTimeInterval(6)
        for await tap in stream {
            guard let data = tap.buffer.floatChannelData?[0] else { continue }
            for i in 0..<Int(tap.buffer.frameLength) {
                if last <= 0, data[i] > 0 { crossings += 1 }
                last = data[i]
            }
            samples += Int(tap.buffer.frameLength)
            if samples >= 24000 || Date() > end { break }
        }
        return samples > 0 ? Double(crossings) * 48000 / Double(samples) : nil
    }

    func testAudioSwitch() async throws {
        for name in ["h264-aac.mkv", "h264-aac.mp4", "h264-aac.ts"] {
            var (request, _) = try request(name, at: 10)
            request.audio = .languages(["ja"])
            try await engine.load(request)
            await wait("motion") { engine.state == .playing && engine.currentPosition > 10.3 }
            XCTAssertEqual(engine.audioTracks.map(\.language), ["eng", "jpn"], name)
            XCTAssertEqual(engine.selectedAudioTrack, engine.audioTracks[1].id)
            let second = await tone()
            XCTAssertEqual(second ?? 0, 880, accuracy: 30, name)
            engine.selectAudioTrack(engine.audioTracks[0].id)
            await wait("the switch") { engine.selectedAudioTrack == engine.audioTracks[0].id && engine.state == .playing }
            let first = await tone()
            XCTAssertEqual(first ?? 0, 440, accuracy: 30, name)
            XCTAssertGreaterThan(engine.currentPosition, 10, name)
            XCTAssertLessThan(engine.currentPosition, 20, name)
        }
    }

    private func check(_ expected: String?, at time: Double, delay: Double = 0, _ label: String,
                       file: StaticString = #filePath, line: UInt = #line) async {
        await engine.seek(to: time)
        await wait("\(label) at \(time)", within: 5, file: file, line: line) {
            engine.subtitles.visible.map { $0.plainText ?? "picture" } == [expected].compactMap { $0 }
        }
    }

    func testEmbeddedSubtitles() async throws {
        var (request, _) = try request("h264-aac.mkv")
        request.startsPlaying = false
        request.subtitle = .languages(["en"])
        try await engine.load(request)
        await wait("the tracks") { engine.subtitleTracks.count == 3 && engine.selectedSubtitleTrack != nil }
        XCTAssertEqual(engine.subtitleTracks.map(\.kind), [.text, .ass, .bitmap])
        await check("line 12", at: 12.5, "SRT")
        await check(nil, at: 13.7, "a gap")
        await check("line 40", at: 40.2, "SRT with a tag")
        if case .text(let text)? = engine.subtitles.visible.first?.content {
            XCTAssertTrue(text.runs.first?.isItalic == true)
        } else { XCTFail("no text") }
        // 1 s later: at 41 there is what was due at 40.
        engine.subtitleDelay = 1
        await check("line 40", at: 41.2, "later")
        engine.subtitleDelay = -1
        await check("line 42", at: 41.2, "earlier")
        engine.subtitleDelay = 0

        engine.selectSubtitleTrack(engine.subtitleTracks[1].id)
        await check("ass 20", at: 20.5, "ASS as text")
        if case .text(let text)? = engine.subtitles.visible.first?.content {
            XCTAssertEqual(text.alignment, 8)
            XCTAssertTrue(text.runs.first?.isBold == true)
        }
        engine.selectSubtitleTrack(engine.subtitleTracks[2].id)
        await engine.seek(to: 30.5)
        await wait("PGS") { if case .picture? = engine.subtitles.visible.first?.content { true } else { false } }
        if case .picture(let picture)? = engine.subtitles.visible.first?.content {
            XCTAssertEqual(picture.canvas, CGSize(width: 1920, height: 1080))
            let rect = picture.rect(in: CGRect(x: 0, y: 0, width: 1920, height: 1080), videoSize: CGSize(width: 640, height: 360))
            XCTAssertEqual(rect.minX, 860, accuracy: 3)
            XCTAssertEqual(rect.minY, 980, accuracy: 3)
            XCTAssertEqual(rect.width, 200, accuracy: 3)
        }
        await engine.seek(to: 31.8)
        await wait("the PGS gone") { engine.subtitles.visible.isEmpty }
        engine.selectSubtitleTrack(nil)
        await wait("none") { engine.selectedSubtitleTrack == nil && engine.subtitles.cues.isEmpty }
    }

    func testRawASS() async throws {
        var (request, _) = try request("h264-aac.mkv")
        request.startsPlaying = false
        request.keepsASSMarkup = true
        request.subtitle = .languages(["zh"])
        try await engine.load(request)
        await wait("the event") { !engine.subtitles.visible.isEmpty }
        guard case .ass(let event)? = engine.subtitles.visible.first?.content else {
            return XCTFail("\(engine.subtitles.visible)")
        }
        XCTAssertTrue(event.raw.hasSuffix("{\\an8\\b1}ass 0"), event.raw)
        XCTAssertEqual(event.plain, "ass 0")
        XCTAssertTrue(engine.subtitles.assHeader?.contains("[V4+ Styles]") == true)
        await wait("the fonts", within: 15) { engine.attachedFontsAreComplete }
        // A plain track stays text.
        engine.selectSubtitleTrack(engine.subtitleTracks[0].id)
        await wait("text") { if case .text? = engine.subtitles.visible.first?.content { true } else { false } }
        XCTAssertNil(engine.subtitles.assHeader)
    }

    func testExternalAndSecondary() async throws {
        for name in ["h264-aac.mp4", "h264-aac.ts"] {
            var (request, _) = try request(name, at: 8.5)
            request.startsPlaying = false
            request.externalSubtitles = [ExternalSubtitle(url: try Clips.url("s.srt"), name: "One", language: "en")]
            try await engine.load(request)
            XCTAssertNil(engine.selectedSubtitleTrack)
            XCTAssertEqual(engine.subtitleTracks.map(\.title), ["One"])
            let added = engine.addSubtitle(ExternalSubtitle(url: try Clips.url("s.ass"), name: "Two", language: "zh"))
            engine.selectSubtitleTrack(engine.subtitleTracks[0].id)
            engine.selectSubtitleTrack(added?.id, for: .secondary)
            await wait("both") {
                engine.subtitles.visible.first?.plainText == "line 8" && engine.secondarySubtitles.visible.first?.plainText == "ass 8"
            }
            // They survive a reload.
            try await engine.reload()
            await wait("both again (\(name))") {
                engine.subtitles.visible.first?.plainText == "line 8" && engine.secondarySubtitles.visible.first?.plainText == "ass 8"
            }
            XCTAssertEqual(engine.subtitleTracks.count, 2)
            engine.removeSubtitle(added!.id)
            await wait("one left") { engine.subtitleTracks.count == 1 && engine.selectedSecondarySubtitleTrack == nil }
        }
    }

    /// A file that is read again never leaves the screen empty in between.
    func testReloadedFileKeepsItsLines() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("grows-\(UUID().uuidString).srt")
        func write(_ text: String) throws { try "1\n00:00:00,000 --> 00:01:00,000\n\(text)\n".write(to: file, atomically: true, encoding: .utf8) }
        defer { try? FileManager.default.removeItem(at: file) }
        try write("one")
        var (request, _) = try request("h264-aac.mp4", at: 8.5)
        request.startsPlaying = false
        try await engine.load(request)
        for slot in [SubtitleSlot.primary, .secondary] {
            var track = try XCTUnwrap(engine.addSubtitle(ExternalSubtitle(url: file, name: "Grows")))
            engine.selectSubtitleTrack(track.id, for: slot)
            func feed() -> SubtitleFeed { slot == .primary ? engine.subtitles : engine.secondarySubtitles }
            await wait("the first line") { feed().visible.first?.plainText?.isEmpty == false }
            for text in ["two", "three", "four"] {
                try write(text)
                track = try XCTUnwrap(engine.reloadSubtitle(track.id))
                var gaps = 0
                let end = Date().addingTimeInterval(5)
                while feed().visible.first?.plainText != text, Date() < end {
                    if feed().visible.isEmpty { gaps += 1 }
                    if (slot == .primary ? engine.selectedSubtitleTrack : engine.selectedSecondarySubtitleTrack) == nil { gaps += 1 }
                    try await Task.sleep(for: .milliseconds(1))
                }
                XCTAssertEqual(feed().visible.first?.plainText, text)
                XCTAssertEqual(gaps, 0, "empty before \(text)")
            }
            // Taken away while it is being read it goes at once; so do the lines of a
            // file that is gone.
            if slot == .primary {
                try FileManager.default.removeItem(at: file)
                _ = engine.reloadSubtitle(track.id)
            } else {
                track = try XCTUnwrap(engine.reloadSubtitle(track.id))
                engine.removeSubtitle(track.id)
            }
            await wait("nothing") { feed().visible.isEmpty }
            try write("one")
        }
    }

    /// A film whose timestamps don't start at 0: lines of its own and of a file beside it
    /// belong to the same pictures.
    func testTimestampOffset() async throws {
        var (request, _) = try request("h264-offset.mkv")
        request.startsPlaying = false
        request.externalSubtitles = [ExternalSubtitle(url: try Clips.url("s.ass"), name: "Beside", language: "zh")]
        request.subtitle = .languages(["en"])
        try await engine.load(request)
        await wait("the picture") { engine.hasPicture }
        engine.selectSubtitleTrack(engine.subtitleTracks.first { $0.external != nil }?.id, for: .secondary)
        for time in [20.5, 40.3] {
            await engine.seek(to: time)
            let picture = await pictureTime() ?? -1
            print("MEASURE offset: position \(engine.currentPosition), picture \(picture), origin \(engine.origin), duration \(engine.timeline.duration)")
            // Whatever the picture is, its line has to be there.
            let line = Int(picture / 2) * 2
            await wait("line \(line) with picture \(picture)", within: 4) {
                engine.subtitles.visible.first?.plainText == "line \(line)" && engine.secondarySubtitles.visible.first?.plainText == "ass \(line)"
            }
        }
    }

    func testChaptersAndDetails() async throws {
        var (request, _) = try request("h264-aac.mkv")
        request.startsPlaying = false
        try await engine.load(request)
        XCTAssertEqual(engine.chapters.map(\.title), ["First", "Second", "Third"])
        XCTAssertEqual(engine.chapters.map(\.start), [0, 20, 40])
        await engine.seek(to: engine.chapters[1])
        await wait("the chapter") { abs(engine.currentPosition - 20) < 0.1 }
        XCTAssertEqual(engine.chapter(at: engine.currentPosition)?.title, "Second")
        let details = try XCTUnwrap(engine.details)
        XCTAssertEqual(details.container, .matroska)
        XCTAssertEqual(details.video?.codec, .h264)
        XCTAssertEqual(details.video?.width, 640)
        XCTAssertEqual(details.video?.frameRate ?? 0, 24, accuracy: 0.01)
        XCTAssertEqual(details.video?.bitDepth, 8)
        XCTAssertEqual(details.audio.first?.codec, .aac)
        XCTAssertEqual(details.audio.first?.sampleRate, 48000)
        XCTAssertGreaterThan(details.bitrate ?? 0, 100_000)

        (request, _) = try self.request("hevc10-ac3.mkv")
        request.chapters = [Chapter(id: 0, title: "Ours", start: 0, end: 60)]
        try await engine.load(request)
        XCTAssertEqual(engine.chapters.map(\.title), ["Ours"])
        XCTAssertEqual(engine.details?.video?.codec, .hevc)
        XCTAssertEqual(engine.details?.video?.bitDepth, 10)
        XCTAssertEqual(engine.details?.audio.first?.codec, .ac3)
        await wait("the statistics") { engine.statistics?.bytesRead ?? 0 > 0 }
        print("MEASURE statistics:", engine.statistics.map { "\($0)" } ?? "-")
    }
}
