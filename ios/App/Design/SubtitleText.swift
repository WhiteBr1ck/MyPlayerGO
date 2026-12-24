import SwiftUI
import UIKit

/// Text in the subtitle style of the settings: size, colour, outline,
/// shadow, box. Sizes are mpv's, for a picture 720 points high.
struct SubtitleText: UIViewRepresentable {
    let text: String
    let style: API.SubtitleStyleSettings
    /// The height of the picture it lies on.
    let pictureHeight: CGFloat

    func makeUIView(context: Context) -> SubtitleTextView {
        let v = SubtitleTextView()
        v.isOpaque = false; v.backgroundColor = .clear; v.contentMode = .redraw; v.isUserInteractionEnabled = false
        v.isAccessibilityElement = true
        return v
    }
    func updateUIView(_ v: SubtitleTextView, context: Context) {
        v.accessibilityLabel = text
        v.set(text, style, pictureHeight / 720)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SubtitleTextView, context: Context) -> CGSize? {
        uiView.fitting(proposal.width ?? 10_000)
    }
}

final class SubtitleTextView: UIView {
    private var text = "", style = API.SubtitleStyleSettings(), scale: CGFloat = 1

    func set(_ t: String, _ s: API.SubtitleStyleSettings, _ k: CGFloat) {
        guard t != text || s != style || k != scale else { return }
        text = t; style = s; scale = k
        invalidateIntrinsicContentSize(); setNeedsDisplay()
    }

    private var pad: CGFloat { (style.background ? 8 : 6 + style.outlineWidth + style.shadowOffset) * scale }

    static func font(_ s: API.SubtitleStyleSettings, size: CGFloat) -> UIFont {
        // mpv's size is the line's height, UIKit's the em square.
        let px = size * 0.82
        var traits: UIFontDescriptor.SymbolicTraits = []
        if s.bold { traits.insert(.traitBold) }
        if s.italic { traits.insert(.traitItalic) }
        let own = s.fontFamily.isEmpty ? nil : UIFontDescriptor(fontAttributes: [.family: s.fontFamily])
        let base = own ?? UIFont.systemFont(ofSize: px, weight: s.bold ? .semibold : .regular).fontDescriptor
        var d = base
        if own != nil || s.italic { d = base.withSymbolicTraits(traits) ?? base }
        // Chinese has no italic of its own: it leans.
        if s.italic, d.symbolicTraits.contains(.traitItalic) == false { d = d.withMatrix(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)) }
        return UIFont(descriptor: d, size: px)
    }

    private func string(_ extra: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        var a: [NSAttributedString.Key: Any] = [
            .font: Self.font(style, size: CGFloat(max(1, style.fontSize)) * CGFloat(style.globalScale == 0 ? 100 : style.globalScale) / 100 * scale),
            .paragraphStyle: p, .kern: style.letterSpacing * scale,
        ]
        a.merge(extra) { _, n in n }
        return NSAttributedString(string: text, attributes: a)
    }

    func fitting(_ width: CGFloat) -> CGSize {
        let r = string([:]).boundingRect(with: CGSize(width: width - pad * 2, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        // A little more than measured, or drawing breaks the line.
        return CGSize(width: min(width, ceil(r.width) + 2 + pad * 2), height: ceil(r.height) + pad * 2)
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let box = bounds.insetBy(dx: pad, dy: pad), options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let fill = UIColor(hex: style.textColor.isEmpty ? "#BEBEBE" : style.textColor), line = UIColor(hex: style.outlineColor.isEmpty ? "#000000" : style.outlineColor)
        if style.background {
            UIColor.black.withAlphaComponent(CGFloat(style.backgroundOpacity == 0 ? 60 : style.backgroundOpacity) / 100).setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: 4 * scale).fill()
            string([.foregroundColor: fill]).draw(with: box, options: options, context: nil)
            return
        }
        c.setLineJoin(.round)
        let outline = style.outline ? CGFloat(style.outlineWidth) * scale : 0
        func pass(_ mode: CGTextDrawingMode, _ color: UIColor, width: CGFloat) {
            c.saveGState()
            c.setTextDrawingMode(mode); c.setLineWidth(width); c.setStrokeColor(color.cgColor)
            string([.foregroundColor: color]).draw(with: box, options: options, context: nil)
            c.restoreGState()
        }
        // The shadow of outline and letters as one shape.
        if style.shadow {
            let o = CGFloat(style.shadowOffset) * scale * 1.4
            c.saveGState(); c.setShadow(offset: CGSize(width: o, height: o), blur: o * 0.8, color: UIColor.black.withAlphaComponent(0.75).cgColor)
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            pass(.fillStroke, style.outline ? line : fill, width: max(outline * 2, 0.1))
            c.endTransparencyLayer(); c.restoreGState()
        } else if style.outline { pass(.fillStroke, line, width: outline * 2) }
        pass(.fill, fill, width: 0)
    }
}

/// Two lines of a film in the style of the settings, over a picture.
struct SubtitlePreview: View {
    let style: API.SubtitleStyleSettings
    var second = false
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack {
                Image("Landscape").resizable().scaledToFill().frame(width: g.size.width, height: h).clipped()
                line("海面起雾了，我们天亮前出发。").position(x: g.size.width / 2, y: y(style.verticalPos == 0 ? 100 : style.verticalPos, h))
                if second {
                    line("The fog is in. We leave before dawn.")
                        .position(x: g.size.width / 2, y: style.secondaryPos == "bottom" ? y((style.verticalPos == 0 ? 100 : style.verticalPos), h) - CGFloat(style.fontSize) * h / 720 * 1.25 : h * 0.09)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipped()
        .motion(.quick, value: second)
    }
    private func line(_ s: String) -> some View { SubtitleText(text: s, style: style, pictureHeight: 720 * 0.46).fixedSize() }
    private func y(_ pos: Int, _ h: CGFloat) -> CGFloat { h * CGFloat(pos) / 100 - h * 0.1 }
}
