import PlayerEngine
import SwiftUI
import UIKit

/// The gestures on the picture. UIKit's recognizers, because they can wait
/// for each other: one tap for the controls, two to skip or pause, up and
/// down for brightness and volume, down in the middle to put the player
/// away, sideways to move in time, holding for speed, two fingers to pause
/// or to fill the screen.
struct PlayerGestures: UIViewRepresentable {
    let ui: PlayerUI

    func makeUIView(context: Context) -> GestureView { GestureView(ui: ui) }
    func updateUIView(_ view: GestureView, context: Context) {}
}

final class GestureView: UIView, UIGestureRecognizerDelegate {
    private enum Pan { case pull, brightness(from: CGFloat), volume(from: Double), time(from: Double), channel, none }

    private let ui: PlayerUI
    private var pan = Pan.none
    private var holdStart = CGPoint.zero
    private let drag = UIPanGestureRecognizer()
    private let double = UITapGestureRecognizer()
    private let hold = UILongPressGestureRecognizer()
    private let two = UITapGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()

    init(ui: PlayerUI) {
        self.ui = ui
        super.init(frame: .zero)
        isMultipleTouchEnabled = true

        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        double.addTarget(self, action: #selector(doubleTapped))
        double.numberOfTapsRequired = 2
        single.require(toFail: double)
        two.addTarget(self, action: #selector(twoFingers))
        two.numberOfTouchesRequired = 2
        // A quick pinch is no tap.
        two.require(toFail: pinch)
        drag.addTarget(self, action: #selector(dragged))
        drag.maximumNumberOfTouches = 1
        hold.addTarget(self, action: #selector(held))
        hold.minimumPressDuration = 0.35
        pinch.addTarget(self, action: #selector(pinched))
        for g in [two, pinch] { g.delegate = self }
        for g in [single, double, drag, hold] {
            g.delegate = self
            addGestureRecognizer(g)
        }
    }

    /// Two fingers often come down on the buttons in the middle: theirs are
    /// on the whole player.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        for g in [two, pinch] {
            g.view?.removeGestureRecognizer(g)
            if window != nil { (ui.host?.view ?? self).addGestureRecognizer(g) }
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // The buttons' own ones don't keep a pinch from beginning.
        g === pinch && other.view !== self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var areOn: Bool { Preferences.shared.gestures && ui.card == nil }
    private var wishes: Gestures { Preferences.shared.gesture }
    private func zone(_ p: CGPoint) -> Gestures.Zone { wishes.zone(p.x / max(1, bounds.width)) }

    // MARK: Who may

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Where two taps do nothing, one doesn't wait for the second.
        if g === double { return areOn && !ui.isLocked && wishes.tap(zone(touch.location(in: self))) != .none }
        // Two fingers that close in start far out.
        if g is UITapGestureRecognizer || g === pinch { return true }
        // The edges belong to the system: home, notifications, control centre.
        let p = touch.location(in: self), i = safeAreaInsets
        return p.y > max(i.top, 26) && p.y < bounds.height - max(i.bottom, 26) && p.x > 18 && p.x < bounds.width - 18
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g is UITapGestureRecognizer {
            if g === double { return areOn && !ui.isLocked }
            return true
        }
        if ui.isLocked { return false }
        switch g {
        case drag:
            pan = kind(of: drag)
            if case .none = pan { return false }
            return true
        case hold: return areOn && wishes.holds && ui.engine.wantsToPlay && ui.session.kind != .live
        case is UIPinchGestureRecognizer: return areOn && wishes.pinches && ui.engine.hasPicture
        default: return true
        }
    }

    private func kind(of g: UIPanGestureRecognizer) -> Pan {
        guard ui.card == nil else { return .none }
        let v = g.velocity(in: self), at = g.location(in: self), t = g.translation(in: self)
        let start = CGPoint(x: at.x - t.x, y: at.y - t.y)
        if abs(v.x) > abs(v.y) * 1.2 {
            guard areOn else { return .none }
            if ui.session.kind == .live { return .channel }
            return wishes.seeks && ui.engine.canSeek && ui.session.problem == nil ? .time(from: ui.position) : .none
        }
        guard abs(v.y) > abs(v.x) * 1.2 else { return .none }
        // Upright, the picture is a band in the middle; above and below it a finger can only pull.
        // On the table all of it: the lower half is there to be touched.
        let onPicture = ui.metrics.pose == .table || bounds.width > bounds.height || abs(start.y - bounds.midY) < bounds.width * 0.42
        if areOn, onPicture, ui.session.kind != .audio, ui.session.problem == nil {
            let z = zone(start)
            switch z == .left ? wishes.leftSlide : z == .right ? wishes.rightSlide : .none {
            case .brightness: return .brightness(from: window?.windowScene?.screen.brightness ?? 0.5)
            case .volume: return .volume(from: ui.volume.value)
            case .none: break
            }
        }
        return v.y > 0 && (wishes.pulls || !Preferences.shared.gestures) ? .pull : .none
    }

    // MARK: Taps

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        // The third tap of a row goes on skipping.
        if let s = ui.skip, s.point != nil, !ui.isLocked {
            let at = g.location(in: self)
            if zone(at) == ui.skipZone { ui.skip(s.side, at: at); return }
        }
        ui.tapped()
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        let z = zone(p), what = wishes.tap(z)
        switch what {
        case .back where ui.session.kind != .live, .forward where ui.session.kind != .live:
            ui.skipZone = z
            ui.skip(what == .back ? .back : .forward, at: p)
        case .none: break
        default:
            Haptics.tap()
            ui.engine.togglePlayPause()
            ui.showControls()
        }
    }

    @objc private func twoFingers() {
        guard areOn, wishes.twoFingers, !ui.isLocked else { return }
        Haptics.tap()
        ui.engine.togglePlayPause()
        ui.showControls()
    }

    // MARK: One finger

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self), v = g.velocity(in: self)
        let isOver = g.state == .ended || g.state == .cancelled || g.state == .failed
        switch pan {
        case .pull:
            if isOver {
                if g.state == .ended, t.y > 120 || v.y > 800, v.y > -100 { Haptics.tap(); ui.minimize() } else {
                    withAnimation(PlayerHost.movement) { ui.pull = .zero }
                }
            } else { ui.pull = CGSize(width: t.x, height: t.y > 0 ? t.y : t.y / 6) }
        case .brightness(let from):
            let new = min(max(from - t.y / (bounds.height * 0.6) * wishes.slideSpeed, 0), 1)
            window?.windowScene?.screen.brightness = new
            ui.show(isOver ? nil : .brightness(new))
        case .volume(let from):
            let new = min(max(from - t.y / (bounds.height * 0.6) * wishes.slideSpeed, 0), 1)
            ui.volume.value = new
            ui.show(isOver ? nil : .volume(new))
        case .time(let from):
            if g.state == .began { ui.beginScrub() }
            let span = wishes.span(of: ui.engine.timeline.duration)
            let to = min(max(0, from + t.x / bounds.width * span), ui.engine.timeline.duration)
            if isOver {
                ui.endScrub(commit: g.state == .ended)
                ui.show(nil)
            } else {
                ui.moveScrub(to: to)
                ui.show(.time(from: from, to: to))
            }
        case .channel:
            if g.state == .ended, abs(t.x) > 60 || abs(v.x) > 500 { Haptics.tap(); ui.session.stepChannel(t.x < 0 ? 1 : -1) }
        case .none: break
        }
        if isOver { pan = .none }
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began: holdStart = g.location(in: self); ui.beginHold()
        case .changed: ui.moveHold(by: g.location(in: self).x - holdStart.x)
        case .ended, .cancelled, .failed: ui.endHold()
        default: break
        }
    }

    // MARK: Two fingers

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        // A finger that ends on a button doesn't press it.
        if g.state == .began { ui.isPinching = true } else if g.state != .changed { Task { try? await Task.sleep(for: .milliseconds(80)); ui.isPinching = false } }
        switch g.state {
        case .changed:
            // Follows, but heavier the further it goes.
            let s = g.scale
            ui.pinch = ui.engine.aspect == .fit ? 1 + (s - 1) * (s > 1 ? 0.55 : 0.2) : 1 + (s - 1) * (s < 1 ? 0.45 : 0.15)
        case .ended:
            let fit = ui.engine.aspect == .fit
            let go = fit ? g.scale > 1.08 : g.scale < 0.94
            if go { Haptics.tap() }
            ui.setAspect(go ? (fit ? .fill : .fit) : ui.engine.aspect)
        case .cancelled, .failed: ui.setAspect(ui.engine.aspect)
        default: break
        }
    }
}
