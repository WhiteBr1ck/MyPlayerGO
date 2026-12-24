import CoreGraphics

/// Where the film's picture is in the player.
nonisolated enum PictureFrame {
    static func rect(of video: CGSize, in screen: CGSize, fills: Bool) -> CGRect {
        guard video.width > 0, video.height > 0, screen.width > 0, screen.height > 0 else { return CGRect(origin: .zero, size: screen) }
        let k = fills ? max(screen.width / video.width, screen.height / video.height) : min(screen.width / video.width, screen.height / video.height)
        let s = CGSize(width: video.width * k, height: video.height * k)
        return CGRect(x: (screen.width - s.width) / 2, y: (screen.height - s.height) / 2, width: s.width, height: s.height)
    }

    /// The same within a part of the screen.
    static func rect(of video: CGSize, in part: CGRect, fills: Bool) -> CGRect {
        rect(of: video, in: part.size, fills: fills).offsetBy(dx: part.minX, dy: part.minY)
    }

    /// Small, to lie out of focus where the next film's picture will be.
    static func small(_ image: CGImage) -> CGImage? {
        let w = 96, h = max(1, w * image.height / max(1, image.width))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()
    }

    /// Whether white words at `area` would drown in the picture.
    static func isBright(_ image: CGImage, _ area: CGRect, picture: CGRect) -> Bool {
        let part = area.intersection(picture)
        guard !part.isNull, part.width > 8, part.height > 8 else { return false }
        let k = CGFloat(image.width) / picture.width, l = CGFloat(image.height) / picture.height
        let crop = CGRect(x: (part.minX - picture.minX) * k, y: (part.minY - picture.minY) * l, width: part.width * k, height: part.height * l)
        let w = 16, h = 4
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let cut = image.cropping(to: crop), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        c.interpolationQuality = .medium
        c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bright = 0
        for i in stride(from: 0, to: px.count, by: 4) where Double(px[i]) * 0.3 + Double(px[i + 1]) * 0.59 + Double(px[i + 2]) * 0.11 > 150 { bright += 1 }
        return bright * 5 > w * h
    }
}
