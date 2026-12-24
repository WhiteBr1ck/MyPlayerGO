import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case account, appearance, playback, subtitles, translation, online, danmaku, library, live, network, downloads, data, about
    var id: Self { self }

    var title: String {
        switch self {
        case .account: L("account.accountAndSync")
        case .appearance: L("settings.sections.appearance")
        case .playback: L("settings.sections.playback")
        case .subtitles: L("settings.sections.fonts")
        case .translation: L("subTrans.name")
        case .online: L("onlineSubs.title")
        case .danmaku: L("danmaku.title")
        case .library: L("prefs.library")
        case .live: L("iptv.nav")
        case .network: L("prefs.network")
        case .downloads: L("downloads.settings.group")
        case .data: L("prefs.data")
        case .about: L("settings.sections.about")
        }
    }
    var icon: IconName {
        switch self {
        case .account: .userRound
        case .appearance: .appearance
        case .playback: .playPause
        case .subtitles: .subtitles
        case .translation: .languages
        case .online: .search
        case .danmaku: .messageSquare
        case .library: .library
        case .live: .tv
        case .network: .database
        case .downloads: .download
        case .data: .history
        case .about: .info
        }
    }
    static let groups: [[SettingsPage]] = [[.appearance], [.playback, .subtitles, .translation, .online, .danmaku], [.library, .live, .network, .downloads], [.data, .about]]
}

