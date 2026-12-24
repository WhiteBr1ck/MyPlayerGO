import PlayerEngine
import SwiftUI
import UIKit

extension View {
    /// Shows the player over everything while `session.isPresented`: it grows
    /// out of the mini player and goes back into it, follows the finger, and
    /// has orientations of its own. For the root of the app, in the place of
    /// a `fullScreenCover`.
    func playerCover() -> some View { modifier(PlayerCoverModifier()) }
}

private struct PlayerCoverModifier: ViewModifier {
    @Environment(PlayerSession.self) private var session
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.background {
            PlayerAnchor(isPresented: session.isPresented, session: session, model: model, router: router)
                .frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }
}

private struct PlayerAnchor: UIViewControllerRepresentable {
    let isPresented: Bool
    let session: PlayerSession
    let model: AppModel
    let router: Router

    func makeUIViewController(context: Context) -> Anchor { Anchor() }
    func updateUIViewController(_ anchor: Anchor, context: Context) { anchor.update(self) }

    final class Anchor: UIViewController {
        private var player: PlayerHost?
        private var wanted: PlayerAnchor?
        private weak var covered: UIView?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            TouchSpot.watch(view.window)
            if let wanted { update(wanted) }
        }

        func update(_ now: PlayerAnchor) {
            wanted = now
            if now.isPresented, player == nil {
                // Not in the middle of an update of SwiftUI.
                DispatchQueue.main.async { [weak self] in self?.open() }
            } else if !now.isPresented, let player, !player.isLeaving {
                DispatchQueue.main.async { [weak self] in self?.close() }
            } else if now.isPresented, let player, player.isLeaving { covered?.accessibilityElementsHidden = true; player.comeBack() }
        }

        private func open() {
            guard let now = wanted, now.isPresented, player == nil, var top = view.window?.rootViewController else { return }
            while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
            let ui = PlayerUI.of(now.session)
            let host = PlayerHost(ui: ui, model: now.model, router: now.router)
            player = host
            ui.presence = 0
            ui.way = Self.way(now.session)
            // The app behind it is still there, but not for VoiceOver.
            covered = top.view
            covered?.accessibilityElementsHidden = true
            top.present(host, animated: false) {
                ui.appeared()
                withAnimation(PlayerHost.movement) { ui.presence = 1 }
                // Big first, then on its side: the way there is still upright.
                Task { try? await Task.sleep(for: .milliseconds(240)); ui.turnToFit() }
            }
        }

        /// Out of the bar when that was touched, else out of what was.
        private static func way(_ session: PlayerSession) -> PlayerUI.Way {
            guard let touch = TouchSpot.last, -touch.time.timeIntervalSinceNow < 3 else { return .nowhere }
            if let bar = PlayerMini.frame, abs(touch.point.y - bar.midY) < 34 { return .mini }
            return .spot(CGRect(x: touch.point.x - 48, y: touch.point.y - 27, width: 96, height: 54))
        }

        private func close() {
            guard let player, wanted?.isPresented == false else { return }
            covered?.accessibilityElementsHidden = false
            player.leave { [weak self] in
                self?.player = nil
                // Asked for again while it went.
                if let w = self?.wanted, w.isPresented { self?.open() }
            }
        }
    }
}

