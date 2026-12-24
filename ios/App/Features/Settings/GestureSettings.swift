import SwiftUI

/// 手势: the player as a picture, its three parts to tap, and what the
/// fingers do in each.
struct GestureSettings: View {
    @Environment(AppModel.self) private var model
    @State private var zone = Gestures.Zone.left
    /// Shows the movement once more.
    @State private var shown = Shown(kind: .tap, count: 0)

    struct Shown: Equatable { enum Kind { case tap, slide, seek, hold, pull }; var kind: Kind; var count: Int }

    var body: some View {
        @Bindable var own = Preferences.shared
        @Bindable var model = model
        let g = own.gesture
        SettingsForm(.playback, title: L("prefs.gestures")) {
            Section {
                SettingsToggle(L("prefs.gestures"), icon: .handTap, isOn: $own.gestures).setting("prefs.gestures")
            }
            if own.gestures {
                Section {
                    GesturePicture(gestures: g, zone: $zone, shown: shown, holdSpeed: own.holdSpeed)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section {
                    Segmented($zone, Gestures.Zone.allCases.map { ($0, L("gesture.zone.\($0.rawValue)")) }, wide: true)
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)).accessibilityIdentifier("gesture.zones")
                    picker(L("gesture.doubleTap"), .handTap, tap, Gestures.Tap.allCases, "gesture.tap.").accessibilityIdentifier("gesture.doubleTap")
                    switch zone {
                    case .left: picker(L("gesture.slide"), .chevronsUpDown, $own.gesture.leftSlide, Gestures.Slide.allCases, "gesture.slide.").accessibilityIdentifier("gesture.slide")
                    case .right: picker(L("gesture.slide"), .chevronsUpDown, $own.gesture.rightSlide, Gestures.Slide.allCases, "gesture.slide.").accessibilityIdentifier("gesture.slide")
                    case .middle: SettingsToggle(L("gesture.pull"), icon: .minimize, isOn: $own.gesture.pulls)
                    }
                }
                if uses(.back) || uses(.forward) {
                    Section {
                        if uses(.back) { SeekRow(title: L("settings.playback.seekBackLabel"), direction: .back, seconds: $model.settings.seekBackSec) }
                        if uses(.forward) { SeekRow(title: L("settings.playback.seekForwardLabel"), direction: .forward, seconds: $model.settings.seekForwardSec) }
                    }
                }
                Section(L("gesture.sideways")) {
                    SettingsToggle(L("gesture.seek"), icon: .moveHorizontal, isOn: $own.gesture.seeks)
                    if g.seeks {
                        SettingsPicker(L("gesture.span"), icon: .timer, selection: $own.gesture.seekSpan,
                                       [(0, L("gesture.span.auto"))] + [30, 60, 90, 120, 180, 300, 600].map { ($0, $0 < 120 ? L("settings.playback.seekSeconds", ["n": $0]) : L("pl.minutes", ["n": $0 / 60])) } + [(-1, L("gesture.span.film"))])
                    }
                }
                Section(L("gesture.hold")) {
                    SettingsToggle(L("gesture.holdOn"), icon: .fastForward, isOn: $own.gesture.holds)
                    if g.holds { SettingsPicker(L("prefs.holdSpeed"), icon: .gauge, selection: $own.holdSpeed, [1.25, 1.5, 1.75, 2].map { ($0, $0.formatted() + "×") }).setting("prefs.holdSpeed") }
                }
                Section(L("gesture.two")) {
                    SettingsToggle(L("gesture.twoTap"), icon: .playPause, isOn: $own.gesture.twoFingers)
                    SettingsToggle(L("gesture.pinch"), icon: .maximize, isOn: $own.gesture.pinches)
                }
                Section(L("gesture.fine")) {
                    SettingsSlider(L("gesture.slideSpeed"), value: $own.gesture.slideSpeed, in: 0.5...2, step: 0.1) { "\(Int(($0 * 100).rounded()))%" }
                    SettingsSlider(L("gesture.side"), value: $own.gesture.side, in: 0.2...0.5, step: 0.01) { "\(Int(($0 * 100).rounded()))%" }
                }
                Section {
                    Button(L("gesture.reset")) { Haptics.tap(); withMotion(.layout) { own.gesture = Gestures(); own.holdSpeed = Preferences.fastest } }
                        .disabled(g == Gestures() && own.holdSpeed == Preferences.fastest).accessibilityIdentifier("gesture.reset")
                }
            }
        }
        .onChange(of: g) { old, new in
            let k: Shown.Kind = old.leftSlide != new.leftSlide || old.rightSlide != new.rightSlide || old.slideSpeed != new.slideSpeed ? .slide
                : old.seeks != new.seeks || old.seekSpan != new.seekSpan ? .seek : old.holds != new.holds ? .hold : old.pulls != new.pulls ? .pull : .tap
            shown = Shown(kind: k, count: shown.count + 1)
        }
        .onChange(of: own.holdSpeed) { shown = Shown(kind: .hold, count: shown.count + 1) }
    }

    private var tap: Binding<Gestures.Tap> {
        @Bindable var own = Preferences.shared
        return switch zone { case .left: $own.gesture.leftTap; case .middle: $own.gesture.middleTap; case .right: $own.gesture.rightTap }
    }
    private func uses(_ t: Gestures.Tap) -> Bool { let g = Preferences.shared.gesture; return g.leftTap == t || g.middleTap == t || g.rightTap == t }

    private func picker<V: Hashable & RawRepresentable>(_ title: String, _ icon: IconName, _ value: Binding<V>, _ all: [V], _ key: String) -> some View where V.RawValue == String {
        SettingsPicker(title, icon: icon, selection: value, all.map { ($0, L(key + $0.rawValue)) })
    }
}

