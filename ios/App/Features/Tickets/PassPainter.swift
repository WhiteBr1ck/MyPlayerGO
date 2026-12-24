import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Everything a pass shows, as text (the desktop's ticketPaint.ts, `passView`).
nonisolated struct PassView: Hashable, Sendable {
    struct Field: Hashable, Sendable { var label: String, value: String, isWide = false }
    var title = "", sub = "", seatLabel = "", seat = "", startLabel = "", endLabel = "", start = "", end = "", startSub = "", endSub = ""
    var fields: [Field] = []
    var rating = 0.0, review = "", code = "", alt = "", stubLabel = "", stubTitle = "", stubDate = "", stubNo = "", color = ""

    init() {}

    @MainActor init(_ t: API.Ticket, color: String? = nil) {
        let c = Tickets.shared.counts(t), no = String(format: "%04d", t.no > 0 ? t.no : Tickets.shared.nextNo), locale = Language.shared.code.locale, cal = Calendar.current
        func hm(_ d: Date) -> String { String(format: "%02d:%02d", cal.component(.hour, from: d), cal.component(.minute, from: d)) }
        func day(_ d: Date) -> String { d.formatted(.dateTime.month().day().weekday().locale(locale)) }
        let e = cal.dateComponents([.year, .month, .day], from: t.ended), date = String(format: "%d.%02d.%02d", e.year ?? 0, e.month ?? 0, e.day ?? 0)
        title = t.title
        sub = t.kind == "episode" ? t.episode : [t.year > 0 ? String(t.year) : "", t.originalTitle].filter { !$0.isEmpty }.joined(separator: "   ")
        seatLabel = L("ticket.seat")
        // The row is the hour it began, the letter its ten minutes: 21:37 is 21D.
        let hour = cal.component(.hour, from: t.started)
        seat = "\(hour == 0 ? 24 : hour)" + ["A", "B", "C", "D", "E", "F"][min(5, cal.component(.minute, from: t.started) / 10)]
        (startLabel, endLabel, start, end) = (L("ticket.start"), L("ticket.end"), hm(t.started), hm(t.ended))
        startSub = day(t.started)
        endSub = t.durationSec > 0 ? Clock.runtime(Int(t.durationSec)) : day(t.ended)
        if !t.venue.isEmpty { fields.append(.init(label: L("ticket.venue"), value: t.venue, isWide: true)) }
        fields.append(.init(label: L("ticket.viewing"), value: L("ticket.viewingValue", ["n": c.viewing])))
        fields.append(.init(label: L("ticket.yearLabel", ["year": String(c.year)]), value: L("ticket.yearValue", ["n": c.inYear])))
        if !t.picture.isEmpty { fields.append(.init(label: L("ticket.picture"), value: t.picture)) }
        if !t.sound.isEmpty { fields.append(.init(label: L("ticket.sound"), value: t.sound)) }
        (rating, review) = (t.rating, t.review.trimmingCharacters(in: .whitespacesAndNewlines))
        code = t.link.isEmpty ? "MyPlayerGO No.\(no) \(t.title)\(t.year > 0 ? " (\(t.year))" : "") \(date)" : t.link
        alt = "MPG \(e.year ?? 0) \(no)"
        (stubLabel, stubDate, stubNo) = (L("ticket.admitOne"), date, "No. " + no)
        stubTitle = t.kind == "episode" ? [t.title, t.episode.split(separator: " ").first.map(String.init) ?? ""].joined(separator: "  ") : t.title
        self.color = color ?? (t.color.isEmpty ? PassPainter.fallback(t.title) : t.color)
    }
}

/// The pictures on a pass.
nonisolated struct PassArt: @unchecked Sendable { var poster: UIImage?, logo: UIImage?, brand: UIImage? }

/// Draws a pass in the anatomy of a boarding pass, exactly as the desktop does:
/// the same film has the same pass on every device.
nonisolated enum PassPainter {
    static let width: CGFloat = 360, stub: CGFloat = 62
    /// What shows of a pass that lies under another; of the one in front.
    static let peek: CGFloat = 106, primary: CGFloat = 220
    private static let pad: CGFloat = 20, radius: CGFloat = 16, notch: CGFloat = 11, hole: CGFloat = 2.4, gap: CGFloat = 10, shift: CGFloat = 34
    private static let posterY: CGFloat = 230, posterSize = CGSize(width: 112, height: 168), row: CGFloat = 45, codeBox: CGFloat = 140, codeHeight: CGFloat = 162

    enum Part: Hashable, Sendable { case top(CGFloat), body, stub, whole(attached: Bool) }

    static func image(_ v: PassView, _ art: PassArt, _ part: Part, scale: CGFloat = 3) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        (f.scale, f.opaque) = (scale, false)
        let l = Layout(v)
        func render(_ s: CGSize, _ draw: @escaping (CGContext) -> Void) -> UIImage { UIGraphicsImageRenderer(size: s, format: f).image { draw($0.cgContext) } }
        switch part {
        case .top(let h): return render(CGSize(width: width, height: min(h, l.end))) { body($0, v, art, l, scale) }
        case .body: return render(CGSize(width: width, height: l.end)) { body($0, v, art, l, scale) }
        case .stub: return render(CGSize(width: width, height: stub)) { tail($0, v) }
        case .whole(let attached):
            // On its own, with a soft shadow and room for it.
            let h = l.end + (attached ? stub : 0), m: CGFloat = 36
            let pass = render(CGSize(width: width, height: h)) { c in
                body(c, v, art, l, scale)
                if attached { c.saveGState(); c.translateBy(x: 0, y: l.end); tail(c, v); c.restoreGState() }
            }
            return render(CGSize(width: width + m * 2, height: h + m * 2)) { c in
                c.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: UIColor.black.withAlphaComponent(0.26).cgColor)
                pass.draw(at: CGPoint(x: m, y: m - 6))
            }
        }
    }

    static func height(_ v: PassView) -> CGFloat { Layout(v).end }

    // MARK: Words

    private static func font(_ w: UIFont.Weight, _ s: CGFloat) -> UIFont { .systemFont(ofSize: s, weight: w) }
    private static func measure(_ s: String, _ f: UIFont, kern: CGFloat = 0) -> CGFloat { (s as NSString).size(withAttributes: [.font: f, .kern: kern]).width }

    private static func put(_ s: String, _ x: CGFloat, _ baseline: CGFloat, _ f: UIFont, _ c: UIColor, _ align: NSTextAlignment = .left, kern: CGFloat = 0) {
        let w = align == .left ? 0 : measure(s, f, kern: kern)
        (s as NSString).draw(at: CGPoint(x: align == .right ? x - w : align == .center ? x - w / 2 : x, y: baseline - f.ascender), withAttributes: [.font: f, .foregroundColor: c, .kern: kern])
    }

    private static func cut(_ s: String, _ f: UIFont, _ w: CGFloat) -> String {
        if measure(s, f) <= w { return s }
        var t = s
        while t.count > 1, measure(t + "…", f) > w { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Smaller until it fits, then cut.
    private static func fit(_ s: String, _ x: CGFloat, _ baseline: CGFloat, _ w: CGFloat, _ weight: UIFont.Weight, _ size: CGFloat, _ least: CGFloat, _ c: UIColor) {
        var n = size
        while n > least, measure(s, font(weight, n)) > w { n -= 0.5 }
        put(cut(s, font(weight, n), w), x, baseline, font(weight, n), c)
    }

    private static func label(_ s: String, _ x: CGFloat, _ baseline: CGFloat, _ ink: Ink, _ align: NSTextAlignment = .left) {
        let latin = !s.unicodeScalars.contains { $0.value > 0x2E7F && $0.value < 0xA000 }
        put(latin ? s.uppercased() : s, x, baseline, font(.semibold, 10.5), ink.label, align, kern: latin ? 1.1 : 0.6)
    }

    private static func lines(_ s: String, _ f: UIFont, _ w: CGFloat, max: Int) -> [String] {
        var out: [String] = [], now = ""
        let words = s.reduce(into: [String]()) { all, c in
            let breaks = c == " " || c.unicodeScalars.first!.value > 0x2E7F
            if breaks || all.isEmpty || all.last!.last == " " || all.last!.unicodeScalars.first!.value > 0x2E7F { all.append(String(c)) } else { all[all.count - 1].append(c) }
        }
        for (n, word) in words.enumerated() {
            if measure(now + word, f) <= w || now.isEmpty { now += now.isEmpty && word == " " ? "" : word; continue }
            out.append(now)
            if out.count == max { out[max - 1] = cut(now + words[n...].joined(), f, w); return out }
            now = word == " " ? "" : word
        }
        if !now.isEmpty { out.append(now) }
        return out
    }

    // MARK: Layout

    private struct Layout {
        var fields: [(field: PassView.Field, x: CGFloat, y: CGFloat, w: CGFloat)] = []
        var rating: CGFloat?, review: [String] = [], reviewY: CGFloat = 0, code: CGFloat = 0, end: CGFloat = 0

        init(_ v: PassView) {
            let x = pad + posterSize.width + 18, column = (width - pad - x) / 2, f = font(.medium, 14)
            var n = 0, half = false
            for i in v.fields {
                if i.isWide || measure(i.value, f) > column - 10 {
                    if half { n += 1; half = false }
                    fields.append((i, x, posterY + CGFloat(n) * row, column * 2)); n += 1
                } else {
                    fields.append((i, half ? x + column : x, posterY + CGFloat(n) * row, column - 8))
                    if half { n += 1 }
                    half.toggle()
                }
            }
            if half { n += 1 }
            var y = max(posterY + posterSize.height, posterY + CGFloat(n) * row - 8) + 22
            if v.rating > 0 { rating = y; y += 16 + (v.review.isEmpty ? 0 : 12) }
            if !v.review.isEmpty { review = lines("“\(v.review)”", font(.regular, 14), width - pad * 2, max: 3) }
            reviewY = y
            y += CGFloat(review.count) * 21
            if v.rating > 0 || !review.isEmpty { y += 20 }
            code = y
            end = (y + codeHeight + 22).rounded()
        }
    }

    private struct Ink {
        var full: UIColor, label: UIColor, faint: UIColor
        let isLight: Bool
        init(_ color: String) {
            isLight = PassPainter.isLight(color)
            let c = isLight ? UIColor.white : UIColor(red: 22 / 255, green: 23 / 255, blue: 26 / 255, alpha: 1)
            (full, label, faint) = (c, c.withAlphaComponent(isLight ? 0.64 : 0.6), c.withAlphaComponent(isLight ? 0.16 : 0.12))
        }
    }

    // MARK: Painting

    private static func body(_ c: CGContext, _ v: PassView, _ art: PassArt, _ l: Layout, _ scale: CGFloat) {
        let ink = Ink(v.color), right = width - pad
        (RGB(hex: v.color) ?? RGB(r: 52, g: 54, b: 58)).color().setFill()
        UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: l.end), byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: radius, height: radius)).fill()

        art.brand?.draw(in: CGRect(x: pad - 2, y: 13, width: 26, height: 26))
        put("MyPlayerGO", pad + 31, 31, font(.semibold, 13.5), ink.full, kern: 0.1)
        let filmWidth = width - pad * 2 - max(36, measure(v.seat, font(.semibold, 20))) - 18
        if let logo = art.logo {
            let bottom = lettering(c, logo, CGRect(x: pad, y: v.sub.isEmpty ? 44 : 45, width: filmWidth, height: v.sub.isEmpty ? 40 : 29), v.color, ink.full, scale)
            if !v.sub.isEmpty { fit(v.sub, pad, min(88, bottom + 14), filmWidth, .medium, 12, 10.5, ink.label) }
        } else {
            fit(v.title, pad, 64, filmWidth, .semibold, 19, 14, ink.full)
            if !v.sub.isEmpty { fit(v.sub, pad, 83, filmWidth, .medium, 12, 10.5, ink.label) }
        }
        label(v.seatLabel, right, 43, ink, .right)
        put(v.seat, right, 65, font(.semibold, 20), ink.full, .right)

        // 开场 → 散场.
        label(v.startLabel, pad, 100 + shift, ink); label(v.endLabel, right, 100 + shift, ink, .right)
        let big = font(.light, 46)
        put(v.start, pad - 2, 146 + shift, big, ink.full, kern: -0.5); put(v.end, right + 1, 146 + shift, big, ink.full, .right, kern: -0.5)
        let y = 129 + shift, a = pad + measure(v.start, big, kern: -0.5) + 14, b = right - measure(v.end, big, kern: -0.5) - 14
        if b - a > 40 {
            let mid = (a + b) / 2
            c.saveGState()
            c.setStrokeColor(ink.label.cgColor); c.setLineWidth(1.2); c.setLineCap(.round); c.setLineDash(phase: 0, lengths: [2, 4])
            c.strokeLineSegments(between: [CGPoint(x: a, y: y), CGPoint(x: mid - 16, y: y), CGPoint(x: mid + 16, y: y), CGPoint(x: b, y: y)])
            c.restoreGState()
            ink.faint.setFill(); c.fillEllipse(in: CGRect(x: mid - 11, y: y - 11, width: 22, height: 22))
            ink.full.setFill(); triangle(CGPoint(x: mid, y: y), 1).fill()
        }
        put(v.startSub, pad, 169 + shift, font(.medium, 12), ink.label); put(v.endSub, right, 169 + shift, font(.medium, 12), ink.label, .right)

        let r = CGRect(origin: CGPoint(x: pad, y: posterY), size: posterSize), frame = UIBezierPath(roundedRect: r, cornerRadius: 9)
        c.saveGState()
        frame.addClip()
        ink.faint.setFill(); c.fill(r)
        if let p = art.poster {
            let k = max(r.width / p.size.width, r.height / p.size.height), s = CGSize(width: p.size.width * k, height: p.size.height * k)
            p.draw(in: CGRect(x: r.midX - s.width / 2, y: r.minY - (s.height - r.height) * 0.3, width: s.width, height: s.height))
        } else { ink.label.setFill(); triangle(CGPoint(x: r.midX, y: r.midY), 2.6).fill() }
        c.restoreGState()
        UIColor(white: ink.isLight ? 1 : 0, alpha: 0.13).setStroke()
        UIBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 8.5).stroke()
        for f in l.fields { label(f.field.label, f.x, f.y + 11, ink); fit(f.field.value, f.x, f.y + 31, f.w, .medium, 14, 11.5, ink.full) }

        if let top = l.rating {
            for i in 0..<5 {
                let at = CGPoint(x: pad + 7.5 + CGFloat(i) * 20, y: top + 7), s = star(at, 7.5), part = min(1, max(0, v.rating - Double(i)))
                ink.faint.setFill(); s.fill()
                guard part > 0 else { continue }
                c.saveGState(); c.clip(to: CGRect(x: at.x - 8, y: at.y - 8, width: 16 * part, height: 16)); ink.full.setFill(); s.fill(); c.restoreGState()
            }
        }
        for (i, s) in l.review.enumerated() { put(s, pad, l.reviewY + 15 + CGFloat(i) * 21, font(.regular, 14), ink.full) }

        let box = CGRect(x: (width - codeBox) / 2, y: l.code, width: codeBox, height: codeHeight)
        UIColor.white.setFill(); UIBezierPath(roundedRect: box, cornerRadius: 12).fill()
        if let q = code(v.code) {
            // Whole pixels for each square: it stays crisp.
            let n = CGFloat(q.width), side = max(1, floor((codeBox - 18) * scale / n)) / scale * n
            c.saveGState()
            c.interpolationQuality = .none
            UIImage(cgImage: q).draw(in: CGRect(x: ((box.midX - side / 2) * scale).rounded() / scale, y: ((box.minY + 10 + (codeBox - 20 - side) / 2) * scale).rounded() / scale, width: side, height: side))
            c.restoreGState()
        }
        put(v.alt, width / 2 + 0.8, box.maxY - 13, font(.semibold, 10.5), UIColor(red: 17 / 255, green: 18 / 255, blue: 20 / 255, alpha: 0.72), .center, kern: 1.6)
        perforate(c, l.end)
    }

    private static func tail(_ c: CGContext, _ v: PassView) {
        let ink = Ink(v.color), right = width - pad, f = font(.semibold, 14)
        (RGB(hex: v.color) ?? RGB(r: 52, g: 54, b: 58)).color().setFill()
        UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: stub), byRoundingCorners: [.bottomLeft, .bottomRight], cornerRadii: CGSize(width: radius, height: radius)).fill()
        label(v.stubLabel, pad, 27, ink); label(v.stubDate, right, 27, ink, .right)
        fit(v.stubTitle, pad, 47, width - pad * 2 - measure(v.stubNo, f) - 16, .semibold, 14, 12, ink.full)
        put(v.stubNo, right, 47, f, ink.full, .right)
        perforate(c, 0)
    }

    /// The notches at the sides and the holes between them.
    private static func perforate(_ c: CGContext, _ y: CGFloat) {
        c.saveGState()
        c.setBlendMode(.clear)
        for x in [0, width] { c.fillEllipse(in: CGRect(x: x - notch, y: y - notch, width: notch * 2, height: notch * 2)) }
        let n = Int((width - 2 * (notch + 10)) / gap), from = (width - CGFloat(n) * gap) / 2
        for i in 0...n { c.fillEllipse(in: CGRect(x: from + CGFloat(i) * gap - hole, y: y - hole, width: hole * 2, height: hole * 2)) }
        c.restoreGState()
    }

    private static func triangle(_ at: CGPoint, _ k: CGFloat) -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: at.x - 3.2 * k, y: at.y - 5 * k)); p.addLine(to: CGPoint(x: at.x + 5.2 * k, y: at.y)); p.addLine(to: CGPoint(x: at.x - 3.2 * k, y: at.y + 5 * k)); p.close()
        return p
    }

    private static func star(_ at: CGPoint, _ r: CGFloat) -> UIBezierPath {
        let p = UIBezierPath()
        for i in 0..<10 {
            let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5, d = i % 2 == 0 ? r : r * 0.48, q = CGPoint(x: at.x + cos(a) * d, y: at.y + sin(a) * d)
            i == 0 ? p.move(to: q) : p.addLine(to: q)
        }
        p.close()
        return p
    }

    private static func code(_ s: String) -> CGImage? {
        let f = CIFilter.qrCodeGenerator()
        (f.message, f.correctionLevel) = (Data(s.utf8), "M")
        guard let i = f.outputImage else { return nil }
        return CIContext().createCGImage(i, from: i.extent)
    }

    // MARK: Colours

    private static func pixels(_ i: UIImage, _ w: Int, _ h: Int) -> [UInt8]? {
        guard let g = i.cgImage else { return nil }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        let ok = out.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(g, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? out : nil
    }

    /// The film's lettering, as heavy as any other; one that wouldn't stand out
    /// is printed in the pass's ink. Returns its lower edge.
    private static func lettering(_ c: CGContext, _ i: UIImage, _ box: CGRect, _ color: String, _ ink: UIColor, _ scale: CGFloat) -> CGFloat {
        guard let g = i.cgImage else { return box.minY }
        let k = min(1, 320 / CGFloat(max(g.width, g.height))), w = max(1, Int(CGFloat(g.width) * k)), h = max(1, Int(CGFloat(g.height) * k))
        var (x0, y0, x1, y1) = (w, h, -1, -1), sum = 0.0, weight = 0.0
        if let p = pixels(i, w, h) {
            for y in 0..<h { for x in 0..<w {
                let n = (y * w + x) * 4, a = Double(p[n + 3])
                guard a >= 24 else { continue }
                (x0, x1, y0, y1) = (min(x0, x), max(x1, x), min(y0, y), max(y1, y))
                sum += RGB(r: Double(p[n]) * 255 / a, g: Double(p[n + 1]) * 255 / a, b: Double(p[n + 2]) * 255 / a).luminance * a; weight += a
            } }
        }
        var part = g
        if x1 >= x0, y1 >= y0, let t = g.cropping(to: CGRect(x: CGFloat(x0) / k, y: CGFloat(y0) / k, width: CGFloat(x1 - x0 + 1) / k, height: CGFloat(y1 - y0 + 1) / k).integral) { part = t }
        let ratio = CGFloat(part.width) / CGFloat(max(1, part.height))
        var high = min(box.height, (5400 / ratio).squareRoot()), wide = high * ratio
        if wide > box.width { wide = box.width; high = wide / ratio }
        let r = CGRect(x: box.minX, y: box.minY + (box.height - high) / 2, width: wide, height: high)
        let back = RGB(hex: color)?.luminance ?? 0, own = weight > 0 ? sum / weight : -1
        let stands = own < 0 || (max(back, own) + 0.05) / (min(back, own) + 0.05) >= 2.4
        let image = UIImage(cgImage: part)
        (stands ? image : image.withTintColor(ink, renderingMode: .alwaysOriginal)).draw(in: r)
        return r.maxY
    }

    static func isLight(_ color: String) -> Bool {
        let l = (RGB(hex: color) ?? RGB(r: 52, g: 54, b: 58)).luminance
        return 1.05 / (l + 0.05) * 1.25 >= (l + 0.05) / (RGB(r: 22, g: 23, b: 26).luminance + 0.05)
    }

    /// The poster's main colour, deep and calm enough for a printed pass.
    static func color(of i: UIImage) -> String? {
        let w = 40, h = max(1, Int((i.size.height / max(1, i.size.width) * 40).rounded()))
        guard let p = pixels(i, w, h) else { return nil }
        var bins: [Int: (n: Double, r: Double, g: Double, b: Double)] = [:]
        for n in stride(from: 0, to: p.count, by: 4) {
            let c = RGB(r: Double(p[n]), g: Double(p[n + 1]), b: Double(p[n + 2])), (hue, _, light) = hsl(c)
            guard light >= 0.06, light <= 0.96 else { continue }
            let chroma = (max(c.r, c.g, c.b) - min(c.r, c.g, c.b)) / 255, step = min(3, Int(light * 4))
            let key = chroma < 0.1 ? 100 + step : Int(hue * 18) * 4 + step, weight = (0.3 + chroma * 2) * max(0.2, 1 - abs(light - 0.5) * 1.3)
            let old = bins[key] ?? (0, 0, 0, 0)
            bins[key] = (old.n + weight, old.r + c.r * weight, old.g + c.g * weight, old.b + c.b * weight)
        }
        guard let best = bins.values.max(by: { $0.n < $1.n }) else { return nil }
        let c = RGB(r: best.r / best.n, g: best.g / best.n, b: best.b / best.n), chroma = (max(c.r, c.g, c.b) - min(c.r, c.g, c.b)) / 255
        var (hue, full, light) = hsl(c)
        if chroma >= 0.16 {
            full = min(max(full, 0.3), 0.6); light = max(0.22, min(light, 0.44))
            while light > 0.16, rgb(hue, full, light).luminance > 0.18 { light -= 0.02 }
        } else if light > 0.62 { full = min(full, 0.38); light = min(max(light, 0.82), 0.9) } else { full = min(full, 0.16); light = max(0.18, min(light, 0.34)) }
        return rgb(hue, full, light).hex
    }

    static func fallback(_ seed: String) -> String {
        let all = ["#2f3a4a", "#4a3a33", "#33463f", "#4b3346", "#3d3d48", "#5a4632", "#2e4752", "#4f3a3a"]
        let h = seed.utf16.reduce(Int32(0)) { ($0 &* 31) &+ Int32($1) }
        return all[Int(h.magnitude) % all.count]
    }

    private static func hsl(_ c: RGB) -> (Double, Double, Double) {
        let (r, g, b) = (c.r / 255, c.g / 255, c.b / 255), hi = max(r, g, b), lo = min(r, g, b), l = (hi + lo) / 2, d = hi - lo
        guard d > 0 else { return (0, 0, l) }
        let h = hi == r ? (g - b) / d + (g < b ? 6 : 0) : hi == g ? (b - r) / d + 2 : (r - g) / d + 4
        return (h / 6, l > 0.5 ? d / (2 - hi - lo) : d / (hi + lo), l)
    }
    private static func rgb(_ h: Double, _ s: Double, _ l: Double) -> RGB {
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func f(_ x: Double) -> Double {
            let t = x < 0 ? x + 1 : x > 1 ? x - 1 : x
            return t < 1 / 6 ? p + (q - p) * 6 * t : t < 0.5 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p
        }
        return RGB(r: f(h + 1 / 3) * 255, g: f(h) * 255, b: f(h - 1 / 3) * 255)
    }
}

