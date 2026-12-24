import PlayerEngine
import SwiftUI
import UIKit

/// The subtitles over the picture, both of them. In Picture in Picture the
/// engine draws them itself.
struct SubtitleLayer: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(AppModel.self) private var model

    var body: some View {
        let e = ui.engine
        let video = e.details?.video?.displaySize ?? CGSize(width: 16, height: 9), fills = e.aspect == .fill, isTable = metrics.pose == .table
        let input = SubtitleInput(
            style: model.subtitleStyle, picture: PictureFrame.rect(of: video, in: metrics.film(video, fills: fills), fills: fills),
            coded: e.details?.video.map { CGSize(width: $0.width, height: $0.height) } ?? video,
            screen: isTable ? metrics.stage.size : metrics.size, bottomInset: metrics.isLandscape || isTable ? 0 : metrics.insets.bottom, page: metrics.pose == .book ? metrics.stage.width : nil,
            primary: e.selectedSubtitleTrack, secondary: e.selectedSecondarySubtitleTrack,
            header: e.subtitles.assHeader, secondHeader: e.secondarySubtitles.assHeader, fonts: e.attachedFonts.count,
            isHidden: e.pictureInPicture.isActive,
            ceiling: ui.showsControls && !ui.isAdjusting && metrics.pose == .flat ? ui.controlsTop : .infinity, sample: ui.isAdjusting ? L("pl.sample") : nil)
        Surface(ui: ui, input: input).allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Surface: UIViewRepresentable {
        let ui: PlayerUI
        let input: SubtitleInput
        func makeUIView(context: Context) -> SubtitleView { SubtitleView(engine: ui.engine) }
        func updateUIView(_ v: SubtitleView, context: Context) { v.take(input) }
        static func dismantleUIView(_ v: SubtitleView, coordinator: ()) { v.stop() }
    }
}

struct SubtitleInput: Equatable {
    var style: API.SubtitleStyleSettings
    /// Where the film is on the screen, and its size in pixels.
    var picture: CGRect
    var coded: CGSize
    var screen: CGSize
    var bottomInset: CGFloat
    /// The first half of a phone held like a book ends here: the lines stand in
    /// it, not in the fold. Signs keep their place in the picture.
    var page: CGFloat?
    var primary: Int?
    var secondary: Int?
    var header: String?
    var secondHeader: String?
    var fonts: Int
    var isHidden: Bool
    /// What lies low keeps above this.
    var ceiling: CGFloat
    /// Shown while its size or place is changed and nobody speaks.
    var sample: String?

    /// Whether lines drawn before still hold.
    func looksLike(_ o: SubtitleInput) -> Bool {
        var a = self; a.ceiling = o.ceiling; a.isHidden = o.isHidden
        return a == o
    }
}

/// Asks the engine for the time at every frame, draws the lines on a queue
/// of its own (the next one ahead of its time) and shows them as layers.
final class SubtitleView: UIView {
    private let engine: any PlaybackEngine
    private var input: SubtitleInput?
    private var link: CADisplayLink?
    private let queue = DispatchQueue(label: "player.subtitles", qos: .userInteractive)
    /// Lines that lie low move up with the controls, the others stay.
    private let low = CALayer(), high = CALayer()
    /// Changes when everything has to be drawn again.
    private var epoch = 0
    /// Marks of the lines, not their ids: a file read again (a translation that
    /// grows) has other words under the same ones.
    private var shown: [Int] = []
    private var cache: [Key: Drawn] = [:]
    private var running: Set<Key> = []
    private var lift: CGFloat = 0
    private var lowest: CGFloat = 0
    private let scripts: [any ASSRenderer] = [LibassRenderer() ?? BasicASSRenderer(), LibassRenderer() ?? BasicASSRenderer()]
    private var scriptSprites: [[SubtitleSprite]] = [[], []]
    private var scriptMarks: [[Int]] = [[], []]
    /// One frame at a time: what comes while it is drawn is left out.
    private var isRendering = [false, false]
    private var asksAgain = false
    private var moves = [false, false]
    private var renderedAt = [-1.0, -1.0]
    /// The top of the script's spoken lines: the second subtitle stays above.
    private var scriptTop: CGFloat = .infinity

