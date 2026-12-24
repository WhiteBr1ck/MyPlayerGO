import SwiftUI

/// What a film is rated, and by whom.
struct Score: Identifiable, Hashable {
    var id: String { source }
    let source: String, value: String

    /// `own`: what the server or the match itself says, by that name.
    static func all(own: Double, from: String, critics: Double = 0) -> [Score] {
        var out: [Score] = []
        if own > 0 { out.append(Score(source: from, value: String(format: "%.1f", own))) }
        if critics > 0 { out.append(Score(source: L("detail.critics"), value: "\(Int(critics.rounded()))%")) }
        return out
    }
}

/// Year and length, and the ratings: below each other on a phone, side by side
/// where there is room.
struct FactsAndScores<C: View>: View {
    let isWide: Bool
    @ViewBuilder let content: C
    var body: some View {
        let l = isWide ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        l { content }
    }
}

/// The ratings in a line, each behind its source's mark.
struct ScoreLine: View {
    let scores: [Score]
    /// More may come: the line keeps its place.
    let awaits: Bool
    let centered: Bool

    var body: some View {
        ZStack(alignment: centered ? .center : .leading) {
            Color.clear.frame(width: 1, height: scores.isEmpty && !awaits ? 0 : 22)
            Lines(spacing: 18, lineSpacing: 8, centered: centered) {
                ForEach(scores) { s in
                    HStack(spacing: 6) {
                        ScoreMark(source: s.source)
                        Text(verbatim: s.value).font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(minHeight: 22)
                    .transition(.opacity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(s.source + " " + s.value)
                }
            }
            .accessibilityIdentifier("detail.scores")
        }
    }
}

/// The sources' marks in one hand: one tone, one height, letters cut out.
struct ScoreMark: View {
    let source: String
    private static let height: CGFloat = 17

    var body: some View {
        switch source {
        case L("detail.critics"): Tomato().fill(style: .init(eoFill: true)).frame(width: 18, height: 18)
        case "Bangumi": Television().fill(style: .init(eoFill: true)).frame(width: 20, height: 18)
        case "Jellyfin", "Emby", "Plex": Image("Servers/" + source).renderingMode(.template).resizable().scaledToFit().frame(height: Self.height)
        case "TMDB": plate(source, Capsule())
        default: plate(source, RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private func plate(_ t: String, _ shape: some Shape) -> some View {
        Text(verbatim: t).font(.system(size: 11, weight: .black).width(.condensed)).tracking(0.2)
            .padding(.horizontal, 5).frame(height: Self.height)
            .blendMode(.destinationOut)
            .background { shape.fill() }
            .compositingGroup()
            .dynamicTypeSize(.large)
    }
}

private struct Tomato: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var p = Path()
        // The fruit, a little wider than high.
        p.move(to: at(0.5, 0.24))
        p.addCurve(to: at(1, 0.6), control1: at(0.78, 0.12), control2: at(1, 0.32))
        p.addCurve(to: at(0.5, 1), control1: at(1, 0.86), control2: at(0.78, 1))
        p.addCurve(to: at(0, 0.6), control1: at(0.22, 1), control2: at(0, 0.86))
        p.addCurve(to: at(0.5, 0.24), control1: at(0, 0.32), control2: at(0.22, 0.12))
        p.closeSubpath()
        // Its leaves, cut out of it.
        var l = Path()
        l.move(to: at(0.5, 0.2))
        for (x, y) in [(0.8, 0.27), (0.66, 0.37), (0.68, 0.54), (0.5, 0.42), (0.32, 0.54), (0.34, 0.37), (0.2, 0.27)] as [(CGFloat, CGFloat)] { l.addLine(to: at(x, y)) }
        l.closeSubpath()
        var stem = Path()
        stem.move(to: at(0.47, 0.16)); stem.addLine(to: at(0.57, 0)); stem.addLine(to: at(0.66, 0.05)); stem.addLine(to: at(0.57, 0.18)); stem.closeSubpath()
        return p.subtracting(l).union(stem)
    }
}

/// Bangumi's set with its two aerials.
private struct Television: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        let box = Path(roundedRect: CGRect(x: r.minX, y: r.minY + 0.24 * r.height, width: r.width, height: 0.76 * r.height), cornerRadius: 0.24 * r.height, style: .continuous)
        var aerials = Path()
        aerials.move(to: at(0.28, 0.03)); aerials.addLine(to: at(0.42, 0.27))
        aerials.move(to: at(0.72, 0.03)); aerials.addLine(to: at(0.58, 0.27))
        var face = Path()
        face.move(to: at(0.29, 0.5)); face.addLine(to: at(0.29, 0.63))
        face.move(to: at(0.71, 0.5)); face.addLine(to: at(0.71, 0.63))
        face.move(to: at(0.4, 0.74)); face.addQuadCurve(to: at(0.6, 0.74), control: at(0.5, 0.86))
        let pen = StrokeStyle(lineWidth: 0.1 * r.height, lineCap: .round, lineJoin: .round)
        return box.subtracting(face.strokedPath(pen)).union(aerials.strokedPath(pen))
    }
}
