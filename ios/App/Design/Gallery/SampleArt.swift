#if DEBUG
import UIKit

/// Drawn pictures for the gallery, as files.
enum SampleArt {
    static func poster(_ i: Int) -> String { file("poster", i, CGSize(width: 500, height: 750)) }
    static func still(_ i: Int) -> String { file("still", i, CGSize(width: 960, height: 540)) }

    private static func file(_ kind: String, _ i: Int, _ size: CGSize) -> String {
        let i = i % 12
        let url = URL.temporaryDirectory.appending(path: "sample-\(kind)-\(i).jpg")
        if !FileManager.default.fileExists(atPath: url.path) { try? draw(i, size).jpegData(compressionQuality: 0.88)?.write(to: url) }
        return url.path
    }

    private static func draw(_ i: Int, _ size: CGSize) -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { r in
            let c = r.cgContext, hue = CGFloat(i) / 12
            let sky = [UIColor(hue: hue, saturation: 0.55, brightness: 0.28, alpha: 1), UIColor(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: 0.92, alpha: 1)]
            let g = CGGradient(colorsSpace: nil, colors: sky.map(\.cgColor) as CFArray, locations: [0, 0.72])!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: .drawsAfterEndLocation)
            var seed = UInt64(i * 7919 + 13)
            func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40) / CGFloat(1 << 24) }
            let d = size.width * (0.12 + rnd() * 0.14)
            UIColor(white: 1, alpha: 0.85).setFill()
            c.fillEllipse(in: CGRect(x: size.width * (0.15 + rnd() * 0.5), y: size.height * (0.12 + rnd() * 0.2), width: d, height: d))
            for layer in 0..<4 {
                let y = size.height * (0.5 + CGFloat(layer) * 0.12), a = rnd() * 6, b = rnd() * 6
                let p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: CGFloat(0), through: size.width, by: 6) {
                    let t = x / size.width * 6
                    p.addLine(to: CGPoint(x: x, y: y - (sin(t + a) * 0.6 + sin(t * 2.3 + b) * 0.3 + abs(sin(t * 5 + a)) * 0.12) * size.height * 0.09))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height)); p.closeSubpath()
                UIColor(hue: hue, saturation: 0.5, brightness: 0.52 - CGFloat(layer) * 0.13, alpha: 1).setFill()
                c.addPath(p); c.fillPath()
            }
        }
    }
}
#endif
