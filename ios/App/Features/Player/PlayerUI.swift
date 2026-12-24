import MediaPlayer
import Observation
import Photos
import PlayerEngine
import SwiftUI

/// The small cards that grow out of their buttons.
enum PlayerCardKind: String, Hashable {
    case speed, audio, subtitles, danmaku, episodes, chapters, picture, channels

    var icon: IconName {
        switch self {
        case .speed: .gauge
        case .audio: .audioLines
        case .subtitles: .subtitles
        case .danmaku: .messageSquareText
        case .episodes: .listVideo
        case .chapters: .bookmark
        case .picture: .moreHorizontal
        case .channels: .listVideo
        }
    }
}

/// What needs the keyboard or a lot of room comes as a sheet of the system.
enum PlayerSheet: Identifiable, Hashable {
    case onlineSubtitles, danmakuSearch(String), information
    var id: Self { self }
}

/// The size of the player and what the device takes of it.
struct PlayerMetrics: Equatable {
    var size = CGSize.zero
    var insets = EdgeInsets()
    /// Where an iPhone Duo folds, and the camera of its outer screen.
    var fold: Fold?
    var camera: CGRect?
    /// The system's bars stand at one side.
    var hasSideBar = false
    /// Only a half of the folded screen.
    private(set) var isHalf = false

    var isLandscape: Bool { size.width > size.height }
    var isPad: Bool { min(size.width, size.height) >= 600 }
    /// Between the controls and the edge of the screen, each side on its own.
    var leading: CGFloat { margin(insets.leading) }
    var trailing: CGFloat { margin(insets.trailing) }
    private func margin(_ inset: CGFloat) -> CGFloat { max(inset + (isPad ? 28 : isLandscape ? 4 : 18), least) }
    var top: CGFloat { max(isLandscape && !isPad ? max(insets.top, 14) : insets.top + 6, least) }
    var bottom: CGFloat { max(insets.bottom, isPad ? 20 : 12) + (isLandscape ? 0 : 8) }
    /// Beside a bar at the other side, and in a half, an edge may have nothing of its own.
    private var least: CGFloat { hasSideBar || isHalf ? 18 : 0 }

    // MARK: The folded screen

    /// Half open like a book: the film goes on across, what is touched and read
    /// keeps to one half. On a table like a laptop: the film above the fold,
    /// everything else below it.
    enum Pose { case flat, book, table }
    var pose: Pose { fold.map { !$0.isBent ? .flat : $0.isUpright ? .book : .table } ?? .flat }

    /// The part with the controls and cards.
    var deck: CGRect {
        guard let f = fold?.frame, pose != .flat else { return CGRect(origin: .zero, size: size) }
        return pose == .book ? CGRect(x: f.maxX, y: 0, width: size.width - f.maxX, height: size.height) : CGRect(x: 0, y: f.maxY, width: size.width, height: size.height - f.maxY)
    }
    /// The other one, with what is only looked at.
    var stage: CGRect {
        guard let f = fold?.frame, pose != .flat else { return CGRect(origin: .zero, size: size) }
        return pose == .book ? CGRect(x: 0, y: 0, width: f.minX, height: size.height) : CGRect(x: 0, y: 0, width: size.width, height: f.minY)
    }
    /// The measures of that part, for what is laid out in it as on a small phone.
    var onDeck: PlayerMetrics { pose == .flat ? self : part(deck) }
    var onStage: PlayerMetrics { pose == .flat ? self : part(stage) }

    private func part(_ r: CGRect) -> PlayerMetrics {
        var m = PlayerMetrics(size: r.size, insets: EdgeInsets(top: max(0, insets.top - r.minY), leading: max(0, insets.leading - r.minX),
                                                               bottom: max(0, insets.bottom - (size.height - r.maxY)), trailing: max(0, insets.trailing - (size.width - r.maxX))))
        m.isHalf = true
        return m
    }

