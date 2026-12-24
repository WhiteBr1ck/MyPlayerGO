import Foundation

/// The full names of what a server says of its files, as the desktop's
/// lib/mediaNames.ts has them.
enum MediaNames {
    static func container(_ c: String) -> String {
        switch c.lowercased().split(separator: ",").first.map(String.init) ?? "" {
        case "mkv", "matroska": "Matroska (MKV)"
        case "webm": "WebM"
        case "mp4", "m4v": "MPEG-4 Part 14 (MP4)"
        case "mov": "QuickTime (MOV)"
        case "mpegts", "ts": "MPEG-2 Transport Stream (TS)"
        case "m2ts": "BDAV MPEG-2 Transport Stream (M2TS)"
        case "avi": "Audio Video Interleave (AVI)"
        case "flv": "Flash Video (FLV)"
        case "asf", "wmv": "Advanced Systems Format (WMV)"
        case "iso": L("media.isoContainer")
        case "bdmv": "Blu-ray (BDMV)"
        case "": ""
        default: c.uppercased()
        }
    }

    static func video(_ codec: String, profile: String) -> String {
        let base = switch codec.lowercased() {
        case "hevc", "h265": "HEVC (H.265)"
        case "h264", "avc": "AVC (H.264)"
        case "av1": "AV1"
        case "vp9": "VP9"
        case "vp8": "VP8"
        case "mpeg2video": "MPEG-2 Video"
        case "mpeg4": "MPEG-4 Part 2"
        case "vc1": "VC-1"
        case "vvc": "VVC (H.266)"
        case "prores": "Apple ProRes"
        case "": L("common.unknown")
        default: codec.uppercased()
        }
        return profile.isEmpty ? base : base + "  " + profile
    }

    static func audio(_ s: API.MSStream) -> String {
        let c = s.codec.lowercased(), all = "\(s.profile) \(s.title) \(s.displayTitle)".lowercased(), p = s.profile.lowercased()
        let atmos = all.contains("atmos") ? " + Dolby Atmos" : ""
        switch c {
        case "truehd", "mlp": return "Dolby TrueHD" + atmos
        case "eac3": return "Dolby Digital Plus (E-AC-3)" + atmos
        case "ac3": return "Dolby Digital (AC-3)"
        case "aac": return s.profile.isEmpty || p == "lc" ? "AAC" : "AAC (\(s.profile))"
        case "flac": return "FLAC"
        case "alac": return "Apple Lossless (ALAC)"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        case "mp3": return "MP3"
        case "mp2": return "MP2"
        case let d where d.hasPrefix("dts") || d == "dca":
            if all.contains("dts:x") || all.contains("dts-x") { return "DTS-HD Master Audio + DTS:X" }
            return p.contains("ma") ? "DTS-HD Master Audio" : p.contains("hra") ? "DTS-HD High Resolution Audio" : "DTS"
        case let d where d.hasPrefix("pcm"): return "PCM"
        case "": return L("common.unknown")
        default: return s.codec.uppercased()
        }
    }

    static func subtitle(_ codec: String) -> String {
        switch codec.lowercased() {
        case "subrip", "srt": "SubRip (SRT)"
        case "ass": "Advanced SubStation Alpha (ASS)"
        case "ssa": "SubStation Alpha (SSA)"
        case "webvtt", "vtt": "WebVTT"
        case "mov_text", "tx3g": "3GPP Timed Text (TX3G)"
        case "hdmv_pgs_subtitle", "pgssub", "pgs": L("media.subPgs")
        case "dvd_subtitle", "dvdsub": L("media.subVobsub")
        case "dvb_subtitle", "dvbsub": L("media.subDvb")
        default: codec.uppercased()
        }
    }

    static func channels(_ n: Int, layout: String) -> String {
        switch n {
        case 8...: L("media.ch71")
        case 7: L("media.ch61")
        case 6: L("media.ch51")
        case 2: L("media.chStereo")
        case 1: L("media.chMono")
        case 0: layout
        default: L("media.chN", ["n": n])
        }
    }

    static func range(_ s: API.MSStream) -> String {
        let t = (s.videoRangeType.isEmpty ? s.videoRange : s.videoRangeType).lowercased(), tr = s.colorTransfer.lowercased()
        let profile = s.dvProfile > 0 ? s.dvProfile : t.contains("dovi") || t.contains("dolby") ? 8 : 0
        if profile > 0 {
            let hlg = tr.contains("b67") || t.contains("hlg"), pq = tr.contains("2084") || tr.isEmpty || t.contains("hdr")
            return range(profile: profile, hlg: hlg, pq: pq)
        }
        if t.contains("hdr10plus") || t.contains("hdr10+") { return L("media.hdr10plusFull") }
        if t.contains("hdr") || tr.contains("2084") { return L("media.hdr10Full") }
        if t.contains("hlg") || tr.contains("b67") { return L("media.hlgFull") }
        return L("media.sdrFull")
    }

