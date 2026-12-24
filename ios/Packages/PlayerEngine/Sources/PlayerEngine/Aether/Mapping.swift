import AetherEngine
import CoreGraphics
import Foundation

/// The engine's values in our own.
enum Mapping {
    static func videoCodec(_ name: String) -> VideoCodec {
        switch name.lowercased() {
        case "h264": .h264
        case "hevc", "h265": .hevc
        case "av1": .av1
        case "vp9": .vp9
        case "vp8": .vp8
        case "mpeg2video": .mpeg2
        case "mpeg4", "msmpeg4v1", "msmpeg4v2", "msmpeg4v3": .mpeg4
        case "vc1", "wmv3": .vc1
        case let other: .other(other)
        }
    }

    static func audioCodec(_ name: String, profile: String? = nil) -> AudioCodec {
        switch name.lowercased() {
        case "aac", "aac_latm": return .aac
        case "ac3": return .ac3
        case "eac3": return .eac3
        case "truehd", "mlp": return .trueHD
        case "dts", "dca":
            let profile = profile?.uppercased() ?? ""
            if profile.contains("MA") { return .dtsHDMasterAudio }
            if profile.contains("HRA") { return .dtsHDHighResolution }
            if profile.contains("EXPRESS") { return .dtsExpress }
            return .dts
        case "flac": return .flac
        case "alac": return .alac
        case "mp3", "mp3float": return .mp3
        case "mp2", "mp2float": return .mp2
        case "opus": return .opus
        case "vorbis": return .vorbis
        case let other where other.hasPrefix("pcm_"): return .pcm
        case let other: return .other(other)
        }
    }

    static func container(_ name: String?, route: VideoRoute) -> Container? {
        guard let name = name?.lowercased() else { return route == .remoteBypass ? .hls : nil }
        let parts = name.split(separator: ",").map(String.init)
        if parts.contains("matroska") { return .matroska }
        if parts.contains("webm") { return .webm }
        if parts.contains("mov") || parts.contains("mp4") { return .mp4 }
        if parts.contains("mpegts") { return .mpegTS }
        if parts.contains("mpeg") { return .mpegPS }
        if parts.contains("avi") { return .avi }
        if parts.contains("flv") { return .flv }
        if parts.contains("asf") { return .wmv }
        if parts.contains("hls") { return .hls }
        if parts.contains("dash") { return .dash }
        if parts.contains("ogg") { return .ogg }
        return .other(name)
    }

    static func range(_ format: VideoFormat) -> DynamicRange {
        switch format {
        case .sdr: .sdr
        case .hdr10: .hdr10
        case .hdr10Plus: .hdr10Plus
        case .dolbyVision: .dolbyVision
        case .hlg: .hlg
        }
    }

    /// The file's own title. The engine makes one up where there is none:
    /// "ENG (aac)", "Track 1 (ac3)".
    static func title(_ track: TrackInfo) -> String {
        let made = "^(Track [0-9]+|\\Q\((track.language ?? "").uppercased())\\E) \\([a-z0-9_]+\\)$"
        return track.name.range(of: made, options: .regularExpression) == nil ? track.name : ""
    }

    static func audioTrack(_ track: TrackInfo) -> AudioTrack {
        let codec = audioCodec(track.codec, profile: track.profile)
        var object: ObjectAudio?
        if track.isAtmos || track.trueHDAtmos == .atmos || track.profile?.contains("Atmos") == true {
            object = .dolbyAtmos
        } else if track.isDTSX {
            object = .dtsX
        }
        return AudioTrack(id: track.id, title: title(track), language: track.language, codec: codec,
                          channels: track.channels, layout: track.channelLayout, sampleRate: track.sampleRate,
                          bitDepth: track.bitsPerSample, bitrate: track.bitrate, objectAudio: object,
                          isDefault: track.isDefault, isCommentary: track.isCommentary,
                          isVisualImpaired: track.isVisualImpaired)
    }

    static func subtitleTrack(_ track: TrackInfo, external: ExternalSubtitle?) -> SubtitleTrack {
        let codec = track.codec.lowercased()
        let kind: SubtitleTrack.Kind
        switch codec {
        case "ass", "ssa": kind = .ass
        case "hdmv_pgs_subtitle", "pgssub", "dvd_subtitle", "dvdsub", "dvb_subtitle", "dvbsub", "xsub": kind = .bitmap
        default: kind = .text
        }
        return SubtitleTrack(id: track.id, title: title(track), language: track.language, kind: kind, codec: codec,
                             isDefault: track.isDefault, isForced: track.isForced,
                             isHearingImpaired: track.isHearingImpaired, external: external,
                             isDrawnBySystem: track.isNativelyRenderedSubtitle)
    }

    static func externalTrack(_ subtitle: ExternalSubtitle) -> ExternalSubtitleTrack {
        ExternalSubtitleTrack(url: subtitle.url, name: subtitle.name, language: subtitle.language,
                              isForced: subtitle.isForced, isHearingImpaired: subtitle.isHearingImpaired,
                              httpHeaders: subtitle.headers, formatHint: subtitle.format)
    }

