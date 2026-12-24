import Foundation

/// Where the media comes from.
public enum MediaSource: Sendable {
    /// Bytes of the app's own. `name` is the file's name: only its extension is used,
    /// to tell a disc image from a film.
    case bytes(any ByteSource, name: String)
    case url(URL, headers: [String: String] = [:], userAgent: String? = nil)
    case discFolder(any DiscFolder)
    case file(URL)
    case live(URL, headers: [String: String] = [:], userAgent: String? = nil)
}

/// What to do with a film whose Dolby Vision Profile 7 has a full enhancement layer (FEL).
public enum FELHandling: String, Sendable, CaseIterable, Codable {
    /// Profile 8.1, with the enhancement layer's brightness folded into its curves.
    case curveFold
    /// Plain Profile 8.1, without the enhancement layer.
    case profile81
    /// Both layers composed. Only in a build with `MPG_DUAL_LAYER`; elsewhere, and
    /// where the device can't do it, the film plays as with `curveFold`.
    case dualLayer

    /// The ones this build can do.
    public static var available: [FELHandling] {
        #if MPG_DUAL_LAYER
        [.curveFold, .profile81, .dualLayer]
        #else
        [.curveFold, .profile81]
        #endif
    }
}

/// Which track a film starts with.
public enum TrackChoice: Sendable, Equatable {
    /// The one the file marks as its default. For subtitles: none.
    case automatic
    /// None. Only for subtitles.
    case off
    /// A track by its `id`, as remembered from an earlier playback of the same file.
    case track(Int)
    /// The first language that has a track (BCP 47 or ISO 639), best first.
    case languages([String])
}

/// How much is read ahead.
public enum BufferSize: Sendable, Equatable {
    /// About 40 seconds.
    case standard
    /// About this many seconds. The space on the device still limits it.
    case seconds(Double)
    /// As much as the space allows.
    case maximum
}

/// A subtitle in a file of its own.
public struct ExternalSubtitle: Sendable, Equatable, Hashable {
    public var url: URL
    public var name: String?
    public var language: String?
    public var isForced: Bool
    public var isHearingImpaired: Bool
    /// nil: those of the film, if it comes from the same server.
    public var headers: [String: String]?
    /// `srt`, `ass`, `vtt`, `sup` … when the address doesn't end in it.
    public var format: String?

    public init(url: URL, name: String? = nil, language: String? = nil, isForced: Bool = false,
                isHearingImpaired: Bool = false, headers: [String: String]? = nil, format: String? = nil) {
        self.url = url
        self.name = name
        self.language = language
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.headers = headers
        self.format = format
    }
}

public struct PlaybackRequest: Sendable {
    public var source: MediaSource
    /// For Now Playing, until `nowPlaying` says more.
    public var title: String?
    public var startPosition: Double = 0
    /// False: stop at the first picture.
    public var startsPlaying = true

    public var audio: TrackChoice = .automatic
    public var subtitle: TrackChoice = .automatic
    public var externalSubtitles: [ExternalSubtitle] = []
    /// ASS and SSA tracks deliver their events untouched (`SubtitleContent.ass`), for a
    /// renderer such as libass. False: text with the styling that `SubtitleRun` has.
    public var keepsASSMarkup = false

    /// Playback speed. A new film starts with this one, not with that of the last.
    public var rate: Double = 1
    public var felHandling: FELHandling = .curveFold
    /// Sound AVPlayer doesn't take (TrueHD, DTS) goes out as lossless FLAC, not as
    /// E-AC-3. For a receiver or a cable that takes multichannel PCM.
    public var prefersLosslessAudio = false
    public var buffer: BufferSize = .standard
    /// Seconds; positive: the sound comes later.
    public var audioDelay: Double = 0
    /// Seconds; positive: the subtitles come later.
    public var subtitleDelay: Double = 0

    /// Sound only, no picture.
    public var audioOnly = false
    /// How far back a live channel can be rewound. nil: not at all.
    public var liveRewindSeconds: Double?
    /// Used when the file has no chapters of its own.
    public var chapters: [Chapter] = []

    /// The disc title (`DiscTitle.id`) and, for Blu-ray, its playlist (`00800.mpls`),
    /// which wins and is what to remember.
    public var discTitle: Int?
    public var discPlaylist: String?

    public init(source: MediaSource, title: String? = nil, startPosition: Double = 0) {
        self.source = source
        self.title = title
        self.startPosition = startPosition
    }
}
