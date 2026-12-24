import CoreText
import PlayerEngine
import UIKit

/// A finished picture of a line, and where it goes in the player.
nonisolated struct SubtitleSprite: @unchecked Sendable {
    var image: CGImage
    var frame: CGRect
    /// A sign with a place of its own: it doesn't make way for the controls.
    var isSign = false
}

/// The look of a line in points of the screen. Sizes are mpv's, for a
/// picture 720 high (as `SubtitleText` of the kit).
nonisolated struct SubtitleLook: Hashable, Sendable {
    var family = ""
    var size: CGFloat = 38
    var bold = false, italic = false, underline = false, strike = false
    var color = RGB(r: 190, g: 190, b: 190)
    var opacity: CGFloat = 1
    var outline: CGFloat = 0
    var outlineColor = RGB.black
    /// How far the shadow falls, 0 none; soft like the kit's, or hard like ASS.
    var shadow: CGFloat = 0
    var isShadowSoft = true
    var shadowColor = RGB.black
    var shadowOpacity: CGFloat = 0.75
    /// Of the box behind it; 0 none.
    var box: CGFloat = 0
    var kern: CGFloat = 0
    var stretch = CGSize(width: 1, height: 1)
    var scale: CGFloat = 1

    init() {}

    init(_ s: API.SubtitleStyleSettings, height: CGFloat, shrink: CGFloat = 1) {
        let k = height / 720 * shrink
        scale = k
        family = s.fontFamily
        size = CGFloat(max(1, s.fontSize)) * CGFloat(s.globalScale == 0 ? 100 : s.globalScale) / 100 * k * 0.82
        bold = s.bold; italic = s.italic
        color = RGB(hex: s.textColor) ?? color
        outline = s.outline && !s.background ? CGFloat(s.outlineWidth) * k : 0
        outlineColor = RGB(hex: s.outlineColor) ?? .black
        shadow = s.shadow && !s.background ? CGFloat(s.shadowOffset) * k * 1.4 : 0
        box = s.background ? CGFloat(s.backgroundOpacity == 0 ? 60 : s.backgroundOpacity) / 100 : 0
        kern = CGFloat(s.letterSpacing) * k
        stretch = CGSize(width: s.scaleX == 0 ? 1 : CGFloat(s.scaleX) / 100, height: s.scaleY == 0 ? 1 : CGFloat(s.scaleY) / 100)
        // Not brighter than wanted over an HDR picture.
        if s.sdrPeak, s.sdrPeakLevel > 0 { color = color.mixed(.black, 1 - Double(s.sdrPeakLevel) / 100) }
    }

    func font() -> UIFont {
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        let own = family.isEmpty ? nil : UIFont(name: family, size: size)?.fontDescriptor ?? (UIFont.fontNames(forFamilyName: family).isEmpty ? nil : UIFontDescriptor(fontAttributes: [.family: family]))
        let base = own ?? UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular).fontDescriptor
        var d = base
        if own != nil || italic { d = base.withSymbolicTraits(traits) ?? base }
        // Chinese has no italic of its own: it leans.
        if italic, !d.symbolicTraits.contains(.traitItalic) { d = d.withMatrix(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)) }
        return UIFont(descriptor: d, size: size)
    }
}

