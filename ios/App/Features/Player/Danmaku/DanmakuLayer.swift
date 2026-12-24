import PlayerEngine
import SwiftUI
import UIKit

/// 弹幕 over the picture.
struct DanmakuLayer: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @AppStorage("danmakuDensity") private var density = 100

    var body: some View {
        let s = session.danmaku
        let comments = ui.demoComments ?? session.comments
        let isOn = (s.on || ui.demoComments != nil) && !comments.isEmpty && !ui.engine.pictureInPicture.isActive
        let video = ui.engine.details?.video?.displaySize ?? CGSize(width: 16, height: 9)
        let fills = ui.engine.aspect == .fill, film = metrics.film(video, fills: fills)
        let picture = PictureFrame.rect(of: video, in: film, fills: fills).intersection(film)
        // Sideways over the whole width, upright over the picture.
        let area = metrics.isLandscape ? CGRect(x: 0, y: picture.minY, width: metrics.size.width, height: picture.height) : picture
        ZStack {
            if isOn {
                Stage(engine: ui.engine, comments: comments, revision: s.rev, style: s.style, density: density, offset: Double(s.offsetMs) / 1000)
                    .frame(width: area.width, height: area.height).position(x: area.midX, y: area.midY)
                    // Steps back while there are words and buttons to read.
                    .opacity(Double(s.style.opacity == 0 ? 80 : s.style.opacity) / 100 * (ui.showsControls && ui.card != .danmaku && metrics.pose != .table ? 0.22 : 1))
                    .motion(.fade, value: ui.showsControls)
                    .transition(.opacity)
            }
        }
        .motion(.fade, value: isOn)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Stage: UIViewRepresentable {
        let engine: any PlaybackEngine
        let comments: [API.Comment]
        let revision: Int
        let style: API.DanmakuStyle
        let density: Int
        let offset: Double
        func makeUIView(context: Context) -> DanmakuView { DanmakuView(engine: engine) }
        func updateUIView(_ v: DanmakuView, context: Context) {
            v.offset = offset
            v.set(style, density: density)
            v.set(comments, revision: revision)
        }
        static func dismantleUIView(_ v: DanmakuView, coordinator: ()) { v.stop() }
    }
}

/// Every comment is a layer with one animation, and the time of the layer
/// they lie in is the film's: pausing, speed and jumps are changes of that
/// one clock. The system moves them at the display's rate; the main thread
/// only puts up the next ones, ten times a second. A flying comment without
/// a free lane is left out, so they never cover each other.
final class DanmakuView: UIView {
    /// Seconds a flying comment takes across, and a standing one stays, at 100 %.
    private static let cross = 9.0, stay = 4.5
    /// Put up this much before their time: drawing them takes a moment.
    private static let ahead = 1.2
    /// So that the film's start isn't 0, which Core Animation takes for "now".
    private static let base = 100_000.0

    var offset = 0.0 { didSet { if offset != oldValue { reset() } } }

    private let engine: any PlaybackEngine
    private let stage = CALayer()
    private var timer: Timer?
    private var all: [API.Comment] = []
    private var revision = Int.min
    private var style = API.DanmakuStyle()
    private var density = 100
    private var words: [String] = []
    private var upcoming = 0
    private var last = -1.0
    private var pace = 0.0
    private var live: [(layer: CALayer, end: Double)] = []
    private var font = UIFont.systemFont(ofSize: 18, weight: .semibold)
    private var laneHeight: CGFloat = 26
    private struct Lane { var start = -Double.infinity; var width: CGFloat = 0 }
    private var lanes: [Lane] = [], top: [Double] = [], bottom: [Double] = []
    private var measured = CGSize.zero
    private var generation = 0
    private let queue = DispatchQueue(label: "player.danmaku", qos: .userInitiated)

