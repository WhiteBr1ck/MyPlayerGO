import CoreGraphics
import Foundation
import UIKit

public enum SeekMode: Sendable {
    /// At the position itself.
    case exact
    /// Where the decoder gets to soonest, near the position. Most films are exact either way.
    case fast
}

public enum KeyframeDirection: Sendable { case previous, next }

public enum PictureAspect: String, Sendable, CaseIterable, Codable {
    /// The whole picture.
    case fit
    /// The whole screen; what doesn't fit is cut off.
    case fill
}

public enum SubtitleSlot: Sendable { case primary, secondary }

public struct PictureInPictureState: Sendable, Equatable {
    /// The device can, and the film too.
    public var isPossible = false
    public var isActive = false

    public init(isPossible: Bool = false, isActive: Bool = false) {
        self.isPossible = isPossible
        self.isActive = isActive
    }
}

public struct AirPlayState: Sendable, Equatable {
    /// The sound goes to an AirPlay device.
    public var isActive = false
    /// The picture too.
    public var showsPicture = false
    /// Its name.
    public var routeName: String?
    /// The picture stays here but could go there: `movePictureToAirPlay()`.
    public var canMovePicture = false

    public init(isActive: Bool = false, showsPicture: Bool = false, routeName: String? = nil, canMovePicture: Bool = false) {
        self.isActive = isActive
        self.showsPicture = showsPicture
        self.routeName = routeName
        self.canMovePicture = canMovePicture
    }
}

/// For the lock screen and Control Center. The player adds the time and the speed.
public struct NowPlayingItem {
    public var title: String
    /// Series and episode, or the artist.
    public var subtitle: String?
    public var album: String?
    public var artwork: UIImage?

    public init(title: String, subtitle: String? = nil, album: String? = nil, artwork: UIImage? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.album = album
        self.artwork = artwork
    }
}

/// A button on the lock screen, in Control Center or on headphones.
public enum RemoteCommand: Sendable, Equatable {
    case play, pause, togglePlayPause
    /// Negative: back.
    case skip(Double)
    case seek(to: Double)
    case next, previous
}

/// A scrub in progress.
public struct ScrubState {
    /// Under the finger.
    public var position: Double
    /// The last still there was, not always of `position`.
    public var still: Still?
}

/// The player. One object for the whole life of the app: load one film after the other.
///
/// Everything is observed by SwiftUI. What changes all the time is apart: `timeline`,
/// `subtitles` and `statistics`. No text for the user comes from here.
@MainActor
public protocol PlaybackEngine: AnyObject, Observable {
    // MARK: State

    var state: PlaybackState { get }
    /// What the user wants, whatever the player waits for: this is what the play button shows.
    var wantsToPlay: Bool { get }
    /// The film loaded, or being loaded. Stays after a failure, for another try.
    var request: PlaybackRequest? { get }
    var timeline: PlaybackTimeline { get }
    /// The position at this moment. Not observed: for a clock of one's own.
    var currentPosition: Double { get }
    /// There is a picture of this film. Until then `PlayerSurface` is transparent.
    var hasPicture: Bool { get }
    var canSeek: Bool { get }

    // MARK: Loading

    /// Opens a film and plays it from `startPosition`. Ends the one before. Throws a
    /// `PlaybackFailure`, which is also in `state`, or a `CancellationError` when
    /// another `load` or `stop` came in between: that one is no failure.
    func load(_ request: PlaybackRequest) async throws
    func stop()
    /// Opens the same film again where it is, with its tracks, speed, delays and
    /// pause. Also after a failure.
    func reload() async throws

    // MARK: Transport

    /// After the end: from the start.
    func play()
    func pause()
    func togglePlayPause()
    /// True when it got there, false when another seek came in between or it couldn't.
    @discardableResult
    func seek(to position: Double, mode: SeekMode) async -> Bool
    /// Live: to now.
    func seekToLive() async
    /// To the keyframe before or after. Returns where that is, or nil if there is none.
    @discardableResult
    func step(to direction: KeyframeDirection) async -> Double?
    /// Pitch is kept. Clamped to `rateRange`. Doesn't start a paused film.
    var rate: Double { get set }
    var rateRange: ClosedRange<Double> { get }

    // MARK: Scrubbing

    /// Not nil while the user scrubs. Playback goes on beneath, unless it was paused.
    var scrub: ScrubState? { get }
    func beginScrub()
    func moveScrub(to position: Double)
    /// `commit`: go there. Otherwise all stays as it was.
    func endScrub(commit: Bool) async
    /// Stills for any position, for a list of chapters for example.
    var thumbnails: ThumbnailProvider { get }

