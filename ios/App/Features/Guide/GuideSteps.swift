import SwiftUI

/// One step. `language` is there so that every word changes at once.
struct GuideStep: View {
    let step: GuideFlow.Step
    let room: GuideRoom
    let language: Language.Code
    /// A small iPhone, or one that lies: the look's choices fit without scrolling.
    private var isShort: Bool { room.page.height < 540 }

    var body: some View {
        switch step {
        case .welcome: GuidePage(room: room, spacing: 28) { WelcomeIcon() } rest: { WelcomeWords(language: language) }
        case .appearance: GuidePage(room: room, spacing: isShort ? 18 : 32) { VStack(spacing: isShort ? 16 : 28) { GuideTitle(L("onboarding.appearanceTitle"), of: step); ThemePicker().frame(maxWidth: isShort ? 280 : 360) } } rest: { LookChoices(language: language) }
        case .account: GuidePage(room: room) { GuideTitle(L("onboarding.accountTitle"), of: step) } rest: { AccountChoices(language: language) }
        case .servers: GuidePage(room: room) { ServersHead(language: language) } rest: { ServerChoices(language: language) }
        case .done: GuidePage(room: room, spacing: 24) { DoneMark() } rest: { DoneWords(language: language) }
        }
    }
}

/// A step's two parts, one below the other or beside each other; it scrolls
/// only when it is too much for the screen.
private struct GuidePage<Head: View, Rest: View>: View {
    let room: GuideRoom
    var spacing: CGFloat = 32
    @ViewBuilder let head: Head
    @ViewBuilder let rest: Rest

    var body: some View {
        let left = room.safe.leading + 24, right = room.safe.trailing + 24
        // Each part moves as one: words with a content transition would else be
        // at their new place at once, while the rest still glides there.
        let head = head.geometryGroup(), rest = rest.geometryGroup()
        switch room.split {
        case .one:
            part(room.page.height) { VStack(spacing: spacing) { head; rest }.frame(maxWidth: 500).padding(.leading, left).padding(.trailing, right) }.transition(.opacity)
        case .columns(let a, let b):
            HStack(spacing: b - a) {
                part(room.page.height) { head.padding(.leading, left).padding(.trailing, 12) }.frame(width: a)
                part(room.page.height) { rest.frame(maxWidth: 500).padding(.leading, 12).padding(.trailing, right) }
            }
            .transition(.opacity)
        case .rows(let a, let b):
            VStack(spacing: b - a) {
                part(a) { head.frame(maxWidth: 500).padding(.leading, left).padding(.trailing, right) }.frame(height: a)
                part(room.page.height - b) { rest.frame(maxWidth: 500).padding(.leading, left).padding(.trailing, right) }
            }
            .transition(.opacity)
        }
    }

    private func part<C: View>(_ height: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        ScrollView { content().padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: max(0, height)) }
            .scrollBounceBehavior(.basedOnSize)
            // What scrolls runs out softly at the buttons.
            .mask { VStack(spacing: 0) { edge(.top); Color.black; edge(.bottom) } }
    }
    private func edge(_ e: VerticalEdge) -> some View {
        LinearGradient(colors: [.clear, .black], startPoint: e == .top ? .top : .bottom, endPoint: e == .top ? .bottom : .top).frame(height: 12)
    }
}

/// The heading of a step. VoiceOver goes to it when the step comes.
private struct GuideTitle: View {
    let text: String, step: GuideFlow.Step
    @Environment(GuideFlow.self) private var flow
    @AccessibilityFocusState private var isHeard: Bool
    init(_ text: String, of step: GuideFlow.Step) { self.text = text; self.step = step }
    var body: some View {
        Text(verbatim: text).font(.display).foregroundStyle(.ink1).multilineTextAlignment(.center).contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true).geometryGroup()
            .accessibilityAddTraits(.isHeader).accessibilityFocused($isHeard)
            .accessibilityIdentifier("guide.title.\(step)")
            .onChange(of: flow.step) { _, now in
                guard now == step else { return }
                Task { try? await Task.sleep(for: .milliseconds(650)); isHeard = true }
            }
    }
}

