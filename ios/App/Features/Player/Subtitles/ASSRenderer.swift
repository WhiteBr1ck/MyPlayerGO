import PlayerEngine
import UIKit

/// Draws ASS scripts. `BasicASSRenderer` knows the styles, places and
/// colours, for when libass can't start. Used from one queue at a time,
/// never the main one.
nonisolated protocol ASSRenderer: AnyObject, Sendable {
    /// A script: `[Script Info]` and `[V4+ Styles]`, the fonts of its file.
    func open(header: String?, fonts: [AttachedFont])
    /// The film's own size in pixels, before the first `render`.
    func setVideo(_ size: CGSize)
    /// The part of the picture that is seen; nil: all of it. Spoken lines are
    /// fitted into it, then `lineScale` times as large.
    func setArea(_ area: CGRect?, lineScale: CGFloat)
    /// What belongs on a picture of `size` points at `time`, with `pixels` to
    /// a point. Nil: as at the last call.
    func render(_ cues: [SubtitleCue], at time: Double, size: CGSize, pixels: CGFloat, scale: CGFloat) -> [SubtitleSprite]?
    /// Has to be asked for every frame (movement, karaoke). Otherwise only
    /// when the lines change.
    var isAnimated: Bool { get }
}

nonisolated extension ASSRenderer {
    func setArea(_ area: CGRect?, lineScale: CGFloat) {}
}

nonisolated extension SubtitleCue {
    /// Tells its drawing apart from another one's, the same id or not. A
    /// script's event has its times in it; words look the same at any time.
    var mark: Int {
        var h = Hasher()
        h.combine(id)
        switch content {
        case .text(let t):
            h.combine(t.alignment); h.combine(t.anchor?.x); h.combine(t.anchor?.y)
            for r in t.runs {
                h.combine(r.text); h.combine(r.isBold); h.combine(r.isItalic); h.combine(r.isUnderlined); h.combine(r.isStruckThrough)
                if let c = r.color { h.combine(c.red); h.combine(c.green); h.combine(c.blue) }
            }
        case .ass(let e): h.combine(e.raw); h.combine(start); h.combine(end)
        case .picture(let p): h.combine(ObjectIdentifier(p.image))
        }
        return h.finalize()
    }
}

nonisolated extension ASSEvent {
    /// Has a place of its own, or is a drawing.
    var isSign: Bool { ["\\pos", "\\move", "\\org", "\\p1", "\\p2", "\\p4", "\\clip", "\\iclip"].contains { raw.contains($0) } }
}

