import AetherEngine
import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

/// `PlaybackEngine` over AetherEngine.
@MainActor @Observable
public final class AetherPlaybackEngine: PlaybackEngine {
    // MARK: State

    public internal(set) var state: PlaybackState = .idle
    public internal(set) var wantsToPlay = false
    public internal(set) var request: PlaybackRequest?
    public let timeline = PlaybackTimeline()
    public internal(set) var hasPicture = false
    public internal(set) var canSeek = false

    public internal(set) var scrub: ScrubState?
    public let thumbnails = ThumbnailProvider()

    public internal(set) var audioTracks: [AudioTrack] = []
    public internal(set) var selectedAudioTrack: Int?
    public internal(set) var subtitleTracks: [SubtitleTrack] = []
    public internal(set) var selectedSubtitleTrack: Int?
    public internal(set) var selectedSecondarySubtitleTrack: Int?
    public let subtitles = SubtitleFeed()
    public let secondarySubtitles = SubtitleFeed()
    public internal(set) var attachedFonts: [AttachedFont] = []
    public internal(set) var attachedFontsAreComplete = true

    public internal(set) var chapters: [Chapter] = []
    public internal(set) var discTitles: [DiscTitle] = []
    public internal(set) var selectedDiscTitle: Int?

    public internal(set) var pictureInPicture = PictureInPictureState()
    public internal(set) var airPlay = AirPlayState()
    public internal(set) var details: MediaDetails?
    public internal(set) var statistics: PlaybackStatistics?
    public internal(set) var felHandling: FELHandling = .curveFold
    public internal(set) var rateRange: ClosedRange<Double> = 0.25...2

    // MARK: Settings

    var storedRate = 1.0
    public var rate: Double {
        get { storedRate }
        set {
            storedRate = min(max(newValue, rateRange.lowerBound), rateRange.upperBound)
            applyRate()
        }
    }

    public var volume = 1.0 { didSet { applyVolume() } }
    public var isMuted = false { didSet { applyVolume() } }

    var storedAudioDelay = 0.0
    public var audioDelay: Double {
        get { storedAudioDelay }
        set {
            storedAudioDelay = min(max(newValue, -2), 2)
            request?.audioDelay = storedAudioDelay
            guard request != nil, engine.audioDelaySeconds != storedAudioDelay else { return }
            if wasOpen, !isOpening { holdPosition() }
            engine.setAudioDelay(storedAudioDelay)
        }
    }

    var storedSubtitleDelay = 0.0
    public var subtitleDelay: Double {
        get { storedSubtitleDelay }
        set {
            storedSubtitleDelay = min(max(newValue, -60), 60)
            request?.subtitleDelay = storedSubtitleDelay
            applySubtitleDelay()
        }
    }

    public var aspect: PictureAspect = .fit { didSet { if aspect != oldValue { applyAspect(animated: true) } } }

    public var playsInBackground = true {
        didSet { allowBackground() }
    }

    public var startsPictureInPictureAutomatically = false {
        didSet { pip.startsAutomatically = startsPictureInPictureAutomatically }
    }

    @ObservationIgnored public var onRestoreInterface: (@MainActor () async -> Void)?
    @ObservationIgnored public var onRemoteCommand: (@MainActor (RemoteCommand) -> Bool)?
    public var nowPlaying: NowPlayingItem? { didSet { publishNowPlaying() } }
    public var remoteSkipInterval = 10.0 { didSet { engine.remoteSkipInterval = remoteSkipInterval } }

    // MARK: Inside

