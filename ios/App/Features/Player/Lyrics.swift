import SwiftUI
import UIKit

/// The playing song's words. `isOpen`: they have their place on the screen;
/// from one song with words to the next it stays.
@Observable
final class SongWords {
    private(set) var words: API.SongLyrics?
    private(set) var isOpen = false
    /// Looked for, and there are none.
    private(set) var areMissing = false
    @ObservationIgnored private var song = ""

    /// `ready`: the player has read the file, so the backend knows it.
    func follow(_ song: String, ready: Bool, on: Bool) async {
        if song != self.song || !on {
            self.song = song
            withMotion(.layout) { words = nil; areMissing = false; if !on || song.isEmpty { isOpen = false } }
        }
        guard on, !song.isEmpty, words == nil, !areMissing else { return }
        // Without an answer they give up their place.
        let late = Task { try await Task.sleep(for: .seconds(1.5)); withMotion(.layout) { isOpen = false } }
        defer { late.cancel() }
        guard ready else { try? await Task.sleep(for: .seconds(5)); return }
        for _ in 0..<12 {
            guard let l = try? await Backend.shared.playerLyrics(), !Task.isCancelled else { return }
            if l.key.isEmpty { try? await Task.sleep(for: .milliseconds(300)); continue } // the song is still being opened there
            late.cancel()
            withMotion(.layout) { areMissing = l.lines.isEmpty; words = l.lines.isEmpty ? nil : l.withIntro; isOpen = !l.lines.isEmpty }
            return
        }
    }
}

extension API.SongLyrics {
    /// The wait before the first line is a break of its own.
    var withIntro: Self {
        guard synced, let f = lines.first, !f.text.isEmpty, f.at >= 5 else { return self }
        var l = self
        l.lines.insert(.init(), at: 0)
        return l
    }

    /// The line sung at `t`, -1 before the first.
    func line(at t: Double) -> Int {
        var lo = 0, hi = lines.count
        while lo < hi { let mid = (lo + hi) / 2; if lines[mid].at <= t { lo = mid + 1 } else { hi = mid } }
        return lo - 1
    }
}

/// The words beside or in place of the cover: the line being sung is bright,
/// the others fainter the further they are. A tap goes to a line; a finger
/// looks around, and after a while the words come back to the song.
struct LyricsView: UIViewRepresentable {
    let words: API.SongLyrics?
    /// Where the song is.
    let clock: () -> Double
    let seek: (Double) -> Void

    func makeUIView(context: Context) -> LyricsBoard { LyricsBoard() }
    func updateUIView(_ v: LyricsBoard, context: Context) { v.clock = clock; v.seek = seek; v.show(words) }
}

final class LyricsBoard: UIView, UIScrollViewDelegate {
    var clock: () -> Double = { 0 }
    var seek: (Double) -> Void = { _ in }

    /// Lines light up this much early: the eye is there when the voice comes.
    private static let lead = 0.2
    /// Where the sung line rests, from the top.
    private static let rest: CGFloat = 0.34
    private static let trail = 0.042