    /// Where the film is fitted in: all of the screen, or its half above the
    /// fold. A picture that would lie under the camera steps aside, just so far
    /// that it is whole.
    func film(_ video: CGSize, fills: Bool) -> CGRect {
        let full = CGRect(origin: .zero, size: size)
        if pose == .table { return stage }
        guard let c = camera?.insetBy(dx: -8, dy: -8), !fills, video.width > 0, video.height > 0 else { return full }
        guard PictureFrame.rect(of: video, in: full, fills: false).intersects(c) else { return full }
        // The screen's own corners are round: some room there as well.
        let round: CGFloat = 30
        let parts = [CGRect(x: 0, y: c.maxY, width: size.width, height: size.height - c.maxY - round), CGRect(x: 0, y: round, width: size.width, height: c.minY - round),
                     CGRect(x: c.maxX, y: 0, width: size.width - c.maxX - round, height: size.height), CGRect(x: round, y: 0, width: c.minX - round, height: size.height)]
        guard let (p, r) = parts.filter({ $0.size.width > 0 && $0.size.height > 0 }).map({ ($0, PictureFrame.rect(of: video, in: $0, fills: false)) }).max(by: { $0.1.width < $1.1.width }) else { return full }
        // As near the middle as that part lets it.
        return CGRect(x: min(max(full.midX - r.width / 2, p.minX), p.maxX - r.width), y: min(max(full.midY - r.height / 2, p.minY), p.maxY - r.height), width: r.width, height: r.height)
    }
}

/// What the player screen shows: controls, cards, what a gesture does. One
/// for the session's whole life, so that it outlasts the screen.
@Observable
final class PlayerUI {
    enum Hint: Equatable {
        case brightness(Double), volume(Double)
        case time(from: Double, to: Double)
        case speed(Double)
    }
    enum Side: Equatable { case back, forward }
    struct Skip: Equatable {
        var side: Side
        /// Seconds so far; nil: keyframes.
        var seconds: Int?
        var taps = 1
        /// By a double tap on the picture (then it ripples there).
        var point: CGPoint?
        fileprivate var target = 0.0
    }

    let session: PlayerSession
    var engine: any PlaybackEngine { session.engine }

    private(set) var showsControls = true
    private(set) var isLocked = false
    /// The unlock disc, for a moment after a tap.
    private(set) var showsUnlock = false
    private(set) var card: PlayerCardKind?
    var sheet: PlayerSheet?
    /// Still on the screen while it goes; set by `CardHost`.
    var drawnCard: PlayerCardKind?
    private(set) var hint: Hint?
    private(set) var skip: Skip?
    /// The time under the finger on the scrubber or the picture.
    private(set) var scrubTime: Double?
    /// Where the film is going after the finger let go: the line stands there
    /// already while the engine is still on its way.
    var landing: Double? { goal.flatMap { $0.film == session.request?.displayPath ? $0.time : nil } }
    private var goal: (time: Double, film: String?)?
    @ObservationIgnored private var landings = 0
    /// What the line and the digits show.
    var position: Double { scrubTime ?? landing ?? engine.timeline.position }
    /// The part of the screen whose double taps skip now.
    @ObservationIgnored var skipZone: Gestures.Zone?
    /// The digits roll: the user moved in time a moment ago.
    private(set) var isJumping = false
    /// Where the buttons of the cards are, in the player's space.
    @ObservationIgnored private(set) var anchors: [PlayerCardKind: CGRect] = [:]
    /// Counts when the button of the open card moved. The others don't tell:
    /// while the phone turns they move all the time, and each telling laid the
    /// player out again, thousands of times.
    private(set) var anchorMoves = 0
    func anchor(_ kind: PlayerCardKind, _ r: CGRect) {
        guard anchors[kind] != r else { return }
        anchors[kind] = r
        if drawnCard == kind { anchorMoves += 1 }
    }
    /// The top of the lower controls: subtitles keep above it.
    var controlsTop: CGFloat = .infinity
    var metrics = PlayerMetrics() {
        didSet {
            guard metrics.pose != oldValue.pose else { return }
            // Below the film the controls are in nobody's way.
            if metrics.pose == .table { showControls() } else if oldValue.pose == .table { poke() }
        }
    }
    /// Whether the picture is bright where words lie on it.
    private(set) var brightness = (top: false, bottom: false)
    /// The picture as it was a moment ago, small, and where it was.
    private(set) var lastPicture: (image: CGImage, frame: CGRect)?

