import Foundation
import Observation
import PlayerEngine
import SwiftUI
import UIKit

/// What plays, for the whole app: it opens things through the backend, hands
/// them to the engine, and tells the backend how it goes, so that history,
/// progress on media servers, skipping intros, live comments and subtitle
/// translation work as on the desktop.
///
/// Screens call `play(_:in:)`; the player screen shows when `isPresented`.
@Observable
final class PlayerSession {
    enum Problem: Equatable {
        /// The backend couldn't open it; its own words.
        case message(String)
        case playback(PlaybackFailure, String?)
    }

    enum Kind { case video, audio, live }

    let engine: any PlaybackEngine

    /// The player covers the screen. False with something loaded: the mini player.
    var isPresented = false { didSet { if oldValue, !isPresented { keepPlace() } } }
    private(set) var kind = Kind.video
    /// What was asked for, from the tap on.
    private(set) var item: API.MediaItem?
    private(set) var request: API.PlayRequest?
    private(set) var title = ""
    private(set) var logoURL: String?
    /// From the tap until the engine has the file.
    private(set) var isOpening = false
    private(set) var problem: Problem?
    private(set) var queue = PlayQueue()

    private(set) var skip = API.SkipInfo()
    /// The part (intro, recap, credits, preview) the film is in, unless the
    /// user waved it away.
    private(set) var segment: API.Segment?
    /// 0 to 1 while a part is about to be skipped by itself (4 s, as on the
    /// desktop); nil: it isn't.
    private(set) var skipCountdown: Double?
    /// The button of `segment` plays the next episode.
    var segmentPlaysNext: Bool {
        guard let s = segment, s.kind == "outro" || s.kind == "preview", queue.next != nil else { return false }
        return s.end >= engine.timeline.duration - 5 || skip.prefs.next
    }
    /// A part was skipped by itself: offered back for a few seconds.
    private(set) var skipped: API.Segment?

    private(set) var danmaku = API.DanmakuState()
    private(set) var comments: [API.Comment] = []

    private(set) var liveState = API.IptvLiveState()
    private(set) var translation = API.SubTransState()
    /// Asks for the state or changes it. What the backend has reported since is
    /// newer than its answer.
    func translation(from ask: () async throws -> API.SubTransState) async throws {
        let before = translation
        let answer = try await ask()
        if translation == before { translation = answer }
    }

    /// Bytes per second from servers.
    private(set) var networkSpeed = 0.0
    /// The same, or what the engine reads by itself (Jellyfin, Emby, Plex, channels).
    var speed: Double { networkSpeed > 0 ? networkSpeed : (engine.statistics?.networkThroughput ?? 0) * 125_000 }
    /// It doesn't lie on this device.
    private(set) var isRemote = true