    init(engine: any PlaybackEngine) {
        self.engine = engine
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.addSublayer(stage)
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func stop() { timer?.invalidate(); timer = nil; reset() }

    var count: Int { live.count }

    func set(_ comments: [API.Comment], revision r: Int) {
        guard r != revision || comments.count != all.count && merged != comments.count else { return }
        revision = r; merged = comments.count
        listGeneration += 1
        let mine = listGeneration
        queue.async {
            let list = Self.merge(comments), tops = list.filter { $0.m == 5 }.map(\.t)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.listGeneration == mine else { return }
                self.all = list; self.tops = tops
                self.reset()
            }
        }
    }
    private var merged = -1
    private var listGeneration = 0
    /// When comments stand at the top: their lanes are kept free for them.
    private var tops: [Double] = []

    private func reserved(from a: Double, to b: Double) -> Int {
        guard !style.hideTop, !tops.isEmpty else { return 0 }
        func at(_ t: Double) -> Int { var lo = 0, hi = tops.count; while lo < hi { let m = (lo + hi) / 2; if tops[m] < t { lo = m + 1 } else { hi = m } }; return lo }
        return min(at(b) - at(a), lanes.count > 5 ? 2 : lanes.count > 2 ? 1 : 0)
    }

    func set(_ s: API.DanmakuStyle, density d: Int) {
        var a = s, b = style
        a.opacity = 0; b.opacity = 0
        guard a != b || d != density || measured == .zero else { style = s; return }
        style = s; density = d
        words = s.words.map { $0.lowercased() }
        measure()
        reset()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != measured, bounds.width > 40, bounds.height > 40 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stage.frame = bounds
        CATransaction.commit()
        measured = bounds.size
        measure()
        reset()
    }

    /// The same words within a few seconds become one comment with its count.
    private nonisolated static func merge(_ list: [API.Comment]) -> [API.Comment] {
        var out: [API.Comment] = [], seen: [String: (index: Int, time: Double, count: Int)] = [:]
        out.reserveCapacity(list.count)
        for c in list {
            let text = c.s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let s = seen[text], c.t - s.time < 8 {
                seen[text] = (s.index, s.time, s.count + 1)
                out[s.index].s = text + "  ×\(s.count + 1)"
            } else {
                seen[text] = (out.count, c.t, 1)
                var n = c; n.s = text.count > 60 ? String(text.prefix(60)) + "…" : text
                out.append(n)
            }
        }
        return out
    }

    private func measure() {
        let h = max(bounds.height, 1), k = CGFloat(style.size == 0 ? 100 : style.size) / 100
        font = .systemFont(ofSize: (max(14, min(40, h * 0.043)) * k).rounded(), weight: .semibold)
        laneHeight = (font.pointSize * 1.4).rounded()
        // The lowest part stays for the subtitles.
        let n = max(1, Int(h * min(0.84, CGFloat(style.area == 0 ? 50 : style.area) / 100) / laneHeight))
        lanes = Array(repeating: Lane(), count: n)
        top = Array(repeating: -.infinity, count: n)
        bottom = Array(repeating: -.infinity, count: max(1, n / 2))
    }

    private func reset() {
        generation += 1
        for l in live { l.layer.removeFromSuperlayer() }
        live = []
        for i in lanes.indices { lanes[i] = Lane() }
        for i in top.indices { top[i] = -.infinity }
        for i in bottom.indices { bottom[i] = -.infinity }
        last = -1
    }

    private var crossing: Double { Self.cross / (Double(style.speed == 0 ? 100 : style.speed) / 100) }

    /// The film's time as the comments see it now.
    private var stageTime: Double { stage.convertTime(CACurrentMediaTime(), from: nil) - Self.base }

