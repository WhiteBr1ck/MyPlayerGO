import Foundation
import SwiftUI
import UIKit

/// A player without media, for previews and UI tests: its clock runs, tracks,
/// chapters and subtitles are there, and every control does what it should.
@MainActor @Observable
public final class FakePlaybackEngine: PlaybackEngine {
    public struct Script {
        public var duration: Double = 6120
        /// How long `load` takes.
        public var loadingTime: Duration = .milliseconds(400)
        /// `load` ends with this.
        public var failure: PlaybackFailure?
        public var details: MediaDetails = FakePlaybackEngine.sampleDetails
        public var chapters: [Chapter] = FakePlaybackEngine.sampleChapters
        public var discTitles: [DiscTitle] = []
        public var statistics = PlaybackStatistics(
            path: .native, videoDecoder: .hardware, videoDecoderName: "VideoToolbox HEVC (HW)",
            audioDecoderName: "Stream-copy (EAC3+JOC Atmos)", presentedRange: .dolbyVision,
            profile7: .felFolded(.active), audio: .passthrough, bitrate: 58.4, averageBitrate: 61.2,
            framesPerSecond: 23.976, droppedFrames: 0, bufferSeconds: 40, networkThroughput: 212, bytesRead: 0,
            cacheBytes: 310_000_000, memoryMB: 240)
        /// The time goes this much faster, for tests.
        public var clockSpeed: Double = 1

        public init() {}
    }

    public var script: Script

    public private(set) var state: PlaybackState = .idle
    public private(set) var wantsToPlay = false
    public private(set) var request: PlaybackRequest?
    public let timeline = PlaybackTimeline()
    public private(set) var hasPicture = false
    public private(set) var canSeek = false
    public private(set) var scrub: ScrubState?
    public let thumbnails = ThumbnailProvider()

    private var storedRate = 1.0
    public var rate: Double {
        get { storedRate }
        set { storedRate = min(max(newValue, rateRange.lowerBound), rateRange.upperBound) }
    }
    public let rateRange: ClosedRange<Double> = 0.25...2
    public var volume = 1.0
    public var isMuted = false
    public var audioDelay = 0.0
    public var subtitleDelay = 0.0 { didSet { showSubtitles() } }

    public private(set) var audioTracks: [AudioTrack] = []
    public private(set) var selectedAudioTrack: Int?
    public private(set) var subtitleTracks: [SubtitleTrack] = []
    public private(set) var selectedSubtitleTrack: Int?
    public private(set) var selectedSecondarySubtitleTrack: Int?
    public let subtitles = SubtitleFeed()
    public let secondarySubtitles = SubtitleFeed()
    public private(set) var attachedFonts: [AttachedFont] = []
    public private(set) var attachedFontsAreComplete = true

    public private(set) var chapters: [Chapter] = []
    public private(set) var discTitles: [DiscTitle] = []
    public private(set) var selectedDiscTitle: Int?

    public var aspect: PictureAspect = .fit { didSet { surfaces.allObjects.forEach { ($0.content as? FakePicture)?.fill = aspect == .fill } } }
    public private(set) var felHandling: FELHandling = .curveFold

    public private(set) var pictureInPicture = PictureInPictureState()
    public var startsPictureInPictureAutomatically = false
    @ObservationIgnored public var onRestoreInterface: (@MainActor () async -> Void)?
    public var airPlay = AirPlayState()

    public var playsInBackground = true
    public var nowPlaying: NowPlayingItem?
    @ObservationIgnored public var onRemoteCommand: (@MainActor (RemoteCommand) -> Bool)?
    public var remoteSkipInterval = 10.0
    public private(set) var details: MediaDetails?
    public private(set) var statistics: PlaybackStatistics?

    @ObservationIgnored private var ticket = 0
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var position = 0.0
    @ObservationIgnored private var reference = ContinuousClock.now
    @ObservationIgnored private let surfaces = NSHashTable<PlayerSurfaceView>.weakObjects()

