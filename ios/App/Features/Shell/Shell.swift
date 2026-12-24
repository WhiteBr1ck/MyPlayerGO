import PlayerEngine
import SwiftUI

/// Which tabs there are and which one is open; `ShellTabs` draws them.
struct Shell: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        let isWide = hasSidebar
        ShellTabs(model: model, router: router, session: session, places: tabs,
                  servers: isWide ? model.servers : [], folders: isWide ? model.shortcuts.map { .init(id: $0.id, name: $0.name) } : [],
                  selected: router.tab, minimizes: Preferences.shared.tabBarMinimizes, isPlaying: session.isActive, accent: model.accent)
            .ignoresSafeArea()
            .onChange(of: width) { _, now in
                // The sidebar's own places aren't there on a narrow screen.
                guard now != .regular else { return }
                switch router.tab {
                case .server(let id): router.go(.library, .server(id))
                case .folder(let id): router.go(.library, .shortcut(id, path: ""))
                default: break
                }
            }
            .onChange(of: places, initial: true) { _, now in
                router.isShown = { now.contains($0) }
                router.settle()
            }
    }

    /// A large phone on its side is wide too, but has none.
    private var hasSidebar: Bool { width == .regular && UIDevice.current.userInterfaceIdiom == .pad }

    private var tabs: [AppTab] { [.home, .library, .files, .live, .search].filter { Screens.shown.contains($0) && ($0 != .live || model.hasLiveSources) } }

    /// Everything one can be in, for `settle`.
    private var places: [AppTab] { tabs + (hasSidebar ? model.servers.map { .server($0.id) } + model.shortcuts.map { .folder($0.id) } : []) }
}

/// A tab's navigation stack.
struct TabStack: View {
    let tab: AppTab
    @Environment(Router.self) private var router
    @Environment(\.accent) private var accent
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: router.path(of: tab)) {
            Screens.content(tab)
                .wholePage()
                .toolbar { AccountItem() }
                .navigationDestination(for: Router.Entry.self) { e in
                    Screens.destination(router.now(e)).id(e.id).wholePage().zoomDestination(e.zoom)
                }
        }
        .tint(accent.ink)
        .environment(\.zoomSpace, zoom)
        // Pages run out softly under the bars, without a band.
        .scrollEdgeEffectStyle(.soft, for: .all)
    }
}

/// The account in the bar. Its picture fits the side bar of an iPhone Duo too.
private struct AccountItem: ToolbarContent {
    var body: some ToolbarContent {
        SteadyItem(placement: .topBarTrailing) { AccountButton() }
    }
}

/// The account's picture in the bar; leads to the settings.
struct AccountButton: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    var body: some View {
        Button { router.openSettings() } label: {
            if let p = model.account { Avatar(profile: p, size: 30) } else { Label(L("common.settings"), icon: .settings) }
        }
        .accessibilityLabel(L("common.settings"))
    }
}

/// An account's picture, emoji or initials.
struct Avatar: View {
    let profile: API.LocalProfile
    var size: CGFloat = 36
    @Environment(\.accent) private var accent
    var body: some View {
        ZStack {
            Circle().fill(.control)
            if !profile.avatar.isEmpty { AvatarImage(source: profile.avatar) }
            else if !profile.emoji.isEmpty { Text(verbatim: profile.emoji).font(.system(size: size * 0.56)) }
            else if !profile.initials.isEmpty { Text(verbatim: profile.initials).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.ink1) }
            else { Icon(.user, size: size * 0.6) }
        }
        .dynamicTypeSize(.large)
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

/// The desktop keeps avatars as data: addresses.
private struct AvatarImage: View {
    let source: String
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if source.hasPrefix("data:") {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            } else { RemoteImage(source, icon: .user) }
        }
        .task(id: source) {
            guard source.hasPrefix("data:"), let comma = source.firstIndex(of: ","), let d = Data(base64Encoded: String(source[source.index(after: comma)...])) else { return }
            image = UIImage(data: d)
        }
    }
}

extension AppModel {
    /// The account the user made; nil while there is only the unnamed first one.
    var account: API.LocalProfile? { settings.accountEnabled ? profile : nil }
}

extension API.MountServer {
    var displayName: String { name.isEmpty ? host : name }
    /// The maker's own mark, in the catalogue.
    var mark: String? { ["Jellyfin", "Emby", "Plex"].contains(`protocol`) ? "Servers/" + `protocol` : nil }
    var icon: IconName {
        switch `protocol` {
        case "Jellyfin": .clapperboard
        case "Emby": .tv
        case "Plex": .film
        case "WebDAV": .cloud
        case "NFS": .hardDrive
        case "SFTP": .terminal
        case "FTP": .folder
        default: .server
        }
    }
}

private extension View {
    /// The page's ground is there before its content: grown by the content it
    /// opened from the middle as a folder's list came in.
    func wholePage() -> some View { frame(maxWidth: .infinity, maxHeight: .infinity).background(.canvas) }
}
