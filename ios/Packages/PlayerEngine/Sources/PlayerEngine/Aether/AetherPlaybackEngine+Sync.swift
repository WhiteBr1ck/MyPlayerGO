import AetherEngine
import AVFoundation
import Combine
import Foundation
import VideoToolbox

/// From the engine to us. It announces every change before it happens and says not
/// which, so changes are gathered and read once they are done.
extension AetherPlaybackEngine {
    func observeEngine() {
        _ = LogTap.shared
        engine.objectWillChange.sink { [weak self] _ in self?.scheduleSync() }.store(in: &cancellables)
        engine.clock.objectWillChange.sink { [weak self] _ in self?.scheduleTick() }.store(in: &cancellables)
        engine.diagnostics.$liveTelemetry.sink { [weak self] telemetry in
            self?.updateStatistics(telemetry)
        }.store(in: &cancellables)
        engine.$subtitleCues.dropFirst().sink { [weak self] cues in
            self?.take(cues, into: \.subtitles, track: self?.engine.activeSubtitleTrackIndex)
        }.store(in: &cancellables)
        engine.$secondarySubtitleCues.dropFirst().sink { [weak self] cues in
            self?.take(cues, into: \.secondarySubtitles, track: self?.engine.activeSecondarySubtitleTrackIndex)
        }.store(in: &cancellables)
        engine.seekEvents.sink { [weak self] event in
            if event.isTerminal { self?.lastSeek = event }
        }.store(in: &cancellables)
        engine.liveSourceReset.sink { [weak self] in self?.liveSourceWasLost() }.store(in: &cancellables)
        let index = keyframes
        engine.setNativeVideoFrameTimeObserver { index.note($0) }

        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateAirPlay() }.store(in: &cancellables)
        updateAirPlay()
    }

    private func scheduleSync() {
        guard !syncPending else { return }
        syncPending = true
        Task { @MainActor [weak self] in
            self?.syncPending = false
            self?.sync()
        }
    }

    private func scheduleTick() {
        guard !tickPending else { return }
        tickPending = true
        Task { @MainActor [weak self] in
            self?.tickPending = false
            self?.tick()
        }
    }

    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AetherPlaybackEngine, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    // MARK: Everything but the time

    func sync() {
        guard request != nil else { return }

        if !isOpening, ownFailure == nil {
            switch engine.state {
            case .playing: set(\.wantsToPlay, true)
            case .paused, .ended: set(\.wantsToPlay, false)
            case .error:
                if wantsToPlay { playedBeforeFailure = true }
                set(\.wantsToPlay, false)
            case .idle, .loading, .seeking: break
            }
        }
        set(\.state, currentState())
        set(\.canSeek, !isBroken && engine.canSeek || engine.state == .ended)
        let picture = engine.hasFirstFrameReadyForDisplay
        // A reopening keeps what is on the screen.
        if picture || !wasOpen { setHasPicture(picture) }

        let audio = engine.audioTracks
        if audio != enginesAudio {
            enginesAudio = audio
            set(\.audioTracks, audio.map(Mapping.audioTrack))
        }
        let subs = engine.subtitleTracks
        if subs != enginesSubtitles {
            enginesSubtitles = subs
            set(\.subtitleTracks, subs.map { Mapping.subtitleTrack($0, external: externals[$0.id]) })
            rawTracks = request?.keepsASSMarkup == true
                ? Set(subtitleTracks.filter { $0.kind == .ass }.map(\.id)) : []
        }
        set(\.selectedAudioTrack, engine.activeAudioTrackIndex)
        // While it is opened again the engine has none selected for a moment.
        if !isOpening && engine.state != .loading || !wasOpen {
            set(\.selectedSubtitleTrack, subtitles.held ?? (engine.isSubtitleActive ? engine.activeSubtitleTrackIndex : nil))
            set(\.selectedSecondarySubtitleTrack,
                secondarySubtitles.held ?? (engine.isSecondarySubtitleActive ? engine.activeSecondarySubtitleTrackIndex : nil))
        }
        syncFeed(subtitles, loading: engine.isLoadingSubtitles, header: engine.sidecarASSHeader,
                 track: engine.activeSubtitleTrackIndex)
        syncFeed(secondarySubtitles, loading: engine.isLoadingSecondarySubtitles,
                 header: engine.secondarySidecarASSHeader, track: engine.activeSecondarySubtitleTrackIndex)

        syncFonts()
        syncChapters()
        if timeline.duration != max(0, engine.duration) { timeline.duration = max(0, engine.duration) }

        set(\.rateRange, 0.25...Double(engine.maxSupportedRate))

        let previewInView = engine.scrubPreviewDrawsInView
        let stills = engine.supportsCacheBackedStills || previewInView
        if thumbnails.isAvailable != stills { thumbnails.isAvailable = stills }

        updateDetails()
        pip.follow(layer: engine.nativePlayerLayer, software: engine.softwarePiPSource)
        observeExternalPlayback()
        updateAirPlay()
        tick()
    }

    private func currentState() -> PlaybackState {
        if let ownFailure { return .failed(ownFailure) }
        let loading = PlaybackState.loading(wasOpen ? .reopening : Mapping.phase(engine.startupProgress))
        if isOpening { return loading }
        switch engine.playbackPhase {
        case .idle: return engine.needsForegroundVideoRestore ? .paused : loading
        case .loading: return loading
        case .playing: return .playing
        case .paused: return .paused
        case .seeking: return .seeking
        case .rebuffering: return .buffering(progress: engine.rebufferProgress?.fraction)
        case .stalled: return .buffering(progress: nil)
        case .ended: return .ended
        case .error:
            return .failed(Mapping.failure(engine.errorInfo, error: nil, sourceError: source?.lastError,
                                           position: timeline.position))
        }
    }

    private func syncFeed(_ feed: SubtitleFeed, loading: Bool, header: String?, track: Int?) {
        if feed.isLoading != loading { feed.isLoading = loading }
        let known = header ?? track.flatMap { id in enginesSubtitles.first { $0.id == id }?.assHeader }
        let value = track.map(rawTracks.contains) == true ? known : nil
        if feed.assHeader != value { feed.assHeader = value }
    }

    func take(_ cues: [AetherEngine::SubtitleCue], into path: KeyPath<AetherPlaybackEngine, SubtitleFeed>, track: Int?) {
        let feed = self[keyPath: path]
        if feed.held != nil {
            if cues.isEmpty { return }
            feed.held = nil
        }
        let raw = track.map(rawTracks.contains) == true
        // A file of its own counts from the start of the film; a track in the film has
        // the film's timestamps.
        let shift = track.map { externals[$0] != nil } == true ? 0 : origin
        feed.cues = cues.map { Mapping.cue($0, raw: raw, shift: shift) }
        feed.show(at: subtitleTime)
    }

    private func syncFonts() {
        guard request?.keepsASSMarkup == true else { return }
        let fonts = engine.fontAttachments
        if fonts.count != attachedFonts.count {
            attachedFonts = fonts.map { AttachedFont(name: $0.filename, data: $0.data) }
        }
        set(\.attachedFontsAreComplete, engine.attachmentReadState != .pending)
    }

    private func syncChapters() {
        let duration = engine.duration
        let own = engine.discChapters.isEmpty ? engine.mediaChapters : engine.discChapters
        set(\.chapters, own.isEmpty ? (request?.chapters ?? []) : Mapping.chapters(own, duration: duration))
        set(\.discTitles, engine.discTitles.map(Mapping.discTitle))
        set(\.selectedDiscTitle, engine.selectedDiscTitle?.id)
    }

    // MARK: The time

    public var currentPosition: Double {
        if isOpening { return timeline.position }
        // Not where it isn't meant to stay.
        if let expectedPosition, abs(engine.currentTime - expectedPosition) > 0.8 { return expectedPosition }
        return engine.currentTime
    }

    func tick() {
        guard request != nil, !isOpening, ownFailure == nil else { return }
        let clock = engine.clock
        let now = currentPosition
        let step = abs(now - timeline.position)
        switch engine.state {
        case .idle, .loading, .error: break
        case .playing: if step >= 0.19 { timeline.position = now }
        default: if step > 0.001 { timeline.position = now }
        }

        updateOrigin()

        let buffered = max(now, clock.bufferedPosition)
        if abs(buffered - timeline.bufferedPosition) >= 0.5 { timeline.bufferedPosition = buffered }
        var ranges = engine.residentRanges
        if ranges.isEmpty, buffered > now { ranges = [now...buffered] }
        if Self.differ(ranges, timeline.bufferedRanges) { timeline.bufferedRanges = ranges }

        if engine.isLive != timeline.isLive, wasOpen { timeline.isLive = engine.isLive }
        if timeline.isLive {
            if timeline.liveRange != clock.seekableLiveRange { timeline.liveRange = clock.seekableLiveRange }
            if abs(timeline.secondsBehindLive - clock.behindLiveSeconds) >= 0.5 {
                timeline.secondsBehindLive = clock.behindLiveSeconds
            }
        }
        showSubtitles()
    }

    /// Only while both clocks stand for the same picture.
    func updateOrigin() {
        guard engine.state == .playing || engine.state == .paused, expectedPosition == nil, !engine.isSeeking,
              engine.hasFirstFrameReadyForDisplay || request?.audioOnly == true else { return }
        noteShift()
        let new = engine.sourceTime - engine.currentTime
        guard abs(new - origin) > 0.03 else { return }
        origin = new
        take(engine.subtitleCues, into: \.subtitles, track: engine.activeSubtitleTrackIndex)
        take(engine.secondarySubtitleCues, into: \.secondarySubtitles, track: engine.activeSecondarySubtitleTrackIndex)
    }

    private static func differ(_ a: [ClosedRange<Double>], _ b: [ClosedRange<Double>]) -> Bool {
        guard a.count == b.count else { return true }
        return zip(a, b).contains { abs($0.lowerBound - $1.lowerBound) >= 0.5 || abs($0.upperBound - $1.upperBound) >= 0.5 }
    }

    // MARK: Information

    private func updateDetails() {
        guard wasOpen else { return }
        var new = MediaDetails()
        new.container = Mapping.container(engine.sourceContainerFormat, route: engine.videoRoute)
        new.duration = max(0, engine.duration)
        new.fileSize = source?.fileSize
        new.audio = audioTracks
        new.subtitles = subtitleTracks
        new.title = engine.metadata?.title
        new.artist = engine.metadata?.artist
        new.album = engine.metadata?.album
        new.artwork = engine.metadata?.artworkData
        if let size = new.fileSize, new.duration > 1 { new.bitrate = Int64(Double(size) * 8 / new.duration) }
        if let name = engine.sourceVideoCodecName {
            let format = engine.sourceVideoStreamFormat
            let width = Int(engine.sourceVideoWidth)
            let height = Int(engine.sourceVideoHeight)
            var video = VideoDetails(codec: Mapping.videoCodec(name), width: width, height: height)
            video.displaySize = CGSize(width: Double(width) * engine.sourceVideoPixelAspectRatio, height: Double(height))
            video.profile = format?.profile
            video.frameRate = engine.sourceVideoFrameRate
            video.bitrate = engine.sourceVideoBitrate
            video.bitDepth = format?.bitDepth
            video.pixelFormat = format?.pixelFormat
            video.primaries = format?.colorPrimaries
            video.transfer = format?.transfer
            video.matrix = format?.matrix
            video.range = format?.range
            switch engine.sourceVideoScan {
            case .progressive: video.scan = .progressive
            case .interlaced: video.scan = .interlaced
            case .unknown: video.scan = nil
            }
            video.dynamicRange = Mapping.range(engine.sourceVideoFormat)
            if let profile = engine.sourceDVProfile {
                video.dolbyVision = DolbyVisionInfo(profile: profile, level: probedLevel,
                                                    compatibilityID: engine.sourceDVBLCompatID,
                                                    enhancementLayer: profile == 7 ? enhancementLayer : nil)
                lookForDolbyVisionDetails()
            }
            new.video = video
        }
        if new.bitrate == nil {
            let sum = (new.video?.bitrate ?? 0) + new.audio.reduce(0) { $0 + $1.bitrate }
            if sum > 0 { new.bitrate = sum }
        }
        set(\.details, new)
    }

    /// What is known about the second layer of a Profile 7 film.
    private var enhancementLayer: DolbyVisionInfo.EnhancementLayer? {
        if let probedLayer { return probedLayer }
        if composesBothLayers { return .fel }
        switch engine.dolbyVisionFoldState {
        case .active, .paused: return .fel
        default: return nil
        }
    }

    /// Reads what the engine doesn't publish: the level, out of the format AVPlayer has,
    /// and the kind of the enhancement layer, out of the first packets of the file.
    private func lookForDolbyVisionDetails() {
        guard !lookedForLayer, engine.hasFirstFrameReadyForDisplay else { return }
        lookedForLayer = true
        let mine = ticket
        if let item = engine.currentAVPlayerItem {
            Task { @MainActor [weak self] in
                let level = await Self.dolbyVisionLevel(of: item)
                guard let self, mine == self.ticket, let level else { return }
                self.probedLevel = level
                self.updateDetails()
            }
        }
        guard engine.sourceDVProfile == 7, let independent = source?.makeIndependentSource() else { return }
        let headers = source?.headers ?? [:]
        Task { @MainActor [weak self] in
            let layer = await Task.detached(priority: .utility) { () -> DolbyVisionEnhancementLayer? in
                var options = LoadOptions()
                options.httpHeaders = headers
                options.skipsContainerAttachments = true
                return try? AetherEngine.probe(source: independent, options: options,
                                               detecting: .dolbyVisionEnhancementLayer).dolbyVisionEnhancementLayer
            }.value
            guard let self, mine == self.ticket, let layer else { return }
            self.probedLayer = layer == .fel ? .fel : .mel
            self.updateDetails()
        }
    }

    private static func dolbyVisionLevel(of item: AVPlayerItem) async -> Int? {
        for track in item.tracks {
            guard let asset = track.assetTrack, asset.mediaType == .video,
                  let formats = try? await asset.load(.formatDescriptions) else { continue }
            for format in formats {
                let atoms = CMFormatDescriptionGetExtension(
                    format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
                guard let record = (atoms?["dvcC"] ?? atoms?["dvvC"] ?? atoms?["dvwC"]) as? Data, record.count >= 4 else { continue }
                // version (2 bytes), profile (7 bits), level (6 bits), …
                let bytes = [UInt8](record)
                return Int((bytes[2] & 1) << 5 | bytes[3] >> 3)
            }
        }
        return nil
    }

    func updateStatistics(_ telemetry: LiveTelemetry?) {
        guard request != nil, wasOpen, let path = path(engine.videoRoute) else {
            if statistics != nil { statistics = nil }
            return
        }
        var new = PlaybackStatistics(path: path)
        new.videoDecoderName = engine.activeVideoDecoder
        new.audioDecoderName = engine.activeAudioDecoder
        new.videoDecoder = videoDecoder(path)
        new.presentedRange = Mapping.range(engine.dynamicRangeState.videoFormat)
        new.profile7 = profile7
        switch engine.audioDelivery {
        case .none, .noAudioInSource: new.audio = .none
        case .streamCopy: new.audio = .passthrough
        case .bridged: new.audio = .converted(to: Mapping.convertedCodec(engine.activeAudioDecoder))
        case .decoded: new.audio = .decoded
        case .playerManaged: new.audio = .system
        case .droppedNoPipeline: new.audio = .unplayable
        }
        if let telemetry {
            new.bitrate = telemetry.instantBitrateMbps
            new.averageBitrate = telemetry.averageBitrateMbps
            new.framesPerSecond = telemetry.observedFps
            new.droppedFrames = telemetry.droppedFrameCount
            new.networkThroughput = telemetry.networkThroughputMbps
            new.bytesRead = telemetry.networkTransferredBytes
            new.cacheBytes = telemetry.cachedBytes
            new.memoryMB = telemetry.rssMb > 0 ? telemetry.rssMb : nil
        }
        new.bufferSeconds = max(0, engine.clock.bufferedPosition - engine.clock.currentTime)
        // For a source of the app's own the engine can't count: what we handed it.
        if let bytes = source?.bytesRead {
            let now = ContinuousClock.now
            new.bytesRead = bytes
            new.networkThroughput = nil
            if let last = lastBytes {
                let seconds = Double((now - last.at).components.seconds) + Double((now - last.at).components.attoseconds) / 1e18
                if seconds > 0.2 { new.networkThroughput = Double(bytes - last.bytes) * 8 / seconds / 1_000_000 }
            }
            lastBytes = (now, bytes)
        }
        if statistics != new { statistics = new }
    }

    private func path(_ route: VideoRoute) -> PlaybackStatistics.Path? {
        switch route {
        case .none: nil
        case .remoteBypass: .nativeDirect
        case .loopback: .native
        case .software: .software
        case .audio: .audioOnly
        }
    }

    private func videoDecoder(_ path: PlaybackStatistics.Path) -> PlaybackStatistics.Decoder {
        switch path {
        case .audioOnly: return .unknown
        case .software:
            guard let name = engine.activeVideoDecoder else { return .unknown }
            return name.hasSuffix("(HW)") ? .hardware : .software
        case .native, .nativeDirect:
            // AVPlayer doesn't say. It uses the hardware wherever there is one for the codec.
            let type: CMVideoCodecType
            switch engine.sourceVideoCodecName {
            case "h264": type = kCMVideoCodecType_H264
            case "hevc": type = kCMVideoCodecType_HEVC
            case "av1": type = kCMVideoCodecType_AV1
            case "vp9": type = kCMVideoCodecType_VP9
            default: return .unknown
            }
            return VTIsHardwareDecodeSupported(type) ? .hardware : .software
        }
    }

    private var profile7: PlaybackStatistics.Profile7? {
        guard engine.sourceDVProfile == 7 else { return nil }
        if engine.sessionDolbyVisionHandling == .baseLayerOnly { return .baseLayer }
        if composesBothLayers { return .dualLayer }
        guard engine.dolbyVisionConversion == .profile7ToProfile81 else {
            return engine.videoRoute == .software ? .baseLayer : nil
        }
        switch engine.dolbyVisionFoldState {
        case .active: return .felFolded(.active)
        case .paused: return .felFolded(.paused)
        case .failed: return enhancementLayer == .mel ? .melAsProfile81 : .felFolded(.failed)
        case .notApplicable: return .melAsProfile81
        case .off, .notBuilt:
            switch enhancementLayer {
            case .fel: return .felAsProfile81
            case .mel: return .melAsProfile81
            case nil: return .profile81
            }
        case nil:
            switch enhancementLayer {
            case .fel: return .felFolded(.unknown)
            case .mel: return .melAsProfile81
            case nil: return .profile81
            }
        }
    }

    // MARK: Live

    /// The engine lost the channel for good. One attempt to take it up where it is; if
    /// that is lost too within half a minute, it is a failure.
    private func liveSourceWasLost() {
        let now = ContinuousClock.now
        let again = lastLiveReset.map { now - $0 < .seconds(30) } ?? false
        lastLiveReset = now
        guard !again else {
            engine.pause()
            ownFailure = PlaybackFailure(.liveUnavailable, detail: "the channel was lost twice within 30 s")
            wantsToPlay = false
            sync()
            return
        }
        if engine.retryLiveSourceRecovery() { return }
        Task { try? await reopen(at: 0) }
    }
}