    private struct Key: Hashable { var slot: Int, id: Int, mark: Int, epoch: Int; init(_ c: SubtitleCue, _ slot: Int, _ epoch: Int) { self.slot = slot; id = c.id; mark = c.mark; self.epoch = epoch } }
    private struct Drawn { var image: CGImage?; var size: CGSize; var inset: CGFloat; var alignment: Int?; var anchor: CGPoint?; var frame: CGRect? }

    init(engine: any PlaybackEngine) {
        self.engine = engine
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for l in [high, low] { l.actions = ["sublayers": NSNull(), "transform": NSNull()]; layer.addSublayer(l) }
        let link = CADisplayLink(target: Proxy(self), selector: #selector(Proxy.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 60)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The link holds its target; this one doesn't hold the view.
    private final class Proxy: NSObject {
        weak var view: SubtitleView?
        init(_ v: SubtitleView) { view = v }
        @objc func tick(_ link: CADisplayLink) { view?.tick() }
    }

    func stop() { link?.invalidate(); link = nil }

    func take(_ new: SubtitleInput) {
        guard new != input else { return }
        let old = input
        input = new
        if old == nil || !old!.looksLike(new) {
            epoch += 1
            cache = cache.filter { $0.key.epoch >= epoch - 1 }
            shown = [-1]
            if old?.header != new.header || old?.secondHeader != new.secondHeader || old?.fonts != new.fonts || old?.primary != new.primary || old?.secondary != new.secondary {
                let fonts = engine.attachedFonts, s = scripts
                // Only here: otherwise they are always what the renderer drew last.
                scriptSprites = [[], []]; moves = [false, false]
                queue.async { s[0].open(header: new.header, fonts: fonts); s[1].open(header: new.secondHeader, fonts: fonts) }
            }
            scriptMarks = [[-1], [-1]]; renderedAt = [-1, -1]; scriptTop = .infinity
        }
        layer.isHidden = new.isHidden
        link?.isPaused = new.primary == nil && new.secondary == nil || new.isHidden
        tick()
        raise(animated: old != nil && old!.looksLike(new))
    }

    // MARK: Which lines

    private static func cues(_ all: [SubtitleCue], at t: Double) -> (now: [SubtitleCue], next: SubtitleCue?) {
        var lo = 0, hi = all.count
        while lo < hi { let m = (lo + hi) / 2; if all[m].start <= t { lo = m + 1 } else { hi = m } }
        return (all[..<lo].suffix(60).filter { $0.end > t }, lo < all.count ? all[lo] : nil)
    }

    private func tick() {
        guard let input, !input.isHidden, bounds.width > 0 || input.screen.width > 0 else { return }
        let t = engine.subtitleTime
        var keys: [Int] = [], sets: [[SubtitleCue]] = [[], []]
        for (slot, feed, track) in [(0, engine.subtitles, input.primary), (1, engine.secondarySubtitles, input.secondary)] {
            guard track != nil else { continue }
            var (now, next) = Self.cues(feed.cues, at: t)
            if now.isEmpty, slot == 0, let sample = input.sample {
                now = [SubtitleCue(id: -7, start: t, end: t + 1, content: .text(PlayerEngine.SubtitleText(runs: [SubtitleRun(sample)])))]
            }
            now.removeAll { Self.isLeftOut($0, slot) }
            sets[slot] = now
            for c in now { keys.append(c.mark &+ slot); prepare(c, slot, input) }
            if let next, next.start - t < 3 { prepare(next, slot, input) }
        }
        guard keys != shown else {
            // Only what moves is drawn again.
            if asksAgain || moves.contains(true) { script(sets, input) }
            return
        }
        // Only once all of them are drawn: lines that belong together come together.
        for (slot, cues) in sets.enumerated() {
            for c in cues where !isScript(c, slot, input) { if cache[Key(c, slot, epoch)] == nil { return } }
        }
        shown = keys
        lay(sets, input)
    }

    private func isScript(_ c: SubtitleCue, _ slot: Int, _ i: SubtitleInput) -> Bool {
        // The second one is only words: two scripts would lie on each other.
        guard slot == 0, case .ass(let e) = c.content else { return false }
        // 套用我的样式: only signs with a place of their own stay the script's.
        return i.style.assOverrideScope != "force-all" || e.isSign
    }

    /// The signs of the second subtitle: the first one has them already.
    private static func isLeftOut(_ c: SubtitleCue, _ slot: Int) -> Bool {
        guard slot == 1, case .ass(let e) = c.content else { return false }
        return e.isSign
    }

    // MARK: Drawing

    /// The height sizes are measured by: the picture's, but as if it were at
    /// least 16:9, so that wide films and upright phones keep readable lines.
    private func reference(_ i: SubtitleInput) -> CGFloat {
        let h = height(i)
        // A phone is small, and held upright it shows the picture smaller still.
        let isPhone = min(i.screen.width, i.screen.height) < 600
        return h * (isPhone ? i.screen.width < i.screen.height ? 1.4 : 1.2 : 1)
    }

    /// Of what is seen: a picture that fills an upright phone is high, but
    /// its lines have no more than the phone's width.
    private func height(_ i: SubtitleInput) -> CGFloat {
        let w = min(i.picture.width, i.screen.width), h = min(i.picture.height, i.screen.height)
        return max(min(h, w * 3 / 4), w * 9 / 16)
    }

    private func prepare(_ c: SubtitleCue, _ slot: Int, _ i: SubtitleInput) {
        let key = Key(c, slot, epoch)
        guard cache[key] == nil, !running.contains(key), !isScript(c, slot, i), !Self.isLeftOut(c, slot) else { return }
        if case .picture(let p) = c.content {
            // As the disc drew it, sized by 字幕大小.
            var r = p.rect(in: i.picture, videoSize: i.coded)
            let k = i.style.globalScale == 0 ? 1 : CGFloat(i.style.globalScale) / 100
            if k != 1 { r = CGRect(x: r.midX - r.width * k / 2, y: r.maxY - r.height * k, width: r.width * k, height: r.height * k) }
            if r.midY > i.picture.midY, !i.style.posDialogueOnly { r.origin.y -= CGFloat(100 - (i.style.verticalPos == 0 ? 100 : i.style.verticalPos)) / 100 * i.picture.height }
            r.origin.y = min(r.origin.y, i.screen.height - r.height - 4)
            if let page = i.page, r.maxX > page - 12, r.midY > i.picture.midY {
                let k = min(1, (page - 32) / r.width)
                r = CGRect(x: page / 2 - r.width * k / 2, y: r.maxY - r.height * k, width: r.width * k, height: r.height * k)
            }
            cache[key] = Drawn(image: p.image, size: r.size, inset: 0, frame: r)
            return
        }
        running.insert(key)
        let look = SubtitleLook(i.style, height: reference(i), shrink: slot == 1 ? 0.84 : 1)
        let width = min(i.picture.width, i.screen.width - 32, (i.page ?? .infinity) - 16) * 0.92, pixels = window?.screen.scale ?? 3
        var pieces: [SubtitleDrawing.Piece] = [], alignment: Int?, anchor: CGPoint?
        switch c.content {
        case .text(let t):
            alignment = t.alignment; anchor = t.anchor
            pieces = t.runs.map { r in
                var l = look
                if let c = r.color { l.color = RGB(r: Double(c.red), g: Double(c.green), b: Double(c.blue)) }
                l.bold = l.bold || r.isBold; l.italic = l.italic || r.isItalic; l.underline = r.isUnderlined; l.strike = r.isStruckThrough
                return .init(text: r.text, look: l)
            }
        case .ass(let e): pieces = [.init(text: e.plain, look: look)]
        case .picture: break
        }
        let edge: SubtitleDrawing.Edge = switch (alignment ?? 2) % 3 { case 1: .leading; case 0: .trailing; default: .centre }
        queue.async { [pieces, alignment, anchor] in
            let d = SubtitleDrawing.draw(pieces, width: width, align: edge, pixels: pixels)
            let done = Drawn(image: d?.image, size: d?.size ?? .zero, inset: d?.inset ?? 0, alignment: alignment, anchor: anchor)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.running.remove(key)
                self.cache[key] = done
                if self.cache.count > 80 { let keep = self.epoch; self.cache = self.cache.filter { $0.key.epoch == keep && abs($0.key.id - key.id) < 40 } }
                self.tick()
            }
        }
    }

    // MARK: Placing

    private func lay(_ sets: [[SubtitleCue]], _ i: SubtitleInput) {
        let ref = reference(i), pos = CGFloat(i.style.verticalPos == 0 ? 100 : i.style.verticalPos)
        // Text may use the black around a wide film, down to 16:9.
        let tall = min(max(i.picture.height, i.picture.width * 9 / 16), i.screen.height)
        let left = max(0, i.picture.minX), right = min(left + min(i.picture.width, i.screen.width), i.page ?? .infinity)
        let area = CGRect(x: left, y: min(max(0, i.picture.midY - tall / 2), i.screen.height - tall), width: right - left, height: tall)
        let margin = ref * 22 / 720
        var sprites: [(CGImage, CGRect, Bool)] = []
        var bottom = min(area.maxY - margin - (100 - pos) / 100 * area.height, i.screen.height - i.bottomInset - 6)
        lowest = bottom
        var top = area.minY + margin
        for (slot, cues) in sets.enumerated() {
            let atTop = slot == 1 && i.style.secondaryPos != "bottom"
            if slot == 1, scriptTop < .infinity { bottom = min(bottom, scriptTop - ref * 0.006) }
            for c in cues where !isScript(c, slot, i) {
                guard let d = cache[Key(c, slot, epoch)], let image = d.image else { continue }
                if let f = d.frame { sprites.append((image, f, f.midY > i.screen.height * 0.6)); lowest = max(lowest, f.midY > i.screen.height * 0.6 ? f.maxY : 0); continue }
                let inner = CGSize(width: d.size.width - d.inset * 2, height: d.size.height - d.inset * 2)
                var o: CGPoint, isLow = false
                let an = d.alignment ?? (atTop ? 8 : 2), column = CGFloat((an - 1) % 3), row = (an - 1) / 3
                if let a = d.anchor {
                    o = CGPoint(x: i.picture.minX + a.x * i.picture.width - inner.width * column / 2, y: i.picture.minY + a.y * i.picture.height - inner.height * CGFloat(2 - row) / 2)
                } else {
                    let x = column == 0 ? area.minX + margin * 2 : column == 2 ? area.maxX - margin * 2 - inner.width : area.midX - inner.width / 2
                    switch row {
                    case 2: o = CGPoint(x: x, y: top); top += inner.height
                    case 1: o = CGPoint(x: x, y: area.midY - inner.height / 2)
                    default: bottom -= inner.height; o = CGPoint(x: x, y: bottom); isLow = true
                    }
                }
                sprites.append((image, CGRect(x: o.x - d.inset, y: o.y - d.inset, width: d.size.width, height: d.size.height), isLow))
            }
            if slot == 0, !cues.isEmpty { bottom -= ref * 0.006 }
        }
        place(sprites, scripts: false)
        script(sets, i)
        raise(animated: true)
    }

    /// Scripts are drawn as a whole, by their renderer.
    private func script(_ sets: [[SubtitleCue]], _ i: SubtitleInput) {
        let t = engine.subtitleTime, pixels = window?.screen.scale ?? 3, scale = i.style.globalScale == 0 ? 1 : CGFloat(i.style.globalScale) / 100, mine = epoch
        asksAgain = false
        for slot in 0...1 {
            let cues = sets[slot].filter { isScript($0, slot, i) }, marks = cues.map(\.mark)
            let isOther = marks != scriptMarks[slot]
            // Moving lines at half the display's rate, and not while the film stands.
            guard isOther || moves[slot] && abs(t - renderedAt[slot]) > 1 / 31 else { continue }
            if isRendering[slot] { asksAgain = asksAgain || isOther; continue }
            scriptMarks[slot] = marks
            renderedAt[slot] = t
            // An empty moment is drawn as well: the renderer has to know that
            // its lines are gone, or it finds them unchanged when they return.
            let r = scripts[slot], size = i.picture.size, video = i.coded
            let seen = i.picture.intersection(CGRect(x: 0, y: 0, width: min(i.screen.width, i.page ?? .infinity), height: i.screen.height - i.bottomInset)), isCut = seen.width < size.width - 1 || seen.height < size.height - 1
            let area = isCut ? seen.offsetBy(dx: -i.picture.minX, dy: -i.picture.minY) : nil
            // The renderer fits the script into what is seen. From there to our
            // size, but a line that fits the film has to fit here: Chinese
            // without spaces isn't wrapped.
            let fitted = max(1, min(seen.height, seen.width * size.height / max(1, size.width)))
            let lineScale = isCut ? min(height(i) / fitted, seen.width / (fitted * size.width / max(1, size.height)) * (i.page == nil ? 1 : 1.5)) : 1
            isRendering[slot] = true
            queue.async {
                r.setVideo(video)
                r.setArea(area, lineScale: lineScale)
                let new = r.render(cues, at: t, size: size, pixels: pixels, scale: scale), isMoving = r.isAnimated
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.isRendering[slot] = false
                    // Another size or track since, or other lines: those are asked for next.
                    guard self.epoch == mine, let i = self.input, self.scriptMarks[slot] == marks else { self.asksAgain = true; self.scriptMarks[slot] = [-1]; return }
                    self.moves[slot] = isMoving
                    guard new != nil || isOther else { return }
                    if let new { self.scriptSprites[slot] = new }
                    self.showScripts(i)
                    self.raise(animated: true)
                }
            }
        }
    }