    /// The whole screen: 0 gone, 1 there. The finger that pulls it down.
    var presence = 0.0
    var pull = CGSize.zero
    /// While two fingers pinch.
    var pinch = 1.0
    var isPinching = false
    /// Kept to this orientation; nil: follows the device.
    private(set) var orientation: UIInterfaceOrientationMask?
    /// Turned by its button: the film's shape doesn't turn it any more.
    @ObservationIgnored private var hasTurned = false
    @ObservationIgnored private var wasUpright = true
    /// What it grows out of, or shrinks into.
    enum Way { case mini, spot(CGRect), nowhere }
    var way = Way.nowhere

    /// Waiting long enough to say so; set by `WaitingRing`.
    var isWaiting = false
    var showsStatistics = UserDefaults.standard.bool(forKey: "playerStatistics") { didSet { UserDefaults.standard.set(showsStatistics, forKey: "playerStatistics") } }
    var statisticsPlace: CGSize?
    /// A slider of the subtitles is held: the card lets the picture through.
    var isAdjusting = false

    /// Comments that aren't from a server, for measuring (`PlayerDemo`).
    var demoComments: [API.Comment]?

    @ObservationIgnored let volume = SystemVolume()
    @ObservationIgnored weak var host: UIViewController?
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var unlockHiding: Task<Void, Never>?
    @ObservationIgnored private var skipping: Task<Void, Never>?
    @ObservationIgnored private var jumping: Task<Void, Never>?
    @ObservationIgnored private var flashing: Task<Void, Never>?
    @ObservationIgnored private var rateBeforeHold: Double?
    @ObservationIgnored private var lastSubtitle: Int?

    init(session: PlayerSession) { self.session = session }

    private static var last: PlayerUI?
    /// The same one for the same session.
    static func of(_ session: PlayerSession) -> PlayerUI {
        if let last, last.session === session { return last }
        let new = PlayerUI(session: session)
        last = new
        return new
    }

    // MARK: Controls

    /// Seconds until the controls go by themselves (播放器界面自动隐藏); nil: never.
    private var delay: Double? {
        if metrics.pose == .table { return nil }
        let s = AppModel.shared.settings.fullscreenHideChrome
        return s == "never" ? nil : Double(s) ?? 3
    }

    func tapped() {
        if isLocked { flashUnlock(); return }
        if card != nil { closeCard(); return }
        showsControls ? hideControls() : showControls()
    }

    func showControls() {
        if !showsControls { measureBrightness() }
        withMotion(.fade) { showsControls = true }
        poke()
    }

    /// Looks at the picture once, as the controls come and after a jump.
    func measureBrightness() {
        let m = metrics
        guard engine.hasPicture, m.size.width > 0 else { return }
        Task {
            guard let frame = await engine.captureFrame() else { return }
            let shape = engine.details?.video?.displaySize ?? CGSize(width: frame.width, height: frame.height)
            let where_ = PictureFrame.rect(of: shape, in: m.film(shape, fills: engine.aspect == .fill), fills: engine.aspect == .fill)
            let d = m.onDeck, at = m.deck.origin
            let (new, small) = await Task.detached { () -> ((top: Bool, bottom: Bool), CGImage?) in
                let title = CGRect(x: at.x + d.leading + 54, y: at.y + d.top, width: 220, height: 40)
                let chapter = CGRect(x: at.x + d.leading, y: at.y + d.size.height - d.bottom - 128, width: 160, height: 28)
                return ((PictureFrame.isBright(frame, title, picture: where_), PictureFrame.isBright(frame, chapter, picture: where_)), PictureFrame.small(frame))
            }.value
            if let small { lastPicture = (small, where_) }
            if new != brightness { withMotion(.quick) { brightness = new } }
        }
    }

    func hideControls() {
        hiding?.cancel()
        guard card == nil else { return }
        withMotion(.fade) { showsControls = false }
    }