/// Draws lines of text with Core Text: the outline is a stroke behind the
/// letters, so it stays sharp at any size.
nonisolated enum SubtitleDrawing {
    struct Piece { var text: String; var look: SubtitleLook }
    enum Edge { case leading, centre, trailing }

    /// The picture and its size in points, the outline's room counted in
    /// (`inset` on every side).
    static func draw(_ pieces: [Piece], width: CGFloat, align: Edge = .centre, pixels: CGFloat) -> (image: CGImage, size: CGSize, inset: CGFloat)? {
        guard let first = pieces.first?.look, pieces.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        let text = NSMutableAttributedString()
        for p in pieces {
            text.append(NSAttributedString(string: p.text, attributes: [
                .font: p.look.font(), .kern: p.look.kern,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                key: Box(p.look),
            ]))
        }
        // The spacing of the largest font for all lines.
        let setter = CTTypesetterCreateWithAttributedString(text)
        let limit = max(40, width / first.stretch.width)
        var lines = wrap(setter, text, limit)
        if lines.count > 1, !text.string.contains("\n") { lines = balanced(setter, text, limit, lines) }

        struct Row { var line: CTLine; var width, ascent, descent: CGFloat }
        let rows = lines.map { l -> Row in
            var a: CGFloat = 0, d: CGFloat = 0, g: CGFloat = 0
            let w = CTLineGetTypographicBounds(l, &a, &d, &g)
            return Row(line: l, width: CGFloat(w) - CGFloat(CTLineGetTrailingWhitespaceWidth(l)), ascent: a, descent: d + g)
        }
        let looks = pieces.map(\.look)
        let edge = looks.map { $0.outline + $0.shadow * 1.8 }.max() ?? 0
        let inset = ceil(first.box > 0 ? 8 * first.scale : edge + 2)
        let inner = CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.ascent + $1.descent })
        let size = CGSize(width: ceil(inner.width * first.stretch.width + inset * 2), height: ceil(inner.height * first.stretch.height + inset * 2))
        let w = Int(size.width * pixels), h = Int(size.height * pixels)
        guard w > 0, h > 0, w < 8192, h < 8192, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.scaleBy(x: pixels, y: pixels)
        c.setLineJoin(.round); c.setLineCap(.round)
        c.setAllowsFontSmoothing(false); c.setShouldAntialias(true)
        if first.box > 0 {
            c.setFillColor(UIColor.black.withAlphaComponent(first.box).cgColor)
            c.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 4 * first.scale, cornerHeight: 4 * first.scale, transform: nil))
            c.fillPath()
        }
        c.translateBy(x: inset, y: inset)
        c.scaleBy(x: first.stretch.width, y: first.stretch.height)

        func each(_ body: (CTRun, SubtitleLook, CGPoint) -> Void) {
            var y = inner.height
            for r in rows {
                y -= r.ascent
                let x: CGFloat = switch align { case .leading: 0; case .centre: (inner.width - r.width) / 2; case .trailing: inner.width - r.width }
                for run in CTLineGetGlyphRuns(r.line) as! [CTRun] {
                    let a = CTRunGetAttributes(run) as NSDictionary
                    guard let look = (a[key.rawValue] as? Box)?.look else { continue }
                    body(run, look, CGPoint(x: x, y: y))
                }
                y -= r.descent
            }
        }
        func rules(_ run: CTRun, _ look: SubtitleLook, _ at: CGPoint) -> [CGRect] {
            guard look.underline || look.strike else { return [] }
            var p = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &p)
            let w = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil)), t = max(1, look.size / 16)
            var all: [CGRect] = []
            if look.underline { all.append(CGRect(x: at.x + p.x, y: at.y - look.size * 0.14, width: w, height: t)) }
            if look.strike { all.append(CGRect(x: at.x + p.x, y: at.y + look.size * 0.27, width: w, height: t)) }
            return all
        }
        func stroke(_ color: ((SubtitleLook) -> CGColor)?) {
            each { run, look, at in
                let line = color?(look) ?? look.outlineColor.color().cgColor
                c.setStrokeColor(line); c.setFillColor(line)
                c.setLineWidth(max(look.outline * 2, 0.01))
                c.setTextDrawingMode(look.outline > 0 ? .fillStroke : .fill)
                c.textMatrix = .identity
                c.textPosition = at
                CTRunDraw(run, c, CFRange(location: 0, length: 0))
                for r in rules(run, look, at) { c.fill(r.insetBy(dx: -look.outline, dy: -look.outline)) }
            }
        }
        if let s = looks.first(where: { $0.shadow > 0 }) {
            c.saveGState()
            // Offsets of a shadow don't follow the context's scale.
            c.setShadow(offset: CGSize(width: s.shadow * pixels, height: -s.shadow * pixels), blur: s.isShadowSoft ? s.shadow * 0.8 * pixels : 0,
                        color: s.shadowColor.color(s.shadowOpacity).cgColor)
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            stroke { $0.outline > 0 ? $0.outlineColor.color().cgColor : $0.color.color().cgColor }
            c.endTransparencyLayer()
            c.restoreGState()
        } else if looks.contains(where: { $0.outline > 0 }) { stroke(nil) }
        each { run, look, at in
            c.setFillColor(look.color.color(look.opacity).cgColor)
            c.setTextDrawingMode(.fill)
            c.textMatrix = .identity
            c.textPosition = at
            CTRunDraw(run, c, CFRange(location: 0, length: 0))
            for r in rules(run, look, at) { c.fill(r) }
        }
        return c.makeImage().map { ($0, size, inset) }
    }

    private static let key = NSAttributedString.Key("mpg.look")
    private final class Box: NSObject { let look: SubtitleLook; init(_ l: SubtitleLook) { look = l } }

    private static func wrap(_ setter: CTTypesetter, _ text: NSAttributedString, _ width: CGFloat) -> [CTLine] {
        var lines: [CTLine] = [], at = 0
        let n = text.length, s = text.string as NSString
        while at < n {
            var count = CTTypesetterSuggestLineBreak(setter, at, Double(width))
            if count <= 0 { count = 1 }
            // The break itself isn't drawn.
            var length = count
            while length > 0, let u = UnicodeScalar(s.character(at: at + length - 1)), CharacterSet.newlines.contains(u) { length -= 1 }
            lines.append(CTTypesetterCreateLine(setter, CFRange(location: at, length: max(0, length))))
            at += count
        }
        return lines
    }

    /// A sentence too long for one line breaks into lines of like length.
    private static func balanced(_ setter: CTTypesetter, _ text: NSAttributedString, _ width: CGFloat, _ lines: [CTLine]) -> [CTLine] {
        var low = width / 2, high = width, best = lines
        for _ in 0..<7 {
            let mid = (low + high) / 2, new = wrap(setter, text, mid)
            if new.count <= lines.count { best = new; high = mid } else { low = mid }
        }
        return best
    }
}
