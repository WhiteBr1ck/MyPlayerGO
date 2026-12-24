import AssLibrary
import CoreGraphics
import Foundation
import PlayerEngine

/// ASS with everything it can do: movement, karaoke, drawings, blur, the
/// film's own fonts. Drawn by libass; the fonts of the system come from
/// Core Text, further ones from the folder Fonts in the app's documents.
///
/// Spoken lines and signs are drawn apart, each with a renderer of its own:
/// the lines make way for the controls, the signs stay on what they name.
nonisolated final class LibassRenderer: ASSRenderer, @unchecked Sendable {
    private final class Stage {
        let renderer: OpaquePointer
        var track: UnsafeMutablePointer<ASS_Track>?
        /// The events the track has, by id, and which ones they were.
        var known: [Int: Int] = [:]
        var wasEmpty = true
        var last: [SubtitleSprite] = []

        init?(_ library: OpaquePointer) {
            guard let r = ass_renderer_init(library) else { return nil }
            renderer = r
            ass_set_cache_limits(r, 4000, 64)
            ass_set_hinting(r, ASS_HINTING_NONE)
        }
        func setFonts() { ass_set_fonts(renderer, nil, "PingFang SC", Int32(ASS_FONTPROVIDER_AUTODETECT.rawValue), nil, 1) }
        func reset() {
            if let track { ass_free_track(track) }
            track = nil; known = [:]; wasEmpty = true; last = []
        }
        func end() { reset(); ass_renderer_done(renderer) }
    }

    private let library: OpaquePointer
    private var header: String?
    private let lines: Stage, signs: Stage
    private struct Frame: Equatable { var size = CGSize.zero, pixels: CGFloat = 0, scale: CGFloat = 0, area: CGRect?, lineScale: CGFloat = 1 }
    private var frame = Frame()
    private var area: CGRect?, lineScale: CGFloat = 1
    private(set) var isAnimated = false

    init?() {
        guard let library = ass_library_init() else { return nil }
        ass_set_message_cb(library, { _, _, _, _ in }, nil)
        if let fonts = Self.fontFolder { ass_set_fonts_dir(library, fonts) }
        guard let lines = Stage(library) else { ass_library_done(library); return nil }
        guard let signs = Stage(library) else { lines.end(); ass_library_done(library); return nil }
        self.library = library
        self.lines = lines; self.signs = signs
        lines.setFonts(); signs.setFonts()
    }

    deinit {
        lines.end(); signs.end()
        ass_library_done(library)
    }

    static var fontFolder: String? {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appending(path: "Fonts")
        return url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0.path : nil }
    }

    func open(header: String?, fonts: [AttachedFont]) {
        isAnimated = false
        for s in [lines, signs] { s.reset() }
        ass_clear_fonts(library)
        for f in fonts {
            f.data.withUnsafeBytes { b in
                guard let p = b.bindMemory(to: CChar.self).baseAddress else { return }
                ass_add_font(library, f.name, p, Int32(b.count))
            }
        }
        self.header = header
        for s in [lines, signs] { s.setFonts(); begin(s) }
    }

    /// An empty script with the file's styles.
    private func begin(_ s: Stage) {
        if let t = s.track { ass_free_track(t) }
        s.track = nil; s.known = [:]
        guard let header, let t = ass_new_track(library) else { return }
        s.track = t
        var text = Array(header.utf8CString)
        ass_process_codec_private(t, &text, Int32(text.count - 1))
        ass_set_check_readorder(t, 1)
        // Chinese and Japanese have no spaces: without this a long line runs off
        // the screen. Signs stay as their author set them.
        if s === lines { ass_track_set_feature(t, ASS_FEATURE_WRAP_UNICODE, 1) }
    }

    /// Blur, borders and 3D turns are in the film's pixels.
    func setVideo(_ size: CGSize) {
        for s in [lines, signs] { ass_set_storage_size(s.renderer, Int32(size.width), Int32(size.height)) }
    }

    func setArea(_ area: CGRect?, lineScale: CGFloat) { self.area = area; self.lineScale = lineScale }

    private static let moving = ["\\t(", "\\move(", "\\k", "\\K", "\\fad"]

    func render(_ cues: [SubtitleCue], at time: Double, size: CGSize, pixels: CGFloat, scale: CGFloat) -> [SubtitleSprite]? {
        guard lines.track != nil, size.width > 1, size.height > 1 else { return [] }
        let new = Frame(size: size, pixels: pixels, scale: scale, area: area, lineScale: lineScale), seen = area ?? CGRect(origin: .zero, size: size)
        if frame != new {
            frame = new
            ass_set_frame_size(signs.renderer, Int32(size.width * pixels), Int32(size.height * pixels))
            ass_set_font_scale(signs.renderer, Double(scale))
            // Margins below zero: that much of the film is outside the frame.
            func px(_ v: CGFloat) -> Int32 { Int32((v * pixels).rounded()) }
            ass_set_frame_size(lines.renderer, px(seen.width), px(seen.height))
            ass_set_margins(lines.renderer, -px(seen.minY), -px(size.height - seen.maxY), -px(seen.minX), -px(size.width - seen.maxX))
            ass_set_use_margins(lines.renderer, area == nil ? 0 : 1)
            ass_set_font_scale(lines.renderer, Double(scale * lineScale))
        }
        // The file was read again and says something else under the same id: a
        // track forgets no single event, so it begins anew.
        for s in [lines, signs] where cues.contains(where: { c in s.known[c.id].map { $0 != c.mark } ?? false }) { begin(s) }
        var moves = false
        for c in cues {
            guard case .ass(let e) = c.content else { continue }
            let parts = e.raw.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
            // An effect ("Scroll up;…", "Banner;…") moves as well.
            moves = moves || (parts.count == 9 && (parts[7].contains(";") || Self.moving.contains { parts[8].contains($0) }))
            let s = e.isSign ? signs : lines
            guard let track = s.track, s.known[c.id] == nil else { continue }
            s.known[c.id] = c.mark
            var text = Array(e.raw.utf8CString)
            // Events of no length would never show.
            let length = max(1, Int64(((c.end - c.start) * 1000).rounded()))
            ass_process_chunk(track, &text, Int32(text.count - 1), Int64((c.start * 1000).rounded()), length)
        }
        isAnimated = moves
        var isNew = false
        for s in [signs, lines] {
            var changed: Int32 = 0
            let first = ass_render_frame(s.renderer, s.track, Int64((time * 1000).rounded()), &changed)
            // A track without events always says "changed": nothing after nothing isn't.
            if first == nil ? s.wasEmpty : changed == 0 && !s.wasEmpty { continue }
            s.wasEmpty = first == nil
            s.last = s === signs ? compose(first, height: Int(size.height * pixels), pixels: pixels, areSigns: true, at: .zero)
                : compose(first, height: Int(seen.height * pixels), pixels: pixels, areSigns: false, at: seen.origin)
            isNew = true
        }
        return isNew ? signs.last + lines.last : nil
    }

    /// The masks as pictures: lines in the lower half apart from those above.
    private func compose(_ first: UnsafeMutablePointer<ASS_Image>?, height: Int, pixels: CGFloat, areSigns: Bool, at origin: CGPoint) -> [SubtitleSprite] {
        var groups: [[ASS_Image]] = [[], []]
        var next = first
        while let p = next {
            let i = p.pointee
            if i.w > 0, i.h > 0 { groups[!areSigns && (Int(i.dst_y) + Int(i.h) / 2) * 100 > height * 55 ? 1 : 0].append(i) }
            next = i.next
        }
        return groups.compactMap { group in
            guard let one = group.first else { return nil }
            var (x0, y0, x1, y1) = (one.dst_x, one.dst_y, one.dst_x + one.w, one.dst_y + one.h)
            for i in group { x0 = min(x0, i.dst_x); y0 = min(y0, i.dst_y); x1 = max(x1, i.dst_x + i.w); y1 = max(y1, i.dst_y + i.h) }
            let w = Int(x1 - x0), h = Int(y1 - y0), row = w * 4
            guard let data = CFDataCreateMutable(nil, row * h) else { return nil }
            CFDataSetLength(data, row * h)
            guard let base = CFDataGetMutableBytePtr(data) else { return nil }
            for i in group {
                ass_blend(base + Int(i.dst_y - y0) * row + Int(i.dst_x - x0) * 4, row, i.bitmap, Int(i.stride), i.w, i.h, i.color)
            }
            guard let provider = CGDataProvider(data: data),
                  let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { return nil }
            return SubtitleSprite(image: image, frame: CGRect(x: origin.x + CGFloat(x0) / pixels, y: origin.y + CGFloat(y0) / pixels, width: CGFloat(w) / pixels, height: CGFloat(h) / pixels), isSign: areSigns)
        }
    }
}
