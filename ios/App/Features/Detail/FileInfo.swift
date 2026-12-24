import PlayerEngine
import SwiftUI

nonisolated extension Feature {
    /// What a file is proud of: its picture and the best of its sounds. The
    /// name helps where the bytes can't say it.
    static func of(_ d: MediaDetails, name: String) -> [Feature] {
        var out: [Feature] = []
        if name.localizedCaseInsensitiveContains("imax") { out.append(.imax) }
        if let v = d.video {
            if let r = resolution(v.width, v.height) { out.append(r) }
            switch v.dynamicRange {
            case .sdr: break
            case .hdr10: out.append(.hdr10)
            case .hdr10Plus: out.append(.hdr10plus)
            case .hlg: out.append(.hlg)
            case .dolbyVision:
                // "Dolby Vision Profile 8.1": the badge says VISION 8.1.
                let full = PlaybackText.dynamicRange(v)
                out.append(.init(.dolbyVision, "VISION" + (full.components(separatedBy: "Profile").dropFirst().first ?? ""), title: full))
            }
        }
        let best = d.audio.enumerated().max { (rank($0.element), $0.element.channels, -$0.offset) < (rank($1.element), $1.element.channels, -$1.offset) }
        if let (n, a) = best {
            // Atmos that wasn't found isn't disproved.
            let named = (a.codec == .eac3 || a.codec == .trueHD) && (a.title.localizedCaseInsensitiveContains("atmos") || n == 0 && name.localizedCaseInsensitiveContains("atmos"))
            let codec = switch a.codec { case .eac3: "eac3"; case .trueHD: "truehd"; case .ac3: "ac3"; case .dts, .dtsHDHighResolution, .dtsHDMasterAudio, .dtsExpress: "dts"; default: "" }
            let says = a.objectAudio == .dolbyAtmos || named ? "atmos" : a.objectAudio == .dtsX ? "dts:x" : a.codec == .dtsHDMasterAudio ? "ma" : ""
            out += sound(codec: codec, profile: says, channels: a.channels)
        }
        if let v = d.video, v.width > v.height, let r = ratio(v.width, v.height) { out.append(r) }
        return out
    }

    private static func rank(_ a: AudioTrack) -> Int {
        if a.isCommentary || a.isVisualImpaired { return 0 }
        if a.objectAudio != nil { return 5 }
        return switch a.codec { case .trueHD, .dtsHDMasterAudio: 4; case .eac3, .dts, .dtsHDHighResolution: 3; case .ac3: 2; default: 1 }
    }
}

extension MediaInfoSection {
    /// A file: what the list knows of it at once, the rest once it was read.
    init(file: API.MediaItem, details d: MediaDetails?, layout: DetailLayout, target: MediaInfoTarget? = nil) {
        self.layout = layout; self.target = target
        name = MetaStore.fileName(file.path)
        let container = d?.container.map { c in
            // The ending tells apart what the bytes don't: MP4 and MOV, TS and M2TS.
            let ending = MediaNames.container((file.path as NSString).pathExtension)
            return switch c { case .mp4, .mpegTS: ending.isEmpty ? PlayerText.name(c) : ending; default: PlayerText.name(c) }
        }
        let size = file.sizeBytes > 0 ? file.sizeBytes : Int(d?.fileSize ?? 0)
        let isDisc = file.hasBlurayMenu || file.path.lowercased().hasSuffix(".iso")
        cards = [Card(id: "file", title: L("detail.fileInfo"), rows: [
            (L("detail.container"), isDisc ? MediaNames.container(file.path.lowercased().hasSuffix(".iso") ? "iso" : "bdmv") : container ?? MediaNames.container(file.container.isEmpty ? (file.path as NSString).pathExtension : file.container)),
            (L("detail.size"), size > 0 ? Bytes.text(size) : ""),
            (L("detail.length"), (d?.duration ?? 0) > 0 ? PlayerText.time(d!.duration) : ""),
            (L("ms.streamBitrate"), (d?.bitrate ?? 0) > 0 ? MediaNames.rate(Int(d!.bitrate!)) : ""),
        ])]
        let whole = isDisc ? MediaNames.container(file.path.lowercased().hasSuffix(".iso") ? "iso" : "bdmv") : container ?? MediaNames.container(file.container.isEmpty ? (file.path as NSString).pathExtension : file.container)
        defer { lines.append(Self.file(whole, size, d?.duration ?? 0, Int(d?.bitrate ?? 0))) }
        guard let d else { return }
        if let v = d.video {
            lines.append(.init(id: "video", icon: .film, label: L("ms.streamVideo"), main: "\(v.width) × \(v.height)  " + Self.short(PlayerText.range(v)),
                               more: [Self.short(PlaybackText.name(v.codec)), v.bitDepth.map { "\($0) bit" } ?? "", v.frameRate.map { String(format: "%.5g fps", $0) } ?? ""]))
        }
        lines += Self.sounds(d.audio.map { (PlayerText.name($0), Self.short(PlaybackText.audio($0)), Self.short(MediaNames.channels($0.channels, layout: $0.layout ?? "")), $0.isDefault) })
        lines += Self.words(d.subtitles.map { PlayerText.language($0.language) ?? PlayerText.name($0) })
        if let v = d.video {
            cards.append(Card(id: "video", title: L("ms.streamVideo"), rows: [
                (L("ms.streamCodec"), [PlaybackText.name(v.codec), v.profile ?? ""].filter { !$0.isEmpty }.joined(separator: "  ")),
                (L("ms.streamRes"), "\(v.width) × \(v.height)"),
                (L("ms.streamRange"), PlayerText.range(v)),
                (L("ms.streamAspect"), Feature.ratio(v.width, v.height)?.label ?? "16:9"),
                (L("ms.streamBitDepth"), v.bitDepth.map { "\($0) bit" } ?? ""),
                (L("ms.streamGamut"), PlayerText.color(v.primaries) ?? ""),
                (L("ms.streamFps"), v.frameRate.map { String(format: "%.5g fps", $0) } ?? ""),
            ]))
        }
        for t in d.audio {
            cards.append(Card(id: "audio\(t.id)", title: PlayerText.name(t), tag: t.isDefault && d.audio.count > 1 ? L("media.flagDefault") : "", rows: [
                (L("detail.language"), t.title.isEmpty ? "" : PlayerText.language(t.language) ?? ""),
                (L("ms.streamCodec"), PlaybackText.audio(t)),
                (L("ms.streamChannels"), MediaNames.channels(t.channels, layout: t.layout ?? "")),
                (L("ms.streamSampleRate"), t.sampleRate > 0 ? String(format: "%g kHz", Double(t.sampleRate) / 1000) + (t.bitDepth > 0 ? "  \(t.bitDepth) bit" : "") : ""),
                (L("ms.streamBitrate"), t.bitrate > 0 ? MediaNames.rate(Int(t.bitrate)) : ""),
            ]))
        }
        if !d.subtitles.isEmpty {
            cards.append(Card(id: "subtitles", title: L("ms.subtitlesCount", ["count": d.subtitles.count]), rows: d.subtitles.map { t in
                let flags = [t.isForced ? L("media.flagForced") : "", t.isDefault ? L("media.flagDefault") : ""]
                return (PlayerText.name(t), ([t.title.isEmpty ? "" : PlayerText.language(t.language) ?? "", MediaNames.subtitle(t.codec)] + flags).filter { !$0.isEmpty && $0 != PlayerText.name(t) }.joined(separator: "  "))
            }))
        }
    }
}
