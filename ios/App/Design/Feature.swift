import SwiftUI

/// What a film is proud of: resolution, dynamic range, sound, shape. The
/// rules are the desktop's (lib/features.ts).
nonisolated struct Feature: Hashable, Sendable, Identifiable {
    enum Kind: String, Sendable {
        case resolution, dolbyVision, hdr10plus, hdr10, hlg, atmos, dtsx, dtshd, truehd, digitalPlus, digital, dts, imax, ratio, channels
    }
    var kind: Kind
    /// The short form on the badge: "4K", "2.39:1", "7.1".
    var label: String
    /// In full, for VoiceOver and media information.
    var title: String
    var id: String { kind.rawValue + label }

    init(_ kind: Kind, _ label: String, title: String? = nil) { self.kind = kind; self.label = label; self.title = title ?? label }

    static let dolbyVision = Feature(.dolbyVision, "VISION", title: "Dolby Vision")
    static let hdr10 = Feature(.hdr10, "HDR10"), hlg = Feature(.hlg, "HLG")
    static let hdr10plus = Feature(.hdr10plus, "HDR10+")
    static let atmos = Feature(.atmos, "ATMOS", title: "Dolby Atmos")
    static let truehd = Feature(.truehd, "TrueHD", title: "Dolby TrueHD")
    static let digitalPlus = Feature(.digitalPlus, "DIGITAL+", title: "Dolby Digital Plus (E-AC-3)")
    static let digital = Feature(.digital, "DIGITAL", title: "Dolby Digital (AC-3)")
    static let dtsx = Feature(.dtsx, "DTS:X"), dtshd = Feature(.dtshd, "DTS-HD MA", title: "DTS-HD Master Audio"), dts = Feature(.dts, "DTS")
    static let imax = Feature(.imax, "IMAX")

    static func resolution(_ w: Int, _ h: Int) -> Feature? {
        if w <= 0 && h <= 0 { return nil }
        if w >= 7000 || h >= 4000 { return .init(.resolution, "8K") }
        if w >= 3800 || h >= 2000 { return .init(.resolution, "4K", title: "4K Ultra HD") }
        if w >= 1900 || h >= 1000 { return .init(.resolution, "1080P", title: "Full HD 1080p") }
        if w >= 1200 || h >= 700 { return .init(.resolution, "720P", title: "HD 720p") }
        return .init(.resolution, "SD")
    }

    /// The frame's shape as cinema names it, nothing for 16:9.
    static func ratio(_ w: Int, _ h: Int) -> Feature? {
        guard w > 0, h > 0 else { return nil }
        let r = Double(w) / Double(h)
        if abs(r - 16.0 / 9) < 0.03 { return nil }
        let known: [(Double, String)] = [(1.33, "4:3"), (1.66, "1.66:1"), (1.85, "1.85:1"), (2, "2.00:1"), (2.2, "2.20:1"), (2.35, "2.35:1"), (2.39, "2.39:1"), (2.76, "2.76:1")]
        let best = known.min { abs($0.0 - r) < abs($1.0 - r) }!
        return .init(.ratio, abs(best.0 - r) < 0.03 ? best.1 : String(format: "%.2f:1", r))
    }

    static func range(_ type: String, dolbyVision profile: Int = 0) -> Feature? {
        let t = type.lowercased()
        if profile > 0 || t.contains("dovi") || t.contains("dolby") {
            return .init(.dolbyVision, "VISION", title: profile > 0 ? "Dolby Vision Profile \(profile)" : "Dolby Vision")
        }
        if t.contains("hdr10plus") || t.contains("hdr10+") { return .hdr10plus }
        if t.contains("hdr") { return .hdr10 }
        return t.contains("hlg") ? .hlg : nil
    }

    static func sound(codec: String, profile: String = "", title: String = "", channels: Int = 0) -> [Feature] {
        let c = codec.lowercased(), all = "\(profile) \(title)".lowercased(), p = profile.lowercased()
        var out: [Feature] = []
        let atmos = all.contains("atmos")
        if c.contains("dts"), all.contains("dts:x") || all.contains("dts-x") || all.contains("dtsx") { out.append(.dtsx) }
        else if atmos {
            out.append(.init(.atmos, "ATMOS", title: c.contains("truehd") ? "Dolby TrueHD + Dolby Atmos" : c.contains("eac3") ? "Dolby Digital Plus (E-AC-3) + Dolby Atmos" : "Dolby Atmos"))
        } else if c.contains("truehd") || c == "mlp" { out.append(.truehd) }
        else if c.contains("eac3") { out.append(.digitalPlus) }
        else if c == "ac3" { out.append(.digital) }
        else if c.contains("dts") { out.append(p.contains("ma") || p.contains("master") ? .dtshd : .dts) }
        if channels >= 6 { out.append(.init(.channels, channels >= 8 ? "7.1" : channels == 7 ? "6.1" : "5.1")) }
        return out
    }

    /// From a media server's streams: the first video, the best sound.
    static func of(_ streams: [API.MSStream], name: String = "") -> [Feature] {
        var out: [Feature] = []
        let video = streams.first { $0.type == "Video" }
        if name.localizedCaseInsensitiveContains("imax") { out.append(.imax) }
        if let v = video {
            if let r = resolution(v.width, v.height) { out.append(r) }
            let type = v.videoRangeType.isEmpty ? v.videoRange : v.videoRangeType
            let hdr = range(type, dolbyVision: v.dvProfile)
            if let hdr { out.append(hdr) }
            if hdr?.kind == .dolbyVision, type.lowercased().contains("hdr10plus") { out.append(.hdr10plus) }
        }
        func rank(_ s: API.MSStream) -> Int {
            switch sound(codec: s.codec, profile: s.profile, title: s.title + " " + s.displayTitle).first?.kind {
            case .atmos, .dtsx: 5
            case .truehd, .dtshd: 4
            case .digitalPlus, .dts: 3
            case .digital: 2
            default: 1
            }
        }
        if let a = streams.filter({ $0.type == "Audio" }).max(by: { (rank($0), $0.channels) < (rank($1), $1.channels) }) {
            out += sound(codec: a.codec, profile: a.profile, title: a.title + " " + a.displayTitle, channels: a.channels)
        }
        if let v = video, let r = ratio(v.width, v.height) { out.append(r) }
        return out
    }
}

