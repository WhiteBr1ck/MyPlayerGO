import SwiftUI

struct LibrarySettings: View {
    @Environment(AppModel.self) private var model
    @State private var providers: [API.ProviderInfo] = []
    @State private var cache: [String: Int] = [:]
    @State private var indexed: Int?
    @State private var key = ""

    var body: some View {
        @Bindable var model = model
        SettingsForm(.library) {
            Section(L("settings.scrape.groupTitle")) {
                SettingsToggle(L("settings.scrape.enableLabel"), icon: .sparkles, isOn: $model.settings.scrapeEnabled).setting("settings.scrape.enableLabel")
                if model.settings.scrapeEnabled {
                    SettingsToggle(L("settings.scrape.autoLabel"), icon: .wand, isOn: $model.settings.scrapeAuto).setting("settings.scrape.autoLabel")
                    SettingsToggle(L("settings.scrape.nfoOnlineLabel"), icon: .cloudDownload, isOn: $model.settings.scrapeNfoOnline).setting("settings.scrape.nfoOnlineLabel")
                }
                SettingsToggle(L("settings.scrape.showTitleLabel"), icon: .type, isOn: $model.settings.showScrapedTitle).setting("settings.scrape.showTitleLabel")
            }
            if model.settings.scrapeEnabled {
                Section {
                    SettingsLink(L("prefs.sources"), icon: .layers, value: model.settings.scrapeProviders.map(name).joined(separator: L("common.listSep"))) { SourceOrder(providers: providers, name: name) }.setting("prefs.sources")
                    SettingsPicker(L("settings.scrape.langLabel"), icon: .languages, selection: Binding { model.settings.scrapeLanguage.isEmpty ? (model.settings.language == "zh-TW" ? "zh-TW" : "zh-CN") : model.settings.scrapeLanguage } set: { model.settings.scrapeLanguage = $0 },
                                   [("zh-CN", "简体中文"), ("zh-TW", "繁體中文（台灣）"), ("zh-HK", "繁體中文（香港）"), ("en-US", "English"), ("ja-JP", "日本語"), ("ko-KR", "한국어")]).setting("settings.scrape.langLabel")
                    SettingsPicker(L("settings.scrape.regionLabel"), icon: .globe, selection: $model.settings.scrapeRegion,
                                   [("", L("settings.scrape.regions.any"))] + ["CN", "HK", "TW", "US", "GB", "JP", "KR"].map { ($0, L("settings.scrape.regions.\($0)")) }).setting("settings.scrape.regionLabel")
                }
                Section {
                    SettingsLink(L("settings.mirrors.title"), icon: .globe, value: hasMirrors ? L("common.on") : nil) { MirrorSettings() }.setting("settings.mirrors.title")
                }
                Section(L("prefs.tmdbKey")) {
                    SettingsSecret(L("settings.scrape.pasteKeyPlaceholder"), text: $key).setting("prefs.tmdbKey")
                    if key != model.settings.tmdbKey {
                        SettingsAction(L("common.save"), icon: .check) {
                            let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !k.isEmpty { try await Backend.shared.metaTestKey(k) }
                            withMotion(.layout) { model.settings.tmdbKey = k; key = k }
                            Haptics.success()
                        }
                    }
                }
            }
            Section(L("settings.search.group")) {
                SettingsToggle(L("settings.search.indexLabel"), icon: .fileVideo, isOn: Binding { !model.settings.searchIndexOff } set: { model.settings.searchIndexOff = !$0 }).setting("settings.search.indexLabel")
                if !model.settings.searchIndexOff {
                    SettingsAction(L("settings.search.rebuild"), icon: .rotateCw, value: indexed.map { L("settings.search.countMeta", ["count": $0]) }) { try await Backend.shared.searchRecrawl(); await count() }
                    SettingsAction(L("settings.search.clear"), icon: .eraser) { try await Backend.shared.searchClearIndex(); await count() }
                }
                SettingsToggle(L("settings.search.onlineLabel"), icon: .globe, isOn: Binding { !model.settings.searchOnlineOff } set: { model.settings.searchOnlineOff = !$0 }).setting("settings.search.onlineLabel")
            }
            Section(L("settings.scrape.matchedDataLabel")) {
                SettingsAction(L("settings.scrape.rescrapeAllBtn"), icon: .sync) { _ = try await Backend.shared.metaRescrapeAll(); Haptics.success() }.setting("settings.scrape.rescrapeAllBtn")
                SettingsAction(L("settings.scrape.clearMissesBtn"), icon: .searchX) { _ = try await Backend.shared.metaClearMisses(); Haptics.success() }
                SettingsAction(L("settings.scrape.clearBtn"), icon: .trash, role: .destructive, value: Bytes.text(cache["bytes"] ?? 0), confirm: L("prefs.clearMetaAsk")) {
                    try await Backend.shared.metaClear(); await measure()
                }
                .disabled((cache["files"] ?? 0) == 0)
                .setting("settings.scrape.matchedDataLabel")
            }
        }
        .task { key = model.settings.tmdbKey; if let p = try? await Backend.shared.metaProviders() { providers = p }; await measure(); await count() }
        // The event says when, not how many.
        .onReceive(of: API.Events.searchIndex) { _ in Task { await count() } }
    }