/// Styles, `\an \pos \move \c \3c \4c \b \i \u \s \fn \fs \bord \shad \r`,
/// line breaks. No movement, no drawings, no karaoke.
nonisolated final class BasicASSRenderer: ASSRenderer, @unchecked Sendable {
    private struct Style {
        var font = "", size = 18.0
        var color = RGB.white, outlineColor = RGB.black, backColor = RGB.black
        var alpha = 1.0, backAlpha = 1.0
        var bold = false, italic = false, underline = false, strike = false
        var scaleX = 1.0, scaleY = 1.0, spacing = 0.0
        var isBox = false, outline = 2.0, shadow = 2.0
        var alignment = 2
        var left = 10.0, right = 10.0, vertical = 10.0
    }

    private var styles: [String: Style] = [:]
    private var canvas = CGSize(width: 384, height: 288)
    /// Outlines are in the script's points, not the video's.
    private var scalesBorder = false
    private var last: Key?
    private struct Key: Equatable { var marks: [Int], size: CGSize, scale: CGFloat }

    let isAnimated = false
    func setVideo(_ size: CGSize) {}

    func open(header: String?, fonts: [AttachedFont]) {
        styles = [:]; last = nil
        canvas = CGSize(width: 384, height: 288)
        for f in fonts { Self.register(f) }
        var format: [String] = [], w: CGFloat?, h: CGFloat?
        for raw in (header ?? "").split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased(), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch name {
            case "playresx": w = Double(value).map { CGFloat($0) }
            case "playresy": h = Double(value).map { CGFloat($0) }
            case "scaledborderandshadow": scalesBorder = value.lowercased() == "yes"
            case "format": format = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            case "style": let (n, s) = style(value, format); styles[n] = s
            default: break
            }
        }
        if let h, h > 0 { canvas = CGSize(width: w ?? h * 4 / 3, height: h) } else if let w, w > 0 { canvas = CGSize(width: w, height: w * 3 / 4) }
    }

    private static func register(_ f: AttachedFont) {
        guard let p = CGDataProvider(data: f.data as CFData), let font = CGFont(p) else { return }
        CTFontManagerRegisterGraphicsFont(font, nil)
    }

    private func style(_ line: String, _ format: [String]) -> (String, Style) {
        let fields = line.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        func field(_ n: String) -> String? { format.firstIndex(of: n).flatMap { fields.indices.contains($0) ? fields[$0] : nil } }
        func number(_ n: String, _ d: Double) -> Double { field(n).flatMap(Double.init) ?? d }
        func flag(_ n: String) -> Bool { number(n, 0) != 0 }
        var s = Style()
        s.font = field("fontname") ?? ""
        s.size = number("fontsize", 18)
        if let (c, a) = field("primarycolour").flatMap(Self.color) { s.color = c; s.alpha = a }
        if let (c, _) = field("outlinecolour").flatMap(Self.color) { s.outlineColor = c }
        if let (c, a) = field("backcolour").flatMap(Self.color) { s.backColor = c; s.backAlpha = a }
        s.bold = flag("bold"); s.italic = flag("italic"); s.underline = flag("underline"); s.strike = flag("strikeout")
        s.scaleX = number("scalex", 100) / 100; s.scaleY = number("scaley", 100) / 100
        s.spacing = number("spacing", 0)
        s.isBox = number("borderstyle", 1) == 3
        s.outline = number("outline", 2); s.shadow = number("shadow", 2)
        s.alignment = Int(number("alignment", 2))
        s.left = number("marginl", 10); s.right = number("marginr", 10); s.vertical = number("marginv", 10)
        return (field("name") ?? "Default", s)
    }

    /// "&H00BBGGRR", "&HBBGGRR&": alpha 0 is opaque.
    private static func color(_ s: String) -> (RGB, Double)? {
        let hex = s.uppercased().filter { $0.isHexDigit }
        guard s.contains("&") || s.uppercased().hasPrefix("H"), let v = UInt32(hex.suffix(8), radix: 16) else { return Int64(s).map { n in
            (RGB(r: Double(n & 255), g: Double(n >> 8 & 255), b: Double(n >> 16 & 255)), 1 - Double(n >> 24 & 255) / 255) } }
        return (RGB(r: Double(v & 255), g: Double(v >> 8 & 255), b: Double(v >> 16 & 255)), 1 - Double(v >> 24 & 255) / 255)
    }

    func render(_ cues: [SubtitleCue], at time: Double, size: CGSize, pixels: CGFloat, scale: CGFloat) -> [SubtitleSprite]? {
        let key = Key(marks: cues.map(\.mark), size: size, scale: scale)
        guard key != last else { return nil }
        last = key
        /// Lines without a place of their own stack up, per edge.
        var used: [Int: CGFloat] = [:]
        return cues.compactMap { cue in
            guard case .ass(let e) = cue.content else { return nil }
            return draw(e, size: size, pixels: pixels, scale: scale, used: &used)
        }
    }

    private func draw(_ e: ASSEvent, size: CGSize, pixels: CGFloat, scale: CGFloat, used: inout [Int: CGFloat]) -> SubtitleSprite? {
        let f = e.raw.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
        guard f.count == 9 else { return nil }
        let name = f[2].trimmingCharacters(in: CharacterSet(charactersIn: "* "))
        let base = styles[name] ?? styles["Default"] ?? Style()
        let k = size.height / canvas.height, kx = size.width / canvas.width
        let border = scalesBorder ? k : k
        var s = base, align = base.alignment, pos: CGPoint?
        var pieces: [SubtitleDrawing.Piece] = [], text = "", isDrawing = false

        func look() -> SubtitleLook {
            var l = SubtitleLook()
            // The size is the height of the line, not of the letters.
            l.family = s.font; l.size = s.size * k * scale * 0.8
            l.bold = s.bold; l.italic = s.italic; l.underline = s.underline; l.strike = s.strike
            l.color = s.color; l.opacity = s.alpha
            l.outline = s.isBox ? 0 : s.outline * border * scale; l.outlineColor = s.outlineColor
            l.shadow = s.isBox ? 0 : s.shadow * border * scale; l.isShadowSoft = false
            l.shadowColor = s.backColor; l.shadowOpacity = s.backAlpha
            l.box = s.isBox ? max(0.01, s.backAlpha) : 0
            l.kern = s.spacing * k * scale
            l.stretch = CGSize(width: s.scaleX, height: s.scaleY)
            l.scale = k * scale
            return l
        }
        func flush() { if !text.isEmpty { pieces.append(.init(text: text, look: look())); text = "" } }

        var rest = Substring(f[8])
        while let c = rest.first {
            if c == "{", let end = rest.firstIndex(of: "}") {
                flush()
                for tag in rest[rest.index(after: rest.startIndex)..<end].split(separator: "\\").map({ String($0).trimmingCharacters(in: .whitespaces) }) {
                    apply(tag, &s, base, &align, &pos, &isDrawing)
                }
                rest = rest[rest.index(after: end)...]
            } else if c == "\\", let n = rest.dropFirst().first, "NnH h".contains(n), n != " " {
                if !isDrawing { text += n == "h" || n == "H" ? "\u{a0}" : "\n" }
                rest = rest.dropFirst(2)
            } else {
                if !isDrawing { text.append(c) }
                rest = rest.dropFirst()
            }
        }
        flush()
        func margin(_ i: Int, _ d: Double) -> CGFloat { let v = Double(f[i]) ?? 0; return CGFloat(v == 0 ? d : v) }
        let left = margin(4, base.left) * kx, right = margin(5, base.right) * kx, vertical = margin(6, base.vertical) * k
        let column = (align - 1) % 3, row = (align - 1) / 3
        guard let d = SubtitleDrawing.draw(pieces, width: size.width - left - right, align: column == 0 ? .leading : column == 1 ? .centre : .trailing, pixels: pixels) else { return nil }
        let inner = CGSize(width: d.size.width - d.inset * 2, height: d.size.height - d.inset * 2)
        var at: CGPoint
        if let p = pos {
            at = CGPoint(x: p.x * kx - inner.width * CGFloat(column) / 2, y: p.y * k - inner.height * CGFloat(2 - row) / 2)
        } else {
            let x = column == 0 ? left : column == 2 ? size.width - right - inner.width : (left + size.width - right - inner.width) / 2
            let before = used[row] ?? 0
            let y = row == 0 ? size.height - vertical - inner.height - before : row == 2 ? vertical + before : (size.height - inner.height) / 2 + before
            used[row] = before + inner.height
            at = CGPoint(x: x, y: y)
        }
        at.x -= d.inset; at.y -= d.inset
        return SubtitleSprite(image: d.image, frame: CGRect(origin: at, size: d.size), isSign: pos != nil)
    }

    private func apply(_ tag: String, _ s: inout Style, _ base: Style, _ align: inout Int, _ pos: inout CGPoint?, _ isDrawing: inout Bool) {
        func rest(_ n: String) -> String? { tag.hasPrefix(n) ? String(tag.dropFirst(n.count)) : nil }
        func numbers(_ v: String) -> [Double] { v.trimmingCharacters(in: CharacterSet(charactersIn: "()")).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) } }
        // The longer names first: \bord before \b.
        if let v = rest("pos"), case let n = numbers(v), n.count >= 2 { pos = CGPoint(x: n[0], y: n[1]) }
        else if let v = rest("move"), case let n = numbers(v), n.count >= 4 { pos = CGPoint(x: n[2], y: n[3]) }
        else if let v = rest("an"), let n = Int(v), 1...9 ~= n { align = n }
        else if let v = rest("bord") { s.outline = Double(v) ?? base.outline }
        else if let v = rest("shad") { s.shadow = Double(v) ?? base.shadow }
        else if let v = rest("blur") ?? rest("be") { _ = v }
        else if let v = rest("fscx") { s.scaleX = (Double(v) ?? base.scaleX * 100) / 100 }
        else if let v = rest("fscy") { s.scaleY = (Double(v) ?? base.scaleY * 100) / 100 }
        else if let v = rest("fsp") { s.spacing = Double(v) ?? base.spacing }
        else if let v = rest("fs") { s.size = Double(v).map { v.hasPrefix("+") || v.hasPrefix("-") ? s.size * (1 + $0 / 10) : $0 } ?? base.size }
        else if let v = rest("fn") { s.font = v.isEmpty ? base.font : v }
        else if rest("fad") != nil || rest("fr") != nil || rest("clip") != nil || rest("iclip") != nil || rest("org") != nil || rest("pbo") != nil { return }
        else if let v = rest("1c") ?? rest("c"), let (c, _) = Self.color(v) { s.color = c }
        else if let v = rest("3c"), let (c, _) = Self.color(v) { s.outlineColor = c }
        else if let v = rest("4c"), let (c, _) = Self.color(v) { s.backColor = c }
        else if let v = rest("alpha") ?? rest("1a"), let n = UInt8(v.filter(\.isHexDigit), radix: 16) { s.alpha = 1 - Double(n) / 255 }
        else if let v = rest("b"), let n = Int(v) { s.bold = n == 1 || n >= 600 }
        else if let v = rest("i"), let n = Int(v) { s.italic = n != 0 }
        else if let v = rest("u"), let n = Int(v) { s.underline = n != 0 }
        else if let v = rest("s"), let n = Int(v) { s.strike = n != 0 }
        else if let v = rest("r") { s = styles[v] ?? base }
        else if let v = rest("p"), let n = Int(v) { isDrawing = n > 0 }
    }
}
