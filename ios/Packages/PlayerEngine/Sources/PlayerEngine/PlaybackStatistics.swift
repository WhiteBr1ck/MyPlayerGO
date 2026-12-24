import Foundation

/// What is really happening, once a second. nil and `unknown` mean just that.
public struct PlaybackStatistics: Sendable, Equatable {
    public enum Path: String, Sendable, Equatable {
        /// AVPlayer, fed by the engine.
        case native
        /// AVPlayer on its own, with the address of the stream (HLS).
        case nativeDirect
        /// Decoded and drawn by the engine.
        case software
        case audioOnly
    }

    public enum Decoder: String, Sendable, Equatable {
        case hardware, software, unknown
    }

    /// What happens to a Dolby Vision Profile 7 film.
    public enum Profile7: Sendable, Equatable {
        /// Minimal enhancement layer: Profile 8.1, and nothing is lost.
        case melAsProfile81
        /// Full enhancement layer, folded into the curves of Profile 8.1.
        case felFolded(Fold)
        /// Full enhancement layer, dropped: plain Profile 8.1.
        case felAsProfile81
        /// Both layers composed.
        case dualLayer
        /// Profile 8.1, but whether there was a full enhancement layer isn't known.
        case profile81
        /// The HDR10 base layer alone.
        case baseLayer

        public enum Fold: String, Sendable, Equatable {
            /// The engine says so.
            case active
            /// Not now: this display wouldn't show it.
            case paused
            /// It couldn't start, so this is plain Profile 8.1.
            case failed
            case unknown
        }
    }

    public enum Audio: Sendable, Equatable {
        case none
        /// Goes out as it is in the file. With E-AC-3 this includes Dolby Atmos.
        case passthrough
        /// Made into another codec first, because AVPlayer doesn't take it.
        case converted(to: AudioCodec?)
        /// Decoded by the engine.
        case decoded
        /// AVPlayer does it by itself.
        case system
        /// The file has sound, but it can't be played.
        case unplayable
    }

    public var path: Path
    public var videoDecoder: Decoder
    /// The decoder's own name, for a table of numbers.
    public var videoDecoderName: String?
    public var audioDecoderName: String?
    /// What goes to the display.
    public var presentedRange: DynamicRange
    /// nil unless the film is Profile 7.
    public var profile7: Profile7?
    public var audio: Audio

    /// Megabits per second of what is being played.
    public var bitrate: Double?
    public var averageBitrate: Double?
    public var framesPerSecond: Double?
    public var droppedFrames: Int?
    /// Seconds ready to play.
    public var bufferSeconds: Double?
    /// Megabits per second from the source.
    public var networkThroughput: Double?
    /// Bytes read from the source so far.
    public var bytesRead: Int64?
    /// Bytes of the buffer on the device.
    public var cacheBytes: Int64?
    public var memoryMB: Int?

    public init(path: Path, videoDecoder: Decoder = .unknown, videoDecoderName: String? = nil,
                audioDecoderName: String? = nil, presentedRange: DynamicRange = .sdr, profile7: Profile7? = nil,
                audio: Audio = .none, bitrate: Double? = nil, averageBitrate: Double? = nil,
                framesPerSecond: Double? = nil, droppedFrames: Int? = nil, bufferSeconds: Double? = nil,
                networkThroughput: Double? = nil, bytesRead: Int64? = nil, cacheBytes: Int64? = nil,
                memoryMB: Int? = nil) {
        self.path = path
        self.videoDecoder = videoDecoder
        self.videoDecoderName = videoDecoderName
        self.audioDecoderName = audioDecoderName
        self.presentedRange = presentedRange
        self.profile7 = profile7
        self.audio = audio
        self.bitrate = bitrate
        self.averageBitrate = averageBitrate
        self.framesPerSecond = framesPerSecond
        self.droppedFrames = droppedFrames
        self.bufferSeconds = bufferSeconds
        self.networkThroughput = networkThroughput
        self.bytesRead = bytesRead
        self.cacheBytes = cacheBytes
        self.memoryMB = memoryMB
    }
}
