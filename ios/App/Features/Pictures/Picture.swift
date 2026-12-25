import CryptoKit
import ImageIO
import SwiftUI
import UIKit

/// One picture: of a folder, or a still of a film.
nonisolated struct Picture: Identifiable, Hashable {
    var title: String
    /// A small copy; "" when only the picture itself can give one.
    var thumb: String
    var server: String
    var path: String
    /// Another when the file was exchanged: what was kept of the old one is no use.
    var version = ""
    var id: String { server + "|" + path }

    init(_ s: API.Still) { (title, thumb, server, path) = (s.title, s.thumbUrl, s.serverId, s.path) }

    /// Nil for what isn't a picture.
    @MainActor init?(_ e: API.Entry) {
        guard let m = e.media, m.kind == "image" else { return nil }
        (title, server, path, version) = (e.name, m.serverId, m.path, "\(e.size) \(e.modTime)")
        thumb = m.path.hasPrefix("/") ? m.path : Self.small(m)
        // Read by nobody but the keeper of pictures.
        if thumb.hasPrefix("http") { thumb += (thumb.contains("?") ? "&v=" : "?v=") + "\(e.size)-\(e.modTime)" }
    }

    /// The backend makes small copies of the usual formats. The others iOS
    /// reads by itself, from the whole file.
    @MainActor private static func small(_ m: API.MediaItem) -> String {
        guard ["JPG", "JPEG", "JFIF", "PNG", "WEBP", "GIF", "BMP"].contains(m.container.uppercased()) else { return m.streamUrl }
        var u = URLComponents(string: AppModel.shared.gatewayBase + "/thumb/image")
        u?.queryItems = [.init(name: "server", value: m.serverId), .init(name: "path", value: m.path)]
        // A plus sign is a space to the other side.
        let query = u?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        u?.percentEncodedQuery = query
        return u?.string ?? ""
    }
}

/// The pictures being looked at, whole, as files: iOS decodes from them, and
/// they can be handed on.
nonisolated enum PictureFiles {
    struct Unreadable: LocalizedError { var errorDescription: String? { L("account.readImageError") } }
    private static let folder = URL.cachesDirectory.appending(path: "pictures-whole", directoryHint: .isDirectory)
    private static let limit = 300 << 20

    static func file(of p: Picture) async throws -> URL {
        if p.path.hasPrefix("/") { return URL(filePath: p.path) }
        let address = try await Backend.shared.hostPicture(p.server, path: p.path)
        // The gateway's port changes with every launch.
        let key = SHA256.hash(data: Data((p.path.hasPrefix("http://127.0.0.1:") ? String(address.dropFirst(17).drop { $0 != "/" }) : p.id + "|" + p.version).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let ending = (p.title as NSString).pathExtension
        let name = p.title.replacingOccurrences(of: "/", with: "-") + (ending.isEmpty ? ".jpg" : "")
        let file = folder.appending(path: key, directoryHint: .isDirectory).appending(path: name)
        let files = FileManager.default
        if files.fileExists(atPath: file.path) {
            try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: file.deletingLastPathComponent().path)
            return file
        }
        guard let url = URL(string: address) else { throw Unreadable() }
        let (got, answer) = try await URLSession.shared.download(from: url)
        defer { try? files.removeItem(at: got) }
        if let s = (answer as? HTTPURLResponse)?.statusCode, !(200..<300 ~= s) { throw Unreadable() }
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: file)
        try files.moveItem(at: got, to: file)
        return file
    }

    /// The oldest go once there are too many.
    static func trim() {
        let files = FileManager.default
        let all = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).map { d in
            let one = (try? files.contentsOfDirectory(at: d, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return (url: d, used: (try? d.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast,
                    size: one.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) })
        }
        var total = all.reduce(0) { $0 + $1.size }
        for d in all.sorted(by: { $0.used < $1.used }) where total > limit {
            try? files.removeItem(at: d.url); total -= d.size
        }
    }

    struct Facts { var size: CGSize; var format: String; var bytes: Int; var moves: Bool }

    /// Its size as it is meant to be seen, and what it is.
    static func facts(_ file: URL) -> Facts? {
        guard let s = CGImageSourceCreateWithURL(file as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        let lies = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let type = CGImageSourceGetType(s) as String? ?? ""
        return Facts(size: lies ? CGSize(width: h, height: w) : CGSize(width: w, height: h), format: file.pathExtension.uppercased(),
                     bytes: (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0,
                     moves: ["com.compuserve.gif", "public.png"].contains(type) && CGImageSourceGetCount(s) > 1)
    }

    /// Decoded for `pixels` on its longer side, nil: as it is. HDR stays HDR.
    @concurrent static func image(_ file: URL, pixels: CGFloat?) async -> UIImage? {
        var c = UIImageReader.Configuration()
        c.prefersHighDynamicRange = true
        if let pixels { c.preferredThumbnailSize = CGSize(width: pixels, height: pixels) }
        return await UIImageReader(configuration: c).image(contentsOf: file)
    }
}

/// Where a picture stands on the page, to grow out of there and go back.
struct PictureSpot: UIViewRepresentable {
    let id: String
    private static let all = NSMapTable<NSString, UIView>.strongToWeakObjects()
    static func view(_ id: String) -> UIView? {
        guard let v = all.object(forKey: id as NSString), let w = v.window, w.bounds.intersects(v.convert(v.bounds, to: w)) else { return nil }
        return v
    }

    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: UIView, context: Context) { Self.all.setObject(v, forKey: id as NSString) }
}

/// A picture's small copy; a tap opens it, with the others before and after it.
struct PictureTile: View {
    let picture: Picture
    let all: [Picture]
    var shape = CardShape.square
    var radius: CGFloat = 8
    @Environment(\.cardWidth) private var width

    var body: some View {
        Button { PictureViewer.open(all, at: picture) } label: {
            Artwork(image: picture.thumb, shape: shape, icon: .image, radius: radius)
                .background { PictureSpot(id: picture.id) }
                .frame(width: width)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(picture.title).accessibilityIdentifier("picture." + picture.title)
    }
}