    @ObservationIgnored let engine: AetherEngine
    @ObservationIgnored let pip = PictureInPictureController()
    @ObservationIgnored var source: LoadedSource?
    /// Goes up with every `load` and `stop`: what a slower one still wants to say is void.
    @ObservationIgnored var ticket = 0
    /// The film has been open once, so what loads now is a reopening.
    @ObservationIgnored var wasOpen = false
    @ObservationIgnored var isOpening = false
    /// It was playing when it failed, so another try plays.
    @ObservationIgnored var playedBeforeFailure = false
    /// Said by us and not by the engine: a failure it doesn't know of.
    @ObservationIgnored var ownFailure: PlaybackFailure?
    /// The subtitle files by the engine's numbers.
    @ObservationIgnored var externals: [Int: ExternalSubtitle] = [:]
    /// ASS tracks deliver raw events; which those are.
    @ObservationIgnored var rawTracks: Set<Int> = []
    @ObservationIgnored var probedLayer: DolbyVisionInfo.EnhancementLayer?
    @ObservationIgnored var probedLevel: Int?
    @ObservationIgnored var lookedForLayer = false
    @ObservationIgnored var composesBothLayers = false
    @ObservationIgnored let keyframes = KeyframeIndex()
    /// What the file's own timestamps are ahead of the position: a TS rarely starts at 0.
    @ObservationIgnored var origin = 0.0
    /// The engine's clock against AVPlayer's as it was when this session began.
    @ObservationIgnored var firstShift: (item: ObjectIdentifier, shift: Double)?
    @ObservationIgnored var extractor: FrameExtractor?
    @ObservationIgnored var stillView: AetherScrubPreviewView?
    @ObservationIgnored var surfaces: [Surface] = []
    @ObservationIgnored var cancellables: Set<AnyCancellable> = []
    @ObservationIgnored var syncPending = false
    @ObservationIgnored var tickPending = false
    @ObservationIgnored var lastSeek: SeekEvent?
    @ObservationIgnored var seekSerial = 0
    @ObservationIgnored var foregroundCheck: Task<Void, Never>?
    /// Where the film has to be once it is open again, until that is so.
    @ObservationIgnored var expectedPosition: Double?
    @ObservationIgnored var positionCheck: Task<Void, Never>?
    @ObservationIgnored var externalPlayback: NSKeyValueObservation?
    @ObservationIgnored weak var observedPlayer: AVPlayer?
    @ObservationIgnored var lastLiveReset: ContinuousClock.Instant?
    @ObservationIgnored var enginesAudio: [TrackInfo] = []
    @ObservationIgnored var enginesSubtitles: [TrackInfo] = []
    @ObservationIgnored var lastBytes: (at: ContinuousClock.Instant, bytes: Int64)?

    /// Off in tests that want the engine itself to do the first read.
    @ObservationIgnored var looksForAV1 = true

    struct Surface {
        weak var view: PlayerSurfaceView?
        let content: AetherPlayerView
    }

    public init() throws {
        engine = try AetherEngine()
        engine.nativeAudioSessionActivationEnabled = true
        engine.ownsVideoNowPlayingSession = true
        engine.ownsVideoNowPlayingCommands = true
        engine.ownsSoftwareNowPlaying = true
        engine.ownsAudioNowPlaying = true
        engine.remoteSkipInterval = remoteSkipInterval
        applySubtitleDelay()
        observeEngine()
        wirePictureInPicture()
        wireRemoteCommands()
        thumbnails.loader = { [weak self] position, width in await self?.loadStill(at: position, width: width) }
    }

    /// The engine's log, line by line, from whatever thread. Addresses in it carry no
    /// passwords the engine can recognize; name the others with `hideInLog`.
    public nonisolated static var logHandler: (@Sendable (String) -> Void)? {
        get { LogTap.shared.handler }
        set { LogTap.shared.handler = newValue }
    }

    public nonisolated static func hideInLog(_ secret: String) { _ = EngineLog.registerSecret(secret) }

    /// The engine's release, for an about page.
    public nonisolated static var engineVersion: String { AetherEngine.version }

    // MARK: Loading

    public func load(_ request: PlaybackRequest) async throws {
        ticket += 1
        let mine = ticket
        let previous = source
        let loaded = LoadedSource(request.source)
        resetFilm()
        source = loaded
        self.request = request
        felHandling = request.felHandling
        storedRate = min(max(request.rate, 0.25), 4)
        storedAudioDelay = min(max(request.audioDelay, -2), 2)
        storedSubtitleDelay = min(max(request.subtitleDelay, -60), 60)
        applySubtitleDelay()
        wantsToPlay = request.startsPlaying
        timeline.isLive = loaded.isLive
        timeline.position = max(0, request.startPosition)
        state = .loading(.connecting)
        publishNowPlaying()
        defer { previous?.retire() }
        try await open(loaded, at: request.startPosition, ticket: mine, carrying: nil)
    }

    /// What a film keeps when it is opened again.
    struct Carry {
        var audio: Int?
        var subtitle: Int?
        var secondary: Int?
    }