    /// `raw`: the track delivers ASS events untouched.
    /// `shift` is taken off its times.
    static func cue(_ cue: AetherEngine::SubtitleCue, raw: Bool, shift: Double = 0) -> SubtitleCue {
        func text(_ runs: [SubtitleRun]) -> SubtitleContent {
            .text(SubtitleText(runs: runs, alignment: cue.placement?.alignment, anchor: cue.placement?.position))
        }
        let content: SubtitleContent
        switch cue.body {
        case .text(let string):
            content = raw ? .ass(ASSEvent(raw: string)) : text([SubtitleRun(string)])
        case .richText(let runs):
            content = text(runs.map { run in
                SubtitleRun(run.text, color: run.color.map { SubtitleColor(red: $0.r, green: $0.g, blue: $0.b) },
                            isBold: run.isBold, isItalic: run.isItalic, isUnderlined: run.isUnderlined,
                            isStruckThrough: run.isStruckThrough, fontName: run.fontName,
                            fontSize: run.fontSize.map(Double.init))
            })
        case .image(let image):
            content = .picture(SubtitlePicture(image: image.cgImage, frame: image.position, canvas: image.canvasSize,
                                               isForced: image.isForced))
        }
        return SubtitleCue(id: cue.id, start: cue.startTime - shift, end: cue.endTime - shift, content: content)
    }

    static func chapters(_ chapters: [ChapterInfo], duration: Double) -> [Chapter] {
        chapters.enumerated().map { index, chapter in
            var end = chapter.startSeconds + chapter.durationSeconds
            if chapter.durationSeconds <= 0 {
                end = index + 1 < chapters.count ? chapters[index + 1].startSeconds : max(duration, chapter.startSeconds)
            }
            return Chapter(id: chapter.id, title: chapter.name, start: chapter.startSeconds, end: end)
        }
    }

    static func discTitle(_ title: TitleInfo) -> DiscTitle {
        DiscTitle(id: title.id, name: title.name, duration: title.durationSeconds, chapterCount: title.chapterCount,
                  playlist: title.playlist)
    }

    static func phase(_ progress: StartupProgress?) -> LoadingPhase {
        switch progress?.stage {
        case nil, .connecting: .connecting
        case .openingContainer: .opening
        case .analyzingStreams: .analyzing
        case .preparingDisplay, .selectingRoute, .buildingSession, .preparingPlayback: .preparing
        case .awaitingFirstFrame, .presenting: .firstPicture
        }
    }

    /// `sourceError`: what the app's own source last answered to a read.
    static func failure(_ info: PlaybackErrorInfo?, error: (any Error)?, sourceError: Int?, position: Double?) -> PlaybackFailure {
        if let own = error as? PlaybackFailure { return own }
        var failure = PlaybackFailure(.unknown, detail: info?.message ?? error.map { "\($0)" } ?? "",
                                      position: position,
                                      underlyingDomain: info?.underlyingDomain ?? (error as NSError?)?.domain,
                                      underlyingCode: info?.underlyingCode ?? (error as NSError?)?.code)
        if let error = error as? AetherEngineError {
            switch error {
            case .dolbyVisionUnplayableOnSoftwarePath: failure.code = .dolbyVisionNeedsHardware
            case .encryptedWithoutKey: failure.code = .encrypted
            case .decryptionFailed: failure.code = .wrongKey
            case .noVideoStream, .noAudioStream: failure.code = .unsupportedFormat
            default: break
            }
            if failure.code != .unknown { return failure }
        }
        guard let kind = info?.kind else {
            if let sourceError {
                failure.code = .sourceReadFailed
                failure.sourceCode = sourceError
            }
            return failure
        }
        switch kind {
        case .sourceOpenFailed, .customSourceProbeFailed:
            failure.code = info?.underlyingDomain == NSURLErrorDomain ? .sourceUnreachable : .unsupportedFormat
        case .sourceRefused:
            failure.code = .sourceRefused
            failure.httpStatus = info?.underlyingCode
        case .sourceRateLimited:
            failure.code = .sourceRateLimited
            failure.httpStatus = info?.underlyingCode
        case .sourceCertificateRejected: failure.code = .certificateRejected
        case .sourceFabricatesRanges: failure.code = .sourceNotSeekable
        case .vodSourceFailed: failure.code = .sourceReadFailed
        case .hlsFormatUnsupported, .noPlayableTrackWithinBudget, .hlsPlaylistOnRawLivePath,
             .demuxedAudioLiveUnsupported:
            failure.code = .unsupportedFormat
        case .hlsIngestFailed: failure.code = .sourceReadFailed
        case .liveSourceUnavailable, .liveReloadNeverReady: failure.code = .liveUnavailable
        case .dolbyVisionRequiresHardware: failure.code = .dolbyVisionNeedsHardware
        case .nativeItemFailed, .masterPlaylistRejected, .softwarePipelineFailed, .reloadFailed:
            failure.code = .decodingFailed
        case .audioSessionFailed, .audioTrackSwitchFailed, .audioBridgeProducedNoOutput: failure.code = .audioFailed
        case .storageExhausted: failure.code = .storageFull
        case .encryptedWithoutKey: failure.code = .encrypted
        case .decryptionFailed: failure.code = .wrongKey
        default: break
        }
        // The source gave up: whatever the engine calls the consequence, this is the cause.
        let consequences: Set<PlaybackFailure.Code> = [.unsupportedFormat, .decodingFailed, .sourceReadFailed, .unknown]
        if let sourceError, consequences.contains(failure.code) {
            failure.code = .sourceReadFailed
            failure.sourceCode = sourceError
        }
        return failure
    }

    static func convertedCodec(_ label: String?) -> AudioCodec? {
        guard let out = label?.components(separatedBy: "→").last?.uppercased() else { return nil }
        if out.contains("EAC3") { return .eac3 }
        if out.contains("FLAC") { return .flac }
        if out.contains("PCM") { return .pcm }
        return nil
    }
}