    private func showScripts(_ i: SubtitleInput) {
        var all: [(CGImage, CGRect, Bool)] = [], top = CGFloat.infinity
        for s in scriptSprites.joined() {
            let f = s.frame.offsetBy(dx: i.picture.minX, dy: i.picture.minY), isLow = !s.isSign && f.midY > i.picture.minY + i.picture.height * 0.55
            if isLow { lowest = max(lowest, f.maxY); top = min(top, f.minY) }
            all.append((s.image, f, isLow))
        }
        place(all, scripts: true)
        // The second subtitle finds its new place.
        if abs(top - scriptTop) > 1 || top.isInfinite != scriptTop.isInfinite { scriptTop = top; if i.secondary != nil { shown = [-1] } }
    }

    private func place(_ sprites: [(CGImage, CGRect, Bool)], scripts: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let name = scripts ? "script" : "line", px = window?.screen.scale ?? 3
        for (parent, isLow) in [(high, false), (low, true)] {
            let new = sprites.filter { $0.2 == isLow }
            var old = parent.sublayers?.filter { $0.name == name } ?? []
            while old.count > new.count { old.removeLast().removeFromSuperlayer() }
            for (n, (image, frame, _)) in new.enumerated() {
                let l: CALayer
                if n < old.count { l = old[n] } else {
                    l = CALayer(); l.name = name; l.contentsScale = px; l.contentsGravity = .resize
                    parent.addSublayer(l)
                }
                l.contents = image
                // On whole pixels: soft edges otherwise.
                l.frame = CGRect(x: (frame.minX * px).rounded() / px, y: (frame.minY * px).rounded() / px, width: frame.width, height: frame.height)
            }
        }
        CATransaction.commit()
    }

    /// Above the controls while they show.
    private func raise(animated: Bool) {
        guard let input else { return }
        let new = max(0, lowest - (input.ceiling - 10))
        guard abs(new - lift) > 0.5 else { return }
        let from = low.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat ?? -lift
        lift = new
        CATransaction.begin(); CATransaction.setDisableActions(true)
        low.transform = CATransform3DMakeTranslation(0, -new, 0)
        if animated, !Motion.isReduced {
            let a = CASpringAnimation(perceptualDuration: 0.36, bounce: 0)
            a.keyPath = "transform.translation.y"
            a.fromValue = from; a.toValue = -new
            a.duration = a.settlingDuration
            low.add(a, forKey: "lift")
        }
        CATransaction.commit()
    }
}
