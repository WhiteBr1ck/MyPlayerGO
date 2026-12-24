import CoreGraphics
import Foundation

public enum VideoCodec: Sendable, Equatable, Hashable {
    case h264, hevc, av1, vp9, vp8, mpeg2, mpeg4, vc1
    case other(String)
}

public enum AudioCodec: Sendable, Equatable, Hashable {
    case aac, ac3, eac3, trueHD
    /// DTS, by what the file says it is.
    case dts, dtsHDHighResolution, dtsHDMasterAudio, dtsExpress
    case flac, alac, mp3, mp2, opus, vorbis, pcm
    case other(String)
}

public enum Container: Sendable, Equatable, Hashable {
    case matroska, webm, mp4, mpegTS, mpegPS, avi, flv, wmv, hls, dash, ogg
    case other(String)
}

public enum DynamicRange: String, Sendable, Equatable, Codable {
    case sdr, hdr10, hdr10Plus, hlg, dolbyVision
}

public struct DolbyVisionInfo: Sendable, Equatable {
    public enum EnhancementLayer: String, Sendable, Equatable {
        /// Minimal: it changes nothing in the picture.
        case mel
        /// Full.
        case fel
    }

    public var profile: Int
    /// nil when it couldn't be read.
    public var level: Int?
    /// What the base layer is on its own: 1 HDR10, 2 SDR, 4 HLG, 6 HDR10 of a Blu-ray, 0 nothing.
    public var compatibilityID: Int?
    /// Only for Profile 7, and nil until it is known.
    public var enhancementLayer: EnhancementLayer?

    public init(profile: Int, level: Int? = nil, compatibilityID: Int? = nil, enhancementLayer: EnhancementLayer? = nil) {
        self.profile = profile
        self.level = level
        self.compatibilityID = compatibilityID
        self.enhancementLayer = enhancementLayer
    }
}

public struct VideoDetails: Sendable, Equatable {
    public enum Scan: String, Sendable, Equatable { case progressive, interlaced }

    public var codec: VideoCodec
    /// `Main 10`, `High` …
    public var profile: String?
    /// As coded, in pixels.
    public var width: Int
    public var height: Int
    /// As it is shown, the shape of the pixels counted in.
    public var displaySize: CGSize
    public var frameRate: Double?
    /// Bits per second, 0 when it isn't known.
    public var bitrate: Int64
    public var bitDepth: Int?
    /// `yuv420p10le` …
    public var pixelFormat: String?
    /// In FFmpeg's names: `bt2020`, `smpte2084`, `bt2020nc`, `tv`. nil where the file doesn't say.
    public var primaries: String?
    public var transfer: String?
    public var matrix: String?
    public var range: String?
    public var scan: Scan?
    /// What the file carries, whatever the display makes of it.
    public var dynamicRange: DynamicRange
    public var dolbyVision: DolbyVisionInfo?

    public init(codec: VideoCodec, profile: String? = nil, width: Int, height: Int, displaySize: CGSize? = nil,
                frameRate: Double? = nil, bitrate: Int64 = 0, bitDepth: Int? = nil, pixelFormat: String? = nil,
                primaries: String? = nil, transfer: String? = nil, matrix: String? = nil, range: String? = nil,
                scan: Scan? = nil, dynamicRange: DynamicRange = .sdr, dolbyVision: DolbyVisionInfo? = nil) {
        self.codec = codec
        self.profile = profile
        self.width = width
        self.height = height
        self.displaySize = displaySize ?? CGSize(width: width, height: height)
        self.frameRate = frameRate
        self.bitrate = bitrate
        self.bitDepth = bitDepth
        self.pixelFormat = pixelFormat
        self.primaries = primaries
        self.transfer = transfer
        self.matrix = matrix
        self.range = range
        self.scan = scan
        self.dynamicRange = dynamicRange
        self.dolbyVision = dolbyVision
    }
}

/// What the file is. What the player makes of it is in `PlaybackStatistics`.
public struct MediaDetails: Sendable, Equatable {
    public var container: Container?
    public var duration: Double
    /// In bytes, when the source knows.
    public var fileSize: Int64?
    /// Of the whole file, in bits per second: size by duration, else the sum of the tracks.
    public var bitrate: Int64?
    public var video: VideoDetails?
    public var audio: [AudioTrack]
    public var subtitles: [SubtitleTrack]
    /// Tags of a music file.
    public var title: String?
    public var artist: String?
    public var album: String?
    public var artwork: Data?

    public init(container: Container? = nil, duration: Double = 0, fileSize: Int64? = nil, bitrate: Int64? = nil,
                video: VideoDetails? = nil, audio: [AudioTrack] = [], subtitles: [SubtitleTrack] = [],
                title: String? = nil, artist: String? = nil, album: String? = nil, artwork: Data? = nil) {
        self.container = container
        self.duration = duration
        self.fileSize = fileSize
        self.bitrate = bitrate
        self.video = video
        self.audio = audio
        self.subtitles = subtitles
        self.title = title
        self.artist = artist
        self.album = album
        self.artwork = artwork
    }
}