// MARK: Badge

/// A feature's mark, drawn in the colour around it (`foregroundStyle`), so it
/// sits on the page, on a picture and in the player.
struct Badge: View {
    enum Size { case small, regular }
    let feature: Feature
    var size: Size = .regular
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1

    init(_ feature: Feature, size: Size = .regular) { self.feature = feature; self.size = size }

    private var h: CGFloat { (size == .small ? 17 : 22) * min(scale, 1.5) }
    private var solid: Bool { feature.kind == .resolution }

    var body: some View {
        mark
            .fixedSize()
            .padding(.horizontal, h * 0.3)
            .frame(height: h)
            .background { plate }
            .compositingGroup()
            .accessibilityElement()
            .accessibilityLabel(feature.title)
    }

    @ViewBuilder private var plate: some View {
        let shape = RoundedRectangle(cornerRadius: h * 0.25, style: .continuous)
        if solid {
            shape.fill(.primary)
        } else {
            shape.fill(.primary.opacity(0.08)).overlay { shape.strokeBorder(.primary.opacity(0.32), lineWidth: 0.75) }
        }
    }

    @ViewBuilder private var mark: some View {
        switch feature.kind {
        case .dolbyVision, .atmos, .truehd, .digitalPlus, .digital:
            HStack(spacing: h * 0.2) {
                DoubleD().fill(.primary).frame(width: h * 0.62, height: h * 0.43)
                word(feature.label, 0.42, .bold, tracking: 0.07)
            }
        case .dtsx, .dtshd, .dts:
            HStack(spacing: h * 0.05) {
                HStack(spacing: h * 0.03) {
                    Text(verbatim: "dts").font(.system(size: h * 0.64, weight: .black).width(.expanded)).tracking(-h * 0.05)
                    if feature.kind == .dtsx { Text(verbatim: ":X").font(.system(size: h * 0.56, weight: .black)) }
                }
                // SF has no expanded italic: leaning around the middle.
                .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.2, d: 1, tx: h * 0.08, ty: 0))
                if feature.kind == .dtshd {
                    word("HD MA", 0.42, .bold, tracking: 0.03).padding(.leading, h * 0.1)
                }
            }
        case .imax: word(feature.label, 0.52, .black, tracking: 0.1, width: .expanded)
        case .resolution:
            // Cut out of the plate.
            word(feature.label, 0.6, .black, tracking: 0.01, width: .expanded).blendMode(.destinationOut)
        case .hdr10plus, .hdr10, .hlg:
            HStack(spacing: h * 0.05) {
                word(feature.label.hasPrefix("HDR") ? "HDR" : feature.label, 0.5, .heavy, tracking: 0.03)
                if feature.label.hasPrefix("HDR") { word(String(feature.label.dropFirst(3)), 0.5, .medium, tracking: 0) }
            }
        case .ratio:
            HStack(spacing: h * 0.2) {
                RoundedRectangle(cornerRadius: h * 0.08).strokeBorder(lineWidth: max(1, h * 0.065)).frame(width: h * 0.72, height: h * 0.34)
                word(feature.label, 0.5, .semibold, tracking: 0)
            }
        case .channels: word(feature.label, 0.52, .semibold, tracking: 0.01)
        }
    }

    private func word(_ s: String, _ size: CGFloat, _ weight: Font.Weight, tracking: CGFloat, width: Font.Width = .standard) -> some View {
        Text(verbatim: s).font(.system(size: h * size, weight: weight).width(width).monospacedDigit()).tracking(h * tracking)
            // Tracking also follows the last letter.
            .padding(.trailing, -h * tracking)
    }
}

