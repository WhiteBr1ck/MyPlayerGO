import Foundation

public enum ObjectAudio: String, Sendable, Equatable, Codable {
    case dolbyAtmos
    case dtsX
}

public struct AudioTrack: Identifiable, Sendable, Equatable {
    /// The same every time the file is opened: remember this one.
    public var id: Int
    /// As the file calls it; may be empty.
    public var title: String
    public var language: String?
    public var codec: AudioCodec
    public var channels: Int
    /// `5.1(side)`, `7.1`, `stereo` …
    public var layout: String?
    public var sampleRate: Int
    /// 0 where the codec has none.
    public var bitDepth: Int
    /// Bits per second, 0 when the file doesn't say.
    public var bitrate: Int64
    public var objectAudio: ObjectAudio?
    public var isDefault: Bool
    public var isCommentary: Bool
    /// Audio description.
    public var isVisualImpaired: Bool

    public init(id: Int, title: String = "", language: String? = nil, codec: AudioCodec, channels: Int = 2,
                layout: String? = nil, sampleRate: Int = 48000, bitDepth: Int = 0, bitrate: Int64 = 0,
                objectAudio: ObjectAudio? = nil, isDefault: Bool = false, isCommentary: Bool = false,
                isVisualImpaired: Bool = false) {
        self.id = id
        self.title = title
        self.language = language
        self.codec = codec
        self.channels = channels
        self.layout = layout
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.bitrate = bitrate
        self.objectAudio = objectAudio
        self.isDefault = isDefault
        self.isCommentary = isCommentary
        self.isVisualImpaired = isVisualImpaired
    }
}

public struct SubtitleTrack: Identifiable, Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case text
        /// ASS or SSA.
        case ass
        /// PGS, VobSub, DVB: pictures, whose look can't be changed.
        case bitmap
    }

    public var id: Int
    public var title: String
    public var language: String?
    public var kind: Kind
    /// `subrip`, `ass`, `hdmv_pgs_subtitle` …
    public var codec: String
    public var isDefault: Bool
    public var isForced: Bool
    public var isHearingImpaired: Bool
    /// The file it is in, if not in the film's.
    public var external: ExternalSubtitle?
    /// The system draws it (HLS): there are no cues, and position, look and delay
    /// can't be changed.
    public var isDrawnBySystem: Bool

    public init(id: Int, title: String = "", language: String? = nil, kind: Kind = .text, codec: String = "subrip",
                isDefault: Bool = false, isForced: Bool = false, isHearingImpaired: Bool = false,
                external: ExternalSubtitle? = nil, isDrawnBySystem: Bool = false) {
        self.id = id
        self.title = title
        self.language = language
        self.kind = kind
        self.codec = codec
        self.isDefault = isDefault
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.external = external
        self.isDrawnBySystem = isDrawnBySystem
    }
}

public struct Chapter: Identifiable, Sendable, Equatable {
    public var id: Int
    /// May be empty.
    public var title: String
    public var start: Double
    public var end: Double

    public init(id: Int, title: String, start: Double, end: Double) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
    }
}

public struct DiscTitle: Identifiable, Sendable, Equatable {
    /// Its place in the list, longest first. 0 is the main film.
    public var id: Int
    public var name: String
    public var duration: Double
    public var chapterCount: Int
    /// Blu-ray: `00800.mpls`. Remember this one, not `id`.
    public var playlist: String?

    public init(id: Int, name: String, duration: Double, chapterCount: Int, playlist: String? = nil) {
        self.id = id
        self.name = name
        self.duration = duration
        self.chapterCount = chapterCount
        self.playlist = playlist
    }
}