private struct GuideLine: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(verbatim: text).font(.body).foregroundStyle(.ink2).multilineTextAlignment(.center).contentTransition(.opacity).fixedSize(horizontal: false, vertical: true).geometryGroup()
    }
}

// MARK: 欢迎

private struct WelcomeIcon: View {
    @State private var isThere = false
    var body: some View {
        Image("Brand").resizable().frame(width: 124, height: 124)
            .scaleEffect(isThere || Motion.isReduced ? 1 : 0.86).opacity(isThere ? 1 : 0)
            .onAppear { withAnimation(Motion.isReduced ? Motion.fade.animation : .spring(duration: 0.7, bounce: 0.18)) { isThere = true } }
            .accessibilityHidden(true)
    }
}

private struct WelcomeWords: View {
    let language: Language.Code
    @State private var isThere = false
    var body: some View {
        VStack(spacing: 10) {
            GuideTitle("MyPlayerGO", of: .welcome).lineLimit(1).minimumScaleFactor(0.5)
            GuideLine(L("onboarding.welcomeLine"))
        }
        .opacity(isThere ? 1 : 0).offset(y: isThere || Motion.isReduced ? 0 : 12)
        .onAppear { withAnimation((Motion.isReduced ? Motion.fade.animation : .smooth(duration: 0.6)).delay(0.12)) { isThere = true } }
    }
}

// MARK: 外观

private struct LookChoices: View {
    let language: Language.Code
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("settings.appearance.groupAccent")).font(.label).foregroundStyle(.ink1).contentTransition(.opacity)
                AccentPalette(selection: $model.settings.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 14).card()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { name; Spacer(minLength: 8); languages.fixedSize() }
                VStack(alignment: .leading, spacing: 10) { name; languages.fixedSize() }.frame(maxWidth: .infinity, alignment: .leading)
                // Large letters: one under the other, out of a button.
                VStack(alignment: .leading, spacing: 4) { name; menu }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 10).card()
        }
    }
    private var name: some View { Text(L("onboarding.language")).font(.label).foregroundStyle(.ink1).contentTransition(.opacity) }
    private var menu: some View {
        Picker(L("onboarding.language"), selection: Binding { language } set: { l in withMotion(.layout) { model.settings.language = l.rawValue } }) {
            ForEach(Language.Code.allCases) { Text(verbatim: $0.name).tag($0) }
        }
        .labelsHidden().pickerStyle(.menu).padding(.leading, -12)
    }
    private var languages: some View {
        Segmented(Binding { language.rawValue } set: { l in withMotion(.layout) { model.settings.language = l } }, Language.Code.allCases.map { ($0.rawValue, $0.name) })
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

// MARK: 账户

private struct AccountChoices: View {
    let language: Language.Code
    @Environment(GuideFlow.self) private var flow
    var body: some View {
        ZStack {
            if let me = flow.account {
                VStack(spacing: 14) {
                    Avatar(profile: me, size: 104)
                        .overlay(alignment: .bottomTrailing) {
                            Icon(.check, style: .line, size: 18).fontWeight(.bold).foregroundStyle(.white).dynamicTypeSize(.large)
                                .frame(width: 30, height: 30).background(.ok, in: .circle).overlay { Circle().strokeBorder(.canvas, lineWidth: 3).padding(-3) }
                        }
                    VStack(spacing: 4) {
                        Text(verbatim: me.shownName).font(.pageTitle).foregroundStyle(.ink1).multilineTextAlignment(.center)
                        Text(L(me.isCloud ? "account.kindCloud" : "account.kindLocal")).font(.subheadline).foregroundStyle(.ink3).contentTransition(.opacity)
                    }
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("guide.account")
                .blurFade()
            } else {
                VStack(spacing: 12) {
                    GuideChoice(icon: .cloud, title: L("account.signIn"), detail: L("onboarding.signInDesc")) { flow.show(.signIn) }.accessibilityIdentifier("guide.signIn")
                    GuideChoice(icon: .user, title: L("onboarding.createLocal"), detail: L("onboarding.createLocalDesc")) { flow.show(.create) }.accessibilityIdentifier("guide.create")
                }
                .blurFade()
            }
        }
    }
}

private struct GuideChoice: View {
    let icon: IconName, title: String, detail: String
    let action: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Icon(icon, size: 24).foregroundStyle(accent.ink).dynamicTypeSize(.large).frame(width: 46, height: 46).background(accent.soft, in: .circle)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.system(.body, weight: .semibold)).foregroundStyle(.ink1)
                    Text(verbatim: detail).font(.footnote).foregroundStyle(.ink3)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !type.isAccessibilitySize { Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4) }
            }
            .padding(16).card()
        }
        .buttonStyle(PressStyle(scale: 0.98))
    }
}