    /// Opens the source in the engine. Everything the user has set since is in the
    /// stored values and in `request`.
    func open(_ loaded: LoadedSource, at position: Double, ticket mine: Int, carrying carry: Carry?) async throws {
        guard var request else { throw CancellationError() }
        request.felHandling = felHandling
        isOpening = true
        ownFailure = nil
        defer {
            if mine == ticket {
                isOpening = false
                sync()
            }
        }
        do {
            #if targetEnvironment(simulator)
            try await refuseWhatCrashesTheSimulator(loaded)
            guard mine == ticket else { throw CancellationError() }
            #endif
            var options = options(for: request, source: loaded)
            var audioIndex: Int32?
            if case .track(let id) = request.audio { audioIndex = Int32(exactly: id) }
            if let carry {
                audioIndex = carry.audio.flatMap { Int32(exactly: $0) }
                options.preferredSubtitleLanguages = []
                options.initialSubtitleTrackID = carry.subtitle
            }
            keyframes.reset()
            composesBothLayers = false
            if position > 0 { holdPosition(position) } else { releasePosition() }
            LogTap.shared.dualLayerTaken = false
            _ = try await engine.load(source: loaded.makeEngineSource(),
                                      startPosition: position > 0 ? position : nil,
                                      options: options,
                                      audioSourceStreamIndex: audioIndex,
                                      discTitleID: request.discTitle,
                                      discPlaylist: request.discPlaylist)
            guard mine == ticket else { throw CancellationError() }
            composesBothLayers = LogTap.shared.dualLayerTaken
            wasOpen = true
            applyVolume()
            applyRate()
            applyAspect(animated: false)
            if let secondary = carry?.secondary { engine.selectSecondarySubtitleTrack(index: secondary) }
            // Pressed while it loaded.
            if wantsToPlay != options.autoplay { wantsToPlay ? engine.play() : engine.pause() }
        } catch {
            guard mine == ticket else { throw CancellationError() }
            if error is CancellationError || Task.isCancelled {
                engine.stop()
                clear()
                throw CancellationError()
            }
            let failure = Mapping.failure(engine.errorInfo, error: error, sourceError: loaded.lastError, position: position)
            ownFailure = failure
            playedBeforeFailure = wantsToPlay
            wantsToPlay = false
            throw failure
        }
    }

    func options(for request: PlaybackRequest, source loaded: LoadedSource) -> LoadOptions {
        var o = LoadOptions()
        o.httpHeaders = loaded.headers
        o.autoplay = wantsToPlay
        o.audioOnly = request.audioOnly
        o.audioDelaySeconds = storedAudioDelay
        o.audioBridgeMode = request.prefersLosslessAudio ? .lossless : .surroundCompat
        // The end of a file is asked for its Atmos only when nothing else is waiting.
        o.confirmAtmos = !loaded.isLive

        switch request.buffer {
        case .standard: break
        case .seconds(let seconds): o.forwardBufferSegments = max(4, Int((seconds / 4).rounded(.up)))
        case .maximum: o.forwardBufferSegments = .max
        }
        o.vodStartsPromptly = true

        if case .languages(let list) = request.audio { o.preferredAudioLanguages = list }
        switch request.subtitle {
        case .automatic, .off: break
        case .track(let id): o.initialSubtitleTrackID = id
        case .languages(let list): o.preferredSubtitleLanguages = list
        }
        // Everything added since counts too, in the order of the engine's numbers.
        let files = externals.isEmpty ? request.externalSubtitles
            : externals.sorted { $0.key < $1.key }.map(\.value)
        o.externalSubtitles = files.map(Mapping.externalTrack)
        externals = Dictionary(uniqueKeysWithValues: files.enumerated().map {
            (AetherEngine.externalSubtitleTrackIDBase + $0.offset, $0.element)
        })
        o.preserveASSMarkup = request.keepsASSMarkup
        o.skipsContainerAttachments = !request.keepsASSMarkup
        o.readsContainerAttachmentsAtFirstFrame = request.keepsASSMarkup
        // For Picture in Picture and AirPlay, where our own overlay can't be.
        o.prepareNativeSubtitles = !loaded.isLive

        o.foldsDolbyVisionFEL = request.felHandling != .profile81
        #if MPG_DUAL_LAYER
        o.preferDualLayerDolbyVision = request.felHandling == .dualLayer
        #endif
        o.softwarePathHardwareDecode = true
        o.transcodesVideoForAirPlayReceiver = true

        if loaded.isLive {
            o.isLive = true
            o.dvrWindowSeconds = request.liveRewindSeconds
            if case .url(let url) = loaded.kind, url.pathExtension.lowercased() == "m3u8" {
                o.nativeRemoteHLS = request.liveRewindSeconds == nil
            }
        }
        return o
    }