    /// The user did something: the time until they go starts again.
    func poke() {
        hiding?.cancel()
        guard let delay else { return }
        hiding = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, session.kind != .audio, card == nil, scrubTime == nil, !UIAccessibility.isVoiceOverRunning else { return }
            guard case .playing = engine.state else { return }
            // An open menu would go with its button.
            if host?.presentedViewController != nil { poke(); return }
            hideControls()
        }
    }

    func lock() {
        Haptics.tap()
        closeCard()
        withMotion(.fade) { isLocked = true; showsControls = false }
        flashUnlock()
    }

    func unlock() {
        Haptics.tap()
        unlockHiding?.cancel()
        withMotion(.fade) { isLocked = false; showsUnlock = false }
        showControls()
    }

    private func flashUnlock() {
        withMotion(.fade) { showsUnlock = true }
        unlockHiding?.cancel()
        unlockHiding = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withMotion(.fade) { showsUnlock = false }
        }
    }

    // MARK: Cards

    func open(_ kind: PlayerCardKind) {
        Haptics.tap()
        hiding?.cancel()
        card = kind
    }

    /// The card grew out of this button: it isn't seen until the card is back.
    func hidesButton(_ kind: PlayerCardKind) -> Bool { drawnCard == kind }

    func closeCard() {
        guard card != nil else { return }
        card = nil
        // A field of the card may have had the keys.
        host?.becomeFirstResponder()
        poke()
    }

    /// On a phone that lies on its side cards are wide and low.
    var isWideCard: Bool { let m = metrics.onDeck; return m.isLandscape && !m.isPad }

    func show(_ s: PlayerSheet) {
        closeCard()
        sheet = s
    }

    // MARK: Picture to Photos, sleep timer

    func screenshot() {
        Task {
            guard let frame = await engine.captureFrame() else { Toast.error(L("player.shotFailed")); return }
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetCreationRequest.creationRequestForAsset(from: UIImage(cgImage: frame)) }
                Haptics.success()
                Toast.show(L("pl.shotSaved"), icon: .image)
            } catch {
                let denied = PHPhotoLibrary.authorizationStatus(for: .addOnly) == .denied
                Toast.error(L(denied ? "pl.shotDenied" : "player.shotFailed"))
            }
        }
    }

    enum Sleep: Hashable { case minutes(Int), end }
    /// 睡眠定时器, and when it ends.
    var sleep: Sleep? { session.stopsAfterThis ? .end : timer }
    private var timer: Sleep?
    private(set) var sleepsAt: Date?
    @ObservationIgnored private var sleeping: Task<Void, Never>?

    func setSleep(_ new: Sleep?) {
        sleeping?.cancel()
        timer = new == .end ? nil : new; sleepsAt = nil
        session.stopsAfterThis = new == .end
        guard case .minutes(let n) = new else { return }
        let at = Date.now.addingTimeInterval(Double(n) * 60)
        sleepsAt = at
        sleeping = Task {
            try? await Task.sleep(until: .now + .seconds(at.timeIntervalSinceNow), clock: .continuous)
            guard !Task.isCancelled else { return }
            // Quieter and quieter, then a pause.
            let before = engine.volume
            for i in stride(from: 1.0, through: 0, by: -0.05) {
                engine.volume = before * i
                try? await Task.sleep(for: .milliseconds(250))
                // Still awake: it plays on as before.
                if Task.isCancelled { engine.volume = before; return }
            }
            engine.pause()
            engine.volume = before
            timer = nil; sleepsAt = nil
        }
    }

    // MARK: Moving in time

    func go(to c: Chapter) {
        jumped()
        poke()
        Task { await engine.seek(to: c) }
    }

    private func jumped() {
        isJumping = true
        jumping?.cancel()
        jumping = Task {
            try? await Task.sleep(for: .seconds(0.7))
            guard !Task.isCancelled else { return }
            isJumping = false
            if showsControls { measureBrightness() }
        }
    }

    /// One step back or forward. Quick repeats add up.
    func skip(_ side: Side, at point: CGPoint? = nil) {
        guard engine.canSeek, !engine.timeline.isLive || engine.timeline.liveRange != nil else { return }
        let s = AppModel.shared.settings
        let step = side == .back ? s.seekBackSec : s.seekForwardSec
        Haptics.tap()
        jumped()
        poke()
        var new = Skip(side: side, seconds: step < 0 ? nil : max(1, step), point: point)
        if let old = skip, old.side == side {
            new.taps = old.taps + 1
            if let n = new.seconds, let sum = old.seconds { new.seconds = sum + n }
        }
        if step < 0 {
            Task { await engine.step(to: side == .back ? .previous : .next) }
        } else {
            let from = skip?.seconds == nil ? landing ?? engine.currentPosition : skip!.target
            let to = from + Double(max(1, step)) * (side == .back ? -1 : 1)
            let range = engine.timeline.liveRange ?? 0...max(0, engine.timeline.duration - 0.5)
            new.target = min(max(to, range.lowerBound), range.upperBound)
            let target = new.target
            Task { await engine.seek(to: target) }
        }
        withMotion(.quick) { skip = new }
        skipping?.cancel()
        skipping = Task {
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            withMotion(.fade) { skip = nil }
        }
    }

    func jump(to t: Double) {
        jumped()
        showControls()
        Task { await engine.seek(to: t) }
    }

    /// Off, and on again with the same track.
    func toggleSubtitles() {
        if let now = engine.selectedSubtitleTrack {
            lastSubtitle = now
            engine.selectSubtitleTrack(nil)
        } else {
            let known = engine.subtitleTracks.first { $0.id == lastSubtitle } ?? engine.subtitleTracks.first
            engine.selectSubtitleTrack(known?.id)
        }
        session.rememberTracks()
    }

    func beginScrub() {
        guard engine.canSeek, scrubTime == nil else { return }
        hiding?.cancel()
        let from = landing ?? engine.currentPosition
        engine.beginScrub()
        withMotion(.quick) { scrubTime = from }
    }

    func moveScrub(to t: Double) {
        guard scrubTime != nil else { return }
        let end = engine.timeline.duration
        let new = min(max(0, t), max(0, end))
        if let old = scrubTime, let a = engine.chapter(at: old), let b = engine.chapter(at: new), a.id != b.id { Haptics.select() }
        scrubTime = new
        engine.moveScrub(to: new)
    }

    /// The player is itself again at once; how long the engine takes is only
    /// seen by the ring.
    func endScrub(commit: Bool = true) {
        guard let to = scrubTime else { return }
        jumped()
        landings += 1
        let mine = landings
        goal = commit ? (to, session.request?.displayPath) : nil
        withMotion(.quick) { scrubTime = nil }
        poke()
        Task {
            await engine.endScrub(commit: commit)
            if mine == landings { goal = nil }
            poke()
        }
    }

    /// A channel has no stills: only the time moves until the finger lets go.
    func scrubLive(to t: Double) { hiding?.cancel(); scrubTime = t }

    func endLiveScrub() {
        guard let t = scrubTime else { return }
        let live = engine.timeline.liveRange.map { $0.upperBound - t < 8 } ?? true
        Task {
            if live { await engine.seekToLive() } else { await engine.seek(to: t) }
            withMotion(.quick) { scrubTime = nil }
            poke()
        }
    }

    // MARK: Gestures

    func show(_ h: Hint?) { flashing?.cancel(); withMotion(.quick) { hint = h } }

    /// Shows it for a moment (keys, buttons).
    func flash(_ h: Hint) {
        show(h)
        flashing = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { withMotion(.fade) { hint = nil } }
        }
    }

    func beginHold() {
        guard rateBeforeHold == nil, case .playing = engine.state, session.kind != .live else { return }
        rateBeforeHold = engine.rate
        Haptics.tap()
        engine.rate = Preferences.shared.holdSpeed
        show(.speed(engine.rate))
    }

    /// The finger moved sideways while it holds.
    func moveHold(by dx: CGFloat) {
        guard rateBeforeHold != nil else { return }
        let raw = Preferences.shared.holdSpeed + Double(dx / 90)
        let new = min(max((raw * 4).rounded() / 4, 0.5), engine.rateRange.upperBound)
        guard new != engine.rate else { return }
        Haptics.select()
        engine.rate = new
        show(.speed(new))
    }

    func endHold() {
        guard let r = rateBeforeHold else { return }
        rateBeforeHold = nil
        engine.rate = r
        show(nil)
    }

    func setRate(_ r: Double) {
        let new = min(max((r * 20).rounded() / 20, engine.rateRange.lowerBound), engine.rateRange.upperBound)
        engine.rate = new
        PlayerSession.rememberedRate = new
    }

    func toggleAspect() { setAspect(engine.aspect == .fit ? .fill : .fit) }

    func setAspect(_ a: PictureAspect) {
        withMotion(.layout) { engine.aspect = a; pinch = 1 }
        if showsControls { measureBrightness() }
    }

    // MARK: Coming and going

    /// To the mini player.
    func minimize() {
        closeCard()
        // Music is meant to go on beside other things.
        if session.kind != .audio {
            switch Preferences.shared.minimizing {
            case .pause: engine.pause()
            case .play: break
            case .close: session.close(); return
            }
        }
        session.isPresented = false
    }

    // MARK: Orientation

    private var scene: UIWindowScene? { host?.view.window?.windowScene }
    /// Whether the app may turn the picture by itself: on a phone's screen. The
    /// iPad and the inner screen of an iPhone Duo always show things as they are
    /// held, and a window beside another app has nothing to turn.
    var canTurn: Bool {
        guard let host, let scene, host.traitCollection.userInterfaceIdiom != .pad else { return false }
        if host.traitCollection.horizontalSizeClass == .regular, host.traitCollection.verticalSizeClass == .regular { return false }
        let own = scene.effectiveGeometry.coordinateSpace.bounds.size, all = scene.screen.bounds.size
        return abs(min(own.width, own.height) - min(all.width, all.height)) < 1 && abs(max(own.width, own.height) - max(all.width, all.height)) < 1
    }

    /// Opened or closed while the player is there.
    func screenChanged() {
        guard turnable != canTurn else { return }
        turnable.toggle()
        host?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if turnable { turnToFit() }
    }
    /// `canTurn` as the controls show it.
    private(set) var turnable = false

    private var isUpright: Bool { scene?.effectiveGeometry.interfaceOrientation.isPortrait ?? !metrics.isLandscape }

    /// Turns the picture, also when the phone itself is kept upright.
    func rotate() {
        hasTurned = true
        turn(upright: metrics.isLandscape)
        poke()
    }

    private func turn(upright: Bool) {
        guard let host, canTurn else { return }
        orientation = upright ? .portrait : .landscape
        host.setNeedsUpdateOfSupportedInterfaceOrientations()
        guard isUpright != upright else { return }
        // On the outer screen of an iPhone Duo the line above has turned it. What
        // is asked for below would hold the inner screen on its side as well,
        // however the phone is held then (seen on iOS 27.2).
        if metrics.hasSideBar { return }
        // Sideways to the side on which the phone already lies.
        let to: UIInterfaceOrientationMask = upright ? .portrait : UIDevice.current.orientation == .landscapeRight ? .landscapeLeft : .landscapeRight
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: to))
    }

    /// The film's shape: from the open film, else what is known of the file.
    var shape: CGSize? {
        engine.details?.video?.displaySize ?? session.item.flatMap { FileDetails.shared.slot(for: $0).details?.video?.displaySize }
    }

    /// A wide film lies on its side, a tall one stands. Until the shape is
    /// known it is taken for a wide one.
    func turnToFit() {
        guard !hasTurned, session.isPresented, session.kind != .audio else { return }
        turn(upright: shape.map { $0.height > $0.width } ?? false)
    }

    /// Back to how the phone was before; true when it turns now.
    func turnBack() -> Bool {
        guard wasUpright, !isUpright, canTurn else { return false }
        turn(upright: true)
        return true
    }

    /// A new opening of the screen.
    func appeared() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        wasUpright = isUpright
        turnable = canTurn
        volume.onChange = { [weak self] v in self?.flash(.volume(v)) }
        hasTurned = false
        isLocked = false
        pinch = 1
        pull = .zero
        showControls()
        UIApplication.shared.isIdleTimerDisabled = session.kind != .audio
    }

    func disappeared() {
        lastPicture = nil
        goal = nil
        volume.onChange = nil
        hiding?.cancel()
        card = nil
        hint = nil
        orientation = nil
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        endHold()
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// The volume of the device, moved through the slider of the system.
final class SystemVolume {
    /// Changed from outside: the buttons, Control Center, headphones.
    var onChange: ((Double) -> Void)? {
        didSet {
            watch = onChange == nil ? nil : AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, c in
                guard let v = c.newValue else { return }
                Task { @MainActor in
                    guard let self, Date.now.timeIntervalSince(self.setAt) > 0.4 else { return }
                    self.onChange?(Double(v))
                }
            }
        }
    }
    private var watch: NSKeyValueObservation?
    private var setAt = Date.distantPast
    let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 100, height: 40))
    private var slider: UISlider? { view.subviews.lazy.compactMap { $0 as? UISlider }.first }

    var value: Double {
        get { Double(AVAudioSession.sharedInstance().outputVolume) }
        set { setAt = .now; slider?.value = Float(newValue) }
    }
}
