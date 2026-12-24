import Foundation

/// What the player is doing now.
public enum PlaybackState: Sendable, Equatable {
    case idle
    case loading(LoadingPhase)
    case playing
    case paused
    /// Waiting for data. The progress is 0...1 where it can be known.
    case buffering(progress: Double?)
    case seeking
    case ended
    case failed(PlaybackFailure)

    /// Something is loaded, or on its way.
    public var isActive: Bool {
        switch self {
        case .idle, .failed: false
        default: true
        }
    }

    /// Nothing moves because the player is waiting.
    public var isWaiting: Bool {
        switch self {
        case .loading, .buffering, .seeking: true
        default: false
        }
    }
}

public enum LoadingPhase: String, Sendable, Equatable {
    case connecting
    case opening
    case analyzing
    case preparing
    /// All is ready but the first picture.
    case firstPicture
    /// The same film is opened again at its position: a track, a setting, the return
    /// to the foreground.
    case reopening
}

/// Why playback failed. There is no text for the user in it: the app words `code`.
public struct PlaybackFailure: Error, Sendable, Equatable {
    public enum Code: String, Sendable, CaseIterable {
        /// The server or the file can't be reached.
        case sourceUnreachable
        /// The server said no; `httpStatus` says how.
        case sourceRefused
        case sourceRateLimited
        case certificateRejected
        /// It was opened and then stopped giving data. `sourceCode` is the value the
        /// `ByteSource` returned.
        case sourceReadFailed
        /// Opened, but it is no media the player knows.
        case unsupportedFormat
        /// Dolby Vision without a base layer, where only the hardware could play it.
        case dolbyVisionNeedsHardware
        /// The picture or the sound can't be decoded.
        case decodingFailed
        case encrypted
        case wrongKey
        /// No room for the buffer on the device.
        case storageFull
        case audioFailed
        case liveUnavailable
        /// The server ignores where a read should start, so nothing but the start can play.
        case sourceNotSeekable
        /// 10-bit AV1 crashes the simulator. Never on a device.
        case simulatorCannotDecode
        /// Nothing is loaded.
        case nothingLoaded
        case unknown
    }

    public var code: Code
    public var httpStatus: Int?
    public var sourceCode: Int?
    /// The position the film had, to go on from.
    public var position: Double?
    public var underlyingDomain: String?
    public var underlyingCode: Int?
    /// For the log. In English or the system's language, and never for the user.
    public var detail: String

    public init(_ code: Code, detail: String = "", httpStatus: Int? = nil, sourceCode: Int? = nil,
                position: Double? = nil, underlyingDomain: String? = nil, underlyingCode: Int? = nil) {
        self.code = code
        self.detail = detail
        self.httpStatus = httpStatus
        self.sourceCode = sourceCode
        self.position = position
        self.underlyingDomain = underlyingDomain
        self.underlyingCode = underlyingCode
    }
}

/// The time, apart from everything else, so that only the views that show it are
/// drawn again. Changes about five times a second, and at once after a seek.
@MainActor @Observable
public final class PlaybackTimeline {
    public internal(set) var position: Double = 0
    /// 0 when it isn't known (live).
    public internal(set) var duration: Double = 0
    /// What is there already, in ascending order.
    public internal(set) var bufferedRanges: [ClosedRange<Double>] = []
    /// How far it could play on from `position` without reading.
    public internal(set) var bufferedPosition: Double = 0

    public internal(set) var isLive = false
    /// Where a live channel can go to.
    public internal(set) var liveRange: ClosedRange<Double>?
    public internal(set) var secondsBehindLive: Double = 0

    public var progress: Double {
        duration > 0 ? min(1, max(0, position / duration)) : 0
    }

    public init() {}

    func reset() {
        position = 0
        duration = 0
        bufferedRanges = []
        bufferedPosition = 0
        isLive = false
        liveRange = nil
        secondsBehindLive = 0
    }
}