    private var hasMirrors: Bool { let s = model.settings; return ![s.tmdbApiUrl, s.tmdbImageUrl, s.bangumiApiUrl, s.bangumiImageUrl].allSatisfy(\.isEmpty) }
    private func measure() async { if let c = try? await Backend.shared.metaCacheInfo() { withMotion(.quick) { cache = c } } }
    private func count() async { if let n = try? await Backend.shared.searchIndexCount() { withMotion(.quick) { indexed = n } } }
    private func name(_ id: String) -> String { providers.first { $0.id == id }?.name ?? (id == "tmdb" ? "TMDB" : id == "bangumi" ? "Bangumi" : id == "tvmaze" ? "TVmaze" : id == "itunes" ? "iTunes" : id) }
}

/// Where a film's data comes from: the first that knows it wins.
private struct SourceOrder: View {
    let providers: [API.ProviderInfo]
    let name: (String) -> String
    @Environment(AppModel.self) private var model
    @State private var order: [String] = []

    var body: some View {
        List {
            ForEach(order, id: \.self) { id in
                let info = providers.first { $0.id == id }
                SettingsToggle(name(id), isOn: Binding { model.settings.scrapeProviders.contains(id) } set: { on in
                    // The last one stays: without a source nothing is found.
                    let next = order.filter { $0 == id ? on : model.settings.scrapeProviders.contains($0) }
                    if !next.isEmpty { model.settings.scrapeProviders = next }
                })
                .disabled(info.map { $0.needsKey && !$0.ready } ?? false)
            }
            .onMove { from, to in
                order.move(fromOffsets: from, toOffset: to)
                model.settings.scrapeProviders = order.filter { model.settings.scrapeProviders.contains($0) }
            }
        }
        .kitForm()
        .environment(\.editMode, .constant(.active))
        .navigationTitle(L("prefs.sources")).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let on = model.settings.scrapeProviders, all = providers.isEmpty ? ["tmdb", "bangumi", "tvmaze", "itunes"] : providers.map(\.id)
            order = on + all.filter { !on.contains($0) }
        }
    }
}

/// 自定义数据源: other addresses for TMDB and Bangumi, tried before they are kept.
private struct MirrorSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var now = API.MetaMirrors()
    @State private var wrong: [String: String] = [:]

    var body: some View {
        List {
            Section("TMDB") {
                field("tmdbApi", $now.tmdbApi, "https://api.themoviedb.org/3")
                field("tmdbImage", $now.tmdbImage, "https://image.tmdb.org/t/p")
            }
            Section("Bangumi") {
                field("bangumiApi", $now.bangumiApi, "https://api.bgm.tv")
                field("bangumiImage", $now.bangumiImage, "https://lain.bgm.tv")
            }
            if now != kept {
                Section { SettingsAction(L("settings.mirrors.save"), icon: .check) { try await save() }.accessibilityIdentifier("mirrors.save") }
            }
        }
        .kitForm()
        .motion(.layout, value: now != kept)
        .navigationTitle(L("settings.mirrors.title")).navigationBarTitleDisplayMode(.inline)
        .onAppear { now = kept }
    }

    private var kept: API.MetaMirrors {
        var m = API.MetaMirrors()
        let s = model.settings
        (m.tmdbApi, m.tmdbImage, m.bangumiApi, m.bangumiImage) = (s.tmdbApiUrl, s.tmdbImageUrl, s.bangumiApiUrl, s.bangumiImageUrl)
        return m
    }

    private func field(_ id: String, _ text: Binding<String>, _ own: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: L("settings.mirrors." + id)).font(.footnote).foregroundStyle(.ink2)
            TextField(own, text: text).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityLabel(L("settings.mirrors." + id)).accessibilityIdentifier("mirrors." + id)
            if let w = wrong[id] { Text(verbatim: w).font(.footnote).foregroundStyle(.bad).transition(.opacity) }
        }
        .padding(.vertical, 2)
        .onChange(of: text.wrappedValue) { if wrong[id] != nil { withMotion(.layout) { wrong[id] = nil } } }
    }

    private func save() async throws {
        let bad = try await Backend.shared.metaSetMirrors(now)
        withMotion(.layout) { wrong = bad.mapValues(\.withoutTrace) }
        guard bad.isEmpty else { Haptics.error(); return }
        // They were kept by the backend, tidied up.
        let s = try await Backend.shared.getState().settings
        (model.settings.tmdbApiUrl, model.settings.tmdbImageUrl, model.settings.bangumiApiUrl, model.settings.bangumiImageUrl) = (s.tmdbApiUrl, s.tmdbImageUrl, s.bangumiApiUrl, s.bangumiImageUrl)
        now = kept
        MetaStore.shared.forgetAll()
        Haptics.success()
        Toast.show(L("settings.mirrors.saved"), icon: .check)
        dismiss()
    }
}

