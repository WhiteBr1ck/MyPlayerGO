import SwiftUI

/// 欢迎引导 over the whole screen: the steps lie side by side and follow the
/// finger; the buttons and the dots stay where they are.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.verticalSizeClass) private var height
    @State private var flow = GuideFlow()
    /// The buttons come after the first words.
    @State private var isThere = false
    @State private var barHeight: CGFloat = 74

    var body: some View {
        GeometryReader { g in
            let room = GuideRoom(g, isLow: height == .compact, bar: barHeight)
            ZStack(alignment: .topLeading) {
                Color.canvas
                pages(room).offset(y: room.page.minY)
                top(room)
                bottom(room)
            }
            .frame(width: room.size.width, height: room.size.height)
            .ignoresSafeArea()
            .motion(.layout, value: room.split)
        }
        .ignoresSafeArea(.keyboard)
        .background { Color.canvas.ignoresSafeArea() }
        .environment(flow)
        .onAppear { flow.start(model); Task { withMotion(.fade) { isThere = true } } }
        .onDisappear { flow.stay() }
        .onChange(of: model.servers) { flow.update(model) }
        .onChange(of: model.account) { flow.update(model) }
        .sheet(item: Binding { flow.sheet } set: { flow.sheet = $0 }, onDismiss: { flow.sheetClosed(model) }) { s in
            Group {
                switch s {
                case .signIn: CloudSheet(.signIn)
                case .create: AccountEditor(.create)
                case .addServer: AddSourceSheet { _ in }
                case .server(let id): EditServerSheet(id: id)
                }
            }
            .look(model)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide")
    }

    private func pages(_ room: GuideRoom) -> some View {
        let language = Language.shared.code
        return GuidePager(flow: flow) {
            HStack(spacing: 0) {
                ForEach(GuideFlow.Step.allCases) { s in
                    GuideStep(step: s, room: room, language: language)
                        .frame(width: room.size.width, height: room.page.height)
                        .modifier(Nearness(step: s))
                }
            }
            .motion(.layout, value: room.split)
            // A tree of its own: nothing comes down to it by itself.
            .environment(flow).environment(model).look(model)
        }
        .frame(width: room.size.width, height: room.page.height)
        .accessibilitySortPriority(1)
    }

    private func finish() { flow.stay(); Guide.shared.finish(model) }

    // MARK: Bars

    private func top(_ room: GuideRoom) -> some View {
        let canGoBack = flow.step != .welcome && flow.step != .done
        return HStack {
            Button { flow.back() } label: { Icon(.chevronLeft, style: .line, size: 20).frame(width: 30, height: 30) }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .keyboardShortcut(flow.sheet == nil ? KeyboardShortcut(.leftArrow, modifiers: []) : nil)
                .accessibilityLabel(L("onboarding.back")).accessibilityIdentifier("guide.back")
                .shown(canGoBack)
            Spacer()
            Button(action: finish) { Text(L("onboarding.skip")).font(.system(.callout, weight: .medium)).contentTransition(.opacity).frame(minHeight: 30).padding(.horizontal, 6) }
                .buttonStyle(.glass).buttonBorderShape(.capsule)
                .accessibilityIdentifier("guide.skip")
                .shown(isThere && flow.step != .done)
        }
        .foregroundStyle(.ink1)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(height: GuideRoom.topBar)
        .padding(.leading, room.safe.leading + 16).padding(.trailing, room.safe.trailing + 16)
        .offset(y: room.safe.top)
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(2)
    }

    private func bottom(_ room: GuideRoom) -> some View {
        Group {
            if case .columns(let left, let right) = room.split {
                HStack(spacing: 0) {
                    GuideDots().frame(width: left)
                    main.padding(.leading, right - left + 12).padding(.trailing, room.safe.trailing + 24).frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 20) { GuideDots(); main }
                    .padding(.leading, room.safe.leading + 28).padding(.trailing, room.safe.trailing + 28)
                    .frame(maxWidth: .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { h in withTransaction(\.disablesAnimations, !isThere) { barHeight = h } }
        .shown(isThere)
        .padding(.bottom, room.below)
        .frame(width: room.size.width, height: room.size.height, alignment: .bottom)
        .allowsHitTesting(isThere)
    }

    /// 继续; quiet as long as the step has something to do itself.
    private var main: some View {
        let isQuiet = flow.step == .account && flow.account == nil || flow.step == .servers && flow.servers.isEmpty
        let title = switch flow.step {
        case .welcome: L("onboarding.start")
        case .done: L("onboarding.finish")
        default: L(isQuiet ? "onboarding.later" : "onboarding.continue")
        }
        return Button { if flow.step == .done { Haptics.success(); finish() } else { flow.next() } } label: { CapsuleLabel(title: title) }
            .buttonStyle(CapsuleStyle(look: isQuiet ? .soft : .primary, wide: true))
            .keyboardShortcut(flow.sheet == nil ? .defaultAction : nil)
            .frame(maxWidth: 380)
            .motion(.quick, value: isQuiet)
            .background {
                // → on a keyboard, as ← goes back.
                Button("") { flow.next() }.opacity(0).accessibilityHidden(true).allowsHitTesting(false)
                    .keyboardShortcut(flow.sheet == nil ? KeyboardShortcut(.rightArrow, modifiers: []) : nil)
            }
            .accessibilityIdentifier("guide.next")
    }
}

/// A step fades as it leaves the middle; only the one that is there counts.
private struct Nearness: ViewModifier {
    let step: GuideFlow.Step
    @Environment(GuideFlow.self) private var flow
    func body(content: Content) -> some View {
        content.opacity(1 - min(1, abs(flow.progress - Double(step.rawValue)) * 1.35))
            .allowsHitTesting(flow.step == step).accessibilityHidden(flow.step != step)
    }
}

/// How the screen is divided.
struct GuideRoom: Equatable {
    enum Split: Equatable {
        /// One below the other.
        case one
        /// Side by side: on a phone that lies, or beside a fold like a book's.
        /// Where the first half ends and the second begins.
        case columns(CGFloat, CGFloat)
        /// Above and below a fold that lies across, from the page's top.
        case rows(CGFloat, CGFloat)
    }
    static let topBar: CGFloat = 60
    var size: CGSize, safe: EdgeInsets, split: Split
    /// Under the main button.
    var below: CGFloat
    /// Between the buttons above and below.
    var page: CGRect

    init(_ g: GeometryProxy, isLow: Bool, bar: CGFloat) {
        safe = g.safeAreaInsets
        size = CGSize(width: g.size.width + safe.leading + safe.trailing, height: g.size.height + safe.top + safe.bottom)
        below = safe.bottom > 0 ? safe.bottom + 4 : 20
        let y = safe.top + Self.topBar
        page = CGRect(x: 0, y: y, width: size.width, height: max(80, (size.height - y - below - bar - 8).rounded()))
        if let f = g.fold, f.isBent {
            split = f.isUpright ? .columns(f.frame.minX + safe.leading, f.frame.maxX + safe.leading) : .rows(max(60, f.frame.minY + safe.top - y), max(60, f.frame.maxY + safe.top - y))
        } else if isLow, size.width > size.height {
            split = .columns((size.width / 2).rounded(), (size.width / 2).rounded())
        } else { split = .one }
    }
}

/// Where one is: the long dot moves along with the pages.
private struct GuideDots: View {
    @Environment(GuideFlow.self) private var flow
    var body: some View {
        HStack(spacing: 8) {
            ForEach(GuideFlow.Step.allCases) { s in
                let near = max(0, 1 - abs(flow.progress - Double(s.rawValue)))
                Capsule().fill(.hairlineStrong)
                    .overlay { Capsule().fill(.ink3).opacity(flow.progress > Double(s.rawValue) ? 1 : 0) }
                    .overlay { Capsule().fill(.ink1).opacity(near) }
                    .frame(width: 7 + 15 * near, height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// Fades where it is, and can't be touched meanwhile. Nothing about VoiceOver:
    /// it skips what can't be seen, and `accessibilityHidden(false)` out here
    /// would bring back what is hidden inside.
    func shown(_ on: Bool) -> some View {
        opacity(on ? 1 : 0).blur(radius: on || Motion.isReduced ? 0 : 6).allowsHitTesting(on).disabled(!on).motion(.fade, value: on)
    }
}