    // MARK: Sound

    /// 0...1, apart from the volume of the device.
    var volume: Double { get set }
    var isMuted: Bool { get set }
    /// Seconds, -2...2. Positive: later. A change costs a short pause of the picture.
    var audioDelay: Double { get set }
    var audioTracks: [AudioTrack] { get }
    var selectedAudioTrack: Int? { get }
    func selectAudioTrack(_ id: Int)

    // MARK: Subtitles

    var subtitleTracks: [SubtitleTrack] { get }
    var selectedSubtitleTrack: Int? { get }
    var selectedSecondarySubtitleTrack: Int? { get }
    /// nil: none.
    func selectSubtitleTrack(_ id: Int?, for slot: SubtitleSlot)
    /// Adds a file while the film plays. It isn't selected by that.
    @discardableResult
    func addSubtitle(_ subtitle: ExternalSubtitle) -> SubtitleTrack?
    func removeSubtitle(_ id: Int)
    /// Reads an added file again after it has changed. Its lines stay on the screen
    /// until the new ones are there. The track has another id afterwards.
    @discardableResult
    func reloadSubtitle(_ id: Int) -> SubtitleTrack?
    var subtitles: SubtitleFeed { get }
    var secondarySubtitles: SubtitleFeed { get }
    /// Seconds, -60...60. Positive: later.
    var subtitleDelay: Double { get set }
    /// The time of the cues that belong on the screen at this moment: the position less
    /// the delay. Not observed: for a renderer that draws every frame.
    var subtitleTime: Double { get }
    /// Fonts in the film's file, only with `keepsASSMarkup`. They come after the first picture.
    var attachedFonts: [AttachedFont] { get }
    /// No more fonts will come.
    var attachedFontsAreComplete: Bool { get }

    // MARK: Chapters and discs

    var chapters: [Chapter] { get }
    func seek(to chapter: Chapter) async
    var discTitles: [DiscTitle] { get }
    var selectedDiscTitle: Int? { get }
    func selectDiscTitle(_ id: Int)

    // MARK: Picture

    var aspect: PictureAspect { get set }
    var felHandling: FELHandling { get }
    /// Reloads where the film is, if it makes a difference for this one.
    func setFELHandling(_ handling: FELHandling) async throws
    /// The picture on the screen in the size of the film, without subtitles.
    func captureFrame() async -> CGImage?

    // MARK: Picture in Picture, AirPlay

    var pictureInPicture: PictureInPictureState { get }
    func startPictureInPicture()
    func stopPictureInPicture()
    /// Starts by itself when the user leaves the app while a film plays.
    var startsPictureInPictureAutomatically: Bool { get set }
    /// The user wants back from the small window: show the player, then return.
    var onRestoreInterface: (@MainActor () async -> Void)? { get set }
    var airPlay: AirPlayState { get }
    func movePictureToAirPlay()

    // MARK: Background

    /// The sound goes on when the app leaves the screen. Needs the `audio` background mode.
    var playsInBackground: Bool { get set }
    /// Call these when the scene goes to the background and when it is active again.
    func willBackground()
    func didForeground()

    // MARK: Now Playing

    /// The player publishes it, and nobody else may. nil: `PlaybackRequest.title`.
    var nowPlaying: NowPlayingItem? { get set }
    /// Sees every remote command first. True: it was dealt with.
    var onRemoteCommand: (@MainActor (RemoteCommand) -> Bool)? { get set }
    /// The distance of the skip buttons.
    var remoteSkipInterval: Double { get set }
    /// With one of them set there are buttons for the next and previous film, not for skipping.
    func setRemoteQueue(next: (@MainActor @Sendable () -> Void)?, previous: (@MainActor @Sendable () -> Void)?)

    // MARK: Information

    var details: MediaDetails? { get }
    var statistics: PlaybackStatistics? { get }

    // MARK: For PlayerSurface

    func attach(_ surface: PlayerSurfaceView)
    func detach(_ surface: PlayerSurfaceView)
}

public extension PlaybackEngine {
    @discardableResult
    func seek(to position: Double) async -> Bool { await seek(to: position, mode: .exact) }

    func selectSubtitleTrack(_ id: Int?) { selectSubtitleTrack(id, for: .primary) }

    /// From where the film is, or from where the last skip was going.
    func skip(by seconds: Double) async {
        await seek(to: max(0, currentPosition + seconds), mode: .exact)
    }

    /// The chapter at a position.
    func chapter(at position: Double) -> Chapter? {
        chapters.last { $0.start <= position + 0.01 }
    }
}
