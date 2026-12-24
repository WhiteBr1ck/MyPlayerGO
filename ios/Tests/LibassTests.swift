import XCTest
import PlayerEngine
@testable import MyPlayerGO

final class LibassTests: XCTestCase {
    private let header = """
    [Script Info]
    ScriptType: v4.00+
    PlayResX: 1920
    PlayResY: 1080

    [V4+ Styles]
    Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    Style: Default,PingFang SC,72,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,3,1,2,30,30,40,1
    """

    private func cue(_ id: Int, _ text: String, _ start: Double = 0, _ end: Double = 5) -> SubtitleCue {
        SubtitleCue(id: id, start: start, end: end, content: .ass(ASSEvent(raw: "\(id),0,Default,,0,0,0,,\(text)")))
    }

    func testDrawsMovesAndKeepsStill() throws {
        let r = try XCTUnwrap(LibassRenderer())
        r.open(header: header, fonts: [])
        let size = CGSize(width: 960, height: 540)
        let still = cue(1, "你好，世界")
        let first = try XCTUnwrap(r.render([still], at: 1, size: size, pixels: 2, scale: 1))
        XCTAssertEqual(first.count, 1)
        XCTAssertGreaterThan(first[0].frame.width, 100)
        XCTAssertGreaterThan(first[0].frame.minY, 400, "at the bottom")
        XCTAssertFalse(r.isAnimated)
        XCTAssertNil(r.render([still], at: 1.5, size: size, pixels: 2, scale: 1), "nothing changed")

        let moving = cue(2, "{\\move(100,100,1700,100)\\k50}ka{\\k50}ra", 5, 10)
        let a = try XCTUnwrap(r.render([moving], at: 6, size: size, pixels: 2, scale: 1)?.first)
        XCTAssertTrue(r.isAnimated)
        let b = try XCTUnwrap(r.render([moving], at: 8, size: size, pixels: 2, scale: 1)?.first)
        XCTAssertGreaterThan(b.frame.minX, a.frame.minX + 100)
        XCTAssertEqual(r.render([], at: 20, size: size, pixels: 2, scale: 1)?.count, 0)
    }

    /// Spoken lines make way for the controls, signs don't: they come apart.
    func testSignsComeApartFromLines() throws {
        let r = try XCTUnwrap(LibassRenderer())
        r.open(header: header, fonts: [])
        let size = CGSize(width: 960, height: 540), line = cue(1, "你好，世界"), sign = cue(2, "{\\pos(960,1000)}SHOP")
        let both = try XCTUnwrap(r.render([line, sign], at: 1, size: size, pixels: 2, scale: 1))
        XCTAssertEqual(both.map(\.isSign).sorted { !$0 && $1 }, [false, true])
        XCTAssertNil(r.render([line, sign], at: 2, size: size, pixels: 2, scale: 1), "nothing changed")
        XCTAssertEqual(r.render([], at: 9, size: size, pixels: 2, scale: 1)?.count, 0)
        XCTAssertNil(r.render([], at: 10, size: size, pixels: 2, scale: 1), "nothing after nothing")
    }

    /// A film that fills an upright phone: its lines stay in the part that is
    /// seen, a sign stays where the film has it.
    func testLinesStayInWhatIsSeen() throws {
        let r = try XCTUnwrap(LibassRenderer())
        r.open(header: header, fonts: [])
        let size = CGSize(width: 1700, height: 956), seen = CGRect(x: 630, y: 0, width: 440, height: 956)
        let line = cue(1, "这一行几乎和画面一样宽，竖着也不能被切掉"), sign = cue(2, "{\\pos(200,200)}SHOP")
        r.setArea(seen, lineScale: 1)
        let all = try XCTUnwrap(r.render([line, sign], at: 1, size: size, pixels: 2, scale: 1))
        for s in all where !s.isSign { XCTAssertTrue(seen.contains(s.frame), "\(s.frame) leaves \(seen)") }
        let words = try XCTUnwrap(all.first { !$0.isSign }).frame
        XCTAssertGreaterThan(words.width, 220, "large enough to read")
        XCTAssertTrue(words.minX > seen.minX + 2 && words.maxX < seen.maxX - 2, "\(words) is cut")
        XCTAssertEqual(try XCTUnwrap(all.first { $0.isSign }).frame.midX, 200 * 1700 / 1920, accuracy: 4)
        // All of it again.
        r.setArea(nil, lineScale: 1)
        let whole = try XCTUnwrap(r.render([line], at: 1, size: size, pixels: 2, scale: 1)?.first { !$0.isSign })
        XCTAssertGreaterThan(whole.frame.width, 600)
    }

    /// A file read again has other words under the same ids.
    func testAnotherTextUnderTheSameID() throws {
        for r in [try XCTUnwrap(LibassRenderer()), BasicASSRenderer()] as [any ASSRenderer] {
            r.open(header: header, fonts: [])
            let size = CGSize(width: 960, height: 540), other = cue(2, "second")
            let short = try XCTUnwrap(r.render([cue(1, "One"), other], at: 1, size: size, pixels: 2, scale: 1)).map(\.frame.width).max() ?? 0
            let new = try XCTUnwrap(r.render([cue(1, "A much longer line than before"), other], at: 1, size: size, pixels: 2, scale: 1), "\(type(of: r)) kept the old line")
            XCTAssertGreaterThan(new.map(\.frame.width).max() ?? 0, short * 1.5)
            XCTAssertNil(r.render([cue(1, "A much longer line than before"), other], at: 1.2, size: size, pixels: 2, scale: 1), "nothing changed")
        }
    }

    /// A long Chinese line, without a space in it, goes on in the next row.
    func testLongChineseLineWraps() throws {
        let r = try XCTUnwrap(LibassRenderer())
        r.open(header: header, fonts: [])
        let size = CGSize(width: 960, height: 540)
        let one = try XCTUnwrap(r.render([cue(1, "短的一行字")], at: 1, size: size, pixels: 2, scale: 1)?.first)
        let long = String(repeating: "这是一句没有空格而且特别长的中文台词，", count: 3)
        let all = try XCTUnwrap(r.render([cue(2, long, 10, 15)], at: 11, size: size, pixels: 2, scale: 1))
        let box = all.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        XCTAssertGreaterThanOrEqual(box.minX, 0); XCTAssertLessThanOrEqual(box.maxX, size.width)
        XCTAssertGreaterThan(box.height, one.frame.height * 1.7, "two rows or more")
    }

    func testSpeed() throws {
        let r = try XCTUnwrap(LibassRenderer())
        r.open(header: header, fonts: [])
        let cues = (0..<30).map { cue($0, "{\\an5\\pos(960,\(30 * $0))\\blur3\\t(0,5000,\\frz360)\\fad(200,200)}第 \($0) 行 effect") }
        let t0 = Date.now
        for i in 0..<120 { _ = r.render(cues, at: Double(i) / 24, size: CGSize(width: 956, height: 538), pixels: 3, scale: 1) }
        print("PROOF libass: \(Int(Date.now.timeIntervalSince(t0) / 120 * 1000)) ms a frame with 30 turning, blurred lines at 2868 x 1614")
    }
}