// MARK: 媒体服务器

private struct ServersHead: View {
    let language: Language.Code
    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 10) {
                ForEach(["SMB", "WebDAV", "Jellyfin", "Emby", "Plex"], id: \.self) { p in
                    let k = ServerKind.of(p)
                    Group { if let m = k.mark { Image(m).resizable().scaledToFit().frame(width: 28, height: 28) } else { Icon(k.icon, size: 27).foregroundStyle(.ink1) } }
                        .dynamicTypeSize(.large)
                        .frame(width: 52, height: 52).background(.raised, in: .rect(cornerRadius: 15, style: .continuous))
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 10) {
                GuideTitle(L("onboarding.serversTitle"), of: .servers)
                GuideLine(L("onboarding.serversLine"))
            }
        }
    }
}

private struct ServerChoices: View {
    let language: Language.Code
    @Environment(GuideFlow.self) private var flow
    var body: some View {
        let has = !flow.servers.isEmpty
        VStack(spacing: 20) {
            if has {
                VStack(spacing: 0) {
                    ForEach(flow.servers) { s in
                        Button { flow.show(.server(s.id)) } label: { row(s) }
                            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("guide.server.\(s.displayName)")
                        if s.id != flow.servers.last?.id { Rectangle().fill(.hairline).frame(height: 0.5).padding(.leading, 56) }
                    }
                }
                .card().blurFade()
            }
            Button { flow.show(.addServer) } label: { CapsuleLabel(title: L(has ? "onboarding.addAnother" : "onboarding.addServer"), icon: .plus) }
                .buttonStyle(CapsuleStyle(look: has ? .soft : .primary))
                .motion(.quick, value: has)
                .accessibilityIdentifier("guide.addServer")
        }
    }

    private func row(_ s: API.MountServer) -> some View {
        HStack(spacing: 14) {
            RowLabel(s.displayName, icon: s.icon, mark: s.mark).font(.label).layoutPriority(1)
            Spacer(minLength: 8)
            Text(verbatim: s.state).font(.subheadline).foregroundStyle(s.isBad ? .bad : .ink3)
            Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
        }
        .lineLimit(1).padding(.horizontal, 16).frame(minHeight: 52).contentShape(.rect)
    }
}

// MARK: 完成

private struct DoneMark: View {
    @Environment(GuideFlow.self) private var flow
    @Environment(\.accent) private var accent
    var body: some View {
        let isThere = flow.step == .done
        Group {
            if let me = flow.account { Avatar(profile: me, size: 104) } else {
                Icon(.check, style: .line, size: 50).fontWeight(.semibold).foregroundStyle(accent.ink).dynamicTypeSize(.large).frame(width: 104, height: 104).background(accent.soft, in: .circle)
            }
        }
        .scaleEffect(isThere || Motion.isReduced ? 1 : 0.7)
        .animation(Motion.isReduced ? nil : .spring(duration: 0.6, bounce: 0.3).delay(isThere ? 0.12 : 0), value: isThere)
        .accessibilityHidden(true)
    }
}

private struct DoneWords: View {
    let language: Language.Code
    @Environment(GuideFlow.self) private var flow
    var body: some View {
        VStack(spacing: 10) {
            GuideTitle(L("onboarding.doneTitle"), of: .done)
            if let me = flow.account { GuideLine(me.shownName) }
        }
    }
}

private extension View {
    func card() -> some View { background(.raised, in: .rect(cornerRadius: 20, style: .continuous)).contentShape(.rect(cornerRadius: 20, style: .continuous)) }
}