    public init(script: Script = Script()) {
        self.script = script
        thumbnails.loader = { position, width in
            try? await Task.sleep(for: .milliseconds(60))
            return FakePicture.still(at: position, width: width).map { Still(image: $0, position: (position / 2).rounded(.down) * 2) }
        }
    }

    // MARK: Loading

    public func load(_ request: PlaybackRequest) async throws {
        end()
        let mine = ticket
        self.request = request
        wantsToPlay = request.startsPlaying
        rate = request.rate
        felHandling = request.felHandling
        audioDelay = request.audioDelay
        subtitleDelay = request.subtitleDelay
        for phase in [LoadingPhase.connecting, .opening, .analyzing, .firstPicture] {
            state = .loading(phase)
            try? await Task.sleep(for: script.loadingTime / 4)
            guard mine == ticket else { throw CancellationError() }
        }
        if let failure = script.failure {
            state = .failed(failure)
            wantsToPlay = false
            throw failure
        }
        details = script.details
        audioTracks = script.details.audio
        subtitleTracks = script.details.subtitles
        request.externalSubtitles.forEach { addSubtitle($0) }
        chapters = script.chapters.isEmpty ? request.chapters : script.chapters
        discTitles = script.discTitles
        selectedDiscTitle = request.discTitle ?? discTitles.first?.id
        selectedAudioTrack = Self.pick(request.audio, audioTracks.map { ($0.id, $0.language, $0.isDefault) })
            ?? audioTracks.first?.id
        if request.subtitle != .automatic {
            selectedSubtitleTrack = Self.pick(request.subtitle, subtitleTracks.map { ($0.id, $0.language, false) })
        }
        statistics = script.statistics
        timeline.duration = script.duration
        timeline.isLive = if case .live = request.source { true } else { false }
        canSeek = true
        thumbnails.isAvailable = true
        pictureInPicture.isPossible = true
        move(to: request.startPosition)
        setHasPicture(!request.audioOnly)
        state = wantsToPlay ? .playing : .paused
        run()
    }

    private static func pick(_ choice: TrackChoice, _ tracks: [(id: Int, language: String?, isDefault: Bool)]) -> Int? {
        switch choice {
        case .automatic: tracks.first { $0.isDefault }?.id
        case .off: nil
        case .track(let id): tracks.first { $0.id == id }?.id
        case .languages(let list): list.lazy.compactMap { l in tracks.first { $0.language == l }?.id }.first
        }
    }

    public func stop() {
        end()
        request = nil
        state = .idle
    }

    private func end() {
        ticket += 1
        clock?.cancel()
        clock = nil
        wantsToPlay = false
        timeline.reset()
        subtitles.reset()
        secondarySubtitles.reset()
        thumbnails.reset()
        scrub = nil
        details = nil
        statistics = nil
        audioTracks = []
        subtitleTracks = []
        selectedAudioTrack = nil
        selectedSubtitleTrack = nil
        selectedSecondarySubtitleTrack = nil
        chapters = []
        discTitles = []
        selectedDiscTitle = nil
        canSeek = false
        pictureInPicture = PictureInPictureState()
        setHasPicture(false)
    }

    public func reload() async throws {
        guard let request else { throw PlaybackFailure(.nothingLoaded) }
        if case .failed = state { return try await load(request) }
        let before = state
        state = .loading(.reopening)
        try? await Task.sleep(for: script.loadingTime / 2)
        state = before
    }

    /// For tests: playback breaks now.
    public func fail(_ failure: PlaybackFailure) {
        guard request != nil else { return }
        wantsToPlay = false
        state = .failed(failure)
    }

    /// For tests: waiting for data, until nil.
    public func setBuffering(_ progress: Double??) {
        guard state.isActive else { return }
        if let progress { state = .buffering(progress: progress) } else { state = wantsToPlay ? .playing : .paused }
    }

    // MARK: The clock

    private func run() {
        reference = .now
        let mine = ticket
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, mine == self.ticket else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        let now = ContinuousClock.now
        let passed = now - reference
        reference = now
        guard state == .playing else { return }
        let seconds = Double(passed.components.seconds) + Double(passed.components.attoseconds) / 1e18
        move(to: position + seconds * rate * script.clockSpeed)
        if position >= script.duration {
            state = .ended
            wantsToPlay = false
        }
    }

