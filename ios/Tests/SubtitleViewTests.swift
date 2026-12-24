@testable import PlayerEngine
import XCTest
@testable import MyPlayerGO

/// The lines as they are on the screen, while a translation grows: the file is
/// read again, its lines keep their ids and times and change their words.
@MainActor
final class SubtitleViewTests: XCTestCase {
    private let header = """
    [Script Info]
    ScriptType: v4.00+
    PlayResX: 1920
    PlayResY: 1080

    [V4+ Styles]
    Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    Style: Default,PingFang SC,72,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,3,1,2,30,30,40,1
    """

    private func input(_ track: Int, ass: Bool) -> SubtitleInput {
        var style = API.SubtitleStyleSettings()
        (style.fontSize, style.textColor) = (40, "#BEBEBE")
        return SubtitleInput(style: style, picture: CGRect(x: 0, y: 0, width: 960, height: 540), coded: CGSize(width: 1920, height: 1080),
                      screen: CGSize(width: 960, height: 540), bottomInset: 0, primary: track, secondary: nil, header: ass ? header : nil, secondHeader: nil,
                      fonts: 0, isHidden: false, ceiling: .infinity, sample: nil)
    }

    private func cues(_ words: [String], ass: Bool, at t: Double) -> [SubtitleCue] {
        words.enumerated().map { i, w in
            SubtitleCue(id: i, start: t - 1 + Double(i) * 4, end: t + 3 + Double(i) * 4,
                        content: ass ? .ass(ASSEvent(raw: "\(i),0,Default,,0,0,0,,\(w)")) : .text(PlayerEngine.SubtitleText(runs: [SubtitleRun(w)])))
        }
    }

    private func check(ass: Bool) async throws {
        let engine = FakePlaybackEngine()
        try await engine.load(PlaybackRequest(source: .file(URL(filePath: "/dev/null")), title: "Film", startPosition: 100))
        engine.pause()
        engine.selectSubtitleTrack(nil)
        let feed = engine.subtitles, t = engine.subtitleTime
        let view = SubtitleView(engine: engine)
        view.frame = CGRect(x: 0, y: 0, width: 960, height: 540)
        let window = UIWindow(frame: view.frame); window.addSubview(view); window.isHidden = false
        defer { view.stop(); window.isHidden = true }
        /// The widest line on the screen; 0: nothing there.
        func width() -> CGFloat { (view.layer.sublayers ?? []).flatMap { $0.sublayers ?? [] }.filter { $0.contents != nil }.map(\.frame.width).max() ?? 0 }
        func wait(_ what: String, _ done: () -> Bool) async throws {
            for _ in 0..<150 where !done() { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertTrue(done(), what)
        }

        feed.assHeader = ass ? header : nil
        feed.cues = cues(["One", "Next"], ass: ass, at: t)
        view.take(input(7, ass: ass))
        try await wait("the first words") { width() > 0 }
        let old = width()
        // As the engine does it: another track at once, still with the old lines.
        view.take(input(8, ass: ass))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(width(), old, accuracy: 2)
        feed.cues = cues(["These are the translated words of the line", "Next"], ass: ass, at: t)
        var least = CGFloat.infinity
        for _ in 0..<150 where width() < old * 2 { least = min(least, width()); try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertGreaterThan(width(), old * 2, "the old words stay")
        XCTAssertGreaterThan(least, 0, "a moment without a line")
    }

    func testWordsUnderTheSameID() async throws { try await check(ass: false) }
    func testScriptUnderTheSameID() async throws { try await check(ass: true) }

    /// The sample line of the settings moves with the clock: that is no other line.
    func testMarks() {
        let a = SubtitleCue(id: 1, start: 0, end: 1, content: .text(PlayerEngine.SubtitleText(runs: [SubtitleRun("A")])))
        var later = a; later.start = 5
        var other = a; other.content = .text(PlayerEngine.SubtitleText(runs: [SubtitleRun("B")]))
        XCTAssertEqual(a.mark, later.mark); XCTAssertNotEqual(a.mark, other.mark)
    }
}
