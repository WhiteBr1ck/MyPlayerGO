import SwiftUI

/// The app once the backend runs: the shell, the settings, the player, and
/// the look chosen in the settings.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var router = router
        @Bindable var tickets = Tickets.shared
        @Bindable var guide = Guide.shared
        // A new language draws everything anew; the router keeps the place.
        let language = Language.shared.code
        ZStack {
            Color.canvas.ignoresSafeArea()
            if guide.showsApp {
                Group { if Screens.shown.isEmpty { SettingsView(isSheet: false) } else { Shell() } }
                    .id(language).transition(.opacity).accessibilityHidden(guide.isFirst)
            }
            if guide.isFirst { GuideView().transition(.opacity.combined(with: .scale(scale: Motion.isReduced ? 1 : 1.04))).zIndex(1) }
        }
        .motion(.fade, value: language)
        .sheet(isPresented: $router.showsSettings, onDismiss: { guide.isReopened = false }) {
            // Outside the id: it stays when the language changes in it.
            SettingsView().id(language).look(model).fullScreenCover(isPresented: $guide.isReopened) { GuideView().look(model) }
        }
        .sheet(item: $router.sheet) { s in Screens.sheet(s).id(language).look(model) }
        .sheet(item: $tickets.opened) { TicketSheet($0).id(language).look(model) }
        .task { await Tickets.shared.start() }
        .playerCover()
        .look(model)
        .onChange(of: model.settings.theme, initial: true) { _, t in Appearance.apply(t) }
        .onChange(of: scheme, initial: true) { _, s in Task { try? await Backend.shared.hostSetLight(s == .light) } }
    }
}

extension View {
    /// Accent and language for a tree of its own (sheets start anew).
    func look(_ model: AppModel) -> some View {
        environment(\.accent, model.accent)
            .environment(\.locale, Language.shared.code.locale)
            .tint(model.accent.ink)
            .motion(.quick, value: model.accent)
    }
}

/// Light or dark for every window at once: sheets, menus and toasts too.
enum Appearance {
    static func apply(_ theme: String) {
        let style: UIUserInterfaceStyle = theme == "light" ? .light : theme == "dark" ? .dark : .unspecified
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in scene.windows where w.overrideUserInterfaceStyle != style {
                UIView.transition(with: w, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) { w.overrideUserInterfaceStyle = style }
            }
        }
    }
}