    private func move(to new: Double) {
        position = min(max(0, new), script.duration)
        timeline.position = position
        timeline.bufferedPosition = min(script.duration, position + 40)
        timeline.bufferedRanges = [max(0, position - 60)...timeline.bufferedPosition]
        showSubtitles()
        surfaces.allObjects.forEach { ($0.content as? FakePicture)?.position = position }
    }

    public var currentPosition: Double { position }
    public var subtitleTime: Double { position - subtitleDelay }

    private func showSubtitles() {
        for (feed, id) in [(subtitles, selectedSubtitleTrack), (secondarySubtitles, selectedSecondarySubtitleTrack)] {
            let track = subtitleTracks.first { $0.id == id }
            let cues = track.map { Self.cues(for: $0, around: subtitleTime) } ?? []
            if cues != feed.cues { feed.cues = cues }
            feed.show(at: subtitleTime)
        }
    }

    // MARK: Transport

    public func play() {
        guard request != nil else { return }
        wantsToPlay = true
        switch state {
        case .ended:
            move(to: 0)
            state = .playing
        case .paused: state = .playing
        case .failed: Task { try? await reload() }
        default: break
        }
    }

    public func pause() {
        wantsToPlay = false
        if state == .playing || state.isWaiting && !isLoading { state = .paused }
    }

    private var isLoading: Bool { if case .loading = state { true } else { false } }

    public func togglePlayPause() { wantsToPlay ? pause() : play() }

    @discardableResult
    public func seek(to target: Double, mode: SeekMode) async -> Bool {
        guard canSeek else { return false }
        move(to: target)
        state = .seeking
        try? await Task.sleep(for: .milliseconds(120))
        guard state == .seeking else { return false }
        state = wantsToPlay ? .playing : .paused
        return true
    }

    public func seekToLive() async { await seek(to: script.duration, mode: .fast) }

    @discardableResult
    public func step(to direction: KeyframeDirection) async -> Double? {
        let target = direction == .next ? (position / 2 + 0.01).rounded(.up) * 2 : (position / 2 - 0.01).rounded(.down) * 2
        guard target >= 0, target < script.duration else { return nil }
        return await seek(to: target, mode: .exact) ? target : nil
    }

    // MARK: Scrubbing

    public func beginScrub() {
        guard canSeek, scrub == nil else { return }
        scrub = ScrubState(position: position)
        moveScrub(to: position)
    }

    public func moveScrub(to target: Double) {
        guard scrub != nil else { return }
        let target = min(max(0, target), script.duration)
        scrub?.position = target
        Task {
            if let still = await thumbnails.still(at: target) { scrub?.still = still }
        }
    }

    public func endScrub(commit: Bool) async {
        guard let target = scrub?.position else { return }
        scrub = nil
        if commit { await seek(to: target, mode: .exact) }
    }

    // MARK: Tracks

    public func selectAudioTrack(_ id: Int) {
        if audioTracks.contains(where: { $0.id == id }) { selectedAudioTrack = id }
    }

    public func selectSubtitleTrack(_ id: Int?, for slot: SubtitleSlot) {
        guard id == nil || subtitleTracks.contains(where: { $0.id == id }) else { return }
        switch slot {
        case .primary: selectedSubtitleTrack = id
        case .secondary: selectedSecondarySubtitleTrack = id
        }
        showSubtitles()
    }

    @discardableResult
    public func addSubtitle(_ subtitle: ExternalSubtitle) -> SubtitleTrack? {
        guard request != nil else { return nil }
        let id = max(100_000, (subtitleTracks.map(\.id).max() ?? 0) + 1)
        let isASS = ["ass", "ssa"].contains((subtitle.format ?? subtitle.url.pathExtension).lowercased())
        let track = SubtitleTrack(id: id, title: subtitle.name ?? subtitle.url.lastPathComponent, language: subtitle.language,
                                  kind: isASS ? .ass : .text, codec: isASS ? "ass" : "subrip", isForced: subtitle.isForced,
                                  isHearingImpaired: subtitle.isHearingImpaired, external: subtitle)
        subtitleTracks.append(track)
        return track
    }