    private func anchor(at now: Double, pace p: Double) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stage.speed = 1; stage.timeOffset = 0; stage.beginTime = 0
        let t = layer.convertTime(CACurrentMediaTime(), from: nil)
        stage.speed = Float(p)
        stage.timeOffset = now + Self.base
        stage.beginTime = p == 0 ? 0 : t
        CATransaction.commit()
        pace = p
    }

    private func tick() {
        guard measured != .zero, !all.isEmpty else { return }
        let now = engine.currentPosition - offset
        let runs = engine.state == .playing
        let p = runs ? engine.rate : 0
        if last < 0 || now < last - 0.4 || now > last + 2 + engine.rate {
            reset()
            // Those already on their way are where they would be by now.
            upcoming = index(at: now - crossing)
            anchor(at: now, pace: p)
        } else if p != pace || abs(stageTime - now) > (runs ? 0.2 : 0.05) { anchor(at: now, pace: p) }
        last = now
        live.removeAll { l in
            guard l.end < now else { return false }
            l.layer.removeFromSuperlayer()
            return true
        }
        let until = now + Self.ahead * max(1, engine.rate)
        while upcoming < all.count, all[upcoming].t <= until { put(all[upcoming], now); upcoming += 1 }
    }

    private func index(at t: Double) -> Int {
        var lo = 0, hi = all.count
        while lo < hi { let m = (lo + hi) / 2; if all[m].t < t { lo = m + 1 } else { hi = m } }
        return lo
    }

    private func put(_ c: API.Comment, _ now: Double) {
        if c.m == 1 ? style.hideScroll : c.m == 5 ? style.hideTop : style.hideBottom { return }
        // The same ones each time they come by.
        if density < 100 {
            var h: UInt64 = 1469598103934665603
            for b in c.s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            if Int((h ^ UInt64(max(0, c.t * 10))) % 100) >= density { return }
        }
        if !words.isEmpty { let low = c.s.lowercased(); if words.contains(where: low.contains) { return } }
        let w = bounds.width, stands = c.m != 1
        var y: CGFloat, width: CGFloat = 0, length = Self.stay
        if stands {
            guard c.t + Self.stay > now else { return }
            let up = c.m == 5
            guard let i = up ? top.indices.prefix(lanes.count > 5 ? 2 : 1).first(where: { top[$0] <= c.t }) : bottom.indices.first(where: { bottom[$0] <= c.t }) else { return }
            if up { top[i] = c.t + Self.stay; y = CGFloat(i) * laneHeight } else {
                bottom[i] = c.t + Self.stay
                y = bounds.height * 0.88 - CGFloat(i + 1) * laneHeight
            }
        } else {
            width = ceil((c.s as NSString).size(withAttributes: [.font: font]).width)
            length = crossing
            let v = (w + width) / length, gap = font.pointSize * 1.6
            func fits(_ l: Lane) -> Bool {
                guard l.start > -.infinity else { return true }
                let lv = (w + l.width) / length
                // The one before is wholly in, and gone before this one gets there.
                return c.t >= l.start + (l.width + gap) / lv && c.t + w / v >= l.start + length
            }
            guard let i = lanes.indices.dropFirst(reserved(from: c.t - Self.stay, to: c.t + length)).first(where: { fits(lanes[$0]) }) else { return }
            lanes[i] = Lane(start: c.t, width: width)
            y = CGFloat(i) * laneHeight
            if c.t + length < now { return }
        }
        let l = CALayer()
        l.contentsScale = window?.screen.scale ?? 3
        let end = c.t + length, a: CABasicAnimation
        if stands {
            l.opacity = 0
            a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 1; a.toValue = 1
        } else {
            l.position.x = -10_000
            a = CABasicAnimation(keyPath: "position.x"); a.fromValue = w + width / 2; a.toValue = -width / 2
        }
        a.beginTime = Self.base + c.t; a.duration = length
        a.timingFunction = CAMediaTimingFunction(name: .linear)
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        live.append((l, end))
        let mine = generation, scale = l.contentsScale, size = font.pointSize, laneHeight = laneHeight
        queue.async {
            var look = SubtitleLook()
            look.size = size; look.bold = true
            look.color = RGB(r: Double(c.c >> 16 & 255), g: Double(c.c >> 8 & 255), b: Double(c.c & 255))
            look.outline = max(0.8, size * 0.055)
            // Dark letters get a light edge.
            if look.color.luminance < 0.05 { look.outlineColor = .white }
            guard let d = SubtitleDrawing.draw([.init(text: c.s, look: look)], width: 6000, pixels: scale) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == mine else { return }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                l.contents = d.image
                l.bounds = CGRect(origin: .zero, size: d.size)
                l.position = CGPoint(x: stands ? w / 2 : -10_000, y: y + laneHeight / 2)
                self.stage.addSublayer(l)
                l.add(a, forKey: "go")
                CATransaction.commit()
            }
        }
    }
}