    static func range(profile: Int, hlg: Bool, pq: Bool) -> String {
        let key: String? = switch profile { case 4: "P4"; case 5: "P5"; case 7: "P7"; case 8: hlg ? "P84" : pq ? "P81" : "P82"; case 9: "P9"; case 10: "P10"; default: nil }
        return key.map { L("media.dv" + $0, ["lv": ""]) } ?? "Dolby Vision Profile \(profile)"
    }

    static func gamut(_ p: String) -> String {
        switch p.lowercased() {
        case "bt2020": "BT.2020"
        case "bt709": "BT.709"
        case "smpte170m", "bt470bg", "bt601": "BT.601"
        case "smpte432": "Display P3"
        case "smpte431": "DCI-P3"
        default: p.uppercased()
        }
    }

    static func rate(_ b: Int) -> String { b >= 1_000_000 ? String(format: "%.1f Mbps", Double(b) / 1e6) : "\(Int((Double(b) / 1000).rounded())) kbps" }

    /// Names of versions side by side: those that sound the same say more, until
    /// each is another.
    static func distinct(_ names: [String], _ more: [[String]]) -> [String] {
        var out = names
        for step in 0..<(more.map(\.count).max() ?? 0) {
            let count = out.reduce(into: [:]) { $0[$1, default: 0] += 1 }
            guard count.values.contains(where: { $0 > 1 }) else { break }
            for n in out.indices where count[out[n]]! > 1 && step < more[n].count && !more[n][step].isEmpty { out[n] += " " + more[n][step] }
        }
        return out
    }

    /// A track in a menu: its name, then what it is.
    static func track(_ s: API.MSStream) -> String {
        let lang = PlayerText.language(s.language)
        let name = s.title.isEmpty ? lang ?? L("ms.unknownLang") : s.title
        return name
    }
    static func trackDetail(_ s: API.MSStream) -> String {
        let lang = PlayerText.language(s.language)
        let what = s.type == "Audio" ? [audio(s), channels(s.channels, layout: s.channelLayout)] : [subtitle(s.codec), s.isForced ? L("media.flagForced") : "", s.isExternal ? L("media.flagExternal") : ""]
        return ([s.title.isEmpty || lang == s.title ? "" : lang ?? ""] + what).filter { !$0.isEmpty }.joined(separator: "  ")
    }

    /// What the name of a file says of it, until the file itself has: "2160p",
    /// "DV", "TrueHD.7.1.Atmos".
    static func features(ofFile item: API.MediaItem) -> [Feature] {
        let n = MetaStore.fileName(item.path).lowercased()
        func has(_ p: String) -> Bool { n.range(of: "(?<![a-z0-9])(?:\(p))(?![a-z0-9])", options: .regularExpression) != nil }
        var out: [Feature] = []
        if has("imax") { out.append(.imax) }
        if has("4320p|8k") { out.append(Feature.resolution(7680, 4320)!) } else if has("2160p|4k|uhd") { out.append(Feature.resolution(3840, 2160)!) }
        else if has("1080[pi]") { out.append(Feature.resolution(1920, 1080)!) } else if has("720p") { out.append(Feature.resolution(1280, 720)!) }
        if has("dv|dovi|dolby[ ._-]?vision") { out.append(.dolbyVision) } else if has("hdr10\\+|hdr10plus|hdr10p") { out.append(.hdr10plus) }
        else if has("hdr10|hdr") { out.append(.hdr10) } else if has("hlg") { out.append(.hlg) }
        if has("dts[ ._-]?x") { out.append(.dtsx) } else if n.contains("atmos") { out.append(.atmos) } else if has("truehd") { out.append(.truehd) }
        else if has("dts[ ._-]?hd[ ._-]?ma|dts[ ._-]?hd") { out.append(.dtshd) } else if has("ddp[0-9]?|dd\\+[0-9]?|e-?ac-?3") { out.append(.digitalPlus) } else if has("dts") { out.append(.dts) } else if has("dd[0-9]?|ac-?3") { out.append(.digital) }
        if n.range(of: "7[. ]1(?![0-9])", options: .regularExpression) != nil { out.append(.init(.channels, "7.1")) } else if n.range(of: "5[. ]1(?![0-9])", options: .regularExpression) != nil { out.append(.init(.channels, "5.1")) }
        return out
    }
}