/// The view controller of the player: orientations, status bar, keyboard.
final class PlayerHost: UIHostingController<AnyView> {
    static var movement: Animation { Motion.isReduced ? .easeOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0.08) }

    let ui: PlayerUI
    private(set) var isLeaving = false
    private var done: (() -> Void)?

    init(ui: PlayerUI, model: AppModel, router: Router) {
        self.ui = ui
        super.init(rootView: AnyView(
            PlayerScreen(ui: ui)
                .environment(ui.session).environment(model).environment(router)
                .environment(\.accent, model.accent)
                .environment(\.locale, Language.shared.code.locale)))
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
        overrideUserInterfaceStyle = .dark
        ui.host = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.addSubview(ui.volume.view)
        follow()
        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (me: PlayerHost, _) in
            // Once the scene has its new size too.
            DispatchQueue.main.async { me.ui.screenChanged() }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    /// The status bar comes and goes with the controls.
    private func follow() {
        withObservationTracking { _ = (ui.showsControls, ui.metrics.pose) } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                UIView.animate(withDuration: 0.24) { self.setNeedsStatusBarAppearanceUpdate() }
                self.follow()
            }
        }
    }

    func leave(_ done: @escaping () -> Void) {
        isLeaving = true
        self.done = done
        ui.way = ui.session.isActive ? .mini : .nowhere
        // Upright first: the bar it goes into is where it will be then.
        guard ui.turnBack() else { return shrink() }
        withAnimation(Self.movement) { ui.pull = .zero }
        Task { try? await Task.sleep(for: .milliseconds(260)); if isLeaving { shrink() } }
    }

    private func shrink() {
        withAnimation(Self.movement, completionCriteria: .logicallyComplete) { ui.presence = 0; ui.pull = .zero } completion: { [weak self] in
            guard let self, self.isLeaving else { return }
            self.ui.disappeared()
            self.dismiss(animated: false) { self.done?(); self.done = nil }
        }
    }

    func comeBack() {
        isLeaving = false
        done = nil
        withAnimation(Self.movement) { ui.presence = 1 }
        ui.turnToFit()
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if let o = ui.orientation, ui.canTurn { return o }
        return traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }
    /// Over the film on the table there is nothing at all.
    override var prefersStatusBarHidden: Bool { !ui.showsControls || ui.metrics.pose == .table }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var childForStatusBarHidden: UIViewController? { nil }
    override var childForStatusBarStyle: UIViewController? { nil }
    override var childForHomeIndicatorAutoHidden: UIViewController? { nil }

    override func accessibilityPerformEscape() -> Bool { ui.minimize(); return true }
    override func accessibilityPerformMagicTap() -> Bool { ui.engine.togglePlayPause(); return true }

    // MARK: Keyboard

    override var canBecomeFirstResponder: Bool { true }

    private static func isTyping(in v: UIView) -> Bool { v.isFirstResponder ? v is any UITextInput : v.subviews.contains(where: isTyping) }

    override var keyCommands: [UIKeyCommand]? {
        // Letters in a field, or on a sheet, are text.
        if presentedViewController != nil || Self.isTyping(in: view) { return nil }
        let plain = [" ", UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow,
                     UIKeyCommand.inputEscape, "j", "k", "l", "m", "f", "c", "[", "]"] + (0...9).map(String.init)
        return plain.map {
            let c = UIKeyCommand(input: $0, modifierFlags: [], action: #selector(key(_:)))
            c.wantsPriorityOverSystemBehavior = true
            return c
        }
    }

    @objc private func key(_ c: UIKeyCommand) {
        let engine = ui.engine
        switch c.input ?? "" {
        case " ", "k": engine.togglePlayPause(); ui.showControls()
        case UIKeyCommand.inputLeftArrow, "j": ui.skip(.back)
        case UIKeyCommand.inputRightArrow, "l": ui.skip(.forward)
        case UIKeyCommand.inputUpArrow: changeVolume(0.0625)
        case UIKeyCommand.inputDownArrow: changeVolume(-0.0625)
        case UIKeyCommand.inputEscape: ui.card != nil ? ui.closeCard() : ui.minimize()
        case "m": engine.isMuted.toggle(); ui.flash(.volume(engine.isMuted ? 0 : ui.volume.value))
        case "f": ui.toggleAspect()
        case "c": ui.toggleSubtitles()
        case "[": ui.setRate(engine.rate - 0.25); ui.flash(.speed(engine.rate))
        case "]": ui.setRate(engine.rate + 0.25); ui.flash(.speed(engine.rate))
        case let d: if let n = Double(d), engine.timeline.duration > 0 { ui.jump(to: engine.timeline.duration * n / 10) }
        }
    }

    private func changeVolume(_ d: Double) {
        let v = min(max(ui.volume.value + d, 0), 1)
        ui.volume.value = v
        ui.flash(.volume(v))
    }
}

/// Where the last finger came down: the player grows out of what was touched.
/// It only looks, every touch goes on as if it weren't there.
private final class TouchSpot: UIGestureRecognizer {
    private(set) static var last: (point: CGPoint, time: Date)?

    static func watch(_ window: UIWindow?) {
        guard let window, window.gestureRecognizers?.contains(where: { $0 is TouchSpot }) != true else { return }
        let g = TouchSpot(target: nil, action: nil)
        (g.cancelsTouchesInView, g.delaysTouchesBegan, g.delaysTouchesEnded) = (false, false, false)
        window.addGestureRecognizer(g)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first { Self.last = (t.location(in: nil), .now) }
        state = .failed
    }
}