    public func stop() {
        ticket += 1
        engine.stop()
        clear()
    }

    private func clear() {
        source?.retire()
        source = nil
        request = nil
        isOpening = false
        wantsToPlay = false
        resetFilm()
        state = .idle
    }

    /// Everything that belongs to one film.
    private func resetFilm() {
        releasePosition()
        foregroundCheck?.cancel()
        playedBeforeFailure = false
        wasOpen = false
        ownFailure = nil
        externals = [:]
        rawTracks = []
        probedLayer = nil
        probedLevel = nil
        lookedForLayer = false
        origin = 0
        firstShift = nil
        lastLiveReset = nil
        lastBytes = nil
        enginesAudio = []
        enginesSubtitles = []
        keyframes.reset()
        dropExtractor()
        thumbnails.reset()
        scrub = nil
        timeline.reset()
        subtitles.reset()
        secondarySubtitles.reset()
        audioTracks = []
        subtitleTracks = []
        selectedAudioTrack = nil
        selectedSubtitleTrack = nil
        selectedSecondarySubtitleTrack = nil
        attachedFonts = []
        attachedFontsAreComplete = true
        chapters = []
        discTitles = []
        selectedDiscTitle = nil
        details = nil
        statistics = nil
        canSeek = false
        setHasPicture(false)
    }

    public func reload() async throws {
        guard request != nil, source != nil else { throw PlaybackFailure(.nothingLoaded) }
        if isBroken {
            if case .failed = state { wantsToPlay = wantsToPlay || playedBeforeFailure }
            return try await reopen(at: timeline.position)
        }
        try await rebuild { _ in }
    }

    /// The session in the engine is over: only opening the film again helps.
    var isBroken: Bool {
        if ownFailure != nil { return true }
        switch engine.state {
        case .idle, .ended, .error: return true
        default: return false
        }
    }

    /// The engine opens the film again by itself, with everything that is set.
    func rebuild(at position: Double? = nil, _ change: @escaping (inout LoadOptions) -> Void) async throws {
        let mine = ticket
        holdPosition(position)
        do {
            try await engine.reloadAtCurrentPosition(applying: change)
            applyRate()
        } catch is CancellationError {
            throw CancellationError()
        } catch AetherEngineError.sessionNotReloadable {
            try await reopen(at: timeline.position)
        } catch {
            guard mine == ticket else { throw CancellationError() }
            let failure = Mapping.failure(engine.errorInfo, error: error, sourceError: source?.lastError,
                                          position: timeline.position)
            ownFailure = failure
            sync()
            throw failure
        }
    }

    /// We open it again, as if it were new, and set everything as it was.
    func reopen(at position: Double) async throws {
        guard let again = beginReopening(at: position) else { throw PlaybackFailure(.nothingLoaded) }
        try await again()
    }

    /// The first half happens at once, so that nobody takes the old session's end for
    /// the state of the new one.
    func beginReopening(at position: Double) -> (() async throws -> Void)? {
        guard let source else { return nil }
        ticket += 1
        isOpening = true
        ownFailure = nil
        let mine = ticket
        let carry = wasOpen
            ? Carry(audio: selectedAudioTrack, subtitle: selectedSubtitleTrack, secondary: selectedSecondarySubtitleTrack)
            : nil
        dropExtractor()
        timeline.position = position
        state = .loading(wasOpen ? .reopening : .connecting)
        return { [self] in try await open(source, at: position, ticket: mine, carrying: carry) }
    }

    // MARK: The position over a reopening