    private let scroll = UIScrollView()
    private let edges = CAGradientLayer()
    private var words: API.SongLyrics?
    private var lines: [LyricLine] = []
    private var at = -2
    private var laid = CGSize.zero
    private var isBrowsing = false
    private var back: Task<Void, Never>?
    private var link: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.delegate = self
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        addSubview(scroll)
        edges.colors = [UIColor.clear, .black, .black, .clear].map(\.cgColor)
        edges.locations = [0, 0.1, 0.82, 1]
        layer.mask = edges
        accessibilityIdentifier = "player.lyrics.board"
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (v: LyricsBoard, _) in v.laid = .zero; v.lines.forEach { $0.dress() }; v.setNeedsLayout() }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let l = CADisplayLink(target: Weak(self), selector: #selector(Weak.tick))
        l.preferredFrameRateRange = .init(minimum: 10, maximum: 20, preferred: 15)
        l.add(to: .main, forMode: .common)
        link = l
    }
    private final class Weak: NSObject {
        weak var board: LyricsBoard?
        init(_ b: LyricsBoard) { board = b }
        @objc func tick() { board?.tick() }
    }

    func show(_ new: API.SongLyrics?) {
        guard new != words else { return }
        words = new
        lines.forEach { $0.removeFromSuperview() }
        lines = []
        at = -2
        isBrowsing = false
        back?.cancel()
        guard let new else { return }
        for l in new.lines {
            let v = LyricLine(l, isTimed: new.synced)
            if new.synced { v.addAction(UIAction { [weak self] _ in self?.go(to: l.at) }, for: .touchUpInside) }
            scroll.addSubview(v)
            lines.append(v)
        }
        laid = .zero
        setNeedsLayout()
        // Another song: its words are simply there.
        scroll.alpha = 0
        UIView.animate(withDuration: 0.24) { self.scroll.alpha = 1 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edges.frame = bounds
        CATransaction.commit()
        scroll.frame = bounds
        guard laid != bounds.size, bounds.width > 40, bounds.height > 40, let words else { return }
        laid = bounds.size
        var y = words.synced ? bounds.height * Self.rest : bounds.height * 0.1
        for l in lines {
            let h = l.height(for: bounds.width)
            l.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: h)
            l.layer.position = CGPoint(x: 0, y: y + h / 2)
            y += h + (words.synced ? 22 : 6)
        }
        scroll.contentSize = CGSize(width: bounds.width, height: y + bounds.height * (words.synced ? 0.6 : 0.2))
        if words.synced { at = words.line(at: clock() + Self.lead); light(animated: false); follow(from: nil) } else { scroll.contentOffset = .zero }
    }

    private func tick() {
        guard let words, words.synced, laid != .zero else { return }
        let now = clock() + Self.lead, i = words.line(at: now)
        if i != at {
            let from = scroll.contentOffset.y
            at = i
            light(animated: true)
            if !isBrowsing { follow(from: from) }
        }
        if lines.indices.contains(i), words.lines[i].text.isEmpty, i + 1 < lines.count {
            lines[i].fill((now - words.lines[i].at) / max(0.1, words.lines[i + 1].at - words.lines[i].at))
        }
    }

    private func light(animated: Bool) {
        let work = { [self] in
            for (k, l) in lines.enumerated() {
                let far = abs(k - max(0, at))
                l.alpha = k == at ? 1 : isBrowsing ? 0.6 : max(0.16, 0.5 - Double(min(far, 5)) * 0.07)
                l.transform = k == at || Motion.isReduced ? .identity : CGAffineTransform(scaleX: 0.94, y: 0.94)
                l.accessibilityTraits = k == at ? [.button, .selected] : .button
            }
        }
        if animated { UIView.animate(withDuration: 0.4, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: work) } else { work() }
    }

    /// The box scrolls at once; the lines are put back where they were and let
    /// go, each a moment after the one before it. The moves add up, so a line
    /// on its way takes the next one without a jolt.
    private func follow(from old: CGFloat?) {
        guard !lines.isEmpty else { return }
        let l = lines[min(lines.count - 1, max(0, at))], h = bounds.height
        let to = min(max(0, l.layer.position.y - h * Self.rest), max(0, scroll.contentSize.height - h))
        scroll.contentOffset.y = to
        guard let old, abs(to - old) > 0.5 else { return }
        if Motion.isReduced { UIView.transition(with: scroll, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {}; return }
        let d = max(-h, min(h, to - old)), i = max(0, at)
        for (k, l) in lines.enumerated() {
            let y = l.layer.position.y - to
            guard max(y, y + d) > -h * 0.2, min(y, y + d) < h * 1.2 else { continue }
            let a = CASpringAnimation(keyPath: "position.y")
            a.isAdditive = true
            a.fromValue = d
            a.toValue = 0
            a.mass = 1
            a.stiffness = 74
            a.damping = 14.1
            a.duration = a.settlingDuration
            a.fillMode = .backwards
            a.beginTime = l.layer.convertTime(CACurrentMediaTime(), from: nil) + Double(min(9, max(0, d > 0 ? k - i : i - k))) * Self.trail
            l.layer.add(a, forKey: nil)
        }
    }

    private func go(to t: Double) {
        Haptics.select()
        back?.cancel()
        isBrowsing = false
        seek(t)
    }

    // MARK: Looking around

    func scrollViewWillBeginDragging(_ s: UIScrollView) {
        guard words?.synced == true else { return }
        back?.cancel()
        lines.forEach { $0.layer.removeAllAnimations() }
        if !isBrowsing { isBrowsing = true; light(animated: true) }
    }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate: Bool) { if !willDecelerate { rest() } }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { rest() }

    private func rest() {
        guard isBrowsing else { return }
        back?.cancel()
        back = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, !Task.isCancelled else { return }
            isBrowsing = false
            light(animated: true)
            follow(from: scroll.contentOffset.y)
        }
    }
}

/// A line with its translation, or the three dots of a break.
private final class LyricLine: UIControl {
    private let line: API.Line
    private let isTimed: Bool
    private let text = UILabel(), sub = UILabel()
    private var dots: [CALayer] = []

    init(_ l: API.Line, isTimed: Bool) {
        line = l
        self.isTimed = isTimed
        super.init(frame: .zero)
        // It grows from its beginning.
        layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        for v in [text, sub] { v.numberOfLines = 0; v.textColor = .white; addSubview(v) }
        text.text = l.text
        sub.text = l.sub
        sub.alpha = 0.72
        dress()
        if l.text.isEmpty, isTimed {
            for _ in 0..<3 { let d = CALayer(); d.backgroundColor = UIColor.white.cgColor; d.opacity = 0.3; layer.addSublayer(d); dots.append(d) }
        }
        isUserInteractionEnabled = isTimed
        isAccessibilityElement = !l.text.isEmpty
        accessibilityLabel = l.sub.isEmpty ? l.text : l.text + "\n" + l.sub
        if !isTimed { alpha = 0.9; accessibilityTraits = .staticText }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func dress() {
        text.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: isTimed ? 27 : 19, weight: isTimed ? .bold : .medium), maximumPointSize: 44)
        sub.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 30)
    }

    func height(for width: CGFloat) -> CGFloat {
        if line.text.isEmpty { return isTimed ? 30 : 14 }
        let room = CGSize(width: width, height: .greatestFiniteMagnitude), a = text.sizeThatFits(room).height, b = line.sub.isEmpty ? 0 : sub.sizeThatFits(room).height + 5
        return (a + b).rounded(.up)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let a = text.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
        text.frame = CGRect(x: 0, y: 0, width: bounds.width, height: a)
        sub.frame = CGRect(x: 0, y: a + 5, width: bounds.width, height: max(0, bounds.height - a - 5))
        for (k, d) in dots.enumerated() { d.frame = CGRect(x: CGFloat(k) * 22 + 2, y: bounds.midY - 6, width: 12, height: 12); d.cornerRadius = 6 }
    }

    /// 0 to 1: the dots light up one after the other while the break lasts.
    func fill(_ part: Double) {
        for (k, d) in dots.enumerated() { d.opacity = Float(0.3 + 0.7 * min(1, max(0, part * 3 - Double(k)))) }
    }
}
