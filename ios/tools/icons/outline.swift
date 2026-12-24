// Turns Kubai's SVG markup into symbol templates: strokes become outlines,
// masks and clips are cut, what is left are two layers of filled paths.
import CoreGraphics
import Foundation

struct Job: Decodable { var name, svg: String; var overlay: String?; var x, y, size: Double?; var cut, solid: Bool?; var minus: String?; var edge: Double? }

// MARK: Path data

func parsePath(_ d: String) -> CGPath {
    let path = CGMutablePath()
    let s = Array(d.utf8); var i = 0
    func skip() { while i < s.count, s[i] == 32 || s[i] == 44 || s[i] == 10 || s[i] == 9 { i += 1 } }
    func number() -> Double {
        skip(); let a = i
        if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
        var dot = false
        while i < s.count {
            let c = s[i]
            if c >= 48 && c <= 57 { i += 1 }
            else if c == 46 && !dot { dot = true; i += 1 }
            else if c == 101 { i += 1; if i < s.count, s[i] == 45 { i += 1 } }
            else { break }
        }
        return Double(String(decoding: s[a..<i], as: UTF8.self))!
    }
    func flag() -> Bool { skip(); defer { i += 1 }; return s[i] == 49 }
    var cmd: UInt8 = 0, p = CGPoint.zero, start = CGPoint.zero, ctl = CGPoint.zero
    while true {
        skip(); guard i < s.count else { break }
        if (s[i] >= 65 && s[i] <= 90) || (s[i] >= 97 && s[i] <= 122) { cmd = s[i]; i += 1 }
        let rel = cmd >= 97, o = rel ? p : .zero
        func pt() -> CGPoint { let x = number(), y = number(); return CGPoint(x: x + o.x, y: y + o.y) }
        let before = p
        switch Character(UnicodeScalar(cmd)).uppercased() {
        case "M": p = pt(); path.move(to: p); start = p; cmd = rel ? 108 : 76; ctl = p
        case "L": p = pt(); path.addLine(to: p); ctl = p
        case "H": p.x = number() + o.x; path.addLine(to: p); ctl = p
        case "V": p.y = number() + o.y; path.addLine(to: p); ctl = p
        case "C": let a = pt(), b = pt(); p = pt(); path.addCurve(to: p, control1: a, control2: b); ctl = b
        case "S": let a = CGPoint(x: 2 * before.x - ctl.x, y: 2 * before.y - ctl.y), b = pt(); p = pt(); path.addCurve(to: p, control1: a, control2: b); ctl = b
        case "Q": let a = pt(); p = pt(); path.addQuadCurve(to: p, control: a); ctl = a
        case "T": ctl = CGPoint(x: 2 * before.x - ctl.x, y: 2 * before.y - ctl.y); p = pt(); path.addQuadCurve(to: p, control: ctl)
        case "A":
            let rx = number(), ry = number(), rot = number(), large = flag(), sweep = flag(); p = pt()
            arc(path, before, p, rx, ry, rot, large, sweep); ctl = p
        case "Z": path.closeSubpath(); p = start; ctl = p
        default: fatalError("path command \(cmd) in \(d)")
        }
    }
    return path
}