enum Bytes {
    /// "0 KB", "1.2 GB": the same in every language.
    static func text(_ n: Int) -> String {
        var v = Double(max(0, n)) / 1000, unit = 0
        while v >= 999.5, unit < 3 { v /= 1000; unit += 1 }
        return String(format: unit > 0 && v < 99.95 ? "%.1f %@" : "%.0f %@", v, ["KB", "MB", "GB", "TB"][unit])
    }
}

extension View {
    /// Follows an event of the backend while the view is there.
    func onReceive<T>(of event: BackendEvent<T>, _ body: @escaping @MainActor (T) -> Void) -> some View {
        task { for await v in Backend.shared.events(event) { body(v) } }
    }
}

struct NetworkSettings: View {
    @Environment(AppModel.self) private var model
    @State private var used: Int?
    @State private var pictures: Int?

    private static let sizes = [0, 1024, 2048, 5120, 10240, 20480, 51200]

    var body: some View {
        @Bindable var model = model
        @Bindable var own = Preferences.shared
        SettingsForm(.network) {
            Section(L("prefs.diskCache")) {
                SettingsPicker(L("prefs.limit"), icon: .hardDrive, selection: Binding { own.diskCacheMb } set: { mb in
                    own.diskCacheMb = mb
                    Task { try? await Backend.shared.hostSetDiskCache(mb); await measure() }
                }, Self.sizes.map { ($0, $0 == 0 ? L("common.off") : "\($0 / 1024) GB") }).setting("prefs.diskCache")
                SettingsAction(L("prefs.clearCache"), icon: .trash, role: .destructive, value: used.map(Bytes.text)) { try await Backend.shared.hostClearCache(); await measure() }.disabled((used ?? 0) == 0)
            }
            Section(L("prefs.pictures")) {
                SettingsAction(L("prefs.clearCache"), icon: .images, role: .destructive, value: pictures.map(Bytes.text)) {
                    await Task.detached { ImageStore.shared.clear() }.value
                    await measure()
                }
                .disabled((pictures ?? 0) == 0).setting("prefs.pictures")
            }
            Section(L("settings.library.groupNetwork")) {
                SettingsSlider(L("settings.library.smbPrefetchLabel"), value: $model.settings.prefetchThreads, in: 2...16, step: 2) { L("settings.library.smbPrefetchMeta", ["count": $0]) }.setting("settings.library.smbPrefetchLabel")
                SettingsToggle(L("prefs.netSpeed"), icon: .gauge, isOn: $model.settings.showNetSpeed)
            }
        }
        .task { await measure() }
    }

    private func measure() async {
        let n = try? await Backend.shared.hostDiskCacheSize(), p = await Task.detached { ImageStore.shared.diskSize() }.value
        withMotion(.quick) { used = n.map { Int($0) }; pictures = p }
    }
}

struct DownloadSettings: View {
    @Environment(AppModel.self) private var model
    @State private var state: API.DownloadsState?

    var body: some View {
        @Bindable var model = model
        SettingsForm(.downloads) {
            Section {
                SettingsPicker(L("downloads.settings.concurrencyLabel"), icon: .download, selection: Binding { model.settings.downloadConcurrency == 0 ? 2 : model.settings.downloadConcurrency } set: { model.settings.downloadConcurrency = $0 },
                               [1, 2, 3].map { ($0, L("downloads.settings.concurrencyN", ["count": $0])) }).setting("downloads.settings.concurrencyLabel")
                SettingsPicker(L("downloads.settings.limitLabel"), icon: .gauge, selection: $model.settings.downloadLimitMBps,
                               [0, 2, 5, 10, 20].map { ($0, $0 == 0 ? L("downloads.settings.limitNone") : L("downloads.settings.limitN", ["n": $0])) }).setting("downloads.settings.limitLabel")
            }
            Section {
                SettingsToggle(L("downloads.settings.pauseWhilePlayingLabel"), icon: .pause, isOn: Binding { !model.settings.downloadKeepWhilePlaying } set: { model.settings.downloadKeepWhilePlaying = !$0 }).setting("downloads.settings.pauseWhilePlayingLabel")
                SettingsToggle(L("downloads.settings.deleteWatchedLabel"), icon: .trash, isOn: $model.settings.downloadDeleteWatched).setting("downloads.settings.deleteWatchedLabel")
            }
            if let state {
                Section {
                    SettingsValue(L("prefs.used"), icon: .hardDrive, Bytes.text(state.usedBytes))
                    SettingsValue(L("prefs.free"), icon: .smartphone, Bytes.text(state.freeBytes))
                }
            }
        }
        .task { if let s = try? await Backend.shared.downloadsGet() { withMotion(.fade) { state = s } } }
        .onReceive(of: API.Events.downloads) { state = $0 }
    }
}
