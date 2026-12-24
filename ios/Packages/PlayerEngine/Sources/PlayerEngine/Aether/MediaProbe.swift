import AetherEngine
import Foundation

/// What a file is, read from its first bytes without playing it: for the page of a film.
public enum MediaProbe {
    /// Where the reading ends. What is known by then is the answer; only a file whose
    /// header wasn't read whole is an error.
    public struct Limits: Sendable {
        /// Files with picture subtitles are searched the longest, up to about 50 MB.
        public var bytes: Int64
        public var seconds: Double

        public init(bytes: Int64 = 96 << 20, seconds: Double = 12) {
            self.bytes = bytes
            self.seconds = seconds
        }
    }

    /// Reads the source and closes it. Never on the main thread, and it ends soon after its
    /// task is cancelled (`CancellationError`). Everything else thrown is a `PlaybackFailure`.
    ///
    /// Dolby Atmos and HDR10+ that aren't in the answer weren't seen; that is no proof that
    /// they aren't there. Dolby Vision's level and interlacing are only known in playback.
    ///
    /// Not while a film opens or buffers: both would read from the same server.
    public static func details(of source: MediaSource, limits: Limits = Limits()) async throws -> MediaDetails {
        let input: Input
        switch source {
        case .bytes(let bytes, let name):
            input = .bytes(SourceLease(bytes), mayBeDisc: await LoadedSource.mayBeDisc(name))
        case .file(let url):
            guard let file = FileByteSource(url: url) else { throw PlaybackFailure(.sourceUnreachable, detail: "") }
            input = .bytes(SourceLease(file), mayBeDisc: await LoadedSource.mayBeDisc(url.lastPathComponent))
        case .discFolder(let folder): input = .disc(DiscLease(folder))
        case .url(let url, let headers, let agent):
            input = .url(url, headers.merging(agent.map { ["User-Agent": $0] } ?? [:]) { $1 })
        case .live: throw PlaybackFailure(.unsupportedFormat, detail: "live")
        }
        let run = Run(input: input, limits: limits)
        defer { input.retire() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                DispatchQueue.global(qos: .utility).async { done.resume(with: Result { try run.details() }) }
            }
        } onCancel: { run.cancel() }
    }

    fileprivate enum Input {
        case bytes(SourceLease, mayBeDisc: Bool)
        case disc(DiscLease)
        case url(URL, [String: String])

        var size: Int64? {
            guard case .bytes(let lease, _) = self, lease.size >= 0 else { return nil }
            return lease.size
        }

        var lastError: Int? {
            switch self {
            case .bytes(let lease, _): lease.lastError
            case .disc(let lease): lease.lastError
            case .url: nil
            }
        }

        func retire() {
            switch self {
            case .bytes(let lease, _): lease.retire()
            case .disc(let lease): lease.retire()
            case .url: break
            }
        }
    }

    /// One look at one source, on one thread.
    private final class Run: @unchecked Sendable {
        private let input: Input
        private let limits: Limits
        private let end: DispatchTime
        private let token = ProbeCancellation()

        init(input: Input, limits: Limits) {
            self.input = input
            self.limits = limits
            end = .now() + limits.seconds
        }

        func cancel() { token.cancel() }

        func details() throws -> MediaDetails {
            do {
                let all: ProbeDetail = [.atmos, .hdr10Plus, .dolbyVisionEnhancementLayer]
                let first = try probe(all, bytes: limits.bytes)
                var details = map(first)
                // The engine settles Atmos for one track: the default one. The best sound
                // often isn't that.
                let looked = (first.audioTracks.first { $0.isDefault } ?? first.audioTracks.first)?.id
                let open = details.audio.filter { $0.id != looked && $0.objectAudio == nil && ($0.codec == .eac3 && $0.channels >= 6 || $0.codec == .trueHD && $0.channels >= 8) }
                for track in open.prefix(2) where DispatchTime.now() < end {
                    guard let again = try? probe(.atmos, track: track.id, bytes: limits.bytes / 2) else { break }
                    if let found = again.audioTracks.first(where: { $0.id == track.id }).map(Mapping.audioTrack), found.objectAudio != nil,
                       let n = details.audio.firstIndex(where: { $0.id == track.id }) { details.audio[n] = found }
                }
                if token.isCancelled { throw CancellationError() }
                return details
            } catch {
                if token.isCancelled || error is CancellationError { throw CancellationError() }
                throw Mapping.failure(nil, error: error, sourceError: input.lastError, position: nil)
            }
        }

        private func probe(_ detail: ProbeDetail, track: Int? = nil, bytes: Int64) throws -> SourceProbe {
            var options = LoadOptions()
            // Fonts inside a file may be larger than all the rest that is read.
            options.skipsContainerAttachments = true
            let left = max(0.5, Double(Int64(end.uptimeNanoseconds) - Int64(DispatchTime.now().uptimeNanoseconds)) / 1e9)
            let atmos = AtmosDetectionOptions(targetTrackID: track)
            let hard = ProbeLimits(maxInputBytes: bytes, maxPackets: 8192, maxPacketBytes: 32 << 20, timeBudget: left)
            switch input {
            case .bytes(let lease, let mayBeDisc):
                let reader = MeasuredReader(SourceReader(lease: lease, mayBeDisc: mayBeDisc), bytes: bytes)
                let timer = DispatchWorkItem { reader.finish() }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + left, execute: timer)
                defer { timer.cancel() }
                return try AetherEngine.probe(source: .custom(reader, formatHint: nil), options: options, detecting: detail,
                                              atmosDetection: atmos, cancellation: token)
            case .disc(let lease):
                return try AetherEngine.probe(source: .custom(DiscFolderReader(lease: lease), formatHint: nil), options: options,
                                              detecting: detail, atmosDetection: atmos, limits: hard, cancellation: token)
            case .url(let url, let headers):
                options.httpHeaders = headers
                return try AetherEngine.probe(url: url, options: options, detecting: detail,
                                              atmosDetection: atmos, limits: hard, cancellation: token)
            }
        }

        private func map(_ probe: SourceProbe) -> MediaDetails {
            var d = MediaDetails()
            d.container = Mapping.container(probe.containerFormat, route: .none)
            d.duration = max(0, probe.durationSeconds)
            d.fileSize = input.size
            if let size = d.fileSize, d.duration > 1 { d.bitrate = Int64(Double(size) * 8 / d.duration) }
            d.audio = probe.audioTracks.map(Mapping.audioTrack)
            d.subtitles = probe.subtitleTracks.map { Mapping.subtitleTrack($0, external: nil) }
            guard let codec = probe.videoCodecName, probe.videoWidth > 0 else { return d }
            let format = probe.videoStreamFormat
            var v = VideoDetails(codec: Mapping.videoCodec(codec), profile: format?.profile, width: Int(probe.videoWidth), height: Int(probe.videoHeight),
                                 frameRate: probe.videoFrameRate, bitDepth: format?.bitDepth, pixelFormat: format?.pixelFormat,
                                 primaries: format?.colorPrimaries, transfer: format?.transfer, matrix: format?.matrix, range: format?.range,
                                 dynamicRange: Mapping.range(probe.videoFormat))
            if let profile = probe.dvProfile {
                let layer: DolbyVisionInfo.EnhancementLayer? = probe.dolbyVisionEnhancementLayer.map { $0 == .fel ? .fel : .mel }
                v.dolbyVision = DolbyVisionInfo(profile: profile, compatibilityID: probe.dvBLCompatID, enhancementLayer: layer)
            }
            d.video = v
            return d
        }
    }
}

/// Reads up to a number of bytes or a moment, then says that there is nothing more: the
/// engine answers with what it has found by then.
private final class MeasuredReader: IOReader, @unchecked Sendable {
    private let reader: SourceReader
    private let lock = NSLock()
    private var left: Int64

    init(_ reader: SourceReader, bytes: Int64) {
        self.reader = reader
        left = bytes
    }

    var discImageProbeEnabled: Bool { reader.discImageProbeEnabled }

    func finish() {
        lock.withLock { left = 0 }
        reader.cancel()
    }

    func read(_ buffer: UnsafeMutablePointer<UInt8>?, size: Int32) -> Int32 {
        guard lock.withLock({ left > 0 }) else { return Int32(SourceLease.cancelledRead) }
        let n = reader.read(buffer, size: size)
        if n > 0 { lock.withLock { left -= Int64(n) } }
        return n
    }

    func seek(offset: Int64, whence: Int32) -> Int64 { reader.seek(offset: offset, whence: whence) }
    func cancel() { reader.cancel() }
    func close() { reader.close() }
    func makeIndependentReader() -> IOReader? { reader.makeIndependentReader() }
}