func arc(_ path: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ rx0: Double, _ ry0: Double, _ deg: Double, _ large: Bool, _ sweep: Bool) {
    if a == b { return }
    var rx = abs(rx0), ry = abs(ry0); if rx == 0 || ry == 0 { path.addLine(to: b); return }
    let phi = deg * .pi / 180, dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
    let x1 = cos(phi) * dx + sin(phi) * dy, y1 = -sin(phi) * dx + cos(phi) * dy
    let lam = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry); if lam > 1 { rx *= lam.squareRoot(); ry *= lam.squareRoot() }
    let num = max(0, rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1)
    let k = (large == sweep ? -1.0 : 1.0) * (num / (rx * rx * y1 * y1 + ry * ry * x1 * x1)).squareRoot()
    let cxp = k * rx * y1 / ry, cyp = -k * ry * x1 / rx
    let c = CGPoint(x: cos(phi) * cxp - sin(phi) * cyp + (a.x + b.x) / 2, y: sin(phi) * cxp + cos(phi) * cyp + (a.y + b.y) / 2)
    let t0 = atan2((y1 - cyp) / ry, (x1 - cxp) / rx)
    var dt = atan2((-y1 - cyp) / ry, (-x1 - cxp) / rx) - t0
    if sweep && dt < 0 { dt += 2 * .pi } else if !sweep && dt > 0 { dt -= 2 * .pi }
    let n = max(1, Int((abs(dt) / (.pi / 2) - 1e-6).rounded(.up))), step = dt / Double(n), h = 4 / 3 * tan(step / 4)
    func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: c.x + rx * x * cos(phi) - ry * y * sin(phi), y: c.y + rx * x * sin(phi) + ry * y * cos(phi)) }
    for j in 0..<n {
        let u = t0 + Double(j) * step, v = u + step
        path.addCurve(to: j == n - 1 ? b : at(cos(v), sin(v)), control1: at(cos(u) - h * sin(u), sin(u) + h * cos(u)), control2: at(cos(v) + h * sin(v), sin(v) - h * cos(v)))
    }
}