/// Painted passes, kept while there is room.
@MainActor
enum PassStore {
    private static let images: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 90 << 20; return c }()
    private static func key(_ v: PassView, _ p: PassPainter.Part, _ s: CGFloat, _ a: String) -> NSString { "\(v.hashValue)|\(p)|\(s)|\(a)" as NSString }

    static func art(poster: String, logo: String) async -> PassArt {
        async let p = poster.isEmpty ? nil : ImageStore.shared.load(poster, pixels: 520)?.image
        async let l = logo.isEmpty ? nil : ImageStore.shared.load(logo, pixels: 720)?.image
        return PassArt(poster: await p, logo: await l, brand: UIImage(named: "Brand", in: nil, compatibleWith: UITraitCollection(userInterfaceStyle: .light)))
    }

    static func cached(_ t: API.Ticket, _ p: PassPainter.Part, scale: CGFloat) -> UIImage? { images.object(forKey: key(PassView(t), p, scale, t.poster + t.logo)) }

    /// Of a saved pass.
    static func image(_ t: API.Ticket, _ p: PassPainter.Part, scale: CGFloat) async -> UIImage {
        let v = PassView(t), k = key(v, p, scale, t.poster + t.logo)
        if let i = images.object(forKey: k) { return i }
        let a = await art(poster: Tickets.shared.image(t.poster), logo: Tickets.shared.image(t.logo))
        let i = await Task.detached(priority: .userInitiated) { PassPainter.image(v, a, p, scale: scale) }.value
        images.setObject(i, forKey: k, cost: Int(i.size.width * i.size.height * scale * scale * 4))
        return i
    }
}