struct SettingsView: View {
    /// False when it is the app's only page.
    var isSheet = true
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.settingsPath) {
            List {
                if query.isEmpty { pages } else { results }
            }
            .kitForm()
            .listSectionSpacing(.compact)
            .navigationTitle(L("common.settings"))
            .navigationBarTitleDisplayMode(isSheet ? .inline : .large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("settings.find.placeholder"))
            .toolbar { if isSheet { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } } }
            .navigationDestination(for: SettingsPage.self) { $0.page }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
    }

    @ViewBuilder private var pages: some View {
        Section { NavigationLink(value: SettingsPage.account) { AccountRow() }.accessibilityIdentifier("settings.account") }
        ForEach(SettingsPage.groups, id: \.self) { g in
            Section { ForEach(g) { p in NavigationLink(value: p) { RowLabel(p.title, icon: p.icon) } } }
        }
    }

    @ViewBuilder private var results: some View {
        let found = SettingsIndex.find(query)
        if found.isEmpty {
            EmptyState(.search, L("settings.find.empty", ["query": query])).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        ForEach(found, id: \.page) { r in
            Section(r.page.title) {
                ForEach(r.keys, id: \.self) { k in
                    Button {
                        router.settingsFocus = k
                        router.settingsPath.append(r.page)
                    } label: {
                        HStack { RowLabel(L(k), icon: r.page.icon); Spacer(); Icon(.chevronRight, size: 16).foregroundStyle(.ink4) }.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension SettingsPage {
    @ViewBuilder var page: some View {
        switch self {
        case .account: AccountSettings()
        case .appearance: AppearanceSettings()
        case .playback: PlaybackSettings()
        case .subtitles: SubtitleSettings()
        case .translation: TranslationSettings()
        case .online: OnlineSubtitleSettings()
        case .danmaku: DanmakuSettings()
        case .library: LibrarySettings()
        case .live: LiveSourceList().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        case .network: NetworkSettings()
        case .downloads: DownloadSettings()
        case .data: DataSettings()
        case .about: AboutSettings()
        }
    }
}

/// A page of the settings; scrolls to the row the search found and lets it
/// light up for a moment.
struct SettingsForm<Content: View>: View {
    let page: SettingsPage
    /// Of a page below it.
    let title: String
    @ViewBuilder let content: Content
    @Environment(Router.self) private var router
    @State private var lit: String?

    init(_ page: SettingsPage, title: String? = nil, @ViewBuilder content: () -> Content) { self.page = page; self.title = title ?? page.title; self.content = content() }

    var body: some View {
        ScrollViewReader { reader in
            Form { content }
                .kitForm()
                .environment(\.litSetting, lit)
                .task {
                    guard let k = router.settingsFocus else { return }
                    router.settingsFocus = nil
                    try? await Task.sleep(for: .milliseconds(450))
                    withMotion(.layout) { reader.scrollTo(k, anchor: .center) }
                    withMotion(.fade) { lit = k }
                    try? await Task.sleep(for: .seconds(1.2))
                    withMotion(.fade) { lit = nil }
                }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
    }
}

extension EnvironmentValues { @Entry var litSetting: String? }

extension View {
    /// The row the search finds under `key` (its text's key; also in `SettingsIndex`).
    func setting(_ key: String) -> some View { modifier(SettingAnchor(key: key)) }
}

private struct SettingAnchor: ViewModifier {
    let key: String
    @Environment(\.litSetting) private var lit
    @Environment(\.accent) private var accent
    func body(content: Content) -> some View {
        content.id(key).listRowBackground(ZStack { Color(uiColor: .secondarySystemGroupedBackground); accent.soft.opacity(lit == key ? 1.6 : 0) })
    }
}

/// What the search looks through: the rows' keys by page, and other words
/// for them.
enum SettingsIndex {
    static let rows: [(page: SettingsPage, keys: [String])] = [
        (.account, ["account.accountAndSync", "account.cloudSection", "account.signIn", "settings.account.syncNow", "settings.account.autoSync", "settings.account.password"]),
        (.appearance, ["settings.appearance.modeLabel", "settings.appearance.groupAccent", "settings.general.homeStyleLabel", "settings.general.languageLabel", "prefs.formats", "prefs.tabBar"]),
        (.playback, ["prefs.controlStyle", "prefs.gestures", "prefs.hideControls", "settings.playback.seekForwardLabel", "settings.playback.seekBackLabel", "settings.playback.endActionLabel", "settings.playback.autoNextLabel", "settings.playback.musicEndLabel",
                     "settings.playback.rememberProgressLabel", "prefs.minimizing", "ticket.settingLabel", "prefs.background", "prefs.pip", "skip.settings.autoIntro", "skip.settings.autoOutro", "skip.settings.next",
                     "settings.playback.prefAudioLabel", "settings.playback.prefSubLabel", "prefs.fel"]),
        (.subtitles, ["player.subStyle.font", "player.subStyle.fontSize", "player.subStyle.color", "player.subStyle.bold", "player.subStyle.italic", "player.subStyle.outline", "player.subStyle.shadow",
                      "player.subStyle.background", "player.subStyle.position", "player.subStyle.assLabel", "player.subStyle.hdrPeakLimit", "player.subStyle.groupSecondary", "settings.playback.autoExternalSubLabel"]),
        (.translation, ["subTrans.engine", "subTrans.target", "subTrans.both"]),
        (.online, ["onlineSubs.assrtKey", "onlineSubs.openSubKey"]),
        (.danmaku, ["danmaku.server", "danmaku.size", "danmaku.opacity", "danmaku.speed", "pl.danmaku.density", "danmaku.area", "danmaku.words"]),
        (.library, ["settings.scrape.enableLabel", "settings.scrape.autoLabel", "settings.scrape.nfoOnlineLabel", "settings.scrape.showTitleLabel", "prefs.sources", "settings.scrape.langLabel", "settings.scrape.regionLabel",
                    "prefs.tmdbKey", "settings.mirrors.title", "settings.scrape.rescrapeAllBtn", "settings.scrape.matchedDataLabel", "settings.search.indexLabel", "settings.search.onlineLabel"]),
        (.live, ["live.playlists"]),
        (.network, ["prefs.diskCache", "prefs.pictures", "settings.library.smbPrefetchLabel"]),
        (.downloads, ["downloads.settings.concurrencyLabel", "downloads.settings.limitLabel", "downloads.settings.pauseWhilePlayingLabel", "downloads.settings.deleteWatchedLabel"]),
        (.data, ["history.clearHistory", "settings.search.historyLabel", "prefs.export", "prefs.import", "settings.reset.allLabel"]),
        (.about, ["onboarding.reopen", "settings.about.repoLabel", "prefs.licenses"]),
    ]
    private static let words: [String: String] = [
        "prefs.gestures": "double tap hold brightness volume 双击 长按 倍速 亮度 音量 滑动", "prefs.fel": "dolby vision fel p7 profile 7 杜比视界 双层", "prefs.pip": "pip picture 画中画", "prefs.controlStyle": "liquid glass blur 玻璃 模糊", "prefs.tmdbKey": "tmdb api key 密钥 token",
        "onlineSubs.assrtKey": "密钥 api key token", "onlineSubs.openSubKey": "密钥 api key token", "settings.appearance.modeLabel": "dark light 深色 浅色 夜间 主题 theme", "settings.appearance.groupAccent": "color 颜色",
        "subTrans.engine": "ai openai 微软 api key 密钥", "prefs.diskCache": "空间 storage cache 清除", "prefs.sources": "tmdb bangumi 刮削 来源", "settings.mirrors.title": "tmdb bangumi mirror proxy 镜像 代理 接口 地址",
    ]

    static func find(_ query: String) -> [(page: SettingsPage, keys: [String])] {
        let terms = query.split(separator: " ").map { fold(String($0)) }
        guard !terms.isEmpty else { return [] }
        return rows.compactMap { r in
            let keys = r.keys.filter { k in
                // In both languages: people know either name.
                let all = fold(((StringTable.shared.entries[k] ?? []) + [r.page.title, words[k] ?? ""]).joined(separator: " "))
                let latin = L(k).applyingTransform(.toLatin, reverse: false).map { fold($0).replacingOccurrences(of: " ", with: "") } ?? ""
                return terms.allSatisfy { all.contains($0) || ($0.count > 1 && latin.contains($0)) }
            }
            return keys.isEmpty ? nil : (r.page, keys)
        }
    }

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
}