    public func removeSubtitle(_ id: Int) {
        guard subtitleTracks.first(where: { $0.id == id })?.external != nil else { return }
        subtitleTracks.removeAll { $0.id == id }
        if selectedSubtitleTrack == id { selectedSubtitleTrack = nil }
        if selectedSecondarySubtitleTrack == id { selectedSecondarySubtitleTrack = nil }
        showSubtitles()
    }

    @discardableResult
    public func reloadSubtitle(_ id: Int) -> SubtitleTrack? {
        guard let subtitle = subtitleTracks.first(where: { $0.id == id })?.external else { return nil }
        let first = selectedSubtitleTrack == id, second = selectedSecondarySubtitleTrack == id
        removeSubtitle(id)
        guard let track = addSubtitle(subtitle) else { return nil }
        if first { selectSubtitleTrack(track.id, for: .primary) }
        if second { selectSubtitleTrack(track.id, for: .secondary) }
        return track
    }

    public func seek(to chapter: Chapter) async { await seek(to: chapter.start, mode: .exact) }

    public func selectDiscTitle(_ id: Int) {
        guard discTitles.contains(where: { $0.id == id }) else { return }
        selectedDiscTitle = id
        move(to: 0)
    }

    // MARK: The rest

    public func setFELHandling(_ handling: FELHandling) async throws {
        guard handling != felHandling else { return }
        felHandling = handling
        script.statistics.profile7 = switch handling {
        case .curveFold: .felFolded(.active)
        case .profile81: .felAsProfile81
        case .dualLayer: .dualLayer
        }
        try await reload()
        if request != nil { statistics = script.statistics }
    }

    public func captureFrame() async -> CGImage? { hasPicture ? FakePicture.still(at: position, width: 1920) : nil }
    public func startPictureInPicture() { if pictureInPicture.isPossible { pictureInPicture.isActive = true } }

    public func stopPictureInPicture() {
        guard pictureInPicture.isActive else { return }
        Task {
            await onRestoreInterface?()
            pictureInPicture.isActive = false
        }
    }

    public func movePictureToAirPlay() {
        guard airPlay.canMovePicture else { return }
        airPlay.canMovePicture = false
        airPlay.showsPicture = true
    }

    public func willBackground() { if !playsInBackground, !pictureInPicture.isActive { pause() } }
    public func didForeground() {}
    public func setRemoteQueue(next: (@MainActor @Sendable () -> Void)?, previous: (@MainActor @Sendable () -> Void)?) {}

    /// For tests: a button on the lock screen.
    public func sendRemote(_ command: RemoteCommand) {
        if onRemoteCommand?(command) == true { return }
        switch command {
        case .play: play()
        case .pause: pause()
        case .togglePlayPause: togglePlayPause()
        case .skip(let seconds): Task { await skip(by: seconds) }
        case .seek(let target): Task { await seek(to: target) }
        case .next, .previous: break
        }
    }

    // MARK: Surface

    public func attach(_ surface: PlayerSurfaceView) {
        surfaces.add(surface)
        let picture = FakePicture()
        picture.position = position
        picture.fill = aspect == .fill
        surface.setContent(picture, visible: hasPicture)
    }

    public func detach(_ surface: PlayerSurfaceView) {
        surfaces.remove(surface)
        surface.setContent(nil, visible: false)
    }

    private func setHasPicture(_ value: Bool) {
        hasPicture = value
        surfaces.allObjects.forEach { $0.setPictureVisible(value) }
    }
}

/// Bars at 2.39:1 that slowly change their colour.
private final class FakePicture: UIView {
    var position = 0.0 { didSet { setNeedsDisplay() } }
    var fill = false { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let ratio = 2.39
        var size = CGSize(width: bounds.width, height: bounds.width / ratio)
        if fill ? size.height < bounds.height : size.height > bounds.height {
            size = CGSize(width: bounds.height * ratio, height: bounds.height)
        }
        let frame = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        Self.draw(at: position, in: frame)
    }