/// The player lying on its side, small: each part says what it does, and a
/// finger shows it once when it changes.
private struct GesturePicture: View {
    let gestures: Gestures
    @Binding var zone: Gestures.Zone
    let shown: GestureSettings.Shown
    let holdSpeed: Double
    @Namespace private var space

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, side = w * gestures.side
            ZStack {
                Image("Landscape").resizable().scaledToFill().frame(width: w, height: g.size.height).clipped()
                Color.black.opacity(0.24)
                // Where one part ends and the next begins.
                ForEach([side, w - side], id: \.self) { x in
                    Capsule().fill(LinearGradient(colors: [.clear, .white.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)).frame(width: 1, height: g.size.height * 0.72).position(x: x, y: g.size.height / 2)
                }
                HStack(spacing: 0) {
                    part(.left).frame(width: side)
                    // At one half there is no middle left.
                    part(.middle).frame(maxWidth: .infinity).opacity(gestures.side > 0.44 ? 0 : 1)
                    part(.right).frame(width: side)
                }
                Finger(kind: shown.kind, size: g.size, centre: centre(w))
                    .id(shown.count).opacity(shown.count == 0 ? 0 : 1)
                VStack {
                    HStack { if gestures.holds { mark(.fastForward, holdSpeed.formatted() + "×") } }
                    Spacer()
                    HStack { if gestures.seeks { mark(.moveHorizontal, gestures.seekSpan < 0 ? L("gesture.span.film") : gestures.seekSpan == 0 ? L("gesture.span.auto") : PlayerText.time(Double(gestures.seekSpan))) } }
                }
                .padding(12).allowsHitTesting(false)
            }
        }
        .aspectRatio(2.05, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.hairlineStrong, lineWidth: 1) }
        .environment(\.colorScheme, .dark).dynamicTypeSize(...DynamicTypeSize.large)
        .motion(.layout, value: gestures)
        .accessibilityElement(children: .contain).accessibilityIdentifier("gesture.picture")
    }

    private func centre(_ w: CGFloat) -> CGFloat {
        switch zone { case .left: w * gestures.side / 2; case .middle: w / 2; case .right: w * (1 - gestures.side / 2) }
    }

    private func part(_ z: Gestures.Zone) -> some View {
        let on = z == zone
        let slide = z == .left ? gestures.leftSlide : z == .right ? gestures.rightSlide : .none
        return Button { Haptics.select(); withMotion(.glide) { zone = z } } label: {
            VStack(spacing: 10) {
                HStack(spacing: 3) {
                    Icon(tapIcon(gestures.tap(z)), style: .line, size: 27)
                    if gestures.tap(z) != .none { Text(verbatim: "×2").font(.system(size: 11, weight: .bold)).opacity(0.7) }
                }
                if z == .middle {
                    if gestures.pulls { Icon(.chevronDown, size: 20).opacity(0.85) }
                } else if slide != .none {
                    HStack(spacing: 3) { Icon(slide == .brightness ? .sun : .volume2, size: 20); Icon(.chevronsUpDown, size: 15).opacity(0.7) }
                }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.55), radius: 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if on { RoundedRectangle(cornerRadius: 21, style: .continuous).fill(.white.opacity(0.22)).matchedGeometryEffect(id: "bed", in: space).padding(5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("gesture.zone.\(z.rawValue)")).accessibilityValue(L("gesture.tap.\(gestures.tap(z).rawValue)")).accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("gesture.part.\(z.rawValue)")
    }

    private func tapIcon(_ t: Gestures.Tap) -> IconName { switch t { case .pause: .playPause; case .back: .rewind; case .forward: .fastForward; case .none: .minus } }

    private func mark(_ i: IconName, _ s: String) -> some View {
        HStack(spacing: 5) { Icon(i, size: 14); Text(verbatim: s).font(.system(size: 12, weight: .semibold)).monospacedDigit().contentTransition(.opacity) }
            .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 24).background(.ultraThinMaterial, in: .capsule)
            .transition(.opacity)
    }

    /// A dot that makes the movement once.
    private struct Finger: View {
        let kind: GestureSettings.Shown.Kind
        let size: CGSize
        let centre: CGFloat
        private struct Step { var at = CGPoint.zero; var shown = 0.0; var scale = 1.0 }
        var body: some View {
            let up = size.height * 0.24, wide = size.width * 0.26
            Circle().fill(.white.opacity(0.85)).frame(width: 30, height: 30)
                .keyframeAnimator(initialValue: Step(), trigger: go) { v, s in v.scaleEffect(s.scale).opacity(s.shown).offset(x: s.at.x, y: s.at.y) } keyframes: { _ in
                    KeyframeTrack(\.shown) { CubicKeyframe(1, duration: 0.15); LinearKeyframe(1, duration: 0.75); CubicKeyframe(0, duration: 0.25) }
                    KeyframeTrack(\.scale) {
                        switch kind {
                        case .tap: CubicKeyframe(0.7, duration: 0.14); CubicKeyframe(1.05, duration: 0.14); CubicKeyframe(0.7, duration: 0.14); CubicKeyframe(1, duration: 0.2)
                        case .hold: CubicKeyframe(1.5, duration: 0.3); LinearKeyframe(1.5, duration: 0.6)
                        default: LinearKeyframe(1, duration: 0.9)
                        }
                    }
                    KeyframeTrack(\.at) {
                        switch kind {
                        case .slide: MoveKeyframe(CGPoint(x: 0, y: up)); CubicKeyframe(CGPoint(x: 0, y: -up), duration: 0.8)
                        case .seek: MoveKeyframe(CGPoint(x: -wide, y: 0)); CubicKeyframe(CGPoint(x: wide, y: 0), duration: 0.8)
                        case .pull: MoveKeyframe(CGPoint(x: 0, y: -up)); CubicKeyframe(CGPoint(x: 0, y: up), duration: 0.8)
                        default: LinearKeyframe(.zero, duration: 0.8)
                        }
                    }
                }
                .position(x: kind == .slide || kind == .tap ? centre : size.width / 2, y: size.height / 2)
                .allowsHitTesting(false).accessibilityHidden(true)
                .onAppear { if !Motion.isReduced { go += 1 } }
        }
        @State private var go = 0
    }
}
