import Foundation
import PlayerEngine

/// What the engine says in structured form, in words: full names, as the
/// desktop's media information has them.
enum PlaybackText {
    static func failure(_ f: PlaybackFailure, server: String?) -> String {
        if let server, !server.isEmpty, f.code == .sourceReadFailed || f.code == .sourceUnreachable { return server }
        let key = switch f.code {
        case .sourceUnreachable: "unreachable"
        case .sourceRefused: "refused"
        case .sourceRateLimited: "rateLimited"
        case .certificateRejected: "certificate"
        case .sourceReadFailed: "readFailed"
        case .unsupportedFormat: "format"
        case .dolbyVisionNeedsHardware: "dolbyVision"
        case .decodingFailed: "decoding"
        case .encrypted, .wrongKey: "encrypted"
        case .storageFull: "storage"
        case .audioFailed: "audio"
        case .liveUnavailable: "live"
        case .sourceNotSeekable: "notSeekable"
        case .simulatorCannotDecode: "simulator"
        case .nothingLoaded, .unknown: "unknown"
        }
        let text = L("playback.error.\(key)")
        return f.httpStatus.map { "\(text) (HTTP \($0))" } ?? text
    }

    static func name(_ c: VideoCodec) -> String {
        switch c {
        case .h264: "AVC (H.264)"
        case .hevc: "HEVC (H.265)"
        case .av1: "AV1"
        case .vp9: "VP9"
        case .vp8: "VP8"
        case .mpeg2: "MPEG-2"
        case .mpeg4: "MPEG-4 Part 2"
        case .vc1: "VC-1"
        case .other(let s): s.uppercased()
        }
    }

    static func name(_ c: AudioCodec) -> String {
        switch c {
        case .aac: "AAC"
        case .ac3: "Dolby Digital (AC-3)"
        case .eac3: "Dolby Digital Plus (E-AC-3)"
        case .trueHD: "Dolby TrueHD"
        case .dts: "DTS"
        case .dtsHDHighResolution: "DTS-HD High Resolution Audio"
        case .dtsHDMasterAudio: "DTS-HD Master Audio"
        case .dtsExpress: "DTS Express"
        case .flac: "FLAC"
        case .alac: "Apple Lossless (ALAC)"
        case .mp3: "MP3"
        case .mp2: "MP2"
        case .opus: "Opus"
        case .vorbis: "Vorbis"
        case .pcm: "PCM"
        case .other(let s): s.uppercased()
        }
    }

    static func audio(_ t: AudioTrack) -> String {
        let base = name(t.codec)
        return switch t.objectAudio {
        case .dolbyAtmos: base + " + Dolby Atmos"
        case .dtsX: "DTS:X"
        case nil: base
        }
    }

    static func channels(_ n: Int, layout: String?) -> String {
        if let layout, let r = layout.range(of: #"^\d\.\d(\.\d)?"#, options: .regularExpression) { return String(layout[r]) }
        return switch n { case 1: "1.0"; case 2: "2.0"; case 6: "5.1"; case 7: "6.1"; case 8: "7.1"; default: "\(n)" }
    }

    static func dynamicRange(_ v: VideoDetails) -> String {
        switch v.dynamicRange {
        case .sdr: return "SDR"
        case .hdr10: return "HDR10"
        case .hdr10Plus: return "HDR10+"
        case .hlg: return "HLG"
        case .dolbyVision:
            guard let d = v.dolbyVision else { return "Dolby Vision" }
            var s = "Dolby Vision Profile \(d.profile)"
            if d.profile == 8 || d.profile == 10, let id = d.compatibilityID { s += ".\(id)" }
            if let el = d.enhancementLayer { s += " " + el.rawValue.uppercased() }
            return s
        }
    }

    /// What really happens to a Profile 7 film, no more than is known.
    static func profile7(_ p: PlaybackStatistics.Profile7) -> String {
        switch p {
        case .melAsProfile81: L("playback.p7.mel")
        case .felFolded(let f):
            switch f {
            case .active: L("playback.p7.fold")
            case .paused: L("playback.p7.foldPaused")
            case .failed: L("playback.p7.foldFailed")
            case .unknown: L("playback.p7.foldUnknown")
            }
        case .felAsProfile81: L("playback.p7.fel81")
        case .dualLayer: L("playback.p7.dual")
        case .profile81: L("playback.p7.p81")
        case .baseLayer: L("playback.p7.base")
        }
    }

    /// The film's picture in the terms of the backend's snapshot.
    static func fill(_ d: MediaDetails, _ set: (Int?, Int?, String?, String?, Int?, Double?) -> Void) {
        guard let v = d.video else { return }
        set(v.width, v.height, name(v.codec), dynamicRange(v), v.dolbyVision?.profile, v.frameRate)
    }
}