    enum Repeat: String { case off, all, one }
    /// For music; kept for the next time.
    var repeats = Repeat(rawValue: UserDefaults.standard.string(forKey: "musicRepeat") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(repeats.rawValue, forKey: "musicRepeat") }
    }
    private(set) var isShuffled = false
    @ObservationIgnored private var inOrder: [API.MediaItem] = []

    /// 睡眠定时器, 播完这一部: nothing follows by itself after this one.
    var stopsAfterThis = false

    /// A channel has neither until the backend has answered.
    var isActive: Bool { item != nil || request != nil || isOpening || problem != nil }

    @ObservationIgnored private let backend = Backend.shared
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The last position of the film before, and its end. The next film waits:
    /// it would be the one that closes.
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var source: GoByteSource?
    @ObservationIgnored private var memory = TrackMemory.load()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var dismissedSegment: API.Segment?
    @ObservationIgnored private var watchedSegment: API.Segment?
    @ObservationIgnored private var fetched: [(at: Date, bytes: Int64)] = []
    @ObservationIgnored private var warmed: String?
    /// The generation whose film the engine has.
    @ObservationIgnored private var loaded = -1
    @ObservationIgnored private var asked: (fromStart: Bool, at: Double?) = (false, nil)
    @ObservationIgnored private var hold = UIBackgroundTaskIdentifier.invalid
    /// Stands still while the app is suspended.
    @ObservationIgnored private var lastBeat = Date.now
    @ObservationIgnored private var wasSuspended = false
    /// As they are now: what is changed while a film plays holds for it.
    private var settings: API.SoftwareSettings { AppModel.shared.settings }

    init(engine: any PlaybackEngine) {
        self.engine = engine
        engine.onRestoreInterface = { [weak self] in self?.isPresented = true }
        engine.onRemoteCommand = { [weak self] command in self?.remote(command) ?? false }
        observe()
    }

    // MARK: Playing

    /// Plays `item`. `list` is what it was shown among: the next and previous
    /// ones come from it.
    func play(_ item: API.MediaItem, in list: [API.MediaItem] = [], fromStart: Bool = false, at seconds: Double? = nil) {
        queue = PlayQueue(item, in: list)
        isShuffled = false
        open(item, fromStart: fromStart, at: seconds, present: true)
    }

    /// Plays any address the backend knows (a file picked on the phone, a link).
    func play(path: String, title: String = "", server: String = "local") {
        var item = API.MediaItem()
        item.id = "file:" + path
        item.path = path
        item.title = title.isEmpty ? (path as NSString).lastPathComponent : title
        item.serverId = server
        item.isRealFile = true
        play(item)
    }

    func playNext() {
        if let n = queue.next { step(to: n) } else if kind == .audio, repeats == .all, let first = queue.items.first { step(to: first) }
    }

    /// What plays stays first, the rest in any order; off: as it was.
    func setShuffled(_ on: Bool) {
        guard on != isShuffled, let now = queue.current else { return }
        isShuffled = on
        if on { inOrder = queue.items }
        queue = PlayQueue(now, in: on ? [now] + queue.items.filter { !$0.isSame(as: now) }.shuffled() : inOrder)
        setRemoteQueue()
    }

    func playPrevious() { if let p = queue.previous { step(to: p) } }
    func play(fromQueue item: API.MediaItem) { step(to: item) }

    private func step(to item: API.MediaItem) {
        queue.move(to: item)
        open(item, fromStart: item.isAudio, at: nil, present: isPresented)
    }

    /// A channel of 电视直播. `group` is the list it was picked in ("" all,
    /// "fav:", "recent:", "grp:<source>\u{0}<group>").
    func playChannel(_ channel: API.Channel, group: String) {
        begin(kind: .live, title: channel.name, present: true)
        run {
            try await self.backend.hostVoid()
            _ = try await self.backend.iptvPlay(channel.id, group: group)
        }
    }

    /// The channel after (1) or before (-1) in that list.
    func stepChannel(_ direction: Int) {
        run {
            let c = try await self.backend.iptvPlayAdjacent(direction)
            self.title = c.name
        }
    }

    func retryLive() { run { try await self.backend.iptvLiveRetry() } }

    /// Tries again what failed, where it was.
    func retry() {
        if kind == .live { retryLive(); return }
        guard let item else { return }
        // It never opened: as it was asked for.
        guard loaded == generation else { open(item, fromStart: asked.fromStart, at: asked.at, present: isPresented); return }
        let position = engine.currentPosition
        open(item, fromStart: false, at: position > 5 ? position : nil, present: isPresented)
    }

    /// Ends playback. The position is saved.
    func close() {
        opening?.cancel()
        rememberTracks()
        // Its last position, while the clock still counts as this film's.
        let last = report(full: false)
        generation += 1
        engine.stop()
        item = nil
        request = nil
        source = nil
        queue = PlayQueue()
        isOpening = false
        problem = nil
        reset()
        isPresented = false
        releaseBackground()
        closing = Task {
            await last?.value
            try? await backend.hostClose()
        }
    }

    private func open(_ item: API.MediaItem, fromStart: Bool, at seconds: Double?, present: Bool) {
        rememberTracks()
        begin(kind: item.isAudio ? .audio : .video, title: item.playerTitle, present: present)
        self.item = item
        findLogo(of: item)
        asked = (fromStart, seconds)
        run {
            let start = try await self.startPosition(of: item, fromStart: fromStart, at: seconds)
            try Task.checkCancellation()
            var r = API.PlayRequest()
            r.path = item.playablePath
            r.title = item.playerTitle
            r.serverId = item.serverId
            r.mediaId = item.id
            r.startSec = start
            r.hasBlurayMenu = item.hasBlurayMenu
            r.reportItemId = item.remoteId
            try await self.backend.hostPlay(r)
            try? await self.backend.hostSetQueue(self.queue.previous != nil, hasNext: self.queue.next != nil)
        }
    }

    private func begin(kind: Kind, title: String, present: Bool) {
        // What played before ends here, with its position: it neither sounds on
        // under the new title nor lends it its place.
        if let last = report(full: false) { closing = last }
        generation += 1
        request = nil
        source = nil
        // The small window, and the right to play in the background, would go
        // with a stop.
        if engine.pictureInPicture.isActive || UIApplication.shared.applicationState == .background { engine.pause() } else { engine.stop() }
        holdBackground()
        self.kind = kind
        self.title = title
        item = nil
        logoURL = nil
        problem = nil
        isOpening = true
        reset()
        if present { isPresented = true }
    }

    private func reset() {
        skip = API.SkipInfo()
        segment = nil
        skipped = nil
        dismissedSegment = nil
        watchedSegment = nil
        skipCountdown = nil
        danmaku = API.DanmakuState()
        comments = []
        liveState = API.IptvLiveState()
        translation = API.SubTransState()
    }

    private func run(_ body: @escaping () async throws -> Void) {
        opening?.cancel()
        let mine = generation
        opening = Task {
            await closing?.value
            do { try await body() } catch is CancellationError {} catch {
                guard mine == generation else { return }
                failed(.message(error.localizedDescription))
            }
        }
    }

    /// The film's logo in the place of its title, once its picture is there.
    private func findLogo(of item: API.MediaItem) {
        guard !item.isAudio else { return }
        let mine = generation
        Task {
            let logo = item.remoteId.isEmpty
                ? (AppModel.shared.settings.showScrapedTitle ? MetaStore.shared.known(item)?.logoUrl : nil)
                : try? await backend.msItem(item.serverId, id: item.remoteId).logoUrl
            guard let logo, !logo.isEmpty, await ImageStore.shared.load(logo, pixels: 480) != nil, mine == generation else { return }
            withAnimation(.smooth(duration: 0.3)) { logoURL = logo }
        }
    }

    private func failed(_ p: Problem) {
        isOpening = false
        problem = p
        if loaded != generation, request == nil || kind != .live { engine.stop() }
        releaseBackground()
    }

    /// Keeps the app awake between two films in the background: the sound of
    /// the one has ended, that of the other isn't there yet.
    private func holdBackground() {
        guard hold == .invalid else { return }
        hold = UIApplication.shared.beginBackgroundTask { [weak self] in self?.releaseBackground() }
    }

    private func releaseBackground() {
        guard hold != .invalid else { return }
        UIApplication.shared.endBackgroundTask(hold)
        hold = .invalid
    }

    /// Where the film goes on: the media server knows it for its own items,
    /// the history for files.
    private func startPosition(of item: API.MediaItem, fromStart: Bool, at seconds: Double?) async throws -> Double {
        let state = try await backend.getState()
        if let seconds { return seconds }
        guard !fromStart, settings.rememberProgress else { return 0 }
        let shared = (item.progress * Double(item.durationSec)).rounded(.down)
        if !item.remoteId.isEmpty { return shared }
        if let h = state.history.first(where: { $0.path == item.path || $0.mediaId == item.id }) {
            return h.durationSec <= 0 || h.positionSec < h.durationSec - 20 ? h.positionSec.rounded(.down) : 0
        }
        return shared
    }

    // MARK: From the backend

    private func observe() {
        listen(API.Events.hostLoad) { [weak self] m in self?.load(m) }
        listen(API.Events.hostCommand) { [weak self] c in self?.command(c.args) }
        listen(API.Events.skipInfo) { [weak self] s in self?.skip = s }
        listen(API.Events.iptvLive) { [weak self] s in self?.liveState = s }
        listen(API.Events.subTrans) { [weak self] s in self?.translation = s }
        listen(API.Events.danmaku) { [weak self] s in self?.received(s) }
        tasks.append(Task { [weak self] in
            var last = ""
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.beat()
                guard let self, self.request != nil else { continue }
                self.tick()
                // The state as a whole when something changed, else the clock.
                let mark = self.stateMark
                self.report(full: mark != last)
                last = mark
            }
        })
        tasks.append(Task { [weak self] in
            guard let engine = self?.engine else { return }
            for await state in Observations({ engine.state }) { self?.changed(to: state) }
        })
    }

    private func listen<T>(_ event: BackendEvent<T>, _ body: @escaping @MainActor (T) -> Void) {
        tasks.append(Task { for await v in Backend.shared.events(event) { body(v) } })
    }

    private func load(_ m: API.HostMedia) {
        // Of something closed or replaced meanwhile.
        guard m.request.live ? kind == .live && (isOpening || request != nil) : item != nil && m.request.mediaId == item?.id else { return }
        let mine = generation
        request = m.request
        isRemote = m.kind != "file"
        if kind != .live || !m.request.title.isEmpty { title = m.request.title }
        logoURL = m.request.logoUrl.isEmpty ? logoURL : m.request.logoUrl
        if m.request.live { kind = .live } else if m.audio { kind = .audio }
        opening?.cancel()
        opening = Task {
            do {
                let source = try await self.source(for: m)
                guard mine == generation else { return }
                var r = PlaybackRequest(source: source, title: title, startPosition: m.request.startSec)
                r.audioOnly = m.audio
                r.felHandling = Preferences.shared.felHandling
                r.keepsASSMarkup = true
                if kind == .video, !m.request.live { r.rate = Self.rememberedRate }
                r.externalSubtitles = m.subFiles.compactMap { Self.subtitle($0) }
                if m.request.live { r.liveRewindSeconds = 1800 }
                applyTracks(to: &r, path: m.request.displayPath)
                engine.playsInBackground = kind == .audio || Preferences.shared.playsInBackground
                engine.startsPictureInPictureAutomatically = kind != .audio && Preferences.shared.startsPiPOnLeaving
                engine.remoteSkipInterval = Double(max(5, settings.seekForwardSec))
                setRemoteQueue()
                publishNowPlaying()
                isOpening = false
                loaded = mine
                try await engine.load(r)
                guard mine == generation else { return }
                await addSideSubtitles(generation: mine)
            } catch is CancellationError {} catch let e as PlaybackFailure {
                guard mine == generation else { return }
                failed(.playback(e, self.source?.failureText))
            } catch {
                guard mine == generation else { return }
                failed(.message(error.localizedDescription))
            }
        }
    }

    private func source(for m: API.HostMedia) async throws -> MediaSource {
        source = nil
        switch m.kind {
        case "file":
            return .file(URL(filePath: OpenedFiles.shared.access(m.path)))
        case "disc":
            let files = try await backend.hostDiscFiles(m.server, path: m.path)
            return .discFolder(GoDiscFolder(server: m.server, files: files))
        case "bytes":
            let (server, path) = (m.server, m.path)
            let s = try await Task.detached(priority: .userInitiated) { try GoByteSource.open(server: server, path: path) }.value
            source = s
            return .bytes(s, name: m.name)
        default:
            guard let url = URL(string: m.url) else { throw Backend.Failure(message: L("playback.error.unreachable")) }
            var headers = m.headers
            let agent = headers.removeValue(forKey: "User-Agent")
            return m.request.live ? .live(url, headers: headers, userAgent: agent) : .url(url, headers: headers, userAgent: agent)
        }
    }

    /// The subtitles next to the film are looked for while it already plays.
    private func addSideSubtitles(generation mine: Int) async {
        guard kind == .video, let found = try? await backend.hostSideSubtitles(), mine == generation else { return }
        let had = engine.selectedSubtitleTrack
        for path in found { if let s = Self.subtitle(path) { engine.addSubtitle(s) } }
        guard had == nil, !found.isEmpty, let path = request?.displayPath else { return }
        let choice = memory.choice(for: path) ?? memory.neighbour(of: path)
        if choice?.subtitlesOff == true { return }
        let external = engine.subtitleTracks.filter { $0.external != nil }
        let best = external.first { $0.title == choice?.subtitleTitle }
            ?? preferred(external, languages: choice?.subtitleLanguage.map { [$0] } ?? settings.subLangs)
            ?? external.first { !$0.isForced } ?? external.first
        engine.selectSubtitleTrack(best?.id)
    }

    /// A subtitle file or address of the gateway, named as the file is.
    static func subtitle(_ path: String, title: String? = nil) -> ExternalSubtitle? {
        let url = path.contains("://") ? URL(string: path) : URL(filePath: path)
        guard let url else { return nil }
        var name = url.lastPathComponent
        if let c = URLComponents(url: url, resolvingAgainstBaseURL: false), !url.isFileURL,
           let inner = c.queryItems?.first(where: { $0.name == "path" || $0.name == "target" })?.value {
            name = ((inner.removingPercentEncoding ?? inner) as NSString).lastPathComponent
        }
        // What a media server says of its file.
        let said = url.isFileURL ? [:] : Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        func say(_ k: String) -> String? { said[k].flatMap { $0.isEmpty ? nil : $0 } }
        let ext = say("format") ?? (name as NSString).pathExtension.lowercased()
        let stem = (name as NSString).deletingPathExtension
        let language = SubtitleLanguage.guess(from: stem) ?? say("lang")
        return ExternalSubtitle(url: url, name: title ?? name, language: language, isForced: say("forced") != nil || stem.lowercased().hasSuffix(".forced"), isHearingImpaired: say("sdh") != nil, format: ext)
    }

    /// Which of a server's files it is, as the film's page counts them.
    static func order(_ s: ExternalSubtitle) -> Int? {
        URLComponents(url: s.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "order" }?.value.flatMap(Int.init)
    }

    /// The speed chosen last (播放速度): the next film starts with it.
    static var rememberedRate: Double {
        get { UserDefaults.standard.object(forKey: "playbackSpeed") as? Double ?? 1 }
        set { UserDefaults.standard.set(newValue, forKey: "playbackSpeed") }
    }

    // MARK: Tracks

    private func applyTracks(to r: inout PlaybackRequest, path: String) {
        let own = memory.choice(for: path)
        let c = own ?? memory.neighbour(of: path)
        r.audioDelay = own?.audioDelay ?? 0
        r.subtitleDelay = own?.subtitleDelay ?? 0
        if let id = c?.audioTrack { r.audio = .track(id) }
        else if let l = c?.audioLanguage { r.audio = .languages([l]) }
        else if !settings.audioLangs.isEmpty { r.audio = .languages(settings.audioLangs.filter { $0 != "orig" }) }
        if c?.subtitlesOff == true { r.subtitle = .off }
        else if let id = c?.subtitleTrack { r.subtitle = .track(id) }
        else if let l = c?.subtitleLanguage { r.subtitle = .languages([l]) }
        else if !settings.subLangs.isEmpty { r.subtitle = .languages(settings.subLangs.filter { $0 != "orig" }) }
    }

    private func preferred(_ tracks: [SubtitleTrack], languages: [String]) -> SubtitleTrack? {
        for l in languages {
            if let t = tracks.first(where: { SubtitleLanguage.matches($0.language, l) }) { return t }
        }
        return nil
    }

    /// Call after the user picks a track or a delay.
    func rememberTracks() {
        guard kind == .video, let path = request?.displayPath, !path.isEmpty, engine.state.isActive, !engine.audioTracks.isEmpty else { return }
        var c = TrackMemory.Choice()
        if let a = engine.audioTracks.first(where: { $0.id == engine.selectedAudioTrack }) {
            c.audioLanguage = a.language
            c.audioTitle = a.title
            c.audioTrack = a.id
        }
        if let s = engine.subtitleTracks.first(where: { $0.id == engine.selectedSubtitleTrack }) {
            c.subtitleLanguage = s.language
            c.subtitleTitle = s.title
            c.subtitleTrack = s.external == nil ? s.id : nil
        } else { c.subtitlesOff = !engine.subtitleTracks.isEmpty }
        c.audioDelay = engine.audioDelay
        c.subtitleDelay = engine.subtitleDelay
        if memory.choice(for: path).map({ var o = $0; o.used = c.used; return o == c }) != true { memory.remember(c, for: path) }
    }

    // MARK: Skipping intros and credits

    private func tick() {
        let now = Date.now
        let total = Int64(MPGFetched())
        if now.timeIntervalSince(fetched.last?.at ?? .distantPast) >= 0.9 {
            // Whole blocks are counted: on a slow net one takes seconds, and in
            // between nothing would seem to come. So it is the mean of a while.
            let window = isOpening || engine.state.isWaiting ? 12.0 : 3
            fetched.removeAll { now.timeIntervalSince($0.at) > 13 || $0.bytes > total }
            let from = fetched.first { now.timeIntervalSince($0.at) <= window + 0.5 }
            networkSpeed = from.map { Double(total - $0.bytes) / max(0.5, now.timeIntervalSince($0.at)) } ?? 0
            fetched.append((now, total))
        }
        guard kind == .video, engine.scrub == nil else { return }
        let t = engine.currentPosition
        warmNext(at: t)
        let inside = skip.segments.first { t >= $0.start && t < $0.end - 1 }
        if inside == nil { dismissedSegment = nil }
        let shown = inside == dismissedSegment ? nil : inside
        if shown != segment { withAnimation(.smooth(duration: 0.25)) { segment = shown } }
        guard let shown, skipped != shown, shown != watchedSegment else { skipCountdown = nil; return }
        let intro = shown.kind == "intro" || shown.kind == "recap"
        guard intro ? skip.prefs.autoIntro : skip.prefs.autoOutro else { skipCountdown = nil; return }
        // It stands still while the film does.
        guard case .playing = engine.state else { return }
        if let c = skipCountdown, c >= 1 { skipCountdown = nil; skipSegment(byItself: true) } else { skipCountdown = min(1, (skipCountdown ?? 0) + 0.125) }
    }

    /// Not skipped by itself this time; the button stays.
    func cancelSkip() {
        watchedSegment = segment
        withAnimation(.smooth(duration: 0.25)) { skipCountdown = nil }
    }

    /// The next film's start is read in the last minute of this one, so that
    /// it begins at once.
    private func warmNext(at t: Double) {
        let left = engine.timeline.duration - t
        guard let next = queue.next, warmed != next.id, engine.timeline.duration > 60, left < 60 || segment?.kind == "outro" else { return }
        warmed = next.id
        Task { try? await backend.hostWarm(next.serverId, path: next.path) }
    }

    func skipSegment(byItself: Bool = false) {
        guard let s = segment else { return }
        let next = segmentPlaysNext
        dismissedSegment = s
        skipCountdown = nil
        if next { playNext(); return }
        withAnimation(.smooth(duration: 0.25)) { segment = nil }
        Task { await engine.seek(to: s.end) }
        guard byItself else { return }
        withAnimation(.smooth(duration: 0.25)) { skipped = s }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if skipped == s { withAnimation(.smooth(duration: 0.25)) { skipped = nil } }
        }
    }

    /// Back into the part that was skipped by itself.
    func undoSkip() {
        guard let s = skipped else { return }
        dismissedSegment = s
        withAnimation(.smooth(duration: 0.25)) { skipped = nil }
        Task { await engine.seek(to: s.start) }
    }

    func dismissSegment() {
        dismissedSegment = segment
        withAnimation(.smooth(duration: 0.25)) { segment = nil }
    }

    // MARK: Live comments

    private func received(_ s: API.DanmakuState) {
        let changed = s.rev != danmaku.rev || s.count != danmaku.count
        danmaku = s
        guard changed else { return }
        if s.count == 0 { comments = []; return }
        Task { if let l = try? await backend.danmakuComments() { comments = l.sorted { $0.t < $1.t } } }
    }

    // MARK: To the backend

    /// What `mpv` would report; names as in `mpv.LiveSnapshot`.
    private struct Patch: Encodable {
        struct Track: Encodable {
            var id: Int, type: String, title: String, lang: String, codec: String
            var selected: Bool, external: Bool, image: Bool, externalFile: String
        }
        struct Mark: Encodable { var title: String, time: Double }
        var loading, playing, buffering, eof: Bool
        var timePos, duration, speed, netSpeed: Double
        var error: String?
        var tracks: [Track]?
        var chapters: [Mark]?
        var videoWidth, videoHeight: Int?
        var videoCodec, hdrFormat: String?
        var doviProfile: Int?
        var fps: Double?
        var subDelayMs: Int?
    }

    private var stateMark: String {
        "\(engine.state) \(engine.audioTracks.count) \(engine.subtitleTracks.count) \(engine.selectedAudioTrack ?? -1) \(engine.selectedSubtitleTrack ?? -1) \(engine.chapters.count) \(engine.timeline.duration > 0) \(engine.subtitleDelay) \(engine.details != nil)"
    }

    @discardableResult private func report(full: Bool) -> Task<Void, Never>? {
        guard request != nil else { return nil }
        let state = engine.state
        // Until the engine has this film open its clock is another one's.
        let isOpen = switch state { case .idle, .loading: engine.timeline.duration > 0; default: true }
        let its = loaded == generation && engine.request != nil && isOpen
        var p = Patch(loading: isOpening, playing: its && state == .playing, buffering: false, eof: its && state == .ended,
                      timePos: its ? engine.currentPosition : 0, duration: its ? engine.timeline.duration : 0, speed: engine.rate, netSpeed: networkSpeed)
        if case .loading = state { p.loading = true }
        if case .buffering = state { p.buffering = true }
        if case .failed(let f) = state { p.error = PlaybackText.failure(f, server: source?.failureText) } else if full { p.error = "" }
        if full {
            p.tracks = engine.audioTracks.map {
                .init(id: $0.id + 1, type: "audio", title: $0.title, lang: $0.language ?? "", codec: "\($0.codec)", selected: $0.id == engine.selectedAudioTrack, external: false, image: false, externalFile: "")
            } + engine.subtitleTracks.map {
                .init(id: $0.id + 1, type: "sub", title: $0.title, lang: $0.language ?? "", codec: $0.codec, selected: $0.id == engine.selectedSubtitleTrack,
                      external: $0.external != nil, image: $0.kind == .bitmap, externalFile: $0.external.map { $0.url.isFileURL ? $0.url.path : $0.url.absoluteString } ?? "")
            }
            p.chapters = engine.chapters.map { .init(title: $0.title, time: $0.start) }
            p.subDelayMs = Int(engine.subtitleDelay * 1000)
            if let d = engine.details, kind == .video, let path = request?.displayPath { Tickets.shared.note(path, d) }
            if let d = engine.details { PlaybackText.fill(d) { w, h, codec, hdr, dovi, fps in
                p.videoWidth = w; p.videoHeight = h; p.videoCodec = codec; p.hdrFormat = hdr; p.doviProfile = dovi; p.fps = fps
            } }
        }
        let patch = p
        return Task { try? await backend.run("HostState", [patch, !full]) }
    }

    private func changed(to state: PlaybackState) {
        switch state { case .playing, .failed: releaseBackground(); default: break }
        switch state {
        case .failed(let f):
            if problem == nil { problem = .playback(f, source?.failureText) }
        case .playing, .paused:
            if problem != nil { problem = nil }
        case .ended: ended()
        default: break
        }
    }

    private func ended() {
        report(full: true)
        if stopsAfterThis { stopsAfterThis = false; return }
        if kind == .audio {
            if repeats == .one { engine.play(); return }
            if settings.musicEnd != "stop", queue.next != nil || repeats == .all { playNext(); return }
        } else if settings.autoNext, queue.next != nil { playNext(); return }
        switch settings.endAction {
        case "loop": engine.play()
        case "close": close()
        default: break
        }
    }

    /// An mpv command of a service.
    private func command(_ args: [JSONValue]) {
        guard let name = args.first?.string else { return }
        let arg = args.dropFirst().first
        // As with mpv, the services go on with the new list of tracks at once.
        defer { if name.hasPrefix("sub-") { report(full: true) } }
        switch name {
        case "seek":
            guard let s = arg?.double else { return }
            let relative = args.last?.string?.hasPrefix("relative") == true
            Task { await engine.seek(to: max(0, relative ? engine.currentPosition + s : s)) }
        case "sub-add":
            guard let path = arg?.string, let s = Self.subtitle(path, title: args.count > 3 ? args[3].string : nil) else { return }
            if let t = engine.addSubtitle(s), args.count < 3 || args[2].string != "auto" { engine.selectSubtitleTrack(t.id) }
        case "sub-remove":
            if let id = arg?.double { engine.removeSubtitle(Int(id) - 1) }
        case "sub-reload":
            if let id = arg?.double { engine.reloadSubtitle(Int(id) - 1) }
        case "set_property":
            guard let property = arg?.string, args.count > 2 else { return }
            let value = args[2]
            switch property {
            case "pause": value.bool == true ? engine.pause() : engine.play()
            case "speed": if let v = value.double { engine.rate = v }
            case "sid": engine.selectSubtitleTrack(value.double.map { Int($0) - 1 })
            case "secondary-sid": engine.selectSubtitleTrack(value.double.map { Int($0) - 1 }, for: .secondary)
            case "aid": if let v = value.double { engine.selectAudioTrack(Int(v) - 1) }
            default: break
            }
        default: break
        }
    }

    // MARK: Lock screen

    private func remote(_ command: RemoteCommand) -> Bool {
        switch command {
        case .next where kind == .live: stepChannel(1); return true
        case .previous where kind == .live: stepChannel(-1); return true
        case .next: playNext(); return queue.next != nil
        case .previous:
            if engine.currentPosition > 5 || queue.previous == nil { Task { await engine.seek(to: 0) } } else { playPrevious() }
            return true
        default: return false
        }
    }

    private func setRemoteQueue() {
        var next: (@MainActor () -> Void)?
        var previous: (@MainActor () -> Void)?
        if queue.next != nil { next = { [weak self] in self?.playNext() } }
        if queue.previous != nil { previous = { [weak self] in self?.playPrevious() } }
        engine.setRemoteQueue(next: next, previous: previous)
    }

    private func publishNowPlaying() {
        var info = NowPlayingItem(title: title)
        if let item, !item.episodeLabel.isEmpty {
            info.title = item.title
            info.subtitle = [item.originalTitle, item.episodeLabel].filter { !$0.isEmpty }.joined(separator: " ")
        }
        engine.nowPlaying = info
        let mine = generation
        guard let poster = item?.posterUrl, !poster.isEmpty, let url = URL(string: poster) else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data), mine == generation else { return }
            info.artwork = image
            engine.nowPlaying = info
        }
    }

    /// Made small: 继续观看 and the history know the place at once, not at the
    /// next of the quarter minutes.
    private func keepPlace() {
        guard kind == .video, item != nil, !isOpening, problem == nil, engine.state.isActive else { return }
        let mine = generation, position = report(full: false)
        Task {
            await position?.value
            if mine == generation { try? await backend.hostSaveProgress() }
        }
    }

    // MARK: The app comes and goes

    /// Done once the position is in the history.
    @discardableResult func appWillLeave() -> Task<Void, Never> {
        engine.willBackground()
        rememberTracks()
        let position = report(full: false)
        return Task {
            await position?.value
            try? await backend.hostSaveProgress()
        }
    }

    private func beat() {
        if Date.now.timeIntervalSince(lastBeat) > 5 { wasSuspended = true }
        lastBeat = .now
    }

    /// Done once servers can be reached again.
    @discardableResult func appCameBack() -> Task<Void, Never> {
        beat()
        let suspended = wasSuspended
        wasSuspended = false
        return Task {
            if suspended { try? await backend.hostNetworkChanged() }
            // iOS may have closed the sockets of a suspended app.
            try? await backend.hostForeground()
            engine.didForeground()
            await backend.followTimeZone()
        }
    }
}