func parseTransform(_ s: String?) -> CGAffineTransform {
    guard let s else { return .identity }
    var t = CGAffineTransform.identity
    for m in s.matches(of: #/(\w+)\(([^)]*)\)/#) {
        let v = m.2.split(whereSeparator: { $0 == " " || $0 == "," }).map { Double($0)! }
        let u: CGAffineTransform
        switch m.1 {
        case "translate": u = .init(translationX: v[0], y: v.count > 1 ? v[1] : 0)
        case "scale": u = .init(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
        case "rotate":
            let r = CGAffineTransform(rotationAngle: v[0] * .pi / 180)
            u = v.count == 3 ? CGAffineTransform(translationX: -v[1], y: -v[2]).concatenating(r).concatenating(.init(translationX: v[1], y: v[2])) : r
        case "matrix": u = .init(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
        default: fatalError("transform \(m.1)")
        }
        t = u.concatenating(t)
    }
    return t
}

// MARK: Drawing

struct Layers { var primary = CGMutablePath() as CGPath, secondary = CGMutablePath() as CGPath }

final class Drawing {
    let doc: XMLDocument
    var ids: [String: XMLElement] = [:]
    let solid: Bool
    init(_ svg: String, solid: Bool = false) throws {
        self.solid = solid
        doc = try XMLDocument(xmlString: svg)
        index(doc.rootElement()!)
    }
    private func index(_ e: XMLElement) {
        if let id = e.attribute(forName: "id")?.stringValue { ids[id] = e }
        for c in e.children ?? [] { if let c = c as? XMLElement { index(c) } }
    }
    private func ref(_ e: XMLElement, _ a: String) -> XMLElement? {
        guard let v = e.attribute(forName: a)?.stringValue, let m = v.firstMatch(of: #/url\(#(.+)\)/#) else { return nil }
        return ids[String(m.1)]!
    }
    private func children(_ e: XMLElement) -> [XMLElement] { (e.children ?? []).compactMap { $0 as? XMLElement } }

    func layers() -> Layers {
        var out = Layers(); walk(doc.rootElement()!, .identity, 1) { path, second in
            // What lies on top hides what is under it, so that a tint with
            // alpha shows each point once.
            if second { out.secondary = out.secondary.union(path).subtracting(out.primary) }
            else { out.primary = out.primary.union(path); out.secondary = out.secondary.subtracting(path) }
        }
        return out
    }

    private func walk(_ e: XMLElement, _ t: CGAffineTransform, _ opacity: Double, _ emit: (CGPath, Bool) -> Void) {
        func a(_ n: String) -> String? { e.attribute(forName: n)?.stringValue }
        switch e.name! {
        case "defs", "mask", "clipPath", "title": return
        case "svg", "g":
            if a("stroke-opacity") == "0" { return }
            let t2 = parseTransform(a("transform")).concatenating(t), o = opacity * (Double(a("opacity") ?? "1")!)
            if o < 0.02 { return }
            let mask = ref(e, "mask").map { cut($0, t2) }, clip = ref(e, "clip-path").map { union($0, t2) }
            for c in children(e) {
                walk(c, t2, o) { p, s in
                    var p = p
                    if let mask { p = p.subtracting(mask) }
                    if let clip { p = p.intersection(clip) }
                    emit(p, s)
                }
            }
        case "path":
            let t2 = parseTransform(a("transform")).concatenating(t), o = opacity * (Double(a("opacity") ?? "1")!)
            let second = (a("style") ?? "").contains("--kd-b") || o < 0.75
            emit(shape(e, t2), second)
        default: fatalError("element \(e.name!)")
        }
    }

    /// The area an element paints.
    private func shape(_ e: XMLElement, _ t: CGAffineTransform) -> CGPath {
        func a(_ n: String) -> String? { e.attribute(forName: n)?.stringValue }
        let p = parsePath(a("d")!)
        var out: CGPath = CGMutablePath()
        if a("fill") != "none" || (solid && a("d")!.contains("Z")) { out = out.union(p) }
        if let w = a("stroke-width"), a("stroke") != nil {
            out = out.union(p.copy(strokingWithWidth: Double(w)!, lineCap: a("stroke-linecap") == "round" ? .round : .butt,
                                   lineJoin: a("stroke-linejoin") == "round" ? .round : .miter, miterLimit: 10))
        }
        var t = t
        return out.copy(using: &t)!
    }
    /// The black of a mask.
    private func cut(_ mask: XMLElement, _ t: CGAffineTransform) -> CGPath { union(mask, t) }
    private func union(_ e: XMLElement, _ t: CGAffineTransform) -> CGPath {
        var out: CGPath = CGMutablePath()
        for c in children(e) {
            let t2 = parseTransform(c.attribute(forName: "transform")?.stringValue).concatenating(t)
            switch c.name! {
            case "path": out = out.union(shape(c, t2))
            case "g": out = out.union(union(c, t2))
            case "rect": continue
            default: fatalError("in a mask: \(c.name!)")
            }
        }
        return out
    }
}

// MARK: Symbols

func data(_ p: CGPath) -> String {
    var s = ""
    func n(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
    func f(_ q: CGPoint) -> String { n(q.x) + " " + n(q.y) }
    p.applyWithBlock { e in
        let q = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint: s += "M" + f(q[0])
        case .addLineToPoint: s += "L" + f(q[0])
        case .addQuadCurveToPoint: s += "Q" + f(q[0]) + " " + f(q[1])
        case .addCurveToPoint: s += "C" + f(q[0]) + " " + f(q[1]) + " " + f(q[2])
        case .closeSubpath: s += "Z"
        @unknown default: break
        }
    }
    return s
}

/// A template with the design in the three scales (tool bars ask for the
/// large one): the icon's box is centred on the capitals, as the system's
/// symbols are.
func template(_ l: Layers) -> String {
    let left = 1400.0
    var guides = "", symbols = ""
    for (name, base, cap, width) in [("S", 696.0, 625.541, 98.0), ("M", 1126.0, 1055.54, 124.0), ("L", 1556.0, 1485.54, 158.0)] {
        let mid = (base + cap) / 2, margin = width * 0.024
        var t = CGAffineTransform(translationX: left, y: mid - width / 2).scaledBy(x: width, y: width)
        let one = l.primary.copy(using: &t)!, two = l.secondary.copy(using: &t)!
        func line(_ id: String, _ x1: Double, _ x2: Double, _ y1: Double, _ y2: Double) {
            guides += "<line id=\"\(id)\" style=\"fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;\" x1=\"\(x1)\" x2=\"\(x2)\" y1=\"\(y1)\" y2=\"\(y2)\"/>\n"
        }
        line("Baseline-\(name)", 263, 3036, base, base)
        line("Capline-\(name)", 263, 3036, cap, cap)
        line("left-margin-Regular-\(name)", left + margin, left + margin, cap - 25, base + 24)
        line("right-margin-Regular-\(name)", left + width - margin, left + width - margin, cap - 25, base + 24)
        symbols += "<g id=\"Regular-\(name)\">\n"
        if !two.isEmpty { symbols += "<path class=\"monochrome-0 multicolor-0:tintColor hierarchical-0:tertiary SFSymbolsPreview\" d=\"\(data(two))\"/>\n" }
        let k = two.isEmpty ? 0 : 1
        if !one.isEmpty { symbols += "<path class=\"monochrome-\(k) multicolor-\(k):tintColor hierarchical-\(k):primary SFSymbolsPreview\" d=\"\(data(one))\"/>\n" }
        symbols += "</g>\n"
    }
    return """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
    <svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
    <g id="Notes"><rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/><text id="template-version" style="stroke:none;fill:black;text-anchor:end;" transform="matrix(1 0 0 1 3036 1933)">Template v.3.0</text></g>
    <g id="Guides">
    \(guides)</g>
    <g id="Symbols">
    \(symbols)</g>
    </svg>
    """
}

func layers(_ svg: String, solid: Bool = false) throws -> Layers {
    var l = try Drawing(svg, solid: solid).layers()
    let side = Double(svg.firstMatch(of: #/viewBox="0 0 (\d+)/#)!.1)!
    // Kubai's two-tone icons fill their box more than the line ones.
    let k = (side == 16 ? 0.95 : 1.0) / side, pad = side == 16 ? 0.025 : 0
    var t = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: pad, ty: pad)
    l.primary = l.primary.copy(using: &t)!; l.secondary = l.secondary.copy(using: &t)!
    return l
}

let jobs = try JSONDecoder().decode([Job].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try #"{"info":{"author":"xcode","version":1},"properties":{"provides-namespace":true}}"#.write(to: out.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
for job in jobs {
    var l = try layers(job.svg, solid: job.solid ?? false)
    if let w = job.edge {
        let whole = l.secondary.symmetricDifference(l.primary)
        // The outline is of the whole shape, without the details inside.
        let full = l.secondary.union(l.primary)
        l.primary = w > 0 ? full.intersection(full.copy(strokingWithWidth: w * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)) : whole
        l.secondary = CGMutablePath()
    }
    if let m = job.minus { let cut = try layers(m); l.primary = l.primary.subtracting(cut.primary.union(cut.secondary)) }
    if let o = job.overlay {
        let top = try layers(o), s = job.size!
        var t = CGAffineTransform(translationX: job.x! - s / 2, y: job.y! - s / 2).scaledBy(x: s, y: s)
        var mark = top.primary.union(top.secondary).copy(using: &t)!
        if s < 0.6 { mark = mark.union(mark.copy(strokingWithWidth: 0.026, lineCap: .round, lineJoin: .round, miterLimit: 10)) }
        if job.cut ?? true {
            let gap = mark.union(mark.copy(strokingWithWidth: 0.13, lineCap: .round, lineJoin: .round, miterLimit: 10))
            l.primary = l.primary.subtracting(gap); l.secondary = l.secondary.subtracting(gap)
        }
        l.primary = l.primary.union(mark); l.secondary = l.secondary.subtracting(mark)
    }
    let dir = out.appending(path: job.name + ".symbolset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try template(l).write(to: dir.appending(path: "icon.svg"), atomically: true, encoding: .utf8)
    try #"{"info":{"author":"xcode","version":1},"symbols":[{"filename":"icon.svg","idiom":"universal"}],"properties":{"symbol-rendering-intent":"hierarchical"}}"#
        .write(to: dir.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
}
