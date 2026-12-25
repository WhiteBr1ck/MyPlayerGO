import Foundation
import Observation
import SwiftUI

/// The backend's data for the whole app: servers, folders, history,
/// favourites and settings, kept up to date from its events.
///
/// Screens read it from the environment (`@Environment(AppModel.self)`);
/// settings are bindable: `@Bindable var model` … `$model.settings.accent`.
@Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var isLoaded = false
    private(set) var servers: [API.MountServer] = []
    private(set) var shortcuts: [API.FolderShortcut] = []
    private(set) var pins: [API.SidebarPin] = []
    private(set) var profiles: [API.LocalProfile] = []
    private(set) var activeProfileId = ""
    private(set) var history: [API.HistoryEntry] = []
    private(set) var favoriteIds: Set<String> = []
    private(set) var watched: Set<String> = []
    private(set) var fontFolders: [API.FontFolder] = []
    private(set) var gatewayBase = ""
    /// The tab 直播 shows when there is one.
    private(set) var hasLiveSources = false

    /// Changes are applied at once and saved after a moment.
    var settings = API.SoftwareSettings() { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    var subtitleStyle = API.SubtitleStyleSettings() { didSet { if subtitleStyle != oldValue, !isReceiving { save(subtitles: true) } } }

    var accent: Accent { Accent(settings.accent) }
    var colorScheme: ColorScheme? { settings.theme == "light" ? .light : settings.theme == "dark" ? .dark : nil }
    var profile: API.LocalProfile? { profiles.first { $0.id == activeProfileId } }

    @ObservationIgnored private let backend = Backend.shared
    /// What arrives from the backend isn't sent back.
    @ObservationIgnored private var isReceiving = false
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var unsaved = (settings: false, subtitles: false)
    @ObservationIgnored private var isListening = false

    /// Loads everything; call it once the backend has started.
    func load() async throws {
        if !isListening { isListening = true; listen() }
        receive(try await backend.getState())
        // The desktop starts light; a phone follows the system until told otherwise.
        if !UserDefaults.standard.bool(forKey: "followsSystemTheme") {
            UserDefaults.standard.set(true, forKey: "followsSystemTheme")
            if settings.theme == "light" { settings.theme = "system" }
        }
        isLoaded = true
        await refreshLive()
    }

    /// After a call that changes servers, folders or favourites without an event.
    func refresh() async {
        if let s = try? await backend.getState() { receive(s) }
    }

    func receive(_ s: API.BackendStatePayload) {
        set(\.servers, s.servers); set(\.shortcuts, s.shortcuts); set(\.pins, s.pins)
        set(\.profiles, s.profiles); set(\.activeProfileId, s.activeProfileId)
        set(\.history, s.history); set(\.favoriteIds, Set(s.favoriteIds)); set(\.watched, Set(s.watched))
        set(\.fontFolders, s.fontFolders); set(\.gatewayBase, s.gatewayBase)
        receive(settings: s.settings, subtitles: s.defaultSubtitleStyle)
    }

    // MARK: Changing

    func isFavorite(_ id: String) -> Bool { favoriteIds.contains(id) }

    func setFavorite(_ id: String, _ on: Bool) async throws {
        var ids = try await backend.getState().favoriteIds
        ids.removeAll { $0 == id }
        if on { ids.insert(id, at: 0) }
        try await backend.saveFavorites(ids)
        withMotion(.quick) { favoriteIds = Set(ids) }
    }

    func saveHistory(_ entries: [API.HistoryEntry]) async throws {
        try await backend.saveHistory(entries)
        withMotion(.layout) { history = entries }
    }

    /// The folders pinned to the desktop's sidebar, and to 我的.
    func savePins(_ list: [API.SidebarPin]) async throws {
        try await backend.savePins(list)
        withMotion(.layout) { pins = list }
    }

    func saveServers(_ list: [API.MountServer]) async throws {
        try await backend.saveServers(list)
        withMotion(.layout) { servers = list }
    }

    func saveShortcuts(_ list: [API.FolderShortcut]) async throws {
        try await backend.saveShortcuts(list)
        withMotion(.layout) { shortcuts = list }
    }

    func refreshLive() async {
        let has = (try? await backend.iptvGetData()).map { !$0.sources.isEmpty } ?? false
        if has != hasLiveSources { withMotion(.layout) { hasLiveSources = has } }
    }

    // MARK: Settings

    private func settingsChanged(from old: API.SoftwareSettings) {
        apply(old: old)
        if !isReceiving { save(subtitles: false) }
    }

    private func apply(old: API.SoftwareSettings?) {
        let c = Language.Code(setting: settings.language)
        if old?.language != settings.language, !settings.language.isEmpty, Language.shared.code != c { Language.shared.code = c }
    }

    private func save(subtitles: Bool) {
        if subtitles { unsaved.subtitles = true } else { unsaved.settings = true }
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { await saveNow() }
        }
    }

    /// Writes what is waiting: the app is about to leave the screen.
    func saveNow() async {
        let (s, t) = unsaved
        unsaved = (false, false)
        do {
            if s { try await backend.saveSettings(settings) }
            if t { try await backend.saveSubtitleDefaults(subtitleStyle) }
        } catch { Toast.error(error.localizedDescription) }
    }

    private func receive(settings s: API.SoftwareSettings, subtitles t: API.SubtitleStyleSettings) {
        isReceiving = true
        defer { isReceiving = false }
        if !unsaved.settings, settings != s { settings = s }
        if !unsaved.subtitles, subtitleStyle != t { subtitleStyle = t }
    }

    // MARK: Events

    /// Only what changed is written: a view isn't drawn again for the same list.
    private func set<V: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, V>, _ value: V) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private func listen() {
        on(API.Events.accountSwitched) { $0.receive($1) }
        on(API.Events.historyUpdated) { m, h in m.set(\.history, h) }
        on(API.Events.watchedUpdated) { m, w in m.set(\.watched, Set(w)) }
        on(API.Events.settingsChanged) { m, s in m.receive(settings: s.settings, subtitles: s.defaultSubtitleStyle) }
        on(API.Events.playerDefaults) { m, d in m.receive(settings: m.settings, subtitles: d.defaultSubtitleStyle) }
        on(API.Events.iptvChanged) { m, _ in Task { await m.refreshLive() } }
        on(API.Events.accountSynced) { m, _ in Task { await m.refresh() } }
        on(API.Events.serverStatus) { m, all in
            var list = m.servers
            for s in all {
                guard let i = list.firstIndex(where: { $0.id == s.id }) else { continue }
                list[i].status = s.status; list[i].lastError = s.lastError; list[i].latencyMs = s.latencyMs
                list[i].needsLogin = s.needsLogin; list[i].itemCount = s.itemCount
            }
            m.set(\.servers, list)
        }
    }

    private func on<T>(_ event: BackendEvent<T>, _ body: @escaping @MainActor (AppModel, T) -> Void) {
        Task { [weak self] in
            for await v in Backend.shared.events(event) { guard let self else { return }; body(self, v) }
        }
    }
}