    static func draw(at position: Double, in frame: CGRect) {
        for i in 0..<7 {
            let hue = (Double(i) / 7 + position / 240).truncatingRemainder(dividingBy: 1)
            UIColor(hue: hue, saturation: 0.45, brightness: 0.55, alpha: 1).setFill()
            let width = frame.width / 7
            UIRectFill(CGRect(x: frame.minX + width * Double(i), y: frame.minY, width: width + 1, height: frame.height))
        }
    }

    static func still(at position: Double, width: Int) -> CGImage? {
        let size = CGSize(width: width, height: Int(Double(width) / 2.39))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(at: position, in: CGRect(origin: .zero, size: size))
        }.cgImage
    }
}

public extension FakePlaybackEngine {
    nonisolated static var sampleDetails: MediaDetails {
        MediaDetails(
            container: .matroska, duration: 6120, fileSize: 46_800_000_000, bitrate: 61_200_000,
            video: VideoDetails(codec: .hevc, profile: "Main 10", width: 3840, height: 2160, frameRate: 23.976,
                                bitrate: 56_000_000, bitDepth: 10, pixelFormat: "yuv420p10le", primaries: "bt2020",
                                transfer: "smpte2084", matrix: "bt2020nc", range: "tv", scan: .progressive,
                                dynamicRange: .dolbyVision,
                                dolbyVision: DolbyVisionInfo(profile: 7, level: 6, compatibilityID: 6, enhancementLayer: .fel)),
            audio: [
                AudioTrack(id: 1, title: "", language: "eng", codec: .trueHD, channels: 8, layout: "7.1", bitDepth: 24,
                           bitrate: 4_600_000, objectAudio: .dolbyAtmos, isDefault: true),
                AudioTrack(id: 2, title: "", language: "zho", codec: .eac3, channels: 6, layout: "5.1(side)",
                           bitrate: 768_000, objectAudio: .dolbyAtmos),
                AudioTrack(id: 3, title: "", language: "jpn", codec: .dtsHDMasterAudio, channels: 8, layout: "7.1",
                           bitDepth: 24, bitrate: 5_100_000, objectAudio: .dtsX),
                AudioTrack(id: 4, title: "Commentary", language: "eng", codec: .ac3, channels: 2, layout: "stereo",
                           bitrate: 192_000, isCommentary: true),
            ],
            subtitles: [
                SubtitleTrack(id: 5, title: "简体中文", language: "zho", kind: .ass, codec: "ass"),
                SubtitleTrack(id: 6, title: "English", language: "eng", kind: .text, codec: "subrip"),
                SubtitleTrack(id: 7, title: "English (SDH)", language: "eng", kind: .bitmap, codec: "hdmv_pgs_subtitle",
                              isHearingImpaired: true),
            ])
    }

    nonisolated static var sampleChapters: [Chapter] {
        let titles = ["Opening", "The Letter", "Departure", "Night Train", "The Harbour", "Rain", "Return", "Credits"]
        return titles.enumerated().map { i, title in
            Chapter(id: i, title: title, start: Double(i) * 765, end: Double(i + 1) * 765)
        }
    }

    /// A line of 3 seconds every 4, for as far as a real track would know them.
    private static func cues(for track: SubtitleTrack, around time: Double) -> [SubtitleCue] {
        let lines = track.language == "zho"
            ? ["我们该走了。", "再等一会儿。\n火车还没来。", "你听见了吗？", "那是海的声音。"]
            : ["We should go.", "Wait a little longer.\nThe train isn't here yet.", "Do you hear that?", "That's the sea."]
        let first = max(0, Int(time / 4) - 5)
        return (first..<(first + 20)).map { i in
            let line = lines[i % lines.count]
            let italic = i % 4 == 2
            return SubtitleCue(id: i, start: Double(i) * 4 + 0.5, end: Double(i) * 4 + 3.5,
                               content: .text(SubtitleText(runs: [SubtitleRun(line, isItalic: italic)])))
        }
    }
}