    /// A file without an index (TS) is cut by the clock, and where the pictures really
    /// are the engine finds out once they are there. It then starts at the next keyframe
    /// instead of where it was, and a little further every time. So it is looked at
    /// after the start, and put right.
    func holdPosition(_ position: Double? = nil) {
        guard !timeline.isLive else { return }
        let expected = position ?? expectedPosition ?? engine.currentTime
        expectedPosition = expected
        positionCheck?.cancel()
        let old = engine.currentAVPlayerItem
        let mine = ticket
        positionCheck = Task { @MainActor [weak self] in
            let step = 0.05
            var played = 0.0
            var ready = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(step))
                guard let self, mine == self.ticket, !Task.isCancelled else { return }
                if self.isOpening && self.engine.state == .loading { continue }
                guard !self.isBroken else { return self.releasePosition() }
                guard self.engine.state == .playing || self.engine.state == .paused, !self.engine.isSeeking else { continue }
                // Decoded here, it starts where it is told to.
                guard self.engine.videoRoute == .loopback else { return self.releasePosition() }
                guard let item = self.engine.currentAVPlayerItem, item !== old, item.status == .readyToPlay else { continue }
                if self.engine.currentAVPlayer?.timeControlStatus == .playing { played += step * self.storedRate }
                ready += 1
                guard ready >= 6 else { continue }
                self.noteShift()
                let off = self.engine.currentTime - (expected + played)
                if abs(off) > (played > 0 ? 0.5 : 0.1) { await self.engine.seek(to: expected + played, exact: true) }
                guard mine == self.ticket, !Task.isCancelled else { return }
                return self.releasePosition()
            }
        }
    }

    /// Without an index the clock also gains two pictures with some of the seeks, one way
    /// only: 1.5 s after 300 of them, and the subtitles and the place to resume with it.
    /// A new session has it right.
    private var clockHasDrifted: Bool {
        guard engine.videoRoute == .loopback, !timeline.isLive, let item = engine.currentAVPlayerItem,
              let first = firstShift, first.item == ObjectIdentifier(item) else { return false }
        return (0.12..<1).contains(abs(engine.playlistShiftSeconds - first.shift))
    }

    private func startClockAgain(at position: Double) async {
        try? await rebuild(at: position) { _ in }
        await positionCheck?.value
        // The engine starts at the beginning for anything near it.
        if position < 5, !isBroken, !Task.isCancelled { await engine.seek(to: position, exact: true) }
    }

    func noteShift() {
        guard engine.videoRoute == .loopback, let item = engine.currentAVPlayerItem else { return }
        let id = ObjectIdentifier(item)
        if firstShift?.item != id { firstShift = (id, engine.playlistShiftSeconds) }
    }

    func releasePosition() {
        positionCheck?.cancel()
        positionCheck = nil
        expectedPosition = nil
    }

    // MARK: Transport

    public func play() {
        guard request != nil else { return }
        if isOpening {
            wantsToPlay = true
            engine.play()
            return
        }
        wantsToPlay = true
        if isBroken {
            let position = engine.state == .ended && ownFailure == nil ? 0 : timeline.position
            if let again = beginReopening(at: position) { Task { try? await again() } }
            return
        } else if engine.needsForegroundVideoRestore {
            Task { try? await rebuild { $0.autoplay = true } }
        } else {
            engine.play()
            applyRate()
        }
        sync()
    }

    public func pause() {
        guard request != nil else { return }
        wantsToPlay = false
        engine.pause()
        sync()
    }

    public func togglePlayPause() { wantsToPlay ? pause() : play() }

    @discardableResult
    public func seek(to position: Double, mode: SeekMode) async -> Bool {
        guard request != nil, position.isFinite else { return false }
        var target = max(0, position)
        if timeline.duration > 0, !timeline.isLive { target = min(target, timeline.duration) }
        if !isOpening, isBroken {
            do { try await reopen(at: target) } catch { return false }
            return true
        }
        releasePosition()
        timeline.position = target
        lastSeek = nil
        seekSerial += 1
        let serial = seekSerial
        let film = ticket
        await engine.seek(to: target, exact: mode == .exact)
        // While it still loads, the engine only makes a note of the seek and does it later.
        var idle = 0
        while serial == seekSerial, film == ticket, !isBroken, idle < 15 {
            if let event = lastSeek, abs(event.target - target) < 0.01 {
                switch event.outcome {
                case .landed(let rendered):
                    updateOrigin()
                    // A session that began in the middle of a file without an index can't
                    // reach its first seconds; one that begins there can.
                    let short = engine.videoRoute == .loopback && target < 15 && rendered - target > 0.3
                    if clockHasDrifted || short { await startClockAgain(at: target) }
                    return true
                case .rejected: return false
                case .began, .superseded, .stalled: break
                }
            }
            idle = engine.isSeeking || engine.state == .loading ? 0 : idle + 1
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    public func seekToLive() async { await engine.seekToLiveEdge() }

    public func applyRate() {
        guard request != nil else { return }
        // 2 for a film, 3 for music. Beyond 2 AVPlayer shows keyframes alone
        // on a phone (the simulator doesn't), which looks like a stuck picture.
        engine.setRate(Float(min(storedRate, Double(engine.maxSupportedRate))))
    }

    func applyVolume() { engine.volume = isMuted ? 0 : Float(min(max(volume, 0), 1)) }

    // MARK: Tracks

    public func selectAudioTrack(_ id: Int) {
        guard id != selectedAudioTrack, audioTracks.contains(where: { $0.id == id }) else { return }
        if wasOpen, !isOpening { holdPosition() }
        engine.selectAudioTrack(index: id)
    }

    public func selectSubtitleTrack(_ id: Int?, for slot: SubtitleSlot) {
        (slot == .primary ? subtitles : secondarySubtitles).held = nil
        switch (slot, id) {
        case (.primary, let id?): engine.selectSubtitleTrack(index: id)
        case (.primary, nil): engine.clearSubtitle()
        case (.secondary, let id?): engine.selectSecondarySubtitleTrack(index: id)
        case (.secondary, nil): engine.clearSecondarySubtitle()
        }
        sync()
    }

    @discardableResult
    public func addSubtitle(_ subtitle: ExternalSubtitle) -> SubtitleTrack? {
        guard request != nil else { return nil }
        let info = engine.addExternalSubtitleTrack(Mapping.externalTrack(subtitle))
        externals[info.id] = subtitle
        request?.externalSubtitles.append(subtitle)
        sync()
        return Mapping.subtitleTrack(info, external: subtitle)
    }

    public func removeSubtitle(_ id: Int) {
        guard let subtitle = externals.removeValue(forKey: id) else { return }
        request?.externalSubtitles.removeAll { $0 == subtitle }
        let held = [subtitles, secondarySubtitles].filter { $0.held == id }
        engine.removeExternalSubtitleTrack(id: id)
        // The engine has nothing more to clear, so it doesn't say so.
        for feed in held { feed.reset() }
        sync()
    }

    @discardableResult
    public func reloadSubtitle(_ id: Int) -> SubtitleTrack? {
        guard let subtitle = externals[id] else { return nil }
        let first = engine.isSubtitleActive && engine.activeSubtitleTrackIndex == id
        let second = engine.isSecondarySubtitleActive && engine.activeSecondarySubtitleTrackIndex == id
        if first { subtitles.held = id }
        if second { secondarySubtitles.held = id }
        externals[id] = nil
        engine.removeExternalSubtitleTrack(id: id)
        let info = engine.addExternalSubtitleTrack(Mapping.externalTrack(subtitle))
        externals[info.id] = subtitle
        if first {
            subtitles.held = info.id
            engine.selectSubtitleTrack(index: info.id)
        }
        if second {
            secondarySubtitles.held = info.id
            engine.selectSecondarySubtitleTrack(index: info.id)
        }
        sync()
        // A file without lines, or one that can't be read any more, ends it too.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self else { return }
            if subtitles.held == info.id {
                subtitles.held = nil
                take(engine.subtitleCues, into: \.subtitles, track: engine.activeSubtitleTrackIndex)
            }
            if secondarySubtitles.held == info.id {
                secondarySubtitles.held = nil
                take(engine.secondarySubtitleCues, into: \.secondarySubtitles, track: engine.activeSecondarySubtitleTrackIndex)
            }
            sync()
        }
        return Mapping.subtitleTrack(info, external: subtitle)
    }

    private func applySubtitleDelay() {
        // The engine reads a film a second time to have lines ready before their time.
        // Only an earlier subtitle needs that.
        engine.maximumSubtitleAdvanceSeconds = storedSubtitleDelay < 0 ? 60 : 0
        engine.maximumSubtitleDelaySeconds = 60
        engine.setSoftwareSubtitleDelay(storedSubtitleDelay)
        showSubtitles()
    }

    public var subtitleTime: Double { currentPosition - storedSubtitleDelay }

    func showSubtitles() {
        let time = subtitleTime
        subtitles.show(at: time)
        secondarySubtitles.show(at: time)
    }

    // MARK: Chapters and discs

    public func seek(to chapter: Chapter) async {
        if !engine.discChapters.isEmpty, engine.discChapters.contains(where: { $0.id == chapter.id }) {
            engine.selectChapter(id: chapter.id)
        } else {
            await seek(to: chapter.start, mode: .exact)
        }
    }

    public func selectDiscTitle(_ id: Int) {
        guard let title = discTitles.first(where: { $0.id == id }), id != selectedDiscTitle else { return }
        request?.discTitle = id
        request?.discPlaylist = title.playlist
        dropExtractor()
        thumbnails.reset()
        releasePosition()
        engine.selectTitle(id: id)
    }

    // MARK: Picture

    func applyAspect(animated: Bool) {
        // The whole frame made to cover the view is what "aspect fill" is, and this way
        // the engine animates it.
        engine.setFillPictureArea(aspect == .fill ? CGRect(x: 0, y: 0, width: 1, height: 1) : nil,
                                  scaling: .cover, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    public func setFELHandling(_ handling: FELHandling) async throws {
        guard handling != felHandling else { return }
        let before = felHandling
        felHandling = handling
        request?.felHandling = handling
        guard request != nil, wasOpen, engine.sourceDVProfile == 7 else { return }
        if isBroken { return }
        #if MPG_DUAL_LAYER
        // Which way both layers go is only decided by a fresh load.
        if handling == .dualLayer || before == .dualLayer { return try await reopen(at: timeline.position) }
        #else
        if (handling == .profile81) == (before == .profile81) { return }
        #endif
        try await rebuild { $0.foldsDolbyVisionFEL = handling != .profile81 }
    }

    public func captureFrame() async -> CGImage? { await engine.captureDisplayedFrame()?.image }

    // MARK: Surface

    public func attach(_ surface: PlayerSurfaceView) {
        surfaces.removeAll { $0.view == nil || $0.view === surface }
        let content = AetherPlayerView()
        content.backgroundColor = .clear
        surfaces.append(Surface(view: surface, content: content))
        surface.setContent(content, visible: hasPicture)
        engine.bind(view: content)
    }

    public func detach(_ surface: PlayerSurfaceView) {
        guard let at = surfaces.firstIndex(where: { $0.view === surface }) else { return }
        engine.unbind(view: surfaces[at].content)
        surface.setContent(nil, visible: false)
        surfaces.remove(at: at)
    }

    func setHasPicture(_ value: Bool) {
        if hasPicture != value { hasPicture = value }
        for surface in surfaces { surface.view?.setPictureVisible(value) }
    }

    #if targetEnvironment(simulator)
    /// VideoToolbox in the simulator crashes the process with 10-bit AV1 (AetherEngine #1280).
    private func refuseWhatCrashesTheSimulator(_ loaded: LoadedSource) async throws {
        guard looksForAV1, !loaded.isLive, let source = loaded.makeIndependentSource() else { return }
        var options = LoadOptions()
        options.httpHeaders = loaded.headers
        options.skipsContainerAttachments = true
        let probe = await Task.detached { [options] in try? AetherEngine.probe(source: source, options: options) }.value
        guard let probe, probe.videoCodecName == "av1", (probe.videoStreamFormat?.bitDepth ?? 8) > 8 else { return }
        throw PlaybackFailure(.simulatorCannotDecode, detail: "10-bit AV1 crashes the simulator; use a device")
    }
    #endif
}

/// The engine has one place for its log lines. One of them says what no property does:
/// that both layers of a Profile 7 film are being composed.
final class LogTap: @unchecked Sendable {
    static let shared = LogTap()
    private let lock = NSLock()
    private var _handler: (@Sendable (String) -> Void)?
    private var _dualLayerTaken = false

    var handler: (@Sendable (String) -> Void)? {
        get { lock.withLock { _handler } }
        set { lock.withLock { _handler = newValue } }
    }

    var dualLayerTaken: Bool {
        get { lock.withLock { _dualLayerTaken } }
        set { lock.withLock { _dualLayerTaken = newValue } }
    }

    private init() {
        EngineLog.handler = { [unowned self] line in
            if line.contains("DV P7 dual-layer route: taken") { dualLayerTaken = true }
            handler?(line)
        }
    }
}