/// The two facing half rounds before VISION, ATMOS, TrueHD.
struct DoubleD: Shape {
    nonisolated func path(in r: CGRect) -> Path {
        let w = r.width * 0.46, rad = r.height / 2
        var p = Path()
        p.move(to: .init(x: r.minX, y: r.minY)); p.addLine(to: .init(x: r.minX + max(0, w - rad), y: r.minY))
        p.addArc(center: .init(x: r.minX + max(0, w - rad), y: r.midY), radius: rad, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: .init(x: r.minX, y: r.maxY)); p.closeSubpath()
        let flip = CGAffineTransform(translationX: r.midX * 2, y: 0).scaledBy(x: -1, y: 1)
        p.addPath(p.applying(flip))
        return p
    }
}

/// Badges in a row that breaks into lines.
struct BadgeRow: View {
    let features: [Feature]
    var size: Badge.Size = .regular
    init(_ features: [Feature], size: Badge.Size = .regular) { self.features = features; self.size = size }
    var body: some View {
        FlowLayout(spacing: 6) { ForEach(features) { Badge($0, size: size) } }
    }
}

/// Lays views out like words: rows that break where the width ends.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat?

    nonisolated func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? .infinity, subviews).size
    }
    nonisolated func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(bounds.width, subviews).points) {
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: min(bounds.width, v.sizeThatFits(.unspecified).width), height: nil))
        }
    }
    private nonisolated func place(_ width: CGFloat, _ views: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, w: CGFloat = 0, points: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified), sw = min(s.width, width)
            if x > 0, x + sw > width + 0.5 { x = 0; y += line + (lineSpacing ?? spacing); line = 0 }
            points.append(.init(x: x, y: y)); x += sw + spacing; line = max(line, s.height); w = max(w, x - spacing)
        }
        return (CGSize(width: w, height: y + line), points)
    }
}
