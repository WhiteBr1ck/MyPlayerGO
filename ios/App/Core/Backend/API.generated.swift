// Written by ios/tools/genswift from the backend's Go types. Don't edit:
// run ios/scripts/gen-api.sh.

import Foundation

nonisolated enum API {}

nonisolated extension API {
    /// store.LocalProfile
    struct LocalProfile: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var username: String = ""
        var name: String = ""
        var initials: String = ""
        var signature: String = ""
        var emoji: String = ""
        var avatar: String = ""
        var syncEnabled: Bool = false
        var syncTarget: String = ""
        var lastSynced: String = ""
        var syncScheme: String = ""
        var syncHost: String = ""
        var syncPort: Int = 0
        var syncPath: String = ""
        var syncUser: String = ""
        var syncPassword: String = ""
        var syncSkipTls: Bool = false
        var syncServerId: String = ""
        var syncFolder: String = ""
        var syncId: String = ""
        var autoSyncOff: Bool = false
        var syncError: String = ""
        var loginSync: Bool = false
        var loginRemote: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.username = try from.decodeIfPresent(String.self, forKey: .username) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.initials = try from.decodeIfPresent(String.self, forKey: .initials) ?? ""
            self.signature = try from.decodeIfPresent(String.self, forKey: .signature) ?? ""
            self.emoji = try from.decodeIfPresent(String.self, forKey: .emoji) ?? ""
            self.avatar = try from.decodeIfPresent(String.self, forKey: .avatar) ?? ""
            self.syncEnabled = try from.decodeIfPresent(Bool.self, forKey: .syncEnabled) ?? false
            self.syncTarget = try from.decodeIfPresent(String.self, forKey: .syncTarget) ?? ""
            self.lastSynced = try from.decodeIfPresent(String.self, forKey: .lastSynced) ?? ""
            self.syncScheme = try from.decodeIfPresent(String.self, forKey: .syncScheme) ?? ""
            self.syncHost = try from.decodeIfPresent(String.self, forKey: .syncHost) ?? ""
            self.syncPort = try from.decodeIfPresent(Int.self, forKey: .syncPort) ?? 0
            self.syncPath = try from.decodeIfPresent(String.self, forKey: .syncPath) ?? ""
            self.syncUser = try from.decodeIfPresent(String.self, forKey: .syncUser) ?? ""
            self.syncPassword = try from.decodeIfPresent(String.self, forKey: .syncPassword) ?? ""
            self.syncSkipTls = try from.decodeIfPresent(Bool.self, forKey: .syncSkipTls) ?? false
            self.syncServerId = try from.decodeIfPresent(String.self, forKey: .syncServerId) ?? ""
            self.syncFolder = try from.decodeIfPresent(String.self, forKey: .syncFolder) ?? ""
            self.syncId = try from.decodeIfPresent(String.self, forKey: .syncId) ?? ""
            self.autoSyncOff = try from.decodeIfPresent(Bool.self, forKey: .autoSyncOff) ?? false
            self.syncError = try from.decodeIfPresent(String.self, forKey: .syncError) ?? ""
            self.loginSync = try from.decodeIfPresent(Bool.self, forKey: .loginSync) ?? false
            self.loginRemote = try from.decodeIfPresent(Bool.self, forKey: .loginRemote) ?? false
        }
    }

    /// service.BackendStatePayload
    struct BackendStatePayload: Codable, Hashable, Sendable {
        var servers: [API.MountServer] = []
        var shortcuts: [API.FolderShortcut] = []
        var fontFolders: [API.FontFolder] = []
        var extensions: [API.ExtensionItem] = []
        var profiles: [API.LocalProfile] = []
        var activeProfileId: String = ""
        var favoriteIds: [String] = []
        var history: [API.HistoryEntry] = []
        var settings: API.SoftwareSettings = API.SoftwareSettings()
        var defaultSubtitleStyle: API.SubtitleStyleSettings = API.SubtitleStyleSettings()
        var defaultHdrMap: API.HdrToneMappingSettings = API.HdrToneMappingSettings()
        var pins: [API.SidebarPin] = []
        var sidebarOrder: [String] = []
        var watched: [String] = []
        var gatewayBase: String = ""
        var mpvVersion: String = ""
        var mpvAvailable: Bool = false
        var portableDir: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.servers = try from.decodeIfPresent([API.MountServer].self, forKey: .servers) ?? []
            self.shortcuts = try from.decodeIfPresent([API.FolderShortcut].self, forKey: .shortcuts) ?? []
            self.fontFolders = try from.decodeIfPresent([API.FontFolder].self, forKey: .fontFolders) ?? []
            self.extensions = try from.decodeIfPresent([API.ExtensionItem].self, forKey: .extensions) ?? []
            self.profiles = try from.decodeIfPresent([API.LocalProfile].self, forKey: .profiles) ?? []
            self.activeProfileId = try from.decodeIfPresent(String.self, forKey: .activeProfileId) ?? ""
            self.favoriteIds = try from.decodeIfPresent([String].self, forKey: .favoriteIds) ?? []
            self.history = try from.decodeIfPresent([API.HistoryEntry].self, forKey: .history) ?? []
            self.settings = try from.decodeIfPresent(API.SoftwareSettings.self, forKey: .settings) ?? API.SoftwareSettings()
            self.defaultSubtitleStyle = try from.decodeIfPresent(API.SubtitleStyleSettings.self, forKey: .defaultSubtitleStyle) ?? API.SubtitleStyleSettings()
            self.defaultHdrMap = try from.decodeIfPresent(API.HdrToneMappingSettings.self, forKey: .defaultHdrMap) ?? API.HdrToneMappingSettings()
            self.pins = try from.decodeIfPresent([API.SidebarPin].self, forKey: .pins) ?? []
            self.sidebarOrder = try from.decodeIfPresent([String].self, forKey: .sidebarOrder) ?? []
            self.watched = try from.decodeIfPresent([String].self, forKey: .watched) ?? []
            self.gatewayBase = try from.decodeIfPresent(String.self, forKey: .gatewayBase) ?? ""
            self.mpvVersion = try from.decodeIfPresent(String.self, forKey: .mpvVersion) ?? ""
            self.mpvAvailable = try from.decodeIfPresent(Bool.self, forKey: .mpvAvailable) ?? false
            self.portableDir = try from.decodeIfPresent(String.self, forKey: .portableDir) ?? ""
        }
    }

    /// service.RemoteAccount
    struct RemoteAccount: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var username: String = ""
        var name: String = ""
        var emoji: String = ""
        var avatar: String = ""
        var signature: String = ""
        var hasPassword: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.username = try from.decodeIfPresent(String.self, forKey: .username) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.emoji = try from.decodeIfPresent(String.self, forKey: .emoji) ?? ""
            self.avatar = try from.decodeIfPresent(String.self, forKey: .avatar) ?? ""
            self.signature = try from.decodeIfPresent(String.self, forKey: .signature) ?? ""
            self.hasPassword = try from.decodeIfPresent(Bool.self, forKey: .hasPassword) ?? false
        }
    }

    /// service.SyncResult
    struct SyncResult: Codable, Hashable, Sendable {
        var lastSynced: String = ""
        var changed: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.lastSynced = try from.decodeIfPresent(String.self, forKey: .lastSynced) ?? ""
            self.changed = try from.decodeIfPresent(Bool.self, forKey: .changed) ?? false
        }
    }

    /// service.SignInResult
    struct SignInResult: Codable, Hashable, Sendable {
        var servers: [API.MountServer] = []
        var shortcuts: [API.FolderShortcut] = []
        var fontFolders: [API.FontFolder] = []
        var extensions: [API.ExtensionItem] = []
        var profiles: [API.LocalProfile] = []
        var activeProfileId: String = ""
        var favoriteIds: [String] = []
        var history: [API.HistoryEntry] = []
        var settings: API.SoftwareSettings = API.SoftwareSettings()
        var defaultSubtitleStyle: API.SubtitleStyleSettings = API.SubtitleStyleSettings()
        var defaultHdrMap: API.HdrToneMappingSettings = API.HdrToneMappingSettings()
        var pins: [API.SidebarPin] = []
        var sidebarOrder: [String] = []
        var watched: [String] = []
        var gatewayBase: String = ""
        var mpvVersion: String = ""
        var mpvAvailable: Bool = false
        var portableDir: String = ""
        var ask: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.servers = try from.decodeIfPresent([API.MountServer].self, forKey: .servers) ?? []
            self.shortcuts = try from.decodeIfPresent([API.FolderShortcut].self, forKey: .shortcuts) ?? []
            self.fontFolders = try from.decodeIfPresent([API.FontFolder].self, forKey: .fontFolders) ?? []
            self.extensions = try from.decodeIfPresent([API.ExtensionItem].self, forKey: .extensions) ?? []
            self.profiles = try from.decodeIfPresent([API.LocalProfile].self, forKey: .profiles) ?? []
            self.activeProfileId = try from.decodeIfPresent(String.self, forKey: .activeProfileId) ?? ""
            self.favoriteIds = try from.decodeIfPresent([String].self, forKey: .favoriteIds) ?? []
            self.history = try from.decodeIfPresent([API.HistoryEntry].self, forKey: .history) ?? []
            self.settings = try from.decodeIfPresent(API.SoftwareSettings.self, forKey: .settings) ?? API.SoftwareSettings()
            self.defaultSubtitleStyle = try from.decodeIfPresent(API.SubtitleStyleSettings.self, forKey: .defaultSubtitleStyle) ?? API.SubtitleStyleSettings()
            self.defaultHdrMap = try from.decodeIfPresent(API.HdrToneMappingSettings.self, forKey: .defaultHdrMap) ?? API.HdrToneMappingSettings()
            self.pins = try from.decodeIfPresent([API.SidebarPin].self, forKey: .pins) ?? []
            self.sidebarOrder = try from.decodeIfPresent([String].self, forKey: .sidebarOrder) ?? []
            self.watched = try from.decodeIfPresent([String].self, forKey: .watched) ?? []
            self.gatewayBase = try from.decodeIfPresent(String.self, forKey: .gatewayBase) ?? ""
            self.mpvVersion = try from.decodeIfPresent(String.self, forKey: .mpvVersion) ?? ""
            self.mpvAvailable = try from.decodeIfPresent(Bool.self, forKey: .mpvAvailable) ?? false
            self.portableDir = try from.decodeIfPresent(String.self, forKey: .portableDir) ?? ""
            self.ask = try from.decodeIfPresent(Bool.self, forKey: .ask) ?? false
        }
    }

    /// vfs.TestResult
    struct TestResult: Codable, Hashable, Sendable {
        var ok: Bool = false
        var latencyMs: Int = 0
        var message: String = ""
        var detail: String = ""
        var shares: [String] = []
        var serverName: String = ""
        var version: String = ""
        var hostKey: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.ok = try from.decodeIfPresent(Bool.self, forKey: .ok) ?? false
            self.latencyMs = try from.decodeIfPresent(Int.self, forKey: .latencyMs) ?? 0
            self.message = try from.decodeIfPresent(String.self, forKey: .message) ?? ""
            self.detail = try from.decodeIfPresent(String.self, forKey: .detail) ?? ""
            self.shares = try from.decodeIfPresent([String].self, forKey: .shares) ?? []
            self.serverName = try from.decodeIfPresent(String.self, forKey: .serverName) ?? ""
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.hostKey = try from.decodeIfPresent(String.self, forKey: .hostKey) ?? ""
        }
    }

    /// store.FontFolder
    struct FontFolder: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var path: String = ""
        var enabled: Bool = false
        var recursive: Bool = false
        var fontCount: Int = 0
        var status: String = ""
        var families: [String] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.enabled = try from.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
            self.recursive = try from.decodeIfPresent(Bool.self, forKey: .recursive) ?? false
            self.fontCount = try from.decodeIfPresent(Int.self, forKey: .fontCount) ?? 0
            self.status = try from.decodeIfPresent(String.self, forKey: .status) ?? ""
            self.families = try from.decodeIfPresent([String].self, forKey: .families) ?? []
        }
    }

    /// service.AppInfo
    struct AppInfo: Codable, Hashable, Sendable {
        var version: String = ""
        var installed: Bool = false
        var dataDir: String = ""
        var defaultDataDir: String = ""
        var dataDirMissing: String = ""
        var dataMoveError: String = ""
        var mpvVersion: String = ""
        var repoUrl: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.installed = try from.decodeIfPresent(Bool.self, forKey: .installed) ?? false
            self.dataDir = try from.decodeIfPresent(String.self, forKey: .dataDir) ?? ""
            self.defaultDataDir = try from.decodeIfPresent(String.self, forKey: .defaultDataDir) ?? ""
            self.dataDirMissing = try from.decodeIfPresent(String.self, forKey: .dataDirMissing) ?? ""
            self.dataMoveError = try from.decodeIfPresent(String.self, forKey: .dataMoveError) ?? ""
            self.mpvVersion = try from.decodeIfPresent(String.self, forKey: .mpvVersion) ?? ""
            self.repoUrl = try from.decodeIfPresent(String.self, forKey: .repoUrl) ?? ""
        }
    }

    /// service.AudioOutput
    struct AudioOutput: Codable, Hashable, Sendable {
        var device: String = ""
        var name: String = ""
        var passthrough: Bool = false
        var devices: [API.AudioDevice] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.device = try from.decodeIfPresent(String.self, forKey: .device) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.passthrough = try from.decodeIfPresent(Bool.self, forKey: .passthrough) ?? false
            self.devices = try from.decodeIfPresent([API.AudioDevice].self, forKey: .devices) ?? []
        }
    }

    /// vfs.MediaItem
    struct MediaItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var kind: String = ""
        var durationSec: Int = 0
        var progress: Double = 0
        var resolution: String = ""
        var hdrFormat: String = ""
        var container: String = ""
        var videoCodec: String = ""
        var audioCodec: String = ""
        var fileSize: String = ""
        var bitrateMbps: Double = 0
        var maxCll: Int = 0
        var maxFall: Int = 0
        var gamut: String = ""
        var hasBlurayMenu: Bool = false
        var serverId: String = ""
        var shortcutId: String = ""
        var path: String = ""
        var streamUrl: String = ""
        var posterUrl: String = ""
        var isRealFile: Bool = false
        var posterTheme: API.PosterTheme = API.PosterTheme()
        var episodeLabel: String = ""
        var remoteId: String = ""
        var sizeBytes: Int = 0
        var library: String = ""
        var libraryPath: String = ""
        var dir: String = ""
        var showPath: String = ""
        var showSeason: Bool = false
        var backdropUrl: String = ""
        var modTime: Int = 0
        var watched: Bool = false
        var audioTracks: [API.MediaTrack] = []
        var subtitleTracks: [API.MediaTrack] = []
        var chapters: [API.ChapterInfo] = []
        var sampleDialogue: API.SampleDialogue = API.SampleDialogue()

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.durationSec = try from.decodeIfPresent(Int.self, forKey: .durationSec) ?? 0
            self.progress = try from.decodeIfPresent(Double.self, forKey: .progress) ?? 0
            self.resolution = try from.decodeIfPresent(String.self, forKey: .resolution) ?? ""
            self.hdrFormat = try from.decodeIfPresent(String.self, forKey: .hdrFormat) ?? ""
            self.container = try from.decodeIfPresent(String.self, forKey: .container) ?? ""
            self.videoCodec = try from.decodeIfPresent(String.self, forKey: .videoCodec) ?? ""
            self.audioCodec = try from.decodeIfPresent(String.self, forKey: .audioCodec) ?? ""
            self.fileSize = try from.decodeIfPresent(String.self, forKey: .fileSize) ?? ""
            self.bitrateMbps = try from.decodeIfPresent(Double.self, forKey: .bitrateMbps) ?? 0
            self.maxCll = try from.decodeIfPresent(Int.self, forKey: .maxCll) ?? 0
            self.maxFall = try from.decodeIfPresent(Int.self, forKey: .maxFall) ?? 0
            self.gamut = try from.decodeIfPresent(String.self, forKey: .gamut) ?? ""
            self.hasBlurayMenu = try from.decodeIfPresent(Bool.self, forKey: .hasBlurayMenu) ?? false
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.shortcutId = try from.decodeIfPresent(String.self, forKey: .shortcutId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.streamUrl = try from.decodeIfPresent(String.self, forKey: .streamUrl) ?? ""
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.isRealFile = try from.decodeIfPresent(Bool.self, forKey: .isRealFile) ?? false
            self.posterTheme = try from.decodeIfPresent(API.PosterTheme.self, forKey: .posterTheme) ?? API.PosterTheme()
            self.episodeLabel = try from.decodeIfPresent(String.self, forKey: .episodeLabel) ?? ""
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
            self.sizeBytes = try from.decodeIfPresent(Int.self, forKey: .sizeBytes) ?? 0
            self.library = try from.decodeIfPresent(String.self, forKey: .library) ?? ""
            self.libraryPath = try from.decodeIfPresent(String.self, forKey: .libraryPath) ?? ""
            self.dir = try from.decodeIfPresent(String.self, forKey: .dir) ?? ""
            self.showPath = try from.decodeIfPresent(String.self, forKey: .showPath) ?? ""
            self.showSeason = try from.decodeIfPresent(Bool.self, forKey: .showSeason) ?? false
            self.backdropUrl = try from.decodeIfPresent(String.self, forKey: .backdropUrl) ?? ""
            self.modTime = try from.decodeIfPresent(Int.self, forKey: .modTime) ?? 0
            self.watched = try from.decodeIfPresent(Bool.self, forKey: .watched) ?? false
            self.audioTracks = try from.decodeIfPresent([API.MediaTrack].self, forKey: .audioTracks) ?? []
            self.subtitleTracks = try from.decodeIfPresent([API.MediaTrack].self, forKey: .subtitleTracks) ?? []
            self.chapters = try from.decodeIfPresent([API.ChapterInfo].self, forKey: .chapters) ?? []
            self.sampleDialogue = try from.decodeIfPresent(API.SampleDialogue.self, forKey: .sampleDialogue) ?? API.SampleDialogue()
        }
    }

    /// danmaku.Comment
    struct Comment: Codable, Hashable, Sendable {
        var t: Double = 0
        var m: Int = 0
        var c: Int = 0
        var s: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.t = try from.decodeIfPresent(Double.self, forKey: .t) ?? 0
            self.m = try from.decodeIfPresent(Int.self, forKey: .m) ?? 0
            self.c = try from.decodeIfPresent(Int.self, forKey: .c) ?? 0
            self.s = try from.decodeIfPresent(String.self, forKey: .s) ?? ""
        }
    }

    /// service.DanmakuEpisodes
    struct DanmakuEpisodes: Codable, Hashable, Sendable {
        var list: [API.Episode] = []
        var current: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.list = try from.decodeIfPresent([API.Episode].self, forKey: .list) ?? []
            self.current = try from.decodeIfPresent(Int.self, forKey: .current) ?? 0
        }
    }

    /// service.DanmakuState
    struct DanmakuState: Codable, Hashable, Sendable {
        var path: String = ""
        var server: Bool = false
        var on: Bool = false
        var style: API.DanmakuStyle = API.DanmakuStyle()
        var phase: String = ""
        var error: String = ""
        var anime: String = ""
        var episode: String = ""
        var file: String = ""
        var count: Int = 0
        var offsetMs: Int = 0
        var query: String = ""
        var rev: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.server = try from.decodeIfPresent(Bool.self, forKey: .server) ?? false
            self.on = try from.decodeIfPresent(Bool.self, forKey: .on) ?? false
            self.style = try from.decodeIfPresent(API.DanmakuStyle.self, forKey: .style) ?? API.DanmakuStyle()
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.anime = try from.decodeIfPresent(String.self, forKey: .anime) ?? ""
            self.episode = try from.decodeIfPresent(String.self, forKey: .episode) ?? ""
            self.file = try from.decodeIfPresent(String.self, forKey: .file) ?? ""
            self.count = try from.decodeIfPresent(Int.self, forKey: .count) ?? 0
            self.offsetMs = try from.decodeIfPresent(Int.self, forKey: .offsetMs) ?? 0
            self.query = try from.decodeIfPresent(String.self, forKey: .query) ?? ""
            self.rev = try from.decodeIfPresent(Int.self, forKey: .rev) ?? 0
        }
    }

    /// danmaku.Episode
    struct Episode: Codable, Hashable, Sendable, Identifiable {
        var id: Int = 0
        var title: String = ""
        var number: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.number = try from.decodeIfPresent(String.self, forKey: .number) ?? ""
        }
    }

    /// danmaku.Anime
    struct Anime: Codable, Hashable, Sendable, Identifiable {
        var id: Int = 0
        var bangumi: String = ""
        var title: String = ""
        var type: String = ""
        var episodes: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.bangumi = try from.decodeIfPresent(String.self, forKey: .bangumi) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.episodes = try from.decodeIfPresent(Int.self, forKey: .episodes) ?? 0
        }
    }

    /// store.DanmakuStyle
    struct DanmakuStyle: Codable, Hashable, Sendable {
        var size: Int = 0
        var opacity: Int = 0
        var speed: Int = 0
        var area: Int = 0
        var hideScroll: Bool = false
        var hideTop: Bool = false
        var hideBottom: Bool = false
        var words: [String] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.size = try from.decodeIfPresent(Int.self, forKey: .size) ?? 0
            self.opacity = try from.decodeIfPresent(Int.self, forKey: .opacity) ?? 0
            self.speed = try from.decodeIfPresent(Int.self, forKey: .speed) ?? 0
            self.area = try from.decodeIfPresent(Int.self, forKey: .area) ?? 0
            self.hideScroll = try from.decodeIfPresent(Bool.self, forKey: .hideScroll) ?? false
            self.hideTop = try from.decodeIfPresent(Bool.self, forKey: .hideTop) ?? false
            self.hideBottom = try from.decodeIfPresent(Bool.self, forKey: .hideBottom) ?? false
            self.words = try from.decodeIfPresent([String].self, forKey: .words) ?? []
        }
    }

    /// service.DownloadFile
    struct DownloadFile: Codable, Hashable, Sendable {
        var name: String = ""
        var path: String = ""
        var localPath: String = ""
        var size: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.localPath = try from.decodeIfPresent(String.self, forKey: .localPath) ?? ""
            self.size = try from.decodeIfPresent(Int.self, forKey: .size) ?? 0
        }
    }

    /// service.DownloadRequest
    struct DownloadRequest: Codable, Hashable, Sendable {
        var serverId: String = ""
        var path: String = ""
        var streamUrl: String = ""
        var remoteId: String = ""
        var mediaId: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var kind: String = ""
        var episodeLabel: String = ""
        var posterUrl: String = ""
        var backdropUrl: String = ""
        var durationSec: Double = 0
        var sizeBytes: Int = 0
        var folder: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.streamUrl = try from.decodeIfPresent(String.self, forKey: .streamUrl) ?? ""
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.episodeLabel = try from.decodeIfPresent(String.self, forKey: .episodeLabel) ?? ""
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.backdropUrl = try from.decodeIfPresent(String.self, forKey: .backdropUrl) ?? ""
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.sizeBytes = try from.decodeIfPresent(Int.self, forKey: .sizeBytes) ?? 0
            self.folder = try from.decodeIfPresent(Bool.self, forKey: .folder) ?? false
        }
    }

    /// service.DownloadEstimate
    struct DownloadEstimate: Codable, Hashable, Sendable {
        var count: Int = 0
        var totalBytes: Int = 0
        var unknown: Int = 0
        var freeBytes: Int = 0
        var dir: String = ""
        var already: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.count = try from.decodeIfPresent(Int.self, forKey: .count) ?? 0
            self.totalBytes = try from.decodeIfPresent(Int.self, forKey: .totalBytes) ?? 0
            self.unknown = try from.decodeIfPresent(Int.self, forKey: .unknown) ?? 0
            self.freeBytes = try from.decodeIfPresent(Int.self, forKey: .freeBytes) ?? 0
            self.dir = try from.decodeIfPresent(String.self, forKey: .dir) ?? ""
            self.already = try from.decodeIfPresent(Int.self, forKey: .already) ?? 0
        }
    }

    /// service.DownloadsState
    struct DownloadsState: Codable, Hashable, Sendable {
        var items: [API.DownloadItem] = []
        var dir: String = ""
        var freeBytes: Int = 0
        var usedBytes: Int = 0
        var active: Int = 0
        var pausedForPlayback: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.items = try from.decodeIfPresent([API.DownloadItem].self, forKey: .items) ?? []
            self.dir = try from.decodeIfPresent(String.self, forKey: .dir) ?? ""
            self.freeBytes = try from.decodeIfPresent(Int.self, forKey: .freeBytes) ?? 0
            self.usedBytes = try from.decodeIfPresent(Int.self, forKey: .usedBytes) ?? 0
            self.active = try from.decodeIfPresent(Int.self, forKey: .active) ?? 0
            self.pausedForPlayback = try from.decodeIfPresent(Bool.self, forKey: .pausedForPlayback) ?? false
        }
    }

    /// service.ExtCatalog
    struct ExtCatalog: Codable, Hashable, Sendable {
        var state: String = ""
        var items: [API.ExtCatalogItem] = []
        var installed: [String: String] = [:]

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.state = try from.decodeIfPresent(String.self, forKey: .state) ?? ""
            self.items = try from.decodeIfPresent([API.ExtCatalogItem].self, forKey: .items) ?? []
            self.installed = try from.decodeIfPresent([String: String].self, forKey: .installed) ?? [:]
        }
    }

    /// store.ExtensionItem
    struct ExtensionItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var category: String = ""
        var version: String = ""
        var sizeBytes: Int = 0
        var size: String = ""
        var author: String = ""
        var installed: Bool = false
        var enabled: Bool = false
        var tag: String = ""
        var kind: String = ""
        var outdated: Bool = false
        var enhance: API.EnhanceFeatures? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.category = try from.decodeIfPresent(String.self, forKey: .category) ?? ""
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.sizeBytes = try from.decodeIfPresent(Int.self, forKey: .sizeBytes) ?? 0
            self.size = try from.decodeIfPresent(String.self, forKey: .size) ?? ""
            self.author = try from.decodeIfPresent(String.self, forKey: .author) ?? ""
            self.installed = try from.decodeIfPresent(Bool.self, forKey: .installed) ?? false
            self.enabled = try from.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
            self.tag = try from.decodeIfPresent(String.self, forKey: .tag) ?? ""
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.outdated = try from.decodeIfPresent(Bool.self, forKey: .outdated) ?? false
            self.enhance = try from.decodeIfPresent(API.EnhanceFeatures.self, forKey: .enhance)
        }
    }

    /// service.ExtensionProgress
    struct ExtensionProgress: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var phase: String = ""
        var bytes: Int = 0
        var total: Int = 0
        var error: String = ""
        var url: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.url = try from.decodeIfPresent(String.self, forKey: .url) ?? ""
        }
    }

    /// service.FolderCoverView
    struct FolderCoverView: Codable, Hashable, Sendable {
        var posterUrl: String = ""
        var film: API.MediaItem? = nil
        var series: Bool = false
        var show: API.FolderShow? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.film = try from.decodeIfPresent(API.MediaItem.self, forKey: .film)
            self.series = try from.decodeIfPresent(Bool.self, forKey: .series) ?? false
            self.show = try from.decodeIfPresent(API.FolderShow.self, forKey: .show)
        }
    }

    /// service.FolderEpisode
    struct FolderEpisode: Codable, Hashable, Sendable {
        var item: API.MediaItem = API.MediaItem()
        var season: Int = 0
        var episode: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.item = try from.decodeIfPresent(API.MediaItem.self, forKey: .item) ?? API.MediaItem()
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
        }
    }

    /// service.FrameCacheInfo
    struct FrameCacheInfo: Codable, Hashable, Sendable {
        var bytes: Int = 0
        var files: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            self.files = try from.decodeIfPresent(Int.self, forKey: .files) ?? 0
        }
    }

    /// service.NowPlaying
    struct NowPlaying: Codable, Hashable, Sendable {
        var running: Bool = false
        var title: String = ""
        var playing: Bool = false
        var timePos: Double = 0
        var duration: Double = 0
        var mediaId: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.running = try from.decodeIfPresent(Bool.self, forKey: .running) ?? false
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.playing = try from.decodeIfPresent(Bool.self, forKey: .playing) ?? false
            self.timePos = try from.decodeIfPresent(Double.self, forKey: .timePos) ?? 0
            self.duration = try from.decodeIfPresent(Double.self, forKey: .duration) ?? 0
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
        }
    }

    /// vfs.HostDiscFile
    struct HostDiscFile: Codable, Hashable, Sendable {
        var rel: String = ""
        var path: String = ""
        var size: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.rel = try from.decodeIfPresent(String.self, forKey: .rel) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.size = try from.decodeIfPresent(Int.self, forKey: .size) ?? 0
        }
    }

    /// mpv.PlayRequest
    struct PlayRequest: Codable, Hashable, Sendable {
        var path: String = ""
        var title: String = ""
        var serverId: String = ""
        var mediaId: String = ""
        var startSec: Double = 0
        var hasBlurayMenu: Bool = false
        var standalone: Bool = false
        var newWindow: Bool = false
        var reportItemId: String = ""
        var logoUrl: String = ""
        var displayPath: String = ""
        var blurayMenu: Bool = false
        var forceDirect: Bool = false
        var discPlaylist: String = ""
        var live: Bool = false
        var channelId: String = ""
        var userAgent: String = ""
        var referrer: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.startSec = try from.decodeIfPresent(Double.self, forKey: .startSec) ?? 0
            self.hasBlurayMenu = try from.decodeIfPresent(Bool.self, forKey: .hasBlurayMenu) ?? false
            self.standalone = try from.decodeIfPresent(Bool.self, forKey: .standalone) ?? false
            self.newWindow = try from.decodeIfPresent(Bool.self, forKey: .newWindow) ?? false
            self.reportItemId = try from.decodeIfPresent(String.self, forKey: .reportItemId) ?? ""
            self.logoUrl = try from.decodeIfPresent(String.self, forKey: .logoUrl) ?? ""
            self.displayPath = try from.decodeIfPresent(String.self, forKey: .displayPath) ?? ""
            self.blurayMenu = try from.decodeIfPresent(Bool.self, forKey: .blurayMenu) ?? false
            self.forceDirect = try from.decodeIfPresent(Bool.self, forKey: .forceDirect) ?? false
            self.discPlaylist = try from.decodeIfPresent(String.self, forKey: .discPlaylist) ?? ""
            self.live = try from.decodeIfPresent(Bool.self, forKey: .live) ?? false
            self.channelId = try from.decodeIfPresent(String.self, forKey: .channelId) ?? ""
            self.userAgent = try from.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
            self.referrer = try from.decodeIfPresent(String.self, forKey: .referrer) ?? ""
        }
    }

    /// iptv.ChannelView
    struct ChannelView: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var sourceId: String = ""
        var number: Int = 0
        var name: String = ""
        var tvgId: String = ""
        var tvgName: String = ""
        var logo: String = ""
        var group: String = ""
        var url: String = ""
        var userAgent: String = ""
        var referrer: String = ""
        var now: API.Programme? = nil
        var next: API.Programme? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.sourceId = try from.decodeIfPresent(String.self, forKey: .sourceId) ?? ""
            self.number = try from.decodeIfPresent(Int.self, forKey: .number) ?? 0
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.tvgId = try from.decodeIfPresent(String.self, forKey: .tvgId) ?? ""
            self.tvgName = try from.decodeIfPresent(String.self, forKey: .tvgName) ?? ""
            self.logo = try from.decodeIfPresent(String.self, forKey: .logo) ?? ""
            self.group = try from.decodeIfPresent(String.self, forKey: .group) ?? ""
            self.url = try from.decodeIfPresent(String.self, forKey: .url) ?? ""
            self.userAgent = try from.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
            self.referrer = try from.decodeIfPresent(String.self, forKey: .referrer) ?? ""
            self.now = try from.decodeIfPresent(API.Programme.self, forKey: .now)
            self.next = try from.decodeIfPresent(API.Programme.self, forKey: .next)
        }
    }

    /// service.IptvData
    struct IptvData: Codable, Hashable, Sendable {
        var sources: [API.Source] = []
        var channels: [API.ChannelView] = []
        var favorites: [String] = []
        var recent: [String] = []
        var busy: [String] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.sources = try from.decodeIfPresent([API.Source].self, forKey: .sources) ?? []
            self.channels = try from.decodeIfPresent([API.ChannelView].self, forKey: .channels) ?? []
            self.favorites = try from.decodeIfPresent([String].self, forKey: .favorites) ?? []
            self.recent = try from.decodeIfPresent([String].self, forKey: .recent) ?? []
            self.busy = try from.decodeIfPresent([String].self, forKey: .busy) ?? []
        }
    }

    /// iptv.Programme
    struct Programme: Codable, Hashable, Sendable {
        var title: String = ""
        var desc: String = ""
        var category: String = ""
        var start: Int = 0
        var stop: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.desc = try from.decodeIfPresent(String.self, forKey: .desc) ?? ""
            self.category = try from.decodeIfPresent(String.self, forKey: .category) ?? ""
            self.start = try from.decodeIfPresent(Int.self, forKey: .start) ?? 0
            self.stop = try from.decodeIfPresent(Int.self, forKey: .stop) ?? 0
        }
    }

    /// service.IptvLiveState
    struct IptvLiveState: Codable, Hashable, Sendable {
        var channelId: String = ""
        var state: String = ""
        var attempt: Int = 0
        var max: Int = 0
        var seq: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.channelId = try from.decodeIfPresent(String.self, forKey: .channelId) ?? ""
            self.state = try from.decodeIfPresent(String.self, forKey: .state) ?? ""
            self.attempt = try from.decodeIfPresent(Int.self, forKey: .attempt) ?? 0
            self.max = try from.decodeIfPresent(Int.self, forKey: .max) ?? 0
            self.seq = try from.decodeIfPresent(Int.self, forKey: .seq) ?? 0
        }
    }

    /// mpv.LiveSnapshot
    struct LiveSnapshot: Codable, Hashable, Sendable {
        var running: Bool = false
        var loading: Bool = false
        var title: String = ""
        var path: String = ""
        var mediaId: String = ""
        var serverId: String = ""
        var playing: Bool = false
        var timePos: Double = 0
        var duration: Double = 0
        var volume: Double = 0
        var leveling: String = ""
        var loopA: Double = 0
        var loopB: Double = 0
        var sleepAt: Int = 0
        var sleepEnd: Bool = false
        var muted: Bool = false
        var speed: Double = 0
        var audioId: Int = 0
        var subId: Int = 0
        var secondarySubId: Int = 0
        var audioDelayMs: Int = 0
        var subDelayMs: Int = 0
        var audioDevice: String = ""
        var audioPassthrough: Bool = false
        var audioDevices: [API.AudioDevice] = []
        var tracks: [API.TrackInfo] = []
        var chapters: [API.ChapterItem] = []
        var chapter: Int = 0
        var videoWidth: Int = 0
        var videoHeight: Int = 0
        var videoCodec: String = ""
        var fps: Double = 0
        var bitrateMbps: Double = 0
        var netSpeed: Double = 0
        var hdrFormat: String = ""
        var primaries: String = ""
        var transfer: String = ""
        var sigPeak: Double = 0
        var maxCll: Double = 0
        var maxFall: Double = 0
        var doviProfile: Int = 0
        var doviEl: String = ""
        var doviElDisabled: Bool = false
        var hwdecCurrent: String = ""
        var buffering: Bool = false
        var cacheEnd: Double = 0
        var seeking: Bool = false
        var eof: Bool = false
        var error: String = ""
        var hasBlurayMenu: Bool = false
        var discMenuMode: Bool = false
        var discMenuActive: Bool = false
        var discPlaylist: String = ""
        var discTitles: [API.DiscTitleItem] = []
        var discHandoff: Bool = false
        var discFromMenu: Bool = false
        var discNotice: String = ""
        var notice: API.PlayerNotice? = nil
        var analysisMode: String = ""
        var analysisOverlays: API.AnalysisOverlays = API.AnalysisOverlays()
        var splitCompare: Bool = false
        var aspectMode: String = ""
        var reverse: Bool = false
        var srcPeak: Double = 0
        var targetPeak: Double = 0
        var targetHdr: Bool = false
        var subStretchable: Bool = false
        var logoUrl: String = ""
        var audio: Bool = false
        var image: Bool = false
        var videoRotate: Int = 0
        var imageTurn: Int = 0
        var live: Bool = false
        var channelId: String = ""
        var audioLevel: Double? = nil
        var matchedFonts: [API.FontMatch] = []
        var startSec: Double = 0
        var updatedAt: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.running = try from.decodeIfPresent(Bool.self, forKey: .running) ?? false
            self.loading = try from.decodeIfPresent(Bool.self, forKey: .loading) ?? false
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.playing = try from.decodeIfPresent(Bool.self, forKey: .playing) ?? false
            self.timePos = try from.decodeIfPresent(Double.self, forKey: .timePos) ?? 0
            self.duration = try from.decodeIfPresent(Double.self, forKey: .duration) ?? 0
            self.volume = try from.decodeIfPresent(Double.self, forKey: .volume) ?? 0
            self.leveling = try from.decodeIfPresent(String.self, forKey: .leveling) ?? ""
            self.loopA = try from.decodeIfPresent(Double.self, forKey: .loopA) ?? 0
            self.loopB = try from.decodeIfPresent(Double.self, forKey: .loopB) ?? 0
            self.sleepAt = try from.decodeIfPresent(Int.self, forKey: .sleepAt) ?? 0
            self.sleepEnd = try from.decodeIfPresent(Bool.self, forKey: .sleepEnd) ?? false
            self.muted = try from.decodeIfPresent(Bool.self, forKey: .muted) ?? false
            self.speed = try from.decodeIfPresent(Double.self, forKey: .speed) ?? 0
            self.audioId = try from.decodeIfPresent(Int.self, forKey: .audioId) ?? 0
            self.subId = try from.decodeIfPresent(Int.self, forKey: .subId) ?? 0
            self.secondarySubId = try from.decodeIfPresent(Int.self, forKey: .secondarySubId) ?? 0
            self.audioDelayMs = try from.decodeIfPresent(Int.self, forKey: .audioDelayMs) ?? 0
            self.subDelayMs = try from.decodeIfPresent(Int.self, forKey: .subDelayMs) ?? 0
            self.audioDevice = try from.decodeIfPresent(String.self, forKey: .audioDevice) ?? ""
            self.audioPassthrough = try from.decodeIfPresent(Bool.self, forKey: .audioPassthrough) ?? false
            self.audioDevices = try from.decodeIfPresent([API.AudioDevice].self, forKey: .audioDevices) ?? []
            self.tracks = try from.decodeIfPresent([API.TrackInfo].self, forKey: .tracks) ?? []
            self.chapters = try from.decodeIfPresent([API.ChapterItem].self, forKey: .chapters) ?? []
            self.chapter = try from.decodeIfPresent(Int.self, forKey: .chapter) ?? 0
            self.videoWidth = try from.decodeIfPresent(Int.self, forKey: .videoWidth) ?? 0
            self.videoHeight = try from.decodeIfPresent(Int.self, forKey: .videoHeight) ?? 0
            self.videoCodec = try from.decodeIfPresent(String.self, forKey: .videoCodec) ?? ""
            self.fps = try from.decodeIfPresent(Double.self, forKey: .fps) ?? 0
            self.bitrateMbps = try from.decodeIfPresent(Double.self, forKey: .bitrateMbps) ?? 0
            self.netSpeed = try from.decodeIfPresent(Double.self, forKey: .netSpeed) ?? 0
            self.hdrFormat = try from.decodeIfPresent(String.self, forKey: .hdrFormat) ?? ""
            self.primaries = try from.decodeIfPresent(String.self, forKey: .primaries) ?? ""
            self.transfer = try from.decodeIfPresent(String.self, forKey: .transfer) ?? ""
            self.sigPeak = try from.decodeIfPresent(Double.self, forKey: .sigPeak) ?? 0
            self.maxCll = try from.decodeIfPresent(Double.self, forKey: .maxCll) ?? 0
            self.maxFall = try from.decodeIfPresent(Double.self, forKey: .maxFall) ?? 0
            self.doviProfile = try from.decodeIfPresent(Int.self, forKey: .doviProfile) ?? 0
            self.doviEl = try from.decodeIfPresent(String.self, forKey: .doviEl) ?? ""
            self.doviElDisabled = try from.decodeIfPresent(Bool.self, forKey: .doviElDisabled) ?? false
            self.hwdecCurrent = try from.decodeIfPresent(String.self, forKey: .hwdecCurrent) ?? ""
            self.buffering = try from.decodeIfPresent(Bool.self, forKey: .buffering) ?? false
            self.cacheEnd = try from.decodeIfPresent(Double.self, forKey: .cacheEnd) ?? 0
            self.seeking = try from.decodeIfPresent(Bool.self, forKey: .seeking) ?? false
            self.eof = try from.decodeIfPresent(Bool.self, forKey: .eof) ?? false
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.hasBlurayMenu = try from.decodeIfPresent(Bool.self, forKey: .hasBlurayMenu) ?? false
            self.discMenuMode = try from.decodeIfPresent(Bool.self, forKey: .discMenuMode) ?? false
            self.discMenuActive = try from.decodeIfPresent(Bool.self, forKey: .discMenuActive) ?? false
            self.discPlaylist = try from.decodeIfPresent(String.self, forKey: .discPlaylist) ?? ""
            self.discTitles = try from.decodeIfPresent([API.DiscTitleItem].self, forKey: .discTitles) ?? []
            self.discHandoff = try from.decodeIfPresent(Bool.self, forKey: .discHandoff) ?? false
            self.discFromMenu = try from.decodeIfPresent(Bool.self, forKey: .discFromMenu) ?? false
            self.discNotice = try from.decodeIfPresent(String.self, forKey: .discNotice) ?? ""
            self.notice = try from.decodeIfPresent(API.PlayerNotice.self, forKey: .notice)
            self.analysisMode = try from.decodeIfPresent(String.self, forKey: .analysisMode) ?? ""
            self.analysisOverlays = try from.decodeIfPresent(API.AnalysisOverlays.self, forKey: .analysisOverlays) ?? API.AnalysisOverlays()
            self.splitCompare = try from.decodeIfPresent(Bool.self, forKey: .splitCompare) ?? false
            self.aspectMode = try from.decodeIfPresent(String.self, forKey: .aspectMode) ?? ""
            self.reverse = try from.decodeIfPresent(Bool.self, forKey: .reverse) ?? false
            self.srcPeak = try from.decodeIfPresent(Double.self, forKey: .srcPeak) ?? 0
            self.targetPeak = try from.decodeIfPresent(Double.self, forKey: .targetPeak) ?? 0
            self.targetHdr = try from.decodeIfPresent(Bool.self, forKey: .targetHdr) ?? false
            self.subStretchable = try from.decodeIfPresent(Bool.self, forKey: .subStretchable) ?? false
            self.logoUrl = try from.decodeIfPresent(String.self, forKey: .logoUrl) ?? ""
            self.audio = try from.decodeIfPresent(Bool.self, forKey: .audio) ?? false
            self.image = try from.decodeIfPresent(Bool.self, forKey: .image) ?? false
            self.videoRotate = try from.decodeIfPresent(Int.self, forKey: .videoRotate) ?? 0
            self.imageTurn = try from.decodeIfPresent(Int.self, forKey: .imageTurn) ?? 0
            self.live = try from.decodeIfPresent(Bool.self, forKey: .live) ?? false
            self.channelId = try from.decodeIfPresent(String.self, forKey: .channelId) ?? ""
            self.audioLevel = try from.decodeIfPresent(Double.self, forKey: .audioLevel)
            self.matchedFonts = try from.decodeIfPresent([API.FontMatch].self, forKey: .matchedFonts) ?? []
            self.startSec = try from.decodeIfPresent(Double.self, forKey: .startSec) ?? 0
            self.updatedAt = try from.decodeIfPresent(Int.self, forKey: .updatedAt) ?? 0
        }
    }

    /// iptv.Channel
    struct Channel: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var sourceId: String = ""
        var number: Int = 0
        var name: String = ""
        var tvgId: String = ""
        var tvgName: String = ""
        var logo: String = ""
        var group: String = ""
        var url: String = ""
        var userAgent: String = ""
        var referrer: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.sourceId = try from.decodeIfPresent(String.self, forKey: .sourceId) ?? ""
            self.number = try from.decodeIfPresent(Int.self, forKey: .number) ?? 0
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.tvgId = try from.decodeIfPresent(String.self, forKey: .tvgId) ?? ""
            self.tvgName = try from.decodeIfPresent(String.self, forKey: .tvgName) ?? ""
            self.logo = try from.decodeIfPresent(String.self, forKey: .logo) ?? ""
            self.group = try from.decodeIfPresent(String.self, forKey: .group) ?? ""
            self.url = try from.decodeIfPresent(String.self, forKey: .url) ?? ""
            self.userAgent = try from.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
            self.referrer = try from.decodeIfPresent(String.self, forKey: .referrer) ?? ""
        }
    }

    /// iptv.Source
    struct Source: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var url: String = ""
        var epgUrl: String = ""
        var userAgent: String = ""
        var refreshHours: Int = 0
        var updatedAt: Int = 0
        var epgUpdatedAt: Int = 0
        var channelCount: Int = 0
        var groupCount: Int = 0
        var epgChannels: Int = 0
        var lastError: String = ""
        var epgError: String = ""
        var playlistEpg: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.url = try from.decodeIfPresent(String.self, forKey: .url) ?? ""
            self.epgUrl = try from.decodeIfPresent(String.self, forKey: .epgUrl) ?? ""
            self.userAgent = try from.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
            self.refreshHours = try from.decodeIfPresent(Int.self, forKey: .refreshHours) ?? 0
            self.updatedAt = try from.decodeIfPresent(Int.self, forKey: .updatedAt) ?? 0
            self.epgUpdatedAt = try from.decodeIfPresent(Int.self, forKey: .epgUpdatedAt) ?? 0
            self.channelCount = try from.decodeIfPresent(Int.self, forKey: .channelCount) ?? 0
            self.groupCount = try from.decodeIfPresent(Int.self, forKey: .groupCount) ?? 0
            self.epgChannels = try from.decodeIfPresent(Int.self, forKey: .epgChannels) ?? 0
            self.lastError = try from.decodeIfPresent(String.self, forKey: .lastError) ?? ""
            self.epgError = try from.decodeIfPresent(String.self, forKey: .epgError) ?? ""
            self.playlistEpg = try from.decodeIfPresent(String.self, forKey: .playlistEpg) ?? ""
        }
    }

    /// vfs.Listing
    struct Listing: Codable, Hashable, Sendable {
        var serverId: String = ""
        var path: String = ""
        var title: String = ""
        var crumbs: [API.Crumb] = []
        var entries: [API.Entry] = []
        var images: [API.Entry] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.crumbs = try from.decodeIfPresent([API.Crumb].self, forKey: .crumbs) ?? []
            self.entries = try from.decodeIfPresent([API.Entry].self, forKey: .entries) ?? []
            self.images = try from.decodeIfPresent([API.Entry].self, forKey: .images) ?? []
        }
    }

    /// vfs.MSContinue
    struct MSContinue: Codable, Hashable, Sendable {
        var resume: [API.MSItem] = []
        var nextUp: [API.MSItem] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.resume = try from.decodeIfPresent([API.MSItem].self, forKey: .resume) ?? []
            self.nextUp = try from.decodeIfPresent([API.MSItem].self, forKey: .nextUp) ?? []
        }
    }

    /// vfs.MSCounts
    struct MSCounts: Codable, Hashable, Sendable {
        var movies: Int = 0
        var series: Int = 0
        var episodes: Int = 0
        var albums: Int = 0
        var songs: Int = 0
        var boxsets: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.movies = try from.decodeIfPresent(Int.self, forKey: .movies) ?? 0
            self.series = try from.decodeIfPresent(Int.self, forKey: .series) ?? 0
            self.episodes = try from.decodeIfPresent(Int.self, forKey: .episodes) ?? 0
            self.albums = try from.decodeIfPresent(Int.self, forKey: .albums) ?? 0
            self.songs = try from.decodeIfPresent(Int.self, forKey: .songs) ?? 0
            self.boxsets = try from.decodeIfPresent(Int.self, forKey: .boxsets) ?? 0
        }
    }

    /// vfs.MSItem
    struct MSItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var serverId: String = ""
        var type: String = ""
        var collectionType: String = ""
        var name: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var overview: String = ""
        var genres: [String] = []
        var posterUrl: String = ""
        var backdropUrl: String = ""
        var thumbUrl: String = ""
        var logoUrl: String = ""
        var rating: Double = 0
        var officialRating: String = ""
        var runtimeSec: Int = 0
        var positionSec: Int = 0
        var played: Bool = false
        var favorite: Bool = false
        var unplayedCount: Int = 0
        var childCount: Int = 0
        var seriesId: String = ""
        var seriesName: String = ""
        var seasonId: String = ""
        var seasonName: String = ""
        var index: Int = 0
        var parentIndex: Int = 0
        var episodeLabel: String = ""
        var premiereDate: String = ""
        var dateCreated: Int = 0
        var status: String = ""
        var itemCount: Int = 0
        var episodeCount: Int = 0
        var media: API.MediaItem? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.collectionType = try from.decodeIfPresent(String.self, forKey: .collectionType) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.overview = try from.decodeIfPresent(String.self, forKey: .overview) ?? ""
            self.genres = try from.decodeIfPresent([String].self, forKey: .genres) ?? []
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.backdropUrl = try from.decodeIfPresent(String.self, forKey: .backdropUrl) ?? ""
            self.thumbUrl = try from.decodeIfPresent(String.self, forKey: .thumbUrl) ?? ""
            self.logoUrl = try from.decodeIfPresent(String.self, forKey: .logoUrl) ?? ""
            self.rating = try from.decodeIfPresent(Double.self, forKey: .rating) ?? 0
            self.officialRating = try from.decodeIfPresent(String.self, forKey: .officialRating) ?? ""
            self.runtimeSec = try from.decodeIfPresent(Int.self, forKey: .runtimeSec) ?? 0
            self.positionSec = try from.decodeIfPresent(Int.self, forKey: .positionSec) ?? 0
            self.played = try from.decodeIfPresent(Bool.self, forKey: .played) ?? false
            self.favorite = try from.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
            self.unplayedCount = try from.decodeIfPresent(Int.self, forKey: .unplayedCount) ?? 0
            self.childCount = try from.decodeIfPresent(Int.self, forKey: .childCount) ?? 0
            self.seriesId = try from.decodeIfPresent(String.self, forKey: .seriesId) ?? ""
            self.seriesName = try from.decodeIfPresent(String.self, forKey: .seriesName) ?? ""
            self.seasonId = try from.decodeIfPresent(String.self, forKey: .seasonId) ?? ""
            self.seasonName = try from.decodeIfPresent(String.self, forKey: .seasonName) ?? ""
            self.index = try from.decodeIfPresent(Int.self, forKey: .index) ?? 0
            self.parentIndex = try from.decodeIfPresent(Int.self, forKey: .parentIndex) ?? 0
            self.episodeLabel = try from.decodeIfPresent(String.self, forKey: .episodeLabel) ?? ""
            self.premiereDate = try from.decodeIfPresent(String.self, forKey: .premiereDate) ?? ""
            self.dateCreated = try from.decodeIfPresent(Int.self, forKey: .dateCreated) ?? 0
            self.status = try from.decodeIfPresent(String.self, forKey: .status) ?? ""
            self.itemCount = try from.decodeIfPresent(Int.self, forKey: .itemCount) ?? 0
            self.episodeCount = try from.decodeIfPresent(Int.self, forKey: .episodeCount) ?? 0
            self.media = try from.decodeIfPresent(API.MediaItem.self, forKey: .media)
        }
    }

    /// vfs.MSHome
    struct MSHome: Codable, Hashable, Sendable {
        var serverId: String = ""
        var serverName: String = ""
        var product: String = ""
        var user: API.MSUser = API.MSUser()
        var views: [API.MSItem] = []
        var resume: [API.MSItem] = []
        var nextUp: [API.MSItem] = []
        var latest: [API.MSShelf] = []
        var featured: [API.MSItem] = []
        var favorites: [API.MSItem] = []
        var pending: [String] = []
        var needCounts: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.serverName = try from.decodeIfPresent(String.self, forKey: .serverName) ?? ""
            self.product = try from.decodeIfPresent(String.self, forKey: .product) ?? ""
            self.user = try from.decodeIfPresent(API.MSUser.self, forKey: .user) ?? API.MSUser()
            self.views = try from.decodeIfPresent([API.MSItem].self, forKey: .views) ?? []
            self.resume = try from.decodeIfPresent([API.MSItem].self, forKey: .resume) ?? []
            self.nextUp = try from.decodeIfPresent([API.MSItem].self, forKey: .nextUp) ?? []
            self.latest = try from.decodeIfPresent([API.MSShelf].self, forKey: .latest) ?? []
            self.featured = try from.decodeIfPresent([API.MSItem].self, forKey: .featured) ?? []
            self.favorites = try from.decodeIfPresent([API.MSItem].self, forKey: .favorites) ?? []
            self.pending = try from.decodeIfPresent([String].self, forKey: .pending) ?? []
            self.needCounts = try from.decodeIfPresent(Bool.self, forKey: .needCounts) ?? false
        }
    }

    /// vfs.MSQuery
    struct MSQuery: Codable, Hashable, Sendable {
        var parentId: String = ""
        var types: [String] = []
        var sortBy: String = ""
        var sortOrder: String = ""
        var filters: [String] = []
        var genres: [String] = []
        var personIds: [String] = []
        var studioIds: [String] = []
        var tags: [String] = []
        var years: [Int] = []
        var search: String = ""
        var start: Int = 0
        var limit: Int = 0
        var recursive: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.parentId = try from.decodeIfPresent(String.self, forKey: .parentId) ?? ""
            self.types = try from.decodeIfPresent([String].self, forKey: .types) ?? []
            self.sortBy = try from.decodeIfPresent(String.self, forKey: .sortBy) ?? ""
            self.sortOrder = try from.decodeIfPresent(String.self, forKey: .sortOrder) ?? ""
            self.filters = try from.decodeIfPresent([String].self, forKey: .filters) ?? []
            self.genres = try from.decodeIfPresent([String].self, forKey: .genres) ?? []
            self.personIds = try from.decodeIfPresent([String].self, forKey: .personIds) ?? []
            self.studioIds = try from.decodeIfPresent([String].self, forKey: .studioIds) ?? []
            self.tags = try from.decodeIfPresent([String].self, forKey: .tags) ?? []
            self.years = try from.decodeIfPresent([Int].self, forKey: .years) ?? []
            self.search = try from.decodeIfPresent(String.self, forKey: .search) ?? ""
            self.start = try from.decodeIfPresent(Int.self, forKey: .start) ?? 0
            self.limit = try from.decodeIfPresent(Int.self, forKey: .limit) ?? 0
            self.recursive = try from.decodeIfPresent(Bool.self, forKey: .recursive) ?? false
        }
    }

    /// vfs.MSPage
    struct MSPage: Codable, Hashable, Sendable {
        var items: [API.MSItem] = []
        var total: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.items = try from.decodeIfPresent([API.MSItem].self, forKey: .items) ?? []
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
        }
    }

    /// vfs.MSPerson
    struct MSPerson: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var overview: String = ""
        var born: String = ""
        var died: String = ""
        var birthplace: String = ""
        var imageUrl: String = ""
        var links: [API.MSLink] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.overview = try from.decodeIfPresent(String.self, forKey: .overview) ?? ""
            self.born = try from.decodeIfPresent(String.self, forKey: .born) ?? ""
            self.died = try from.decodeIfPresent(String.self, forKey: .died) ?? ""
            self.birthplace = try from.decodeIfPresent(String.self, forKey: .birthplace) ?? ""
            self.imageUrl = try from.decodeIfPresent(String.self, forKey: .imageUrl) ?? ""
            self.links = try from.decodeIfPresent([API.MSLink].self, forKey: .links) ?? []
        }
    }

    /// vfs.MSUser
    struct MSUser: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var avatarUrl: String = ""
        var isAdmin: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.avatarUrl = try from.decodeIfPresent(String.self, forKey: .avatarUrl) ?? ""
            self.isAdmin = try from.decodeIfPresent(Bool.self, forKey: .isAdmin) ?? false
        }
    }

    /// vfs.MSViewCount
    struct MSViewCount: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var type: String = ""
        var items: Int = 0
        var episodes: Int = 0
        var ok: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.items = try from.decodeIfPresent(Int.self, forKey: .items) ?? 0
            self.episodes = try from.decodeIfPresent(Int.self, forKey: .episodes) ?? 0
            self.ok = try from.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        }
    }

    /// vfs.VideoFacts
    struct VideoFacts: Codable, Hashable, Sendable {
        var known: Bool = false
        var dv: Bool = false
        var dvProfile: Int = 0
        var transfer: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.known = try from.decodeIfPresent(Bool.self, forKey: .known) ?? false
            self.dv = try from.decodeIfPresent(Bool.self, forKey: .dv) ?? false
            self.dvProfile = try from.decodeIfPresent(Int.self, forKey: .dvProfile) ?? 0
            self.transfer = try from.decodeIfPresent(String.self, forKey: .transfer) ?? ""
        }
    }

    /// vfs.ItemDetail
    struct ItemDetail: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var type: String = ""
        var name: String = ""
        var originalTitle: String = ""
        var overview: String = ""
        var tagline: String = ""
        var genres: [String] = []
        var genreLinks: [API.MSLink] = []
        var studios: [String] = []
        var studioLinks: [API.MSLink] = []
        var tags: [String] = []
        var externalLinks: [API.MSLink] = []
        var year: Int = 0
        var premiereDate: String = ""
        var endDate: String = ""
        var dateAdded: String = ""
        var status: String = ""
        var runtimeSec: Int = 0
        var rating: Double = 0
        var criticRating: Double = 0
        var officialRating: String = ""
        var posterUrl: String = ""
        var backdropUrl: String = ""
        var logoUrl: String = ""
        var backdrops: [String] = []
        var tmdbId: Int = 0
        var people: [API.ItemPerson] = []
        var seriesName: String = ""
        var episodeLabel: String = ""
        var seasonCount: Int = 0
        var episodeCount: Int = 0
        var played: Bool = false
        var positionSec: Int = 0
        var sources: [API.MSSource] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.overview = try from.decodeIfPresent(String.self, forKey: .overview) ?? ""
            self.tagline = try from.decodeIfPresent(String.self, forKey: .tagline) ?? ""
            self.genres = try from.decodeIfPresent([String].self, forKey: .genres) ?? []
            self.genreLinks = try from.decodeIfPresent([API.MSLink].self, forKey: .genreLinks) ?? []
            self.studios = try from.decodeIfPresent([String].self, forKey: .studios) ?? []
            self.studioLinks = try from.decodeIfPresent([API.MSLink].self, forKey: .studioLinks) ?? []
            self.tags = try from.decodeIfPresent([String].self, forKey: .tags) ?? []
            self.externalLinks = try from.decodeIfPresent([API.MSLink].self, forKey: .externalLinks) ?? []
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.premiereDate = try from.decodeIfPresent(String.self, forKey: .premiereDate) ?? ""
            self.endDate = try from.decodeIfPresent(String.self, forKey: .endDate) ?? ""
            self.dateAdded = try from.decodeIfPresent(String.self, forKey: .dateAdded) ?? ""
            self.status = try from.decodeIfPresent(String.self, forKey: .status) ?? ""
            self.runtimeSec = try from.decodeIfPresent(Int.self, forKey: .runtimeSec) ?? 0
            self.rating = try from.decodeIfPresent(Double.self, forKey: .rating) ?? 0
            self.criticRating = try from.decodeIfPresent(Double.self, forKey: .criticRating) ?? 0
            self.officialRating = try from.decodeIfPresent(String.self, forKey: .officialRating) ?? ""
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.backdropUrl = try from.decodeIfPresent(String.self, forKey: .backdropUrl) ?? ""
            self.logoUrl = try from.decodeIfPresent(String.self, forKey: .logoUrl) ?? ""
            self.backdrops = try from.decodeIfPresent([String].self, forKey: .backdrops) ?? []
            self.tmdbId = try from.decodeIfPresent(Int.self, forKey: .tmdbId) ?? 0
            self.people = try from.decodeIfPresent([API.ItemPerson].self, forKey: .people) ?? []
            self.seriesName = try from.decodeIfPresent(String.self, forKey: .seriesName) ?? ""
            self.episodeLabel = try from.decodeIfPresent(String.self, forKey: .episodeLabel) ?? ""
            self.seasonCount = try from.decodeIfPresent(Int.self, forKey: .seasonCount) ?? 0
            self.episodeCount = try from.decodeIfPresent(Int.self, forKey: .episodeCount) ?? 0
            self.played = try from.decodeIfPresent(Bool.self, forKey: .played) ?? false
            self.positionSec = try from.decodeIfPresent(Int.self, forKey: .positionSec) ?? 0
            self.sources = try from.decodeIfPresent([API.MSSource].self, forKey: .sources) ?? []
        }
    }

    /// service.MetaView
    struct MetaView: Codable, Hashable, Sendable, Identifiable {
        var key: String = ""
        var source: String = ""
        var id: Int = 0
        var kind: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var overview: String = ""
        var tagline: String = ""
        var genres: [String] = []
        var rating: Double = 0
        var runtimeMin: Int = 0
        var posterUrl: String = ""
        var backdropUrl: String = ""
        var logoUrl: String = ""
        var cast: [API.MetaPerson] = []
        var season: Int = 0
        var episode: Int = 0
        var episodeTitle: String = ""
        var episodeOverview: String = ""
        var stillUrl: String = ""
        var locked: Bool = false
        var studios: [String] = []
        var directors: [String] = []
        var officialRating: String = ""
        var local: Bool = false
        var custom: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.overview = try from.decodeIfPresent(String.self, forKey: .overview) ?? ""
            self.tagline = try from.decodeIfPresent(String.self, forKey: .tagline) ?? ""
            self.genres = try from.decodeIfPresent([String].self, forKey: .genres) ?? []
            self.rating = try from.decodeIfPresent(Double.self, forKey: .rating) ?? 0
            self.runtimeMin = try from.decodeIfPresent(Int.self, forKey: .runtimeMin) ?? 0
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.backdropUrl = try from.decodeIfPresent(String.self, forKey: .backdropUrl) ?? ""
            self.logoUrl = try from.decodeIfPresent(String.self, forKey: .logoUrl) ?? ""
            self.cast = try from.decodeIfPresent([API.MetaPerson].self, forKey: .cast) ?? []
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
            self.episodeTitle = try from.decodeIfPresent(String.self, forKey: .episodeTitle) ?? ""
            self.episodeOverview = try from.decodeIfPresent(String.self, forKey: .episodeOverview) ?? ""
            self.stillUrl = try from.decodeIfPresent(String.self, forKey: .stillUrl) ?? ""
            self.locked = try from.decodeIfPresent(Bool.self, forKey: .locked) ?? false
            self.studios = try from.decodeIfPresent([String].self, forKey: .studios) ?? []
            self.directors = try from.decodeIfPresent([String].self, forKey: .directors) ?? []
            self.officialRating = try from.decodeIfPresent(String.self, forKey: .officialRating) ?? ""
            self.local = try from.decodeIfPresent(Bool.self, forKey: .local) ?? false
            self.custom = try from.decodeIfPresent(Bool.self, forKey: .custom) ?? false
        }
    }

    /// scrape.Guess
    struct Guess: Codable, Hashable, Sendable {
        var title: String = ""
        var altTitle: String = ""
        var year: Int = 0
        var season: Int = 0
        var episode: Int = 0
        var kind: String = ""
        var kindSure: Bool = false
        var confidence: Int = 0
        var junk: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.altTitle = try from.decodeIfPresent(String.self, forKey: .altTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.kindSure = try from.decodeIfPresent(Bool.self, forKey: .kindSure) ?? false
            self.confidence = try from.decodeIfPresent(Int.self, forKey: .confidence) ?? 0
            self.junk = try from.decodeIfPresent(Bool.self, forKey: .junk) ?? false
        }
    }

    /// service.MetaReq
    struct MetaReq: Codable, Hashable, Sendable {
        var key: String = ""
        var name: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
        }
    }

    /// scrape.ProviderInfo
    struct ProviderInfo: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var desc: String = ""
        var needsKey: Bool = false
        var ready: Bool = false
        var builtinKey: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.desc = try from.decodeIfPresent(String.self, forKey: .desc) ?? ""
            self.needsKey = try from.decodeIfPresent(Bool.self, forKey: .needsKey) ?? false
            self.ready = try from.decodeIfPresent(Bool.self, forKey: .ready) ?? false
            self.builtinKey = try from.decodeIfPresent(Bool.self, forKey: .builtinKey) ?? false
        }
    }

    /// scrape.Custom
    struct Custom: Codable, Hashable, Sendable {
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var kind: String = ""
        var season: Int = 0
        var episode: Int = 0
        var overview: String = ""
        var poster: String = ""
        var backdrop: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
            self.overview = try from.decodeIfPresent(String.self, forKey: .overview) ?? ""
            self.poster = try from.decodeIfPresent(String.self, forKey: .poster) ?? ""
            self.backdrop = try from.decodeIfPresent(String.self, forKey: .backdrop) ?? ""
        }
    }

    /// service.ScrapeFolderResult
    struct ScrapeFolderResult: Codable, Hashable, Sendable {
        var videos: Int = 0
        var queued: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.videos = try from.decodeIfPresent(Int.self, forKey: .videos) ?? 0
            self.queued = try from.decodeIfPresent(Int.self, forKey: .queued) ?? 0
        }
    }

    /// scrape.Status
    struct Status: Codable, Hashable, Sendable {
        var running: Bool = false
        var total: Int = 0
        var done: Int = 0
        var matched: Int = 0
        var unmatched: Int = 0
        var failed: Int = 0
        var current: String = ""
        var lastError: String = ""
        var retryable: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.running = try from.decodeIfPresent(Bool.self, forKey: .running) ?? false
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
            self.done = try from.decodeIfPresent(Int.self, forKey: .done) ?? 0
            self.matched = try from.decodeIfPresent(Int.self, forKey: .matched) ?? 0
            self.unmatched = try from.decodeIfPresent(Int.self, forKey: .unmatched) ?? 0
            self.failed = try from.decodeIfPresent(Int.self, forKey: .failed) ?? 0
            self.current = try from.decodeIfPresent(String.self, forKey: .current) ?? ""
            self.lastError = try from.decodeIfPresent(String.self, forKey: .lastError) ?? ""
            self.retryable = try from.decodeIfPresent(Int.self, forKey: .retryable) ?? 0
        }
    }

    /// scrape.Candidate
    struct Candidate: Codable, Hashable, Sendable, Identifiable {
        var source: String = ""
        var id: Int = 0
        var kind: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var overview: String = ""
        var posterUrl: String = ""
        var score: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.overview = try from.decodeIfPresent(String.self, forKey: .overview) ?? ""
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.score = try from.decodeIfPresent(Double.self, forKey: .score) ?? 0
        }
    }

    /// service.MetaMirrors
    struct MetaMirrors: Codable, Hashable, Sendable {
        var tmdbApi: String = ""
        var tmdbImage: String = ""
        var bangumiApi: String = ""
        var bangumiImage: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.tmdbApi = try from.decodeIfPresent(String.self, forKey: .tmdbApi) ?? ""
            self.tmdbImage = try from.decodeIfPresent(String.self, forKey: .tmdbImage) ?? ""
            self.bangumiApi = try from.decodeIfPresent(String.self, forKey: .bangumiApi) ?? ""
            self.bangumiImage = try from.decodeIfPresent(String.self, forKey: .bangumiImage) ?? ""
        }
    }

    /// service.MetaSuggestion
    struct MetaSuggestion: Codable, Hashable, Sendable {
        var guess: API.Guess = API.Guess()
        var candidates: [API.Candidate] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.guess = try from.decodeIfPresent(API.Guess.self, forKey: .guess) ?? API.Guess()
            self.candidates = try from.decodeIfPresent([API.Candidate].self, forKey: .candidates) ?? []
        }
    }

    /// service.OnlineSubSaved
    struct OnlineSubSaved: Codable, Hashable, Sendable {
        var place: String = ""
        var name: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.place = try from.decodeIfPresent(String.self, forKey: .place) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
        }
    }

    /// service.OnlineSubFilm
    struct OnlineSubFilm: Codable, Hashable, Sendable {
        var serverId: String = ""
        var path: String = ""
        var itemId: String = ""
        var file: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var season: Int = 0
        var episode: Int = 0
        var durationSec: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.itemId = try from.decodeIfPresent(String.self, forKey: .itemId) ?? ""
            self.file = try from.decodeIfPresent(String.self, forKey: .file) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
        }
    }

    /// service.OnlineSubFound
    struct OnlineSubFound: Codable, Hashable, Sendable {
        var source: String = ""
        var needKey: Bool = false
        var query: String = ""
        var list: [API.SubfindResult] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
            self.needKey = try from.decodeIfPresent(Bool.self, forKey: .needKey) ?? false
            self.query = try from.decodeIfPresent(String.self, forKey: .query) ?? ""
            self.list = try from.decodeIfPresent([API.SubfindResult].self, forKey: .list) ?? []
        }
    }

    /// service.OnlineSubSource
    struct OnlineSubSource: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var ready: Bool = false
        var on: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.ready = try from.decodeIfPresent(Bool.self, forKey: .ready) ?? false
            self.on = try from.decodeIfPresent(Bool.self, forKey: .on) ?? false
        }
    }

    /// service.OnlineSubState
    struct OnlineSubState: Codable, Hashable, Sendable {
        var beside: [String] = []
        var name: String = ""
        var temp: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.beside = try from.decodeIfPresent([String].self, forKey: .beside) ?? []
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.temp = try from.decodeIfPresent(Bool.self, forKey: .temp) ?? false
        }
    }

    /// store.MountServer
    struct MountServer: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var remark: String = ""
        var `protocol`: String = ""
        var scheme: String = ""
        var host: String = ""
        var port: Int = 0
        var path: String = ""
        var address: String = ""
        var username: String = ""
        var password: String = ""
        var privateKey: String = ""
        var keyPassphrase: String = ""
        var hostKey: String = ""
        var uid: Int = 0
        var gid: Int = 0
        var mountPort: Int = 0
        var skipTlsVerify: Bool = false
        var userAgent: String = ""
        var pinned: Bool = false
        var status: String = ""
        var itemCount: Int = 0
        var latencyMs: Int = 0
        var lastError: String = ""
        var identityLabel: String = ""
        var libraryPaths: [String] = []
        var reqRate: Double = 0
        var reqParallel: Int = 0
        var rescan: String = ""
        var needsLogin: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.remark = try from.decodeIfPresent(String.self, forKey: .remark) ?? ""
            self.`protocol` = try from.decodeIfPresent(String.self, forKey: .`protocol`) ?? ""
            self.scheme = try from.decodeIfPresent(String.self, forKey: .scheme) ?? ""
            self.host = try from.decodeIfPresent(String.self, forKey: .host) ?? ""
            self.port = try from.decodeIfPresent(Int.self, forKey: .port) ?? 0
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.address = try from.decodeIfPresent(String.self, forKey: .address) ?? ""
            self.username = try from.decodeIfPresent(String.self, forKey: .username) ?? ""
            self.password = try from.decodeIfPresent(String.self, forKey: .password) ?? ""
            self.privateKey = try from.decodeIfPresent(String.self, forKey: .privateKey) ?? ""
            self.keyPassphrase = try from.decodeIfPresent(String.self, forKey: .keyPassphrase) ?? ""
            self.hostKey = try from.decodeIfPresent(String.self, forKey: .hostKey) ?? ""
            self.uid = try from.decodeIfPresent(Int.self, forKey: .uid) ?? 0
            self.gid = try from.decodeIfPresent(Int.self, forKey: .gid) ?? 0
            self.mountPort = try from.decodeIfPresent(Int.self, forKey: .mountPort) ?? 0
            self.skipTlsVerify = try from.decodeIfPresent(Bool.self, forKey: .skipTlsVerify) ?? false
            self.userAgent = try from.decodeIfPresent(String.self, forKey: .userAgent) ?? ""
            self.pinned = try from.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
            self.status = try from.decodeIfPresent(String.self, forKey: .status) ?? ""
            self.itemCount = try from.decodeIfPresent(Int.self, forKey: .itemCount) ?? 0
            self.latencyMs = try from.decodeIfPresent(Int.self, forKey: .latencyMs) ?? 0
            self.lastError = try from.decodeIfPresent(String.self, forKey: .lastError) ?? ""
            self.identityLabel = try from.decodeIfPresent(String.self, forKey: .identityLabel) ?? ""
            self.libraryPaths = try from.decodeIfPresent([String].self, forKey: .libraryPaths) ?? []
            self.reqRate = try from.decodeIfPresent(Double.self, forKey: .reqRate) ?? 0
            self.reqParallel = try from.decodeIfPresent(Int.self, forKey: .reqParallel) ?? 0
            self.rescan = try from.decodeIfPresent(String.self, forKey: .rescan) ?? ""
            self.needsLogin = try from.decodeIfPresent(Bool.self, forKey: .needsLogin) ?? false
        }
    }

    /// service.PlaylistItem
    struct PlaylistItem: Codable, Hashable, Sendable {
        var title: String = ""
        var sub: String = ""
        var thumbUrl: String = ""
        var durationSec: Double = 0
        var progress: Double = 0
        var watched: Bool = false
        var path: String = ""
        var serverId: String = ""
        var mediaId: String = ""
        var remoteId: String = ""
        var logoUrl: String = ""
        var playTitle: String = ""
        var hasBlurayMenu: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.sub = try from.decodeIfPresent(String.self, forKey: .sub) ?? ""
            self.thumbUrl = try from.decodeIfPresent(String.self, forKey: .thumbUrl) ?? ""
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.progress = try from.decodeIfPresent(Double.self, forKey: .progress) ?? 0
            self.watched = try from.decodeIfPresent(Bool.self, forKey: .watched) ?? false
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
            self.logoUrl = try from.decodeIfPresent(String.self, forKey: .logoUrl) ?? ""
            self.playTitle = try from.decodeIfPresent(String.self, forKey: .playTitle) ?? ""
            self.hasBlurayMenu = try from.decodeIfPresent(Bool.self, forKey: .hasBlurayMenu) ?? false
        }
    }

    /// winx.Display
    struct Display: Codable, Hashable, Sendable {
        var name: String = ""
        var hdr: Bool = false
        var bits: Int = 0
        var max: Double = 0
        var maxFull: Double = 0
        var min: Double = 0
        var edidMax: Double = 0
        var edidFull: Double = 0
        var edidMin: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.hdr = try from.decodeIfPresent(Bool.self, forKey: .hdr) ?? false
            self.bits = try from.decodeIfPresent(Int.self, forKey: .bits) ?? 0
            self.max = try from.decodeIfPresent(Double.self, forKey: .max) ?? 0
            self.maxFull = try from.decodeIfPresent(Double.self, forKey: .maxFull) ?? 0
            self.min = try from.decodeIfPresent(Double.self, forKey: .min) ?? 0
            self.edidMax = try from.decodeIfPresent(Double.self, forKey: .edidMax) ?? 0
            self.edidFull = try from.decodeIfPresent(Double.self, forKey: .edidFull) ?? 0
            self.edidMin = try from.decodeIfPresent(Double.self, forKey: .edidMin) ?? 0
        }
    }

    /// service.FileRates
    struct FileRates: Codable, Hashable, Sendable {
        var overall: Double = 0
        var video: Double = 0
        var videoAbout: Bool = false
        var audio: [Double] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.overall = try from.decodeIfPresent(Double.self, forKey: .overall) ?? 0
            self.video = try from.decodeIfPresent(Double.self, forKey: .video) ?? 0
            self.videoAbout = try from.decodeIfPresent(Bool.self, forKey: .videoAbout) ?? false
            self.audio = try from.decodeIfPresent([Double].self, forKey: .audio) ?? []
        }
    }

    /// mpv.ImageView
    struct ImageView: Codable, Hashable, Sendable {
        var zoom: Double = 0
        var panX: Double = 0
        var panY: Double = 0
        var rotate: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.zoom = try from.decodeIfPresent(Double.self, forKey: .zoom) ?? 0
            self.panX = try from.decodeIfPresent(Double.self, forKey: .panX) ?? 0
            self.panY = try from.decodeIfPresent(Double.self, forKey: .panY) ?? 0
            self.rotate = try from.decodeIfPresent(Int.self, forKey: .rotate) ?? 0
        }
    }

    /// service.SongLyrics
    struct SongLyrics: Codable, Hashable, Sendable {
        var key: String = ""
        var source: String = ""
        var synced: Bool = false
        var lines: [API.Line] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
            self.synced = try from.decodeIfPresent(Bool.self, forKey: .synced) ?? false
            self.lines = try from.decodeIfPresent([API.Line].self, forKey: .lines) ?? []
        }
    }

    /// service.MusicInfo
    struct MusicInfo: Codable, Hashable, Sendable {
        var key: String = ""
        var title: String = ""
        var artist: String = ""
        var album: String = ""
        var albumArtist: String = ""
        var genre: String = ""
        var year: Int = 0
        var track: Int = 0
        var trackTotal: Int = 0
        var disc: Int = 0
        var discTotal: Int = 0
        var coverUrl: String = ""
        var coverSource: String = ""
        var bitDepth: Int = 0
        var sampleRate: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.artist = try from.decodeIfPresent(String.self, forKey: .artist) ?? ""
            self.album = try from.decodeIfPresent(String.self, forKey: .album) ?? ""
            self.albumArtist = try from.decodeIfPresent(String.self, forKey: .albumArtist) ?? ""
            self.genre = try from.decodeIfPresent(String.self, forKey: .genre) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.track = try from.decodeIfPresent(Int.self, forKey: .track) ?? 0
            self.trackTotal = try from.decodeIfPresent(Int.self, forKey: .trackTotal) ?? 0
            self.disc = try from.decodeIfPresent(Int.self, forKey: .disc) ?? 0
            self.discTotal = try from.decodeIfPresent(Int.self, forKey: .discTotal) ?? 0
            self.coverUrl = try from.decodeIfPresent(String.self, forKey: .coverUrl) ?? ""
            self.coverSource = try from.decodeIfPresent(String.self, forKey: .coverSource) ?? ""
            self.bitDepth = try from.decodeIfPresent(Int.self, forKey: .bitDepth) ?? 0
            self.sampleRate = try from.decodeIfPresent(Int.self, forKey: .sampleRate) ?? 0
        }
    }

    /// service.PlayerPrefsState
    struct PlayerPrefsState: Codable, Hashable, Sendable {
        var showNetSpeed: Bool = false
        var screenshotButton: Bool = false
        var seekForwardSec: Int = 0
        var seekBackSec: Int = 0
        var keyframeSeek: Bool = false
        var hdrSplash: Bool = false
        var language: String = ""
        var blurOff: Bool = false
        var glass: Bool = false
        var hideChrome: String = ""
        var theme: String = ""
        var playerKeys: [String: [String]] = [:]
        var lyrics: Bool = false
        var musicStyle: String = ""
        var pictureDisplay: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.showNetSpeed = try from.decodeIfPresent(Bool.self, forKey: .showNetSpeed) ?? false
            self.screenshotButton = try from.decodeIfPresent(Bool.self, forKey: .screenshotButton) ?? false
            self.seekForwardSec = try from.decodeIfPresent(Int.self, forKey: .seekForwardSec) ?? 0
            self.seekBackSec = try from.decodeIfPresent(Int.self, forKey: .seekBackSec) ?? 0
            self.keyframeSeek = try from.decodeIfPresent(Bool.self, forKey: .keyframeSeek) ?? false
            self.hdrSplash = try from.decodeIfPresent(Bool.self, forKey: .hdrSplash) ?? false
            self.language = try from.decodeIfPresent(String.self, forKey: .language) ?? ""
            self.blurOff = try from.decodeIfPresent(Bool.self, forKey: .blurOff) ?? false
            self.glass = try from.decodeIfPresent(Bool.self, forKey: .glass) ?? false
            self.hideChrome = try from.decodeIfPresent(String.self, forKey: .hideChrome) ?? ""
            self.theme = try from.decodeIfPresent(String.self, forKey: .theme) ?? ""
            self.playerKeys = try from.decodeIfPresent([String: [String]].self, forKey: .playerKeys) ?? [:]
            self.lyrics = try from.decodeIfPresent(Bool.self, forKey: .lyrics) ?? false
            self.musicStyle = try from.decodeIfPresent(String.self, forKey: .musicStyle) ?? ""
            self.pictureDisplay = try from.decodeIfPresent(Bool.self, forKey: .pictureDisplay) ?? false
        }
    }

    /// service.PlaylistState
    struct PlaylistState: Codable, Hashable, Sendable {
        var title: String = ""
        var items: [API.PlaylistItem] = []
        var current: Int = 0
        var after: Int = 0
        var next: [API.PlaylistItem] = []
        var playing: API.PlaylistItem? = nil
        var audio: Bool = false
        var image: Bool = false
        var loading: Bool = false
        var hasPrev: Bool = false
        var hasNext: Bool = false
        var auto: Bool = false
        var shuffle: Bool = false
        var `repeat`: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.items = try from.decodeIfPresent([API.PlaylistItem].self, forKey: .items) ?? []
            self.current = try from.decodeIfPresent(Int.self, forKey: .current) ?? 0
            self.after = try from.decodeIfPresent(Int.self, forKey: .after) ?? 0
            self.next = try from.decodeIfPresent([API.PlaylistItem].self, forKey: .next) ?? []
            self.playing = try from.decodeIfPresent(API.PlaylistItem.self, forKey: .playing)
            self.audio = try from.decodeIfPresent(Bool.self, forKey: .audio) ?? false
            self.image = try from.decodeIfPresent(Bool.self, forKey: .image) ?? false
            self.loading = try from.decodeIfPresent(Bool.self, forKey: .loading) ?? false
            self.hasPrev = try from.decodeIfPresent(Bool.self, forKey: .hasPrev) ?? false
            self.hasNext = try from.decodeIfPresent(Bool.self, forKey: .hasNext) ?? false
            self.auto = try from.decodeIfPresent(Bool.self, forKey: .auto) ?? false
            self.shuffle = try from.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
            self.`repeat` = try from.decodeIfPresent(String.self, forKey: .`repeat`) ?? ""
        }
    }

    /// vfs.PlexServer
    struct PlexServer: Codable, Hashable, Sendable {
        var name: String = ""
        var owned: Bool = false
        var token: String = ""
        var scheme: String = ""
        var host: String = ""
        var port: Int = 0
        var local: Bool = false
        var relay: Bool = false
        var online: Bool = false
        var version: String = ""
        var clientId: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.owned = try from.decodeIfPresent(Bool.self, forKey: .owned) ?? false
            self.token = try from.decodeIfPresent(String.self, forKey: .token) ?? ""
            self.scheme = try from.decodeIfPresent(String.self, forKey: .scheme) ?? ""
            self.host = try from.decodeIfPresent(String.self, forKey: .host) ?? ""
            self.port = try from.decodeIfPresent(Int.self, forKey: .port) ?? 0
            self.local = try from.decodeIfPresent(Bool.self, forKey: .local) ?? false
            self.relay = try from.decodeIfPresent(Bool.self, forKey: .relay) ?? false
            self.online = try from.decodeIfPresent(Bool.self, forKey: .online) ?? false
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.clientId = try from.decodeIfPresent(String.self, forKey: .clientId) ?? ""
        }
    }

    /// vfs.PlexAccount
    struct PlexAccount: Codable, Hashable, Sendable {
        var token: String = ""
        var username: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.token = try from.decodeIfPresent(String.self, forKey: .token) ?? ""
            self.username = try from.decodeIfPresent(String.self, forKey: .username) ?? ""
        }
    }

    /// vfs.PlexPin
    struct PlexPin: Codable, Hashable, Sendable, Identifiable {
        var id: Int = 0
        var code: String = ""
        var authUrl: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.code = try from.decodeIfPresent(String.self, forKey: .code) ?? ""
            self.authUrl = try from.decodeIfPresent(String.self, forKey: .authUrl) ?? ""
        }
    }

    /// store.HdrToneMappingSettings
    struct HdrToneMappingSettings: Codable, Hashable, Sendable {
        var algorithm: String = ""
        var targetPeak: Int = 0
        var computePeak: Bool = false
        var gamutMode: String = ""
        var contrastRecovery: Double = 0
        var splitCompare: Bool = false
        var splitPosition: Int = 0
        var toneMode: String = ""
        var clipPeak: Int = 0
        var preset: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.algorithm = try from.decodeIfPresent(String.self, forKey: .algorithm) ?? ""
            self.targetPeak = try from.decodeIfPresent(Int.self, forKey: .targetPeak) ?? 0
            self.computePeak = try from.decodeIfPresent(Bool.self, forKey: .computePeak) ?? false
            self.gamutMode = try from.decodeIfPresent(String.self, forKey: .gamutMode) ?? ""
            self.contrastRecovery = try from.decodeIfPresent(Double.self, forKey: .contrastRecovery) ?? 0
            self.splitCompare = try from.decodeIfPresent(Bool.self, forKey: .splitCompare) ?? false
            self.splitPosition = try from.decodeIfPresent(Int.self, forKey: .splitPosition) ?? 0
            self.toneMode = try from.decodeIfPresent(String.self, forKey: .toneMode) ?? ""
            self.clipPeak = try from.decodeIfPresent(Int.self, forKey: .clipPeak) ?? 0
            self.preset = try from.decodeIfPresent(String.self, forKey: .preset) ?? ""
        }
    }

    /// store.HistoryEntry
    struct HistoryEntry: Codable, Hashable, Sendable {
        var mediaId: String = ""
        var title: String = ""
        var path: String = ""
        var serverId: String = ""
        var container: String = ""
        var hdrFormat: String = ""
        var durationSec: Double = 0
        var positionSec: Double = 0
        var playedAt: Int = 0
        var isRealFile: Bool = false
        var remoteId: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.container = try from.decodeIfPresent(String.self, forKey: .container) ?? ""
            self.hdrFormat = try from.decodeIfPresent(String.self, forKey: .hdrFormat) ?? ""
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.positionSec = try from.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0
            self.playedAt = try from.decodeIfPresent(Int.self, forKey: .playedAt) ?? 0
            self.isRealFile = try from.decodeIfPresent(Bool.self, forKey: .isRealFile) ?? false
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
        }
    }

    /// store.SidebarPin
    struct SidebarPin: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var serverId: String = ""
        var kind: String = ""
        var path: String = ""
        var name: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
        }
    }

    /// store.SoftwareSettings
    struct SoftwareSettings: Codable, Hashable, Sendable {
        var theme: String = ""
        var windowFrameMode: String = ""
        var language: String = ""
        var fileAssociation: Bool = false
        var standaloneOnOpen: Bool = false
        var preferredAudioLang: String = ""
        var preferredSubLang: String = ""
        var autoLoadExternalSub: Bool = false
        var hwdecMode: String = ""
        var rememberProgress: Bool = false
        var fallbackFont: String = ""
        var cacheSizeMb: Int = 0
        var prefetchThreads: Int = 0
        var scraperSource: String = ""
        var writeNfo: Bool = false
        var javaHomePath: String = ""
        var accent: String = ""
        var themePack: String = ""
        var themeAccentOff: Bool = false
        var windowMaterial: String = ""
        var motion: String = ""
        var blurOff: Bool = false
        var playerGlass: Bool = false
        var scrubPreview: String = ""
        var frameThumbs: String = ""
        var showNetSpeed: Bool = false
        var homeStyle: String = ""
        var homeWrap: Bool = false
        var sidebarMain: [String] = []
        var sidebarHide: [String] = []
        var welcomeRecentOff: Bool = false
        var speechLang: String = ""
        var speechTranslate: Bool = false
        var hoverPreview: String = ""
        var hiddenTips: [String] = []
        var accountEnabled: Bool = false
        var onboarding: String = ""
        var audioLangs: [String] = []
        var subLangs: [String] = []
        var seekShortSec: Int = 0
        var seekLongSec: Int = 0
        var keyframeSeek: Bool = false
        var seekForwardSec: Int = 0
        var seekBackSec: Int = 0
        var scrapeEnabled: Bool = false
        var tmdbKey: String = ""
        var closeToTray: Bool = false
        var scrapeProviders: [String] = []
        var screenshotButton: Bool = false
        var hideHdrSplash: Bool = false
        var fullscreenHideChrome: String = ""
        var ticketPromptOff: Bool = false
        var skipAutoIntro: Bool = false
        var skipAutoOutro: Bool = false
        var skipNext: Bool = false
        var searchIndexOff: Bool = false
        var searchExclude: [String] = []
        var searchOnlineOff: Bool = false
        var searchHistoryOff: Bool = false
        var multiInstance: Bool = false
        var screenshotMode: String = ""
        var screenshotFolder: String = ""
        var screenshotCopy: Bool = false
        var endAction: String = ""
        var autoNext: Bool = false
        var musicEnd: String = ""
        var musicShuffle: Bool = false
        var musicRepeat: String = ""
        var showScrapedTitle: Bool = false
        var scrapeAuto: Bool = false
        var scrapeNfoOnline: Bool = false
        var scrapeLanguage: String = ""
        var scrapeRegion: String = ""
        var blurayMenuEnabled: Bool = false
        var subTransEngine: String = ""
        var subTransProtocol: String = ""
        var subTransBaseUrl: String = ""
        var subTransModel: String = ""
        var subTransKey: String = ""
        var subTransLang: String = ""
        var subTransBoth: Bool = false
        var subFindOff: [String] = []
        var assrtKey: String = ""
        var openSubKey: String = ""
        var danmakuServer: String = ""
        var danmakuOff: Bool = false
        var danmaku: API.DanmakuStyle = API.DanmakuStyle()
        var playerKeys: [String: [String]] = [:]
        var tmdbApiUrl: String = ""
        var tmdbImageUrl: String = ""
        var bangumiApiUrl: String = ""
        var bangumiImageUrl: String = ""
        var musicStyle: String = ""
        var lyricsOff: Bool = false
        var lyricsOnlineOff: Bool = false
        var pictureDisplayOff: Bool = false
        var proxyMode: String = ""
        var proxyUrl: String = ""
        var playerVolume: Int = 0
        var audioLeveling: String = ""
        var audioDevice: String = ""
        var audioDeviceName: String = ""
        var audioPassthrough: Bool = false
        var discMenuKeep: Bool = false
        var updateCheckOff: Bool = false
        var updateCheckDays: Int = 0
        var updateDownloadOff: Bool = false
        var extAutoUpdateOff: Bool = false
        var downloadDir: String = ""
        var downloadConcurrency: Int = 0
        var downloadLimitMBps: Int = 0
        var downloadKeepWhilePlaying: Bool = false
        var downloadDeleteWatched: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.theme = try from.decodeIfPresent(String.self, forKey: .theme) ?? ""
            self.windowFrameMode = try from.decodeIfPresent(String.self, forKey: .windowFrameMode) ?? ""
            self.language = try from.decodeIfPresent(String.self, forKey: .language) ?? ""
            self.fileAssociation = try from.decodeIfPresent(Bool.self, forKey: .fileAssociation) ?? false
            self.standaloneOnOpen = try from.decodeIfPresent(Bool.self, forKey: .standaloneOnOpen) ?? false
            self.preferredAudioLang = try from.decodeIfPresent(String.self, forKey: .preferredAudioLang) ?? ""
            self.preferredSubLang = try from.decodeIfPresent(String.self, forKey: .preferredSubLang) ?? ""
            self.autoLoadExternalSub = try from.decodeIfPresent(Bool.self, forKey: .autoLoadExternalSub) ?? false
            self.hwdecMode = try from.decodeIfPresent(String.self, forKey: .hwdecMode) ?? ""
            self.rememberProgress = try from.decodeIfPresent(Bool.self, forKey: .rememberProgress) ?? false
            self.fallbackFont = try from.decodeIfPresent(String.self, forKey: .fallbackFont) ?? ""
            self.cacheSizeMb = try from.decodeIfPresent(Int.self, forKey: .cacheSizeMb) ?? 0
            self.prefetchThreads = try from.decodeIfPresent(Int.self, forKey: .prefetchThreads) ?? 0
            self.scraperSource = try from.decodeIfPresent(String.self, forKey: .scraperSource) ?? ""
            self.writeNfo = try from.decodeIfPresent(Bool.self, forKey: .writeNfo) ?? false
            self.javaHomePath = try from.decodeIfPresent(String.self, forKey: .javaHomePath) ?? ""
            self.accent = try from.decodeIfPresent(String.self, forKey: .accent) ?? ""
            self.themePack = try from.decodeIfPresent(String.self, forKey: .themePack) ?? ""
            self.themeAccentOff = try from.decodeIfPresent(Bool.self, forKey: .themeAccentOff) ?? false
            self.windowMaterial = try from.decodeIfPresent(String.self, forKey: .windowMaterial) ?? ""
            self.motion = try from.decodeIfPresent(String.self, forKey: .motion) ?? ""
            self.blurOff = try from.decodeIfPresent(Bool.self, forKey: .blurOff) ?? false
            self.playerGlass = try from.decodeIfPresent(Bool.self, forKey: .playerGlass) ?? false
            self.scrubPreview = try from.decodeIfPresent(String.self, forKey: .scrubPreview) ?? ""
            self.frameThumbs = try from.decodeIfPresent(String.self, forKey: .frameThumbs) ?? ""
            self.showNetSpeed = try from.decodeIfPresent(Bool.self, forKey: .showNetSpeed) ?? false
            self.homeStyle = try from.decodeIfPresent(String.self, forKey: .homeStyle) ?? ""
            self.homeWrap = try from.decodeIfPresent(Bool.self, forKey: .homeWrap) ?? false
            self.sidebarMain = try from.decodeIfPresent([String].self, forKey: .sidebarMain) ?? []
            self.sidebarHide = try from.decodeIfPresent([String].self, forKey: .sidebarHide) ?? []
            self.welcomeRecentOff = try from.decodeIfPresent(Bool.self, forKey: .welcomeRecentOff) ?? false
            self.speechLang = try from.decodeIfPresent(String.self, forKey: .speechLang) ?? ""
            self.speechTranslate = try from.decodeIfPresent(Bool.self, forKey: .speechTranslate) ?? false
            self.hoverPreview = try from.decodeIfPresent(String.self, forKey: .hoverPreview) ?? ""
            self.hiddenTips = try from.decodeIfPresent([String].self, forKey: .hiddenTips) ?? []
            self.accountEnabled = try from.decodeIfPresent(Bool.self, forKey: .accountEnabled) ?? false
            self.onboarding = try from.decodeIfPresent(String.self, forKey: .onboarding) ?? ""
            self.audioLangs = try from.decodeIfPresent([String].self, forKey: .audioLangs) ?? []
            self.subLangs = try from.decodeIfPresent([String].self, forKey: .subLangs) ?? []
            self.seekShortSec = try from.decodeIfPresent(Int.self, forKey: .seekShortSec) ?? 0
            self.seekLongSec = try from.decodeIfPresent(Int.self, forKey: .seekLongSec) ?? 0
            self.keyframeSeek = try from.decodeIfPresent(Bool.self, forKey: .keyframeSeek) ?? false
            self.seekForwardSec = try from.decodeIfPresent(Int.self, forKey: .seekForwardSec) ?? 0
            self.seekBackSec = try from.decodeIfPresent(Int.self, forKey: .seekBackSec) ?? 0
            self.scrapeEnabled = try from.decodeIfPresent(Bool.self, forKey: .scrapeEnabled) ?? false
            self.tmdbKey = try from.decodeIfPresent(String.self, forKey: .tmdbKey) ?? ""
            self.closeToTray = try from.decodeIfPresent(Bool.self, forKey: .closeToTray) ?? false
            self.scrapeProviders = try from.decodeIfPresent([String].self, forKey: .scrapeProviders) ?? []
            self.screenshotButton = try from.decodeIfPresent(Bool.self, forKey: .screenshotButton) ?? false
            self.hideHdrSplash = try from.decodeIfPresent(Bool.self, forKey: .hideHdrSplash) ?? false
            self.fullscreenHideChrome = try from.decodeIfPresent(String.self, forKey: .fullscreenHideChrome) ?? ""
            self.ticketPromptOff = try from.decodeIfPresent(Bool.self, forKey: .ticketPromptOff) ?? false
            self.skipAutoIntro = try from.decodeIfPresent(Bool.self, forKey: .skipAutoIntro) ?? false
            self.skipAutoOutro = try from.decodeIfPresent(Bool.self, forKey: .skipAutoOutro) ?? false
            self.skipNext = try from.decodeIfPresent(Bool.self, forKey: .skipNext) ?? false
            self.searchIndexOff = try from.decodeIfPresent(Bool.self, forKey: .searchIndexOff) ?? false
            self.searchExclude = try from.decodeIfPresent([String].self, forKey: .searchExclude) ?? []
            self.searchOnlineOff = try from.decodeIfPresent(Bool.self, forKey: .searchOnlineOff) ?? false
            self.searchHistoryOff = try from.decodeIfPresent(Bool.self, forKey: .searchHistoryOff) ?? false
            self.multiInstance = try from.decodeIfPresent(Bool.self, forKey: .multiInstance) ?? false
            self.screenshotMode = try from.decodeIfPresent(String.self, forKey: .screenshotMode) ?? ""
            self.screenshotFolder = try from.decodeIfPresent(String.self, forKey: .screenshotFolder) ?? ""
            self.screenshotCopy = try from.decodeIfPresent(Bool.self, forKey: .screenshotCopy) ?? false
            self.endAction = try from.decodeIfPresent(String.self, forKey: .endAction) ?? ""
            self.autoNext = try from.decodeIfPresent(Bool.self, forKey: .autoNext) ?? false
            self.musicEnd = try from.decodeIfPresent(String.self, forKey: .musicEnd) ?? ""
            self.musicShuffle = try from.decodeIfPresent(Bool.self, forKey: .musicShuffle) ?? false
            self.musicRepeat = try from.decodeIfPresent(String.self, forKey: .musicRepeat) ?? ""
            self.showScrapedTitle = try from.decodeIfPresent(Bool.self, forKey: .showScrapedTitle) ?? false
            self.scrapeAuto = try from.decodeIfPresent(Bool.self, forKey: .scrapeAuto) ?? false
            self.scrapeNfoOnline = try from.decodeIfPresent(Bool.self, forKey: .scrapeNfoOnline) ?? false
            self.scrapeLanguage = try from.decodeIfPresent(String.self, forKey: .scrapeLanguage) ?? ""
            self.scrapeRegion = try from.decodeIfPresent(String.self, forKey: .scrapeRegion) ?? ""
            self.blurayMenuEnabled = try from.decodeIfPresent(Bool.self, forKey: .blurayMenuEnabled) ?? false
            self.subTransEngine = try from.decodeIfPresent(String.self, forKey: .subTransEngine) ?? ""
            self.subTransProtocol = try from.decodeIfPresent(String.self, forKey: .subTransProtocol) ?? ""
            self.subTransBaseUrl = try from.decodeIfPresent(String.self, forKey: .subTransBaseUrl) ?? ""
            self.subTransModel = try from.decodeIfPresent(String.self, forKey: .subTransModel) ?? ""
            self.subTransKey = try from.decodeIfPresent(String.self, forKey: .subTransKey) ?? ""
            self.subTransLang = try from.decodeIfPresent(String.self, forKey: .subTransLang) ?? ""
            self.subTransBoth = try from.decodeIfPresent(Bool.self, forKey: .subTransBoth) ?? false
            self.subFindOff = try from.decodeIfPresent([String].self, forKey: .subFindOff) ?? []
            self.assrtKey = try from.decodeIfPresent(String.self, forKey: .assrtKey) ?? ""
            self.openSubKey = try from.decodeIfPresent(String.self, forKey: .openSubKey) ?? ""
            self.danmakuServer = try from.decodeIfPresent(String.self, forKey: .danmakuServer) ?? ""
            self.danmakuOff = try from.decodeIfPresent(Bool.self, forKey: .danmakuOff) ?? false
            self.danmaku = try from.decodeIfPresent(API.DanmakuStyle.self, forKey: .danmaku) ?? API.DanmakuStyle()
            self.playerKeys = try from.decodeIfPresent([String: [String]].self, forKey: .playerKeys) ?? [:]
            self.tmdbApiUrl = try from.decodeIfPresent(String.self, forKey: .tmdbApiUrl) ?? ""
            self.tmdbImageUrl = try from.decodeIfPresent(String.self, forKey: .tmdbImageUrl) ?? ""
            self.bangumiApiUrl = try from.decodeIfPresent(String.self, forKey: .bangumiApiUrl) ?? ""
            self.bangumiImageUrl = try from.decodeIfPresent(String.self, forKey: .bangumiImageUrl) ?? ""
            self.musicStyle = try from.decodeIfPresent(String.self, forKey: .musicStyle) ?? ""
            self.lyricsOff = try from.decodeIfPresent(Bool.self, forKey: .lyricsOff) ?? false
            self.lyricsOnlineOff = try from.decodeIfPresent(Bool.self, forKey: .lyricsOnlineOff) ?? false
            self.pictureDisplayOff = try from.decodeIfPresent(Bool.self, forKey: .pictureDisplayOff) ?? false
            self.proxyMode = try from.decodeIfPresent(String.self, forKey: .proxyMode) ?? ""
            self.proxyUrl = try from.decodeIfPresent(String.self, forKey: .proxyUrl) ?? ""
            self.playerVolume = try from.decodeIfPresent(Int.self, forKey: .playerVolume) ?? 0
            self.audioLeveling = try from.decodeIfPresent(String.self, forKey: .audioLeveling) ?? ""
            self.audioDevice = try from.decodeIfPresent(String.self, forKey: .audioDevice) ?? ""
            self.audioDeviceName = try from.decodeIfPresent(String.self, forKey: .audioDeviceName) ?? ""
            self.audioPassthrough = try from.decodeIfPresent(Bool.self, forKey: .audioPassthrough) ?? false
            self.discMenuKeep = try from.decodeIfPresent(Bool.self, forKey: .discMenuKeep) ?? false
            self.updateCheckOff = try from.decodeIfPresent(Bool.self, forKey: .updateCheckOff) ?? false
            self.updateCheckDays = try from.decodeIfPresent(Int.self, forKey: .updateCheckDays) ?? 0
            self.updateDownloadOff = try from.decodeIfPresent(Bool.self, forKey: .updateDownloadOff) ?? false
            self.extAutoUpdateOff = try from.decodeIfPresent(Bool.self, forKey: .extAutoUpdateOff) ?? false
            self.downloadDir = try from.decodeIfPresent(String.self, forKey: .downloadDir) ?? ""
            self.downloadConcurrency = try from.decodeIfPresent(Int.self, forKey: .downloadConcurrency) ?? 0
            self.downloadLimitMBps = try from.decodeIfPresent(Int.self, forKey: .downloadLimitMBps) ?? 0
            self.downloadKeepWhilePlaying = try from.decodeIfPresent(Bool.self, forKey: .downloadKeepWhilePlaying) ?? false
            self.downloadDeleteWatched = try from.decodeIfPresent(Bool.self, forKey: .downloadDeleteWatched) ?? false
        }
    }

    /// store.FolderShortcut
    struct FolderShortcut: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var sourceLabel: String = ""
        var path: String = ""
        var itemCount: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.sourceLabel = try from.decodeIfPresent(String.self, forKey: .sourceLabel) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.itemCount = try from.decodeIfPresent(Int.self, forKey: .itemCount) ?? 0
        }
    }

    /// store.SubtitleStyleSettings
    struct SubtitleStyleSettings: Codable, Hashable, Sendable {
        var fontSize: Int = 0
        var scaleX: Int = 0
        var scaleY: Int = 0
        var letterSpacing: Double = 0
        var verticalPos: Int = 0
        var outlineWidth: Double = 0
        var assOverrideScope: String = ""
        var delayMs: Int = 0
        var textColor: String = ""
        var outlineColor: String = ""
        var bold: Bool = false
        var italic: Bool = false
        var outline: Bool = false
        var shadow: Bool = false
        var shadowOffset: Double = 0
        var globalScale: Int = 0
        var secondaryPos: String = ""
        var fontFamily: String = ""
        var background: Bool = false
        var backgroundOpacity: Int = 0
        var sdrPeak: Bool = false
        var sdrPeakLevel: Int = 0
        var posDialogueOnly: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.fontSize = try from.decodeIfPresent(Int.self, forKey: .fontSize) ?? 0
            self.scaleX = try from.decodeIfPresent(Int.self, forKey: .scaleX) ?? 0
            self.scaleY = try from.decodeIfPresent(Int.self, forKey: .scaleY) ?? 0
            self.letterSpacing = try from.decodeIfPresent(Double.self, forKey: .letterSpacing) ?? 0
            self.verticalPos = try from.decodeIfPresent(Int.self, forKey: .verticalPos) ?? 0
            self.outlineWidth = try from.decodeIfPresent(Double.self, forKey: .outlineWidth) ?? 0
            self.assOverrideScope = try from.decodeIfPresent(String.self, forKey: .assOverrideScope) ?? ""
            self.delayMs = try from.decodeIfPresent(Int.self, forKey: .delayMs) ?? 0
            self.textColor = try from.decodeIfPresent(String.self, forKey: .textColor) ?? ""
            self.outlineColor = try from.decodeIfPresent(String.self, forKey: .outlineColor) ?? ""
            self.bold = try from.decodeIfPresent(Bool.self, forKey: .bold) ?? false
            self.italic = try from.decodeIfPresent(Bool.self, forKey: .italic) ?? false
            self.outline = try from.decodeIfPresent(Bool.self, forKey: .outline) ?? false
            self.shadow = try from.decodeIfPresent(Bool.self, forKey: .shadow) ?? false
            self.shadowOffset = try from.decodeIfPresent(Double.self, forKey: .shadowOffset) ?? 0
            self.globalScale = try from.decodeIfPresent(Int.self, forKey: .globalScale) ?? 0
            self.secondaryPos = try from.decodeIfPresent(String.self, forKey: .secondaryPos) ?? ""
            self.fontFamily = try from.decodeIfPresent(String.self, forKey: .fontFamily) ?? ""
            self.background = try from.decodeIfPresent(Bool.self, forKey: .background) ?? false
            self.backgroundOpacity = try from.decodeIfPresent(Int.self, forKey: .backgroundOpacity) ?? 0
            self.sdrPeak = try from.decodeIfPresent(Bool.self, forKey: .sdrPeak) ?? false
            self.sdrPeakLevel = try from.decodeIfPresent(Int.self, forKey: .sdrPeakLevel) ?? 0
            self.posDialogueOnly = try from.decodeIfPresent(Bool.self, forKey: .posDialogueOnly) ?? false
        }
    }

    /// service.SearchFiles
    struct SearchFiles: Codable, Hashable, Sendable {
        var version: Int = 0
        var sources: [String] = []
        var rows: [[JSONValue]] = []
        var unchanged: Bool = false
        var crawling: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.version = try from.decodeIfPresent(Int.self, forKey: .version) ?? 0
            self.sources = try from.decodeIfPresent([String].self, forKey: .sources) ?? []
            self.rows = try from.decodeIfPresent([[JSONValue]].self, forKey: .rows) ?? []
            self.unchanged = try from.decodeIfPresent(Bool.self, forKey: .unchanged) ?? false
            self.crawling = try from.decodeIfPresent(Bool.self, forKey: .crawling) ?? false
        }
    }

    /// service.SearchMeta
    struct SearchMeta: Codable, Hashable, Sendable, Identifiable {
        var key: String = ""
        var source: String = ""
        var id: Int = 0
        var kind: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var season: Int = 0
        var episode: Int = 0
        var episodeTitle: String = ""
        var genres: [String] = []
        var cast: [String] = []
        var castImages: [String] = []
        var directors: [String] = []
        var posterUrl: String = ""
        var stillUrl: String = ""
        var rating: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
            self.episodeTitle = try from.decodeIfPresent(String.self, forKey: .episodeTitle) ?? ""
            self.genres = try from.decodeIfPresent([String].self, forKey: .genres) ?? []
            self.cast = try from.decodeIfPresent([String].self, forKey: .cast) ?? []
            self.castImages = try from.decodeIfPresent([String].self, forKey: .castImages) ?? []
            self.directors = try from.decodeIfPresent([String].self, forKey: .directors) ?? []
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.stillUrl = try from.decodeIfPresent(String.self, forKey: .stillUrl) ?? ""
            self.rating = try from.decodeIfPresent(Double.self, forKey: .rating) ?? 0
        }
    }

    /// service.SearchPrefsData
    struct SearchPrefsData: Codable, Hashable, Sendable {
        var recent: [String] = []
        var scope: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.recent = try from.decodeIfPresent([String].self, forKey: .recent) ?? []
            self.scope = try from.decodeIfPresent(String.self, forKey: .scope) ?? ""
        }
    }

    /// store.WatchedItem
    struct WatchedItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var path: String = ""
        var remote: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.remote = try from.decodeIfPresent(Bool.self, forKey: .remote) ?? false
        }
    }

    /// service.SkipInfo
    struct SkipInfo: Codable, Hashable, Sendable {
        var path: String = ""
        var episode: Bool = false
        var segments: [API.Segment] = []
        var hasNext: Bool = false
        var prefs: API.SkipPrefs = API.SkipPrefs()

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.episode = try from.decodeIfPresent(Bool.self, forKey: .episode) ?? false
            self.segments = try from.decodeIfPresent([API.Segment].self, forKey: .segments) ?? []
            self.hasNext = try from.decodeIfPresent(Bool.self, forKey: .hasNext) ?? false
            self.prefs = try from.decodeIfPresent(API.SkipPrefs.self, forKey: .prefs) ?? API.SkipPrefs()
        }
    }

    /// service.SpeechState
    struct SpeechState: Codable, Hashable, Sendable {
        var phase: String = ""
        var error: String = ""
        var until: Double = 0
        var lang: String = ""
        var translate: Bool = false
        var canTranslate: Bool = false
        var into: String = ""
        var both: Bool = false
        var problem: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.until = try from.decodeIfPresent(Double.self, forKey: .until) ?? 0
            self.lang = try from.decodeIfPresent(String.self, forKey: .lang) ?? ""
            self.translate = try from.decodeIfPresent(Bool.self, forKey: .translate) ?? false
            self.canTranslate = try from.decodeIfPresent(Bool.self, forKey: .canTranslate) ?? false
            self.into = try from.decodeIfPresent(String.self, forKey: .into) ?? ""
            self.both = try from.decodeIfPresent(Bool.self, forKey: .both) ?? false
            self.problem = try from.decodeIfPresent(String.self, forKey: .problem) ?? ""
        }
    }

    /// service.StillsReq
    struct StillsReq: Codable, Hashable, Sendable {
        var serverId: String = ""
        var path: String = ""
        var key: String = ""
        var show: Bool = false
        var backdrops: [String] = []
        var kind: String = ""
        var tmdbId: Int = 0
        var season: Int = 0
        var episode: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.show = try from.decodeIfPresent(Bool.self, forKey: .show) ?? false
            self.backdrops = try from.decodeIfPresent([String].self, forKey: .backdrops) ?? []
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.tmdbId = try from.decodeIfPresent(Int.self, forKey: .tmdbId) ?? 0
            self.season = try from.decodeIfPresent(Int.self, forKey: .season) ?? 0
            self.episode = try from.decodeIfPresent(Int.self, forKey: .episode) ?? 0
        }
    }

    /// service.Still
    struct Still: Codable, Hashable, Sendable {
        var title: String = ""
        var thumbUrl: String = ""
        var path: String = ""
        var serverId: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.thumbUrl = try from.decodeIfPresent(String.self, forKey: .thumbUrl) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
        }
    }

    /// service.SubSyncState
    struct SubSyncState: Codable, Hashable, Sendable {
        var phase: String = ""
        var error: String = ""
        var step: String = ""
        var percent: Int = 0
        var bytes: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.step = try from.decodeIfPresent(String.self, forKey: .step) ?? ""
            self.percent = try from.decodeIfPresent(Int.self, forKey: .percent) ?? 0
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
        }
    }

    /// service.SubTransState
    struct SubTransState: Codable, Hashable, Sendable {
        var phase: String = ""
        var done: Int = 0
        var total: Int = 0
        var error: String = ""
        var engine: String = ""
        var model: String = ""
        var ready: Bool = false
        var lang: String = ""
        var both: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.done = try from.decodeIfPresent(Int.self, forKey: .done) ?? 0
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.engine = try from.decodeIfPresent(String.self, forKey: .engine) ?? ""
            self.model = try from.decodeIfPresent(String.self, forKey: .model) ?? ""
            self.ready = try from.decodeIfPresent(Bool.self, forKey: .ready) ?? false
            self.lang = try from.decodeIfPresent(String.self, forKey: .lang) ?? ""
            self.both = try from.decodeIfPresent(Bool.self, forKey: .both) ?? false
        }
    }

    /// service.SubtitleFont
    struct SubtitleFont: Codable, Hashable, Sendable {
        var family: String = ""
        var label: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.family = try from.decodeIfPresent(String.self, forKey: .family) ?? ""
            self.label = try from.decodeIfPresent(String.self, forKey: .label) ?? ""
        }
    }

    /// service.TicketCueResult
    struct TicketCueResult: Codable, Hashable, Sendable {
        var ok: Bool = false
        var prompt: API.TicketPrompt? = nil
        var canReveal: Bool = false
        var retry: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.ok = try from.decodeIfPresent(Bool.self, forKey: .ok) ?? false
            self.prompt = try from.decodeIfPresent(API.TicketPrompt.self, forKey: .prompt)
            self.canReveal = try from.decodeIfPresent(Bool.self, forKey: .canReveal) ?? false
            self.retry = try from.decodeIfPresent(Bool.self, forKey: .retry) ?? false
        }
    }

    /// service.TicketExportResult
    struct TicketExportResult: Codable, Hashable, Sendable {
        var path: String = ""
        var cancelled: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.cancelled = try from.decodeIfPresent(Bool.self, forKey: .cancelled) ?? false
        }
    }

    /// service.Ticket
    struct Ticket: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var no: Int = 0
        var mediaId: String = ""
        var path: String = ""
        var serverId: String = ""
        var remoteId: String = ""
        var kind: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var episode: String = ""
        var poster: String = ""
        var logo: String = ""
        var color: String = ""
        var startedAt: Int = 0
        var endedAt: Int = 0
        var durationSec: Double = 0
        var venue: String = ""
        var picture: String = ""
        var sound: String = ""
        var link: String = ""
        var rating: Double = 0
        var review: String = ""
        var createdAt: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.no = try from.decodeIfPresent(Int.self, forKey: .no) ?? 0
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.episode = try from.decodeIfPresent(String.self, forKey: .episode) ?? ""
            self.poster = try from.decodeIfPresent(String.self, forKey: .poster) ?? ""
            self.logo = try from.decodeIfPresent(String.self, forKey: .logo) ?? ""
            self.color = try from.decodeIfPresent(String.self, forKey: .color) ?? ""
            self.startedAt = try from.decodeIfPresent(Int.self, forKey: .startedAt) ?? 0
            self.endedAt = try from.decodeIfPresent(Int.self, forKey: .endedAt) ?? 0
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.venue = try from.decodeIfPresent(String.self, forKey: .venue) ?? ""
            self.picture = try from.decodeIfPresent(String.self, forKey: .picture) ?? ""
            self.sound = try from.decodeIfPresent(String.self, forKey: .sound) ?? ""
            self.link = try from.decodeIfPresent(String.self, forKey: .link) ?? ""
            self.rating = try from.decodeIfPresent(Double.self, forKey: .rating) ?? 0
            self.review = try from.decodeIfPresent(String.self, forKey: .review) ?? ""
            self.createdAt = try from.decodeIfPresent(Int.self, forKey: .createdAt) ?? 0
        }
    }

    /// service.UpdateState
    struct UpdateState: Codable, Hashable, Sendable {
        var phase: String = ""
        var current: String = ""
        var version: String = ""
        var notes: String = ""
        var pageUrl: String = ""
        var bytes: Int = 0
        var total: Int = 0
        var speed: Double = 0
        var error: String = ""
        var installable: Bool = false
        var autoDownload: Bool = false
        var checkedAt: Int = 0
        var installAfter: Bool = false
        var selfUpdate: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.current = try from.decodeIfPresent(String.self, forKey: .current) ?? ""
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.notes = try from.decodeIfPresent(String.self, forKey: .notes) ?? ""
            self.pageUrl = try from.decodeIfPresent(String.self, forKey: .pageUrl) ?? ""
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
            self.speed = try from.decodeIfPresent(Double.self, forKey: .speed) ?? 0
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.installable = try from.decodeIfPresent(Bool.self, forKey: .installable) ?? false
            self.autoDownload = try from.decodeIfPresent(Bool.self, forKey: .autoDownload) ?? false
            self.checkedAt = try from.decodeIfPresent(Int.self, forKey: .checkedAt) ?? 0
            self.installAfter = try from.decodeIfPresent(Bool.self, forKey: .installAfter) ?? false
            self.selfUpdate = try from.decodeIfPresent(Bool.self, forKey: .selfUpdate) ?? false
        }
    }

    /// service.AccountSyncState
    struct AccountSyncState: Codable, Hashable, Sendable {
        var profiles: [API.LocalProfile] = []
        var changed: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.profiles = try from.decodeIfPresent([API.LocalProfile].self, forKey: .profiles) ?? []
            self.changed = try from.decodeIfPresent(Bool.self, forKey: .changed) ?? false
        }
    }

    /// service.DataDirProgress
    struct DataDirProgress: Codable, Hashable, Sendable {
        var phase: String = ""
        var bytes: Int = 0
        var total: Int = 0
        var error: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
        }
    }

    /// service.DriveSignIn
    struct DriveSignIn: Codable, Hashable, Sendable, Identifiable {
        var id: Int = 0
        var kind: String = ""
        var phase: String = ""
        var qr: String = ""
        var error: String = ""
        var server: API.MountServer? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.qr = try from.decodeIfPresent(String.self, forKey: .qr) ?? ""
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.server = try from.decodeIfPresent(API.MountServer.self, forKey: .server)
        }
    }

    /// service.HostCommand
    struct HostCommand: Codable, Hashable, Sendable {
        var args: [JSONValue] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.args = try from.decodeIfPresent([JSONValue].self, forKey: .args) ?? []
        }
    }

    /// service.HostMedia
    struct HostMedia: Codable, Hashable, Sendable {
        var kind: String = ""
        var server: String = ""
        var path: String = ""
        var url: String = ""
        var headers: [String: String] = [:]
        var name: String = ""
        var audio: Bool = false
        var subFiles: [String] = []
        var request: API.PlayRequest = API.PlayRequest()
        var reload: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.server = try from.decodeIfPresent(String.self, forKey: .server) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.url = try from.decodeIfPresent(String.self, forKey: .url) ?? ""
            self.headers = try from.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.audio = try from.decodeIfPresent(Bool.self, forKey: .audio) ?? false
            self.subFiles = try from.decodeIfPresent([String].self, forKey: .subFiles) ?? []
            self.request = try from.decodeIfPresent(API.PlayRequest.self, forKey: .request) ?? API.PlayRequest()
            self.reload = try from.decodeIfPresent(Bool.self, forKey: .reload) ?? false
        }
    }

    /// service.MetaChange
    struct MetaChange: Codable, Hashable, Sendable {
        var key: String = ""
        var meta: API.MetaView? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.key = try from.decodeIfPresent(String.self, forKey: .key) ?? ""
            self.meta = try from.decodeIfPresent(API.MetaView.self, forKey: .meta)
        }
    }

    /// service.PlayerDefaults
    struct PlayerDefaults: Codable, Hashable, Sendable {
        var defaultSubtitleStyle: API.SubtitleStyleSettings = API.SubtitleStyleSettings()
        var defaultHdrMap: API.HdrToneMappingSettings = API.HdrToneMappingSettings()

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.defaultSubtitleStyle = try from.decodeIfPresent(API.SubtitleStyleSettings.self, forKey: .defaultSubtitleStyle) ?? API.SubtitleStyleSettings()
            self.defaultHdrMap = try from.decodeIfPresent(API.HdrToneMappingSettings.self, forKey: .defaultHdrMap) ?? API.HdrToneMappingSettings()
        }
    }

    /// service.InstancePlayer
    struct InstancePlayer: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var running: Bool = false
        var title: String = ""
        var playing: Bool = false
        var timePos: Double = 0
        var duration: Double = 0
        var mediaId: String = ""
        var hidden: Bool = false
        var pid: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.running = try from.decodeIfPresent(Bool.self, forKey: .running) ?? false
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.playing = try from.decodeIfPresent(Bool.self, forKey: .playing) ?? false
            self.timePos = try from.decodeIfPresent(Double.self, forKey: .timePos) ?? 0
            self.duration = try from.decodeIfPresent(Double.self, forKey: .duration) ?? 0
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.hidden = try from.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
            self.pid = try from.decodeIfPresent(Int.self, forKey: .pid) ?? 0
        }
    }

    /// service.PluginInfo
    struct PluginInfo: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var version: String = ""
        var name: [String: String] = [:]
        var description: [String: String] = [:]
        var author: String = ""
        var homepage: String = ""
        var license: String = ""
        var shaders: [API.PluginShaderInfo] = []
        var hdrPresets: [API.PluginItem] = []
        var themes: [API.PluginTheme] = []
        var enabled: Bool = false
        var broken: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.name = try from.decodeIfPresent([String: String].self, forKey: .name) ?? [:]
            self.description = try from.decodeIfPresent([String: String].self, forKey: .description) ?? [:]
            self.author = try from.decodeIfPresent(String.self, forKey: .author) ?? ""
            self.homepage = try from.decodeIfPresent(String.self, forKey: .homepage) ?? ""
            self.license = try from.decodeIfPresent(String.self, forKey: .license) ?? ""
            self.shaders = try from.decodeIfPresent([API.PluginShaderInfo].self, forKey: .shaders) ?? []
            self.hdrPresets = try from.decodeIfPresent([API.PluginItem].self, forKey: .hdrPresets) ?? []
            self.themes = try from.decodeIfPresent([API.PluginTheme].self, forKey: .themes) ?? []
            self.enabled = try from.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
            self.broken = try from.decodeIfPresent(String.self, forKey: .broken) ?? ""
        }
    }

    /// service.ServerStatus
    struct ServerStatus: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var status: String = ""
        var lastError: String = ""
        var latencyMs: Int = 0
        var needsLogin: Bool = false
        var itemCount: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.status = try from.decodeIfPresent(String.self, forKey: .status) ?? ""
            self.lastError = try from.decodeIfPresent(String.self, forKey: .lastError) ?? ""
            self.latencyMs = try from.decodeIfPresent(Int.self, forKey: .latencyMs) ?? 0
            self.needsLogin = try from.decodeIfPresent(Bool.self, forKey: .needsLogin) ?? false
            self.itemCount = try from.decodeIfPresent(Int.self, forKey: .itemCount) ?? 0
        }
    }

    /// service.SettingsState
    struct SettingsState: Codable, Hashable, Sendable {
        var settings: API.SoftwareSettings = API.SoftwareSettings()
        var defaultSubtitleStyle: API.SubtitleStyleSettings = API.SubtitleStyleSettings()
        var defaultHdrMap: API.HdrToneMappingSettings = API.HdrToneMappingSettings()

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.settings = try from.decodeIfPresent(API.SoftwareSettings.self, forKey: .settings) ?? API.SoftwareSettings()
            self.defaultSubtitleStyle = try from.decodeIfPresent(API.SubtitleStyleSettings.self, forKey: .defaultSubtitleStyle) ?? API.SubtitleStyleSettings()
            self.defaultHdrMap = try from.decodeIfPresent(API.HdrToneMappingSettings.self, forKey: .defaultHdrMap) ?? API.HdrToneMappingSettings()
        }
    }

    /// service.SpeedTestProgress
    struct SpeedTestProgress: Codable, Hashable, Sendable, Identifiable {
        var id: Int = 0
        var phase: String = ""
        var file: String = ""
        var latencyMs: Double = 0
        var bytes: Int = 0
        var elapsedMs: Int = 0
        var mbps: Double = 0
        var peakMbps: Double = 0
        var error: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.phase = try from.decodeIfPresent(String.self, forKey: .phase) ?? ""
            self.file = try from.decodeIfPresent(String.self, forKey: .file) ?? ""
            self.latencyMs = try from.decodeIfPresent(Double.self, forKey: .latencyMs) ?? 0
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            self.elapsedMs = try from.decodeIfPresent(Int.self, forKey: .elapsedMs) ?? 0
            self.mbps = try from.decodeIfPresent(Double.self, forKey: .mbps) ?? 0
            self.peakMbps = try from.decodeIfPresent(Double.self, forKey: .peakMbps) ?? 0
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
        }
    }

    /// service.TicketOpen
    struct TicketOpen: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
        }
    }

    /// service.TicketPrompt
    struct TicketPrompt: Codable, Hashable, Sendable {
        var mediaId: String = ""
        var path: String = ""
        var serverId: String = ""
        var remoteId: String = ""
        var title: String = ""
        var startedAt: Int = 0
        var endedAt: Int = 0
        var durationSec: Double = 0
        var snap: API.LiveSnapshot = API.LiveSnapshot()

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.startedAt = try from.decodeIfPresent(Int.self, forKey: .startedAt) ?? 0
            self.endedAt = try from.decodeIfPresent(Int.self, forKey: .endedAt) ?? 0
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.snap = try from.decodeIfPresent(API.LiveSnapshot.self, forKey: .snap) ?? API.LiveSnapshot()
        }
    }

    /// mpv.AudioDevice
    struct AudioDevice: Codable, Hashable, Sendable {
        var name: String = ""
        var description: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.description = try from.decodeIfPresent(String.self, forKey: .description) ?? ""
        }
    }

    /// vfs.PosterTheme
    struct PosterTheme: Codable, Hashable, Sendable {
        var base: String = ""
        var mid: String = ""
        var accent: String = ""
        var highlight: String = ""
        var motif: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.base = try from.decodeIfPresent(String.self, forKey: .base) ?? ""
            self.mid = try from.decodeIfPresent(String.self, forKey: .mid) ?? ""
            self.accent = try from.decodeIfPresent(String.self, forKey: .accent) ?? ""
            self.highlight = try from.decodeIfPresent(String.self, forKey: .highlight) ?? ""
            self.motif = try from.decodeIfPresent(String.self, forKey: .motif) ?? ""
        }
    }

    /// vfs.MediaTrack
    struct MediaTrack: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var label: String = ""
        var language: String = ""
        var codec: String = ""
        var isDefault: Bool = false
        var type: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.label = try from.decodeIfPresent(String.self, forKey: .label) ?? ""
            self.language = try from.decodeIfPresent(String.self, forKey: .language) ?? ""
            self.codec = try from.decodeIfPresent(String.self, forKey: .codec) ?? ""
            self.isDefault = try from.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
        }
    }

    /// vfs.ChapterInfo
    struct ChapterInfo: Codable, Hashable, Sendable {
        var title: String = ""
        var timeSec: Int = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.timeSec = try from.decodeIfPresent(Int.self, forKey: .timeSec) ?? 0
        }
    }

    /// vfs.SampleDialogue
    struct SampleDialogue: Codable, Hashable, Sendable {
        var main: String = ""
        var secondary: String = ""
        var assSign: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.main = try from.decodeIfPresent(String.self, forKey: .main) ?? ""
            self.secondary = try from.decodeIfPresent(String.self, forKey: .secondary) ?? ""
            self.assSign = try from.decodeIfPresent(String.self, forKey: .assSign) ?? ""
        }
    }

    /// service.DownloadItem
    struct DownloadItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var serverId: String = ""
        var path: String = ""
        var remoteId: String = ""
        var mediaId: String = ""
        var title: String = ""
        var originalTitle: String = ""
        var year: Int = 0
        var kind: String = ""
        var episodeLabel: String = ""
        var seriesName: String = ""
        var posterUrl: String = ""
        var backdropUrl: String = ""
        var durationSec: Double = 0
        var folder: Bool = false
        var localPath: String = ""
        var state: String = ""
        var bytes: Int = 0
        var total: Int = 0
        var speed: Double = 0
        var error: String = ""
        var addedAt: Int = 0
        var doneAt: Int = 0
        var files: Int = 0
        var filesDone: Int = 0
        var disc: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.serverId = try from.decodeIfPresent(String.self, forKey: .serverId) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.remoteId = try from.decodeIfPresent(String.self, forKey: .remoteId) ?? ""
            self.mediaId = try from.decodeIfPresent(String.self, forKey: .mediaId) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.originalTitle = try from.decodeIfPresent(String.self, forKey: .originalTitle) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.episodeLabel = try from.decodeIfPresent(String.self, forKey: .episodeLabel) ?? ""
            self.seriesName = try from.decodeIfPresent(String.self, forKey: .seriesName) ?? ""
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.backdropUrl = try from.decodeIfPresent(String.self, forKey: .backdropUrl) ?? ""
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.folder = try from.decodeIfPresent(Bool.self, forKey: .folder) ?? false
            self.localPath = try from.decodeIfPresent(String.self, forKey: .localPath) ?? ""
            self.state = try from.decodeIfPresent(String.self, forKey: .state) ?? ""
            self.bytes = try from.decodeIfPresent(Int.self, forKey: .bytes) ?? 0
            self.total = try from.decodeIfPresent(Int.self, forKey: .total) ?? 0
            self.speed = try from.decodeIfPresent(Double.self, forKey: .speed) ?? 0
            self.error = try from.decodeIfPresent(String.self, forKey: .error) ?? ""
            self.addedAt = try from.decodeIfPresent(Int.self, forKey: .addedAt) ?? 0
            self.doneAt = try from.decodeIfPresent(Int.self, forKey: .doneAt) ?? 0
            self.files = try from.decodeIfPresent(Int.self, forKey: .files) ?? 0
            self.filesDone = try from.decodeIfPresent(Int.self, forKey: .filesDone) ?? 0
            self.disc = try from.decodeIfPresent(Bool.self, forKey: .disc) ?? false
        }
    }

    /// service.ExtCatalogItem
    struct ExtCatalogItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var version: String = ""
        var size: Int = 0
        var newer: Bool = false
        var compatible: Bool = false
        var minApp: String = ""
        var platformUnavailable: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.version = try from.decodeIfPresent(String.self, forKey: .version) ?? ""
            self.size = try from.decodeIfPresent(Int.self, forKey: .size) ?? 0
            self.newer = try from.decodeIfPresent(Bool.self, forKey: .newer) ?? false
            self.compatible = try from.decodeIfPresent(Bool.self, forKey: .compatible) ?? false
            self.minApp = try from.decodeIfPresent(String.self, forKey: .minApp) ?? ""
            self.platformUnavailable = try from.decodeIfPresent(Bool.self, forKey: .platformUnavailable) ?? false
        }
    }

    /// store.EnhanceFeatures
    struct EnhanceFeatures: Codable, Hashable, Sendable {
        var anime4k: Bool = false
        var anime4kInstalled: Bool = false
        var sdrToHdr: Bool = false
        var hdrToSdr: Bool = false
        var interp: Bool = false
        var rtx: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.anime4k = try from.decodeIfPresent(Bool.self, forKey: .anime4k) ?? false
            self.anime4kInstalled = try from.decodeIfPresent(Bool.self, forKey: .anime4kInstalled) ?? false
            self.sdrToHdr = try from.decodeIfPresent(Bool.self, forKey: .sdrToHdr) ?? false
            self.hdrToSdr = try from.decodeIfPresent(Bool.self, forKey: .hdrToSdr) ?? false
            self.interp = try from.decodeIfPresent(Bool.self, forKey: .interp) ?? false
            self.rtx = try from.decodeIfPresent(Bool.self, forKey: .rtx) ?? false
        }
    }

    /// service.FolderShow
    struct FolderShow: Codable, Hashable, Sendable {
        var sample: API.MediaItem = API.MediaItem()
        var ids: [String] = []
        var season: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.sample = try from.decodeIfPresent(API.MediaItem.self, forKey: .sample) ?? API.MediaItem()
            self.ids = try from.decodeIfPresent([String].self, forKey: .ids) ?? []
            self.season = try from.decodeIfPresent(Bool.self, forKey: .season) ?? false
        }
    }

    /// mpv.TrackInfo
    struct TrackInfo: Codable, Hashable, Sendable, Identifiable {
        var id: Int = 0
        var type: String = ""
        var title: String = ""
        var lang: String = ""
        var codec: String = ""
        var codecDesc: String = ""
        var profile: String = ""
        var selected: Bool = false
        var external: Bool = false
        var `default`: Bool = false
        var forced: Bool = false
        var image: Bool = false
        var channels: String = ""
        var channelCount: Int = 0
        var sampleRate: Int = 0
        var width: Int = 0
        var height: Int = 0
        var fps: Double = 0
        var doviProfile: Int = 0
        var made: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(Int.self, forKey: .id) ?? 0
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.lang = try from.decodeIfPresent(String.self, forKey: .lang) ?? ""
            self.codec = try from.decodeIfPresent(String.self, forKey: .codec) ?? ""
            self.codecDesc = try from.decodeIfPresent(String.self, forKey: .codecDesc) ?? ""
            self.profile = try from.decodeIfPresent(String.self, forKey: .profile) ?? ""
            self.selected = try from.decodeIfPresent(Bool.self, forKey: .selected) ?? false
            self.external = try from.decodeIfPresent(Bool.self, forKey: .external) ?? false
            self.`default` = try from.decodeIfPresent(Bool.self, forKey: .`default`) ?? false
            self.forced = try from.decodeIfPresent(Bool.self, forKey: .forced) ?? false
            self.image = try from.decodeIfPresent(Bool.self, forKey: .image) ?? false
            self.channels = try from.decodeIfPresent(String.self, forKey: .channels) ?? ""
            self.channelCount = try from.decodeIfPresent(Int.self, forKey: .channelCount) ?? 0
            self.sampleRate = try from.decodeIfPresent(Int.self, forKey: .sampleRate) ?? 0
            self.width = try from.decodeIfPresent(Int.self, forKey: .width) ?? 0
            self.height = try from.decodeIfPresent(Int.self, forKey: .height) ?? 0
            self.fps = try from.decodeIfPresent(Double.self, forKey: .fps) ?? 0
            self.doviProfile = try from.decodeIfPresent(Int.self, forKey: .doviProfile) ?? 0
            self.made = try from.decodeIfPresent(String.self, forKey: .made) ?? ""
        }
    }

    /// mpv.ChapterItem
    struct ChapterItem: Codable, Hashable, Sendable {
        var title: String = ""
        var time: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.time = try from.decodeIfPresent(Double.self, forKey: .time) ?? 0
        }
    }

    /// mpv.DiscTitleItem
    struct DiscTitleItem: Codable, Hashable, Sendable {
        var playlist: String = ""
        var label: String = ""
        var duration: Double = 0
        var chapters: Int = 0
        var clips: Int = 0
        var main: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.playlist = try from.decodeIfPresent(String.self, forKey: .playlist) ?? ""
            self.label = try from.decodeIfPresent(String.self, forKey: .label) ?? ""
            self.duration = try from.decodeIfPresent(Double.self, forKey: .duration) ?? 0
            self.chapters = try from.decodeIfPresent(Int.self, forKey: .chapters) ?? 0
            self.clips = try from.decodeIfPresent(Int.self, forKey: .clips) ?? 0
            self.main = try from.decodeIfPresent(Bool.self, forKey: .main) ?? false
        }
    }

    /// mpv.PlayerNotice
    struct PlayerNotice: Codable, Hashable, Sendable {
        var seq: Int = 0
        var text: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.seq = try from.decodeIfPresent(Int.self, forKey: .seq) ?? 0
            self.text = try from.decodeIfPresent(String.self, forKey: .text) ?? ""
        }
    }

    /// mpv.AnalysisOverlays
    struct AnalysisOverlays: Codable, Hashable, Sendable {
        var markers: Bool = false
        var card: Bool = false
        var cie: Bool = false
        var scope: Bool = false
        var rate: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.markers = try from.decodeIfPresent(Bool.self, forKey: .markers) ?? false
            self.card = try from.decodeIfPresent(Bool.self, forKey: .card) ?? false
            self.cie = try from.decodeIfPresent(Bool.self, forKey: .cie) ?? false
            self.scope = try from.decodeIfPresent(Bool.self, forKey: .scope) ?? false
            self.rate = try from.decodeIfPresent(Double.self, forKey: .rate) ?? 0
        }
    }

    /// fonts.FontMatch
    struct FontMatch: Codable, Hashable, Sendable {
        var name: String = ""
        var matched: Bool = false
        var path: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.matched = try from.decodeIfPresent(Bool.self, forKey: .matched) ?? false
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
        }
    }

    /// vfs.Crumb
    struct Crumb: Codable, Hashable, Sendable {
        var name: String = ""
        var path: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
        }
    }

    /// vfs.Entry
    struct Entry: Codable, Hashable, Sendable {
        var name: String = ""
        var path: String = ""
        var kind: String = ""
        var size: Int = 0
        var modTime: Int = 0
        var posterUrl: String = ""
        var year: Int = 0
        var childCount: Int = 0
        var media: API.MediaItem? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.size = try from.decodeIfPresent(Int.self, forKey: .size) ?? 0
            self.modTime = try from.decodeIfPresent(Int.self, forKey: .modTime) ?? 0
            self.posterUrl = try from.decodeIfPresent(String.self, forKey: .posterUrl) ?? ""
            self.year = try from.decodeIfPresent(Int.self, forKey: .year) ?? 0
            self.childCount = try from.decodeIfPresent(Int.self, forKey: .childCount) ?? 0
            self.media = try from.decodeIfPresent(API.MediaItem.self, forKey: .media)
        }
    }

    /// vfs.MSShelf
    struct MSShelf: Codable, Hashable, Sendable {
        var view: API.MSItem = API.MSItem()
        var items: [API.MSItem] = []

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.view = try from.decodeIfPresent(API.MSItem.self, forKey: .view) ?? API.MSItem()
            self.items = try from.decodeIfPresent([API.MSItem].self, forKey: .items) ?? []
        }
    }

    /// vfs.MSLink
    struct MSLink: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var url: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.url = try from.decodeIfPresent(String.self, forKey: .url) ?? ""
        }
    }

    /// vfs.ItemPerson
    struct ItemPerson: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var role: String = ""
        var type: String = ""
        var imageUrl: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.role = try from.decodeIfPresent(String.self, forKey: .role) ?? ""
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.imageUrl = try from.decodeIfPresent(String.self, forKey: .imageUrl) ?? ""
        }
    }

    /// vfs.MSSource
    struct MSSource: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: String = ""
        var path: String = ""
        var container: String = ""
        var size: Int = 0
        var bitrate: Int = 0
        var streams: [API.MSStream] = []
        var streamUrl: String = ""
        var disc: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.path = try from.decodeIfPresent(String.self, forKey: .path) ?? ""
            self.container = try from.decodeIfPresent(String.self, forKey: .container) ?? ""
            self.size = try from.decodeIfPresent(Int.self, forKey: .size) ?? 0
            self.bitrate = try from.decodeIfPresent(Int.self, forKey: .bitrate) ?? 0
            self.streams = try from.decodeIfPresent([API.MSStream].self, forKey: .streams) ?? []
            self.streamUrl = try from.decodeIfPresent(String.self, forKey: .streamUrl) ?? ""
            self.disc = try from.decodeIfPresent(Bool.self, forKey: .disc) ?? false
        }
    }

    /// service.MetaPerson
    struct MetaPerson: Codable, Hashable, Sendable {
        var name: String = ""
        var role: String = ""
        var imageUrl: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.role = try from.decodeIfPresent(String.self, forKey: .role) ?? ""
            self.imageUrl = try from.decodeIfPresent(String.self, forKey: .imageUrl) ?? ""
        }
    }

    /// subfind.Result
    struct SubfindResult: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var source: String = ""
        var name: String = ""
        var ext: String = ""
        var lang: String = ""
        var durationSec: Double = 0
        var best: Bool = false
        var score: Double = 0

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
            self.name = try from.decodeIfPresent(String.self, forKey: .name) ?? ""
            self.ext = try from.decodeIfPresent(String.self, forKey: .ext) ?? ""
            self.lang = try from.decodeIfPresent(String.self, forKey: .lang) ?? ""
            self.durationSec = try from.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0
            self.best = try from.decodeIfPresent(Bool.self, forKey: .best) ?? false
            self.score = try from.decodeIfPresent(Double.self, forKey: .score) ?? 0
        }
    }

    /// lyrics.Line
    struct Line: Codable, Hashable, Sendable {
        var at: Double = 0
        var text: String = ""
        var sub: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.at = try from.decodeIfPresent(Double.self, forKey: .at) ?? 0
            self.text = try from.decodeIfPresent(String.self, forKey: .text) ?? ""
            self.sub = try from.decodeIfPresent(String.self, forKey: .sub) ?? ""
        }
    }

    /// skip.Segment
    struct Segment: Codable, Hashable, Sendable {
        var kind: String = ""
        var start: Double = 0
        var end: Double = 0
        var source: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.kind = try from.decodeIfPresent(String.self, forKey: .kind) ?? ""
            self.start = try from.decodeIfPresent(Double.self, forKey: .start) ?? 0
            self.end = try from.decodeIfPresent(Double.self, forKey: .end) ?? 0
            self.source = try from.decodeIfPresent(String.self, forKey: .source) ?? ""
        }
    }

    /// service.SkipPrefs
    struct SkipPrefs: Codable, Hashable, Sendable {
        var autoIntro: Bool = false
        var autoOutro: Bool = false
        var next: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.autoIntro = try from.decodeIfPresent(Bool.self, forKey: .autoIntro) ?? false
            self.autoOutro = try from.decodeIfPresent(Bool.self, forKey: .autoOutro) ?? false
            self.next = try from.decodeIfPresent(Bool.self, forKey: .next) ?? false
        }
    }

    /// service.PluginShaderInfo
    struct PluginShaderInfo: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: [String: String] = [:]
        var description: [String: String] = [:]
        var `for`: String = ""
        var on: Bool = false
        var failed: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent([String: String].self, forKey: .name) ?? [:]
            self.description = try from.decodeIfPresent([String: String].self, forKey: .description) ?? [:]
            self.`for` = try from.decodeIfPresent(String.self, forKey: .`for`) ?? ""
            self.on = try from.decodeIfPresent(Bool.self, forKey: .on) ?? false
            self.failed = try from.decodeIfPresent(Bool.self, forKey: .failed) ?? false
        }
    }

    /// service.PluginItem
    struct PluginItem: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: [String: String] = [:]

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent([String: String].self, forKey: .name) ?? [:]
        }
    }

    /// service.PluginTheme
    struct PluginTheme: Codable, Hashable, Sendable, Identifiable {
        var id: String = ""
        var name: [String: String] = [:]
        var light: API.Colors = API.Colors()
        var dark: API.Colors = API.Colors()

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try from.decodeIfPresent(String.self, forKey: .id) ?? ""
            self.name = try from.decodeIfPresent([String: String].self, forKey: .name) ?? [:]
            self.light = try from.decodeIfPresent(API.Colors.self, forKey: .light) ?? API.Colors()
            self.dark = try from.decodeIfPresent(API.Colors.self, forKey: .dark) ?? API.Colors()
        }
    }

    /// vfs.MSStream
    struct MSStream: Codable, Hashable, Sendable {
        var type: String = ""
        var index: Int = 0
        var codec: String = ""
        var profile: String = ""
        var title: String = ""
        var displayTitle: String = ""
        var language: String = ""
        var width: Int = 0
        var height: Int = 0
        var bitDepth: Int = 0
        var bitRate: Int = 0
        var frameRate: Double = 0
        var aspectRatio: String = ""
        var videoRange: String = ""
        var videoRangeType: String = ""
        var colorPrimaries: String = ""
        var colorTransfer: String = ""
        var colorSpace: String = ""
        var dvProfile: Int = 0
        var channels: Int = 0
        var channelLayout: String = ""
        var sampleRate: Int = 0
        var isDefault: Bool = false
        var isForced: Bool = false
        var isExternal: Bool = false

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.type = try from.decodeIfPresent(String.self, forKey: .type) ?? ""
            self.index = try from.decodeIfPresent(Int.self, forKey: .index) ?? 0
            self.codec = try from.decodeIfPresent(String.self, forKey: .codec) ?? ""
            self.profile = try from.decodeIfPresent(String.self, forKey: .profile) ?? ""
            self.title = try from.decodeIfPresent(String.self, forKey: .title) ?? ""
            self.displayTitle = try from.decodeIfPresent(String.self, forKey: .displayTitle) ?? ""
            self.language = try from.decodeIfPresent(String.self, forKey: .language) ?? ""
            self.width = try from.decodeIfPresent(Int.self, forKey: .width) ?? 0
            self.height = try from.decodeIfPresent(Int.self, forKey: .height) ?? 0
            self.bitDepth = try from.decodeIfPresent(Int.self, forKey: .bitDepth) ?? 0
            self.bitRate = try from.decodeIfPresent(Int.self, forKey: .bitRate) ?? 0
            self.frameRate = try from.decodeIfPresent(Double.self, forKey: .frameRate) ?? 0
            self.aspectRatio = try from.decodeIfPresent(String.self, forKey: .aspectRatio) ?? ""
            self.videoRange = try from.decodeIfPresent(String.self, forKey: .videoRange) ?? ""
            self.videoRangeType = try from.decodeIfPresent(String.self, forKey: .videoRangeType) ?? ""
            self.colorPrimaries = try from.decodeIfPresent(String.self, forKey: .colorPrimaries) ?? ""
            self.colorTransfer = try from.decodeIfPresent(String.self, forKey: .colorTransfer) ?? ""
            self.colorSpace = try from.decodeIfPresent(String.self, forKey: .colorSpace) ?? ""
            self.dvProfile = try from.decodeIfPresent(Int.self, forKey: .dvProfile) ?? 0
            self.channels = try from.decodeIfPresent(Int.self, forKey: .channels) ?? 0
            self.channelLayout = try from.decodeIfPresent(String.self, forKey: .channelLayout) ?? ""
            self.sampleRate = try from.decodeIfPresent(Int.self, forKey: .sampleRate) ?? 0
            self.isDefault = try from.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
            self.isForced = try from.decodeIfPresent(Bool.self, forKey: .isForced) ?? false
            self.isExternal = try from.decodeIfPresent(Bool.self, forKey: .isExternal) ?? false
        }
    }

    /// plugin.Colors
    struct Colors: Codable, Hashable, Sendable {
        var accent: String = ""
        var window: String = ""
        var canvas: String = ""
        var raised: String = ""
        var sunken: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let from = try decoder.container(keyedBy: CodingKeys.self)
            self.accent = try from.decodeIfPresent(String.self, forKey: .accent) ?? ""
            self.window = try from.decodeIfPresent(String.self, forKey: .window) ?? ""
            self.canvas = try from.decodeIfPresent(String.self, forKey: .canvas) ?? ""
            self.raised = try from.decodeIfPresent(String.self, forKey: .raised) ?? ""
            self.sunken = try from.decodeIfPresent(String.self, forKey: .sunken) ?? ""
        }
    }

}

nonisolated extension API {
    enum Events {}
}

nonisolated extension API.Events {
    static let accountSwitched = BackendEvent<API.BackendStatePayload>("myplayergo:account-switched")
    static let accountSynced = BackendEvent<API.AccountSyncState>("myplayergo:account-synced")
    static let audioLevel = BackendEvent<Double>("myplayergo:audio-level")
    static let danmaku = BackendEvent<API.DanmakuState>("myplayergo:danmaku")
    static let dataDir = BackendEvent<API.DataDirProgress>("myplayergo:datadir")
    static let downloads = BackendEvent<API.DownloadsState>("myplayergo:downloads")
    static let driveSignIn = BackendEvent<API.DriveSignIn>("myplayergo:drive-signin")
    static let extensionProgress = BackendEvent<API.ExtensionProgress>("myplayergo:extension-progress")
    static let extensions = BackendEvent<[API.ExtensionItem]>("myplayergo:extensions")
    static let historyUpdated = BackendEvent<[API.HistoryEntry]>("myplayergo:history-updated")
    static let hostCommand = BackendEvent<API.HostCommand>("mpg:command")
    static let hostLoad = BackendEvent<API.HostMedia>("mpg:load")
    static let hostStopped = BackendEvent<Bool>("mpg:stopped")
    static let iptvChanged = BackendEvent<Int>("myplayergo:iptv-changed")
    static let iptvLive = BackendEvent<API.IptvLiveState>("myplayergo:iptv-live")
    static let meta = BackendEvent<API.MetaChange>("myplayergo:meta")
    static let nowPlaying = BackendEvent<API.NowPlaying>("myplayergo:now-playing")
    static let playerDefaults = BackendEvent<API.PlayerDefaults>("myplayergo:player-defaults")
    static let playerPrefs = BackendEvent<API.PlayerPrefsState>("myplayergo:player-prefs")
    static let players = BackendEvent<[API.InstancePlayer]>("myplayergo:players")
    static let playlist = BackendEvent<API.PlaylistState>("myplayergo:playlist")
    static let plugins = BackendEvent<[API.PluginInfo]>("myplayergo:plugins")
    static let scrape = BackendEvent<API.Status>("myplayergo:scrape")
    static let searchIndex = BackendEvent<Int>("myplayergo:search-index")
    static let serverStatus = BackendEvent<[API.ServerStatus]>("myplayergo:server-status")
    static let settingsChanged = BackendEvent<API.SettingsState>("myplayergo:settings-changed")
    static let skipInfo = BackendEvent<API.SkipInfo>("myplayergo:skip-info")
    static let speech = BackendEvent<API.SpeechState>("myplayergo:speech")
    static let speedTest = BackendEvent<API.SpeedTestProgress>("myplayergo:speedtest")
    static let subSync = BackendEvent<API.SubSyncState>("myplayergo:sub-sync")
    static let subTrans = BackendEvent<API.SubTransState>("myplayergo:sub-translate")
    static let ticketOpen = BackendEvent<API.TicketOpen>("myplayergo:ticket-open")
    static let ticketPrompt = BackendEvent<API.TicketPrompt>("myplayergo:ticket-prompt")
    static let ticketsChanged = BackendEvent<Int>("myplayergo:tickets-changed")
    static let watchedUpdated = BackendEvent<[String]>("myplayergo:watched-updated")
}

// MARK: - Calls

nonisolated extension Backend {
    /// AccountAddFromCloud downloads an account of loc's folder as a new
    /// account on this PC (从云端添加) and switches to it. An account with an
    /// 账户密码 needs it: a wrong one fails before anything is saved; with the
    /// right one its servers sign in with the first sync.
    @discardableResult func accountAddFromCloud(_ loc: API.LocalProfile, remoteID: String, pass: String) async throws -> API.BackendStatePayload { try await call("AccountAddFromCloud", [loc, remoteID, pass]) }

    /// AccountCloudDisable turns a cloud account back into a local one (停止云
    /// 同步): its data stays here, its file in the folder is left alone, and
    /// this PC forgets the password's key. The folder stays filled in for later.
    @discardableResult func accountCloudDisable(_ id: String) async throws -> API.BackendStatePayload { try await call("AccountCloudDisable", [id]) }

    /// AccountCloudEnable makes the active account a cloud account in loc's
    /// folder, or moves it to another folder. mode "new" uploads it as a new
    /// account (with username, when given, as its 用户名: 另存为新账户), which
    /// fails when the folder already has an account of that username; "merge"
    /// joins the folder's account of its username. A sync follows (how it went
    /// is on the account).
    @discardableResult func accountCloudEnable(_ loc: API.LocalProfile, mode: String, username: String) async throws -> API.BackendStatePayload { try await call("AccountCloudEnable", [loc, mode, username]) }

    /// AccountCreate adds a local account and switches to it (添加账户):
    /// copyPrefs gives it this account's preferences (从当前账户复制设置),
    /// otherwise it starts from the defaults (从头开始).
    @discardableResult func accountCreate(_ p: API.LocalProfile, copyPrefs: Bool) async throws -> API.BackendStatePayload { try await call("AccountCreate", [p, copyPrefs]) }

    /// AccountListRemote lists the accounts already in a sync folder, so a PC
    /// can join one.
    @discardableResult func accountListRemote(_ p: API.LocalProfile) async throws -> [API.RemoteAccount] { try await call("AccountListRemote", [p]) }

    /// AccountNameDefault is the first 创建账户: the default account (which has
    /// held everything since the first launch) gets a name, a username and an
    /// avatar, and accounts become visible.
    @discardableResult func accountNameDefault(_ p: API.LocalProfile) async throws -> API.BackendStatePayload { try await call("AccountNameDefault", [p]) }

    /// AccountPasswordEnter gives this PC the active account's 账户密码 (set on
    /// another PC): a wrong one fails with nothing saved; the right one lets the
    /// sync that follows sign the servers in.
    @discardableResult func accountPasswordEnter(_ pass: String) async throws -> API.SyncResult { try await call("AccountPasswordEnter", [pass]) }

    /// AccountPasswordSet sets, changes or removes the active cloud account's
    /// 账户密码. Without one, next becomes it. With one, current must open it;
    /// then next replaces it (the logins are sealed again with the new key and
    /// the other PCs ask for it) or, empty, removes it (the logins leave the
    /// file; every PC keeps its own). A sync follows. The passwords are used
    /// here only: never stored, logged or sent.
    @discardableResult func accountPasswordSet(_ current: String, next: String) async throws -> API.SyncResult { try await call("AccountPasswordSet", [current, next]) }

    /// AccountRemove deletes an account and its folder on this PC (删除账户).
    /// deleteCloud also deletes its file in the sync folder; otherwise the
    /// cloud copy stays and another PC (or a new account here) can join it.
    /// Removing the active account switches to another one first.
    @discardableResult func accountRemove(_ id: String, deleteCloud: Bool) async throws -> API.BackendStatePayload { try await call("AccountRemove", [id, deleteCloud]) }

    /// AccountSignIn signs this PC in to an account of loc's folder. mode "":
    /// when the active account is still empty (a fresh install), it becomes the
    /// cloud account (its identity, and every item from the cloud), so the PC
    /// has one account rather than an empty one beside the signed-in one; when
    /// it has data, nothing changes and Ask is set. "merge": the active account
    /// joins the cloud account, records merged item by item (as 合并). "new":
    /// added as another account (从云端添加), which is also what a cloud account
    /// being active means. A wrong 账户密码 fails before anything else.
    @discardableResult func accountSignIn(_ loc: API.LocalProfile, remoteID: String, pass: String, mode: String) async throws -> API.SignInResult { try await call("AccountSignIn", [loc, remoteID, pass, mode]) }

    /// AccountSwitch makes another account the active one.
    @discardableResult func accountSwitch(_ id: String) async throws -> API.BackendStatePayload { try await call("AccountSwitch", [id]) }

    /// AccountSyncNow syncs the active account (立即同步).
    @discardableResult func accountSyncNow() async throws -> API.SyncResult { try await call("AccountSyncNow", []) }

    /// AccountTestSync checks a sync folder before it is saved.
    @discardableResult func accountTestSync(_ p: API.LocalProfile) async throws -> API.TestResult { try await call("AccountTestSync", [p]) }

    @discardableResult func addFontFolder(_ folderPath: String) async throws -> API.FontFolder { try await call("AddFontFolder", [folderPath]) }

    /// AddToStartMenu gives a portable copy its entry in the Start menu, once
    /// (an installed one has the installer's): the system's media controls take
    /// the app's name and icon from there. start-entry in the data folder says
    /// it was done, so that an entry the user deletes stays deleted.
    func addToStartMenu() async throws { try await run("AddToStartMenu", []) }

    @discardableResult func appInfo() async throws -> API.AppInfo { try await call("AppInfo", []) }

    /// AudioOutputs is the choice and what there is to choose from.
    @discardableResult func audioOutputs() async throws -> API.AudioOutput { try await call("AudioOutputs", []) }

    /// BrowseServer scans a server for the library wall.
    @discardableResult func browseServer(_ serverID: String, _ arg1: String) async throws -> [API.MediaItem] { try await call("BrowseServer", [serverID, arg1]) }

    /// ClearFrameThumbs empties the cache.
    func clearFrameThumbs() async throws { try await run("ClearFrameThumbs", []) }

    /// DanmakuComments returns the playing film's comments, sorted by time.
    @discardableResult func danmakuComments() async throws -> [API.Comment] { try await call("DanmakuComments", []) }

    /// DanmakuEpisodesOf lists the episodes of a title found.
    @discardableResult func danmakuEpisodesOf(_ bangumi: String) async throws -> API.DanmakuEpisodes { try await call("DanmakuEpisodesOf", [bangumi]) }

    /// DanmakuGet returns the state.
    @discardableResult func danmakuGet() async throws -> API.DanmakuState { try await call("DanmakuGet", []) }

    /// DanmakuOpenFile has the user pick an XML or ASS file for the playing film.
    func danmakuOpenFile() async throws { try await run("DanmakuOpenFile", []) }

    /// DanmakuPick takes an episode of a title found for the playing film; the
    /// show's other episodes then come from the same title.
    func danmakuPick(_ bangumi: String, e: API.Episode) async throws { try await run("DanmakuPick", [bangumi, e]) }

    /// DanmakuReload asks the server again.
    func danmakuReload() async throws { try await run("DanmakuReload", []) }

    /// DanmakuSearch looks for titles (换一个).
    @discardableResult func danmakuSearch(_ query: String) async throws -> [API.Anime] { try await call("DanmakuSearch", [query]) }

    /// DanmakuSetOffset shifts the film's comments (positive: later).
    func danmakuSetOffset(_ ms: Int) async throws { try await run("DanmakuSetOffset", [ms]) }

    /// DanmakuSetOn switches 弹幕 on or off.
    func danmakuSetOn(_ on: Bool) async throws { try await run("DanmakuSetOn", [on]) }

    /// DanmakuSetServer checks an address by a search and keeps it ("" removes
    /// it). What plays gets its comments at once.
    func danmakuSetServer(_ addr: String) async throws { try await run("DanmakuSetServer", [addr]) }

    /// DanmakuSetStyle changes how they look.
    func danmakuSetStyle(_ s: API.DanmakuStyle) async throws { try await run("DanmakuSetStyle", [s]) }

    /// DeleteServer removes a server. The one the account syncs through takes
    /// the account's cloud sync with it (the page asks first).
    func deleteServer(_ id: String) async throws { try await run("DeleteServer", [id]) }

    /// DownloadCancel stops a download and deletes what it wrote.
    func downloadCancel(_ id: String) async throws { try await run("DownloadCancel", [id]) }

    /// DownloadDelete deletes a download's files (and the folders they leave
    /// empty inside the download folder).
    func downloadDelete(_ id: String) async throws { try await run("DownloadDelete", [id]) }

    /// DownloadFiles lists the videos of a finished folder download.
    @discardableResult func downloadFiles(_ id: String) async throws -> [API.DownloadFile] { try await call("DownloadFiles", [id]) }

    /// DownloadPause pauses a download, keeping what it has.
    func downloadPause(_ id: String) async throws { try await run("DownloadPause", [id]) }

    /// DownloadResume continues a paused download, or retries a failed one.
    func downloadResume(_ id: String) async throws { try await run("DownloadResume", [id]) }

    /// DownloadsEstimate sizes requests for the confirm sheet (folders are
    /// walked to add up their files).
    @discardableResult func downloadsEstimate(_ reqs: [API.DownloadRequest]) async throws -> API.DownloadEstimate { try await call("DownloadsEstimate", [reqs]) }

    /// DownloadsGet returns every download.
    @discardableResult func downloadsGet() async throws -> API.DownloadsState { try await call("DownloadsGet", []) }

    /// DownloadsPauseAll pauses every download.
    func downloadsPauseAll() async throws { try await run("DownloadsPauseAll", []) }

    /// DownloadsResumeAll continues every paused (or failed) download.
    func downloadsResumeAll() async throws { try await run("DownloadsResumeAll", []) }

    /// DownloadsStart queues downloads; ones already queued or done are skipped.
    @discardableResult func downloadsStart(_ reqs: [API.DownloadRequest]) async throws -> API.DownloadsState { try await call("DownloadsStart", [reqs]) }

    @discardableResult func exportConfig() async throws -> String { try await call("ExportConfig", []) }

    /// ExtensionCancel stops an extension's download; what has arrived stays for
    /// the next time.
    func extensionCancel(_ id: String) async throws { try await run("ExtensionCancel", [id]) }

    /// ExtensionCatalog reads the catalogue (cached for a few minutes; refresh
    /// reads it again) and says which installed extensions have an update.
    @discardableResult func extensionCatalog(_ refresh: Bool) async throws -> API.ExtCatalog { try await call("ExtensionCatalog", [refresh]) }

    /// ExtensionInstall downloads an extension (or its newer version), checks it
    /// and puts it in place; it returns the updated list. Progress arrives as
    /// ExtensionProgressEvent.
    @discardableResult func extensionInstall(_ id: String) async throws -> [API.ExtensionItem] { try await call("ExtensionInstall", [id]) }

    /// ExtensionStatus is the download of id in flight (Phase "" for none).
    @discardableResult func extensionStatus(_ id: String) async throws -> API.ExtensionProgress { try await call("ExtensionStatus", [id]) }

    /// ExtensionUninstall removes a downloaded extension's files (the bundled
    /// copy of an older build too); it returns the updated list.
    @discardableResult func extensionUninstall(_ id: String) async throws -> [API.ExtensionItem] { try await call("ExtensionUninstall", [id]) }

    /// FolderCover looks into one folder of the browser for its poster and the
    /// film it is about (a film kept in a folder of its own). The pages ask for
    /// the folders on screen, a few at a time. fresh reads the disk again.
    @discardableResult func folderCover(_ kind: String, id: String, path: String, fresh: Bool) async throws -> API.FolderCoverView { try await call("FolderCover", [kind, id, path, fresh]) }

    /// FolderEpisodes lists every episode of a show's folder, for its page.
    @discardableResult func folderEpisodes(_ kind: String, id: String, path: String) async throws -> [API.FolderEpisode] { try await call("FolderEpisodes", [kind, id, path]) }

    /// FrameThumbCacheInfo reports the cache's size, for settings.
    @discardableResult func frameThumbCacheInfo() async throws -> API.FrameCacheInfo { try await call("FrameThumbCacheInfo", []) }

    /// GetCachedLibrary returns the library as last indexed, at once, while a
    /// fresh scan runs; its gateway URLs are moved to this run's gateway.
    @discardableResult func getCachedLibrary() async throws -> [API.MediaItem] { try await call("GetCachedLibrary", []) }

    /// GetNowPlaying returns the mini player's state for a page that just loaded.
    @discardableResult func getNowPlaying() async throws -> API.NowPlaying { try await call("GetNowPlaying", []) }

    @discardableResult func getState() async throws -> API.BackendStatePayload { try await call("GetState", []) }

    /// HostClose ends playback: the progress is saved and reported.
    func hostClose() async throws { try await run("HostClose", []) }

    /// HostDiscFiles lists a Blu-ray folder: paths relative to it, and sizes.
    @discardableResult func hostDiscFiles(_ serverID: String, path: String) async throws -> [API.HostDiscFile] { try await call("HostDiscFiles", [serverID, path]) }

    /// HostForeground is called when the app comes back: iOS may have ended the
    /// sockets of a suspended app, the gateway's listener among them.
    func hostForeground() async throws { try await run("HostForeground", []) }

    /// HostMetaBlocked are those of keys whose match the user took away.
    @discardableResult func hostMetaBlocked(_ keys: [String]) async throws -> [String] { try await call("HostMetaBlocked", [keys]) }

    /// HostNetworkChanged is called when the phone is in another network, or was
    /// suspended: connections from before are dead without saying so.
    func hostNetworkChanged() async throws { try await run("HostNetworkChanged", []) }

    /// HostPicture is where the app reads a picture whole: of a share, beside a
    /// film, or a still (an address of the gateway already).
    @discardableResult func hostPicture(_ serverID: String, path: String) async throws -> String { try await call("HostPicture", [serverID, path]) }

    /// HostPlay is PlayMedia for the Swift player: discs and shares are read by
    /// the player through the backend itself, and the folder listing for
    /// subtitles doesn't hold up the start.
    func hostPlay(_ req: API.PlayRequest) async throws { try await run("HostPlay", [req]) }

    /// HostRequest is what plays.
    @discardableResult func hostRequest() async throws -> API.PlayRequest { try await call("HostRequest", []) }

    /// HostSaveProgress saves where playback is, as the app goes to the
    /// background.
    func hostSaveProgress() async throws { try await run("HostSaveProgress", []) }

    /// HostSetQueue says whether something comes before and after what plays. The
    /// queue is the app's own; the list here only has its places, so that skipping
    /// the credits knows of a next episode.
    func hostSetQueue(_ hasPrev: Bool, hasNext: Bool) async throws { try await run("HostSetQueue", [hasPrev, hasNext]) }

    /// HostSideSubtitles are the subtitle files next to the film playing
    /// (addresses of this run's gateway).
    @discardableResult func hostSideSubtitles() async throws -> [String] { try await call("HostSideSubtitles", []) }

    /// HostState takes the player's state (a JSON object with mpv.LiveSnapshot's
    /// names, only what changed). fast: only the clock moved.
    func hostState(_ patch: JSONValue, fast: Bool) async throws { try await run("HostState", [patch, fast]) }

    /// HostVoid makes a HostPlay still at work give up: a channel was chosen.
    func hostVoid() async throws { try await run("HostVoid", []) }

    /// HostWarm reads the start and the end (where many files have their index)
    /// of what plays next into the cache, so that it starts at once.
    func hostWarm(_ serverID: String, path: String) async throws { try await run("HostWarm", [serverID, path]) }

    @discardableResult func importConfig() async throws -> API.BackendStatePayload { try await call("ImportConfig", []) }

    /// IptvChannelInfo is one channel with what is on (the player's live bar).
    @discardableResult func iptvChannelInfo(_ id: String) async throws -> API.ChannelView { try await call("IptvChannelInfo", [id]) }

    /// IptvContextChannels lists the channels of the list the playing channel
    /// was picked in (the player's channel card).
    @discardableResult func iptvContextChannels() async throws -> [API.ChannelView] { try await call("IptvContextChannels", []) }

    /// IptvGetData lists the sources and channels with what is on now and next;
    /// playlists and guides past their refresh time reload in the background.
    @discardableResult func iptvGetData() async throws -> API.IptvData { try await call("IptvGetData", []) }

    /// IptvGuide lists a channel's programmes from the one on now (at most n).
    @discardableResult func iptvGuide(_ id: String, n: Int) async throws -> [API.Programme] { try await call("IptvGuide", [id, n]) }

    /// IptvLiveRetry reconnects at once, with a fresh count (the live bar's
    /// retry button after the reconnects gave up).
    func iptvLiveRetry() async throws { try await run("IptvLiveRetry", []) }

    /// IptvLiveState reports the live channel's reconnect state (a player page
    /// that just loaded).
    @discardableResult func iptvLiveState() async throws -> API.IptvLiveState { try await call("IptvLiveState", []) }

    /// IptvLogoTone says how a channel logo's ink reads ("light", "dark",
    /// "opaque", "mixed"; "" unknown), so the page picks the tile behind it.
    /// The page asks once per logo and keeps the answer.
    @discardableResult func iptvLogoTone(_ url: String) async throws -> String { try await call("IptvLogoTone", [url]) }

    /// IptvPickPlaylistFile asks for a local M3U file.
    @discardableResult func iptvPickPlaylistFile() async throws -> String { try await call("IptvPickPlaylistFile", []) }

    /// IptvPlay plays a channel. group is the list it was picked in, which
    /// channel up/down steps through: "" all, "fav:", "recent:", or
    /// "grp:<sourceId>\x00<group>".
    @discardableResult func iptvPlay(_ id: String, group: String) async throws -> API.LiveSnapshot { try await call("IptvPlay", [id, group]) }

    /// IptvPlayAdjacent switches the player to the next (1) or previous (-1)
    /// channel of the list the current one was picked in.
    @discardableResult func iptvPlayAdjacent(_ dir: Int) async throws -> API.Channel { try await call("IptvPlayAdjacent", [dir]) }

    /// IptvPlayNumber switches to the channel with that number (typed digits).
    @discardableResult func iptvPlayNumber(_ n: Int) async throws -> API.Channel { try await call("IptvPlayNumber", [n]) }

    /// IptvRefresh reloads a playlist and its guide ("" = all).
    func iptvRefresh(_ id: String) async throws { try await run("IptvRefresh", [id]) }

    /// IptvRemoveSource deletes a playlist and what was kept of it.
    func iptvRemoveSource(_ id: String) async throws { try await run("IptvRemoveSource", [id]) }

    /// IptvSaveSource adds (no id) or edits a playlist and loads it. An edited
    /// playlist that fails to load is kept (with its error) so it can be fixed;
    /// a new one is not added.
    @discardableResult func iptvSaveSource(_ src: API.Source) async throws -> API.Source { try await call("IptvSaveSource", [src]) }

    /// IptvSetFavorite adds or removes a favourite channel.
    @discardableResult func iptvSetFavorite(_ id: String, on: Bool) async throws -> [String] { try await call("IptvSetFavorite", [id, on]) }

    /// ListDirectory lists one folder of a server for the browser.
    @discardableResult func listDirectory(_ serverID: String, path: String) async throws -> API.Listing { try await call("ListDirectory", [serverID, path]) }

    /// ListLocalDirectory lists a folder of a local shortcut.
    @discardableResult func listLocalDirectory(_ shortcutID: String, path: String) async throws -> API.Listing { try await call("ListLocalDirectory", [shortcutID, path]) }

    /// MSContinue returns the home page's rows that change with playback.
    @discardableResult func msContinue(_ serverID: String) async throws -> API.MSContinue { try await call("MSContinue", [serverID]) }

    /// MSCounts returns how much a media server holds (films, series, episodes).
    @discardableResult func msCounts(_ serverID: String) async throws -> API.MSCounts { try await call("MSCounts", [serverID]) }

    /// MSEpisodes lists a season's episodes.
    @discardableResult func msEpisodes(_ serverID: String, seriesID: String, seasonID: String) async throws -> [API.MSItem] { try await call("MSEpisodes", [serverID, seriesID, seasonID]) }

    /// MSGenres lists a library's genres.
    @discardableResult func msGenres(_ serverID: String, parentID: String) async throws -> [String] { try await call("MSGenres", [serverID, parentID]) }

    /// MSHome returns a media server's home page.
    @discardableResult func msHome(_ serverID: String) async throws -> API.MSHome { try await call("MSHome", [serverID]) }

    /// MSItem returns one item.
    @discardableResult func msItem(_ serverID: String, id: String) async throws -> API.MSItem { try await call("MSItem", [serverID, id]) }

    /// MSItems runs a query against a media server.
    @discardableResult func msItems(_ serverID: String, q: API.MSQuery) async throws -> API.MSPage { try await call("MSItems", [serverID, q]) }

    /// MSLatest returns the newest items of the libraries ids, in their order.
    @discardableResult func msLatest(_ serverID: String, ids: [String]) async throws -> [[API.MSItem]] { try await call("MSLatest", [serverID, ids]) }

    /// MSNextUp is the next episode of a series, or null.
    @discardableResult func msNextUp(_ serverID: String, seriesID: String) async throws -> API.MSItem? { try await call("MSNextUp", [serverID, seriesID]) }

    /// MSPerson returns an actor's or a director's page.
    @discardableResult func msPerson(_ serverID: String, id: String) async throws -> API.MSPerson { try await call("MSPerson", [serverID, id]) }

    /// MSSeasons lists a series' seasons.
    @discardableResult func msSeasons(_ serverID: String, seriesID: String) async throws -> [API.MSItem] { try await call("MSSeasons", [serverID, seriesID]) }

    /// MSSetFavorite adds an item to the server's favourites or removes it.
    func msSetFavorite(_ serverID: String, id: String, fav: Bool) async throws { try await run("MSSetFavorite", [serverID, id, fav]) }

    /// MSSetPlayed marks an item watched or unwatched on the server.
    func msSetPlayed(_ serverID: String, id: String, played: Bool) async throws { try await run("MSSetPlayed", [serverID, id, played]) }

    /// MSSimilar lists items like this one.
    @discardableResult func msSimilar(_ serverID: String, id: String) async throws -> [API.MSItem] { try await call("MSSimilar", [serverID, id]) }

    /// MSUser returns the signed-in user of a media server (name and avatar).
    @discardableResult func msUser(_ serverID: String) async throws -> API.MSUser { try await call("MSUser", [serverID]) }

    /// MSViewCounts returns how much each of the libraries views holds.
    @discardableResult func msViewCounts(_ serverID: String, views: [API.MSViewCount]) async throws -> [API.MSViewCount] { try await call("MSViewCounts", [serverID, views]) }

    /// MediaFacts reads the containers of a server's files (at most a few at a
    /// time) and returns, by path, the dynamic range they declare. Files that
    /// don't say are left out.
    @discardableResult func mediaFacts(_ serverID: String, paths: [String]) async throws -> [String: API.VideoFacts] { try await call("MediaFacts", [serverID, paths]) }

    /// MediaServerDetail returns a Jellyfin/Emby item's details for its page.
    @discardableResult func mediaServerDetail(_ serverID: String, itemID: String) async throws -> API.ItemDetail { try await call("MediaServerDetail", [serverID, itemID]) }

    /// MetaApply matches a file by hand (kept: never re-matched automatically).
    /// source is the candidate's source ("" = TMDB).
    @discardableResult func metaApply(_ key: String, source: String, kind: String, id: Int, season: Int, episode: Int) async throws -> API.MetaView { try await call("MetaApply", [key, source, kind, id, season, episode]) }

    /// MetaBackdrop is the address of a match's backdrop at its original size
    /// (fetched on the first call), or "" when there is none better.
    @discardableResult func metaBackdrop(_ key: String) async throws -> String { try await call("MetaBackdrop", [key]) }

    /// MetaCacheInfo reports the scraped data's size on disk.
    @discardableResult func metaCacheInfo() async throws -> [String: Int] { try await call("MetaCacheInfo", []) }

    /// MetaCancel takes a file's match away and leaves it unmatched (取消匹配).
    func metaCancel(_ key: String) async throws { try await run("MetaCancel", [key]) }

    /// MetaClear deletes every match and cached picture.
    func metaClear() async throws { try await run("MetaClear", []) }

    /// MetaClearMisses forgets which files found no match, so they are tried
    /// again; it returns how many there were.
    @discardableResult func metaClearMisses() async throws -> Int { try await call("MetaClearMisses", []) }

    /// MetaForget drops a file's match (it is matched again automatically
    /// when 自动刮削 is on).
    func metaForget(_ key: String) async throws { try await run("MetaForget", [key]) }

    /// MetaGuess is what a file name says, to fill the picker's search box.
    @discardableResult func metaGuess(_ name: String) async throws -> API.Guess { try await call("MetaGuess", [name]) }

    /// MetaLookup returns what is known about the files, and queues the rest
    /// for matching in the background (myplayergo:meta tells when they land).
    /// With 自动刮削 off only the NFOs and artwork next to them are read.
    @discardableResult func metaLookup(_ reqs: [API.MetaReq]) async throws -> [String: API.MetaView] { try await call("MetaLookup", [reqs]) }

    /// MetaPickImage asks for a picture file (a poster or backdrop of one's own).
    @discardableResult func metaPickImage() async throws -> String { try await call("MetaPickImage", []) }

    /// MetaPreview loads a candidate's details (artwork, genres, cast) for the
    /// confirm step, without matching anything to it.
    @discardableResult func metaPreview(_ source: String, kind: String, id: Int) async throws -> API.MetaView { try await call("MetaPreview", [source, kind, id]) }

    /// MetaProviders lists the metadata sources for the settings page: what
    /// each is good for, whether it needs a key and is ready, and whether a
    /// TMDB key is built in (never the key itself).
    @discardableResult func metaProviders() async throws -> [API.ProviderInfo] { try await call("MetaProviders", []) }

    /// MetaRescrape matches the files again (their user-edited data stays).
    /// It returns how many were queued.
    @discardableResult func metaRescrape(_ reqs: [API.MetaReq]) async throws -> Int { try await call("MetaRescrape", [reqs]) }

    /// MetaRescrapeAll matches every file the cache knows again (matched or
    /// not; the user's own data stays). It returns how many were queued.
    @discardableResult func metaRescrapeAll() async throws -> Int { try await call("MetaRescrapeAll", []) }

    /// MetaReset drops a file's match, the user's own data included, and
    /// matches it again automatically (恢复自动匹配).
    func metaReset(_ key: String, name: String) async throws { try await run("MetaReset", [key, name]) }

    /// MetaRetryFailed queues again the files that failed on a source error.
    @discardableResult func metaRetryFailed() async throws -> Int { try await call("MetaRetryFailed", []) }

    /// MetaSaveCustom stores the user's own data for a file (自定义信息); no
    /// automatic or re-scraping replaces it.
    @discardableResult func metaSaveCustom(_ key: String, c: API.Custom) async throws -> API.MetaView { try await call("MetaSaveCustom", [key, c]) }

    /// MetaScrapeFolder matches the videos in a folder and its sub-folders
    /// without adding it to the library. kind is "server" or "shortcut" (id is
    /// then the server's or the local shortcut's), path the browsing path.
    /// force re-matches files matched before (重新刮削).
    @discardableResult func metaScrapeFolder(_ kind: String, id: String, path: String, force: Bool) async throws -> API.ScrapeFolderResult { try await call("MetaScrapeFolder", [kind, id, path, force]) }

    /// MetaScrapeStatus reports the queue's progress.
    @discardableResult func metaScrapeStatus() async throws -> API.Status { try await call("MetaScrapeStatus", []) }

    /// MetaScrapeStop drops the queued files and cancels those running.
    func metaScrapeStop() async throws { try await run("MetaScrapeStop", []) }

    /// MetaSearch searches for the match picker. kind: "", "movie" or "tv";
    /// source: "" (every enabled source, merged by score) or one source id.
    @discardableResult func metaSearch(_ query: String, year: Int, kind: String, source: String) async throws -> [API.Candidate] { try await call("MetaSearch", [query, year, kind, source]) }

    /// MetaSetMirrors checks the addresses given and keeps them all, or none:
    /// the errors say which don't work (by field).
    @discardableResult func metaSetMirrors(_ m: API.MetaMirrors) async throws -> [String: String] { try await call("MetaSetMirrors", [m]) }

    /// MetaSuggest searches every enabled source for a file the way automatic
    /// matching sees it (both titles, year, kind, folder names).
    @discardableResult func metaSuggest(_ key: String, name: String) async throws -> API.MetaSuggestion { try await call("MetaSuggest", [key, name]) }

    /// MetaTestKey checks a TMDB key with one search, without saving it.
    func metaTestKey(_ key: String) async throws { try await run("MetaTestKey", [key]) }

    /// OnlineSubApply shows the subtitle found as id over the playing film at
    /// once, in place of one tried before; save keeps it as OnlineSubSave does.
    @discardableResult func onlineSubApply(_ id: String, save: Bool) async throws -> API.OnlineSubSaved { try await call("OnlineSubApply", [id, save]) }

    /// OnlineSubForget drops the subtitle the app keeps for the film (files
    /// next to it stay).
    func onlineSubForget(_ f: API.OnlineSubFilm) async throws { try await run("OnlineSubForget", [f]) }

    /// OnlineSubPlaying is the playing film, to look its subtitles up (no path:
    /// it takes none, a disc or a channel).
    @discardableResult func onlineSubPlaying() async throws -> API.OnlineSubFilm { try await call("OnlineSubPlaying", []) }

    /// OnlineSubSave keeps the subtitle found as id: next to the film when that
    /// can be written, else in the app.
    @discardableResult func onlineSubSave(_ f: API.OnlineSubFilm, id: String) async throws -> API.OnlineSubSaved { try await call("OnlineSubSave", [f, id]) }

    /// OnlineSubSearch looks for f's subtitles in one source (the page asks
    /// them all at once and shows each answer as it comes): under query, or
    /// under its title, then its original title when the first finds nothing.
    @discardableResult func onlineSubSearch(_ f: API.OnlineSubFilm, query: String, src: String) async throws -> API.OnlineSubFound { try await call("OnlineSubSearch", [f, query, src]) }

    /// OnlineSubSetSource switches a source on or off.
    func onlineSubSetSource(_ src: String, on: Bool) async throws { try await run("OnlineSubSetSource", [src, on]) }

    /// OnlineSubSources lists the sources.
    @discardableResult func onlineSubSources() async throws -> [API.OnlineSubSource] { try await call("OnlineSubSources", []) }

    /// OnlineSubState says what subtitles a film has besides those inside it.
    @discardableResult func onlineSubState(_ f: API.OnlineSubFilm) async throws -> API.OnlineSubState { try await call("OnlineSubState", [f]) }

    /// OnlineSubUse has the film play with the subtitle found as id, until the
    /// app is closed.
    func onlineSubUse(_ f: API.OnlineSubFilm, id: String) async throws { try await run("OnlineSubUse", [f, id]) }

    /// OpenExternal opens a web page (an item's IMDb or TMDB page) in the
    /// browser; only http(s) addresses.
    func openExternal(_ url: String) async throws { try await run("OpenExternal", [url]) }

    /// ParseServerAddress splits a pasted address into the editor's fields.
    @discardableResult func parseServerAddress(_ `protocol`: String, address: String) async throws -> API.MountServer { try await call("ParseServerAddress", [`protocol`, address]) }

    @discardableResult func pickFolder(_ title: String) async throws -> String { try await call("PickFolder", [title]) }

    @discardableResult func pickSubtitleFile() async throws -> String { try await call("PickSubtitleFile", []) }

    @discardableResult func pickVideoFile() async throws -> String { try await call("PickVideoFile", []) }

    /// PlayMediaFrom is PlayMedia for a file of the list the page shows, which
    /// becomes the playlist.
    @discardableResult func playMediaFrom(_ req: API.PlayRequest, list: [API.PlaylistItem]) async throws -> API.LiveSnapshot { try await call("PlayMediaFrom", [req, list]) }

    /// PlayerDisplay is the screen the player is on, for the pictures' readout.
    @discardableResult func playerDisplay() async throws -> API.Display? { try await call("PlayerDisplay", []) }

    /// PlayerFileRates reads the playing file's bit rates with MediaInfo, once
    /// per file. Playback comes first: only the headers are read (a full parse
    /// gives the same rates for 10 to 30 times the data), and from a network
    /// source only once the player has some seconds buffered.
    @discardableResult func playerFileRates() async throws -> API.FileRates { try await call("PlayerFileRates", []) }

    /// PlayerImageView lays out the picture the player shows.
    func playerImageView(_ v: API.ImageView) async throws { try await run("PlayerImageView", [v]) }

    /// PlayerLoopAB sets the loop's points in seconds (-1: none).
    func playerLoopAB(_ from: Double, to: Double) async throws { try await run("PlayerLoopAB", [from, to]) }

    /// PlayerLyrics looks for the playing song's words, once per song.
    @discardableResult func playerLyrics() async throws -> API.SongLyrics { try await call("PlayerLyrics", []) }

    /// PlayerMusicInfo reads the playing music file's tags and cover (once per
    /// file; later calls answer from memory). mpv's own metadata fills in what
    /// the tag reader can't parse (APE, WavPack, WMA tags).
    @discardableResult func playerMusicInfo() async throws -> API.MusicInfo { try await call("PlayerMusicInfo", []) }

    /// PlayerPrefs returns the player pages' settings.
    @discardableResult func playerPrefs() async throws -> API.PlayerPrefsState { try await call("PlayerPrefs", []) }

    /// PlayerPreviewEnabled reports whether the playing file gets scrub previews.
    @discardableResult func playerPreviewEnabled() async throws -> Bool { try await call("PlayerPreviewEnabled", []) }

    /// PlayerSetLyrics shows or hides the words on the music screen.
    func playerSetLyrics(_ on: Bool) async throws { try await run("PlayerSetLyrics", [on]) }

    /// PlayerSetMusicStyle turns the music screen to the record player ("") or
    /// the album's cover ("cover").
    func playerSetMusicStyle(_ style: String) async throws { try await run("PlayerSetMusicStyle", [style]) }

    /// PlayerShowNetSpeed sets whether the player's top bar keeps the network
    /// speed, and tells the player pages.
    func playerShowNetSpeed(_ on: Bool) async throws { try await run("PlayerShowNetSpeed", [on]) }

    /// PlayerSleep stops playback in minutes, at the file's end (-1), or never (0).
    func playerSleep(_ minutes: Int) async throws { try await run("PlayerSleep", [minutes]) }

    /// PlaylistAddNext puts files next, after those put there before.
    func playlistAddNext(_ items: [API.PlaylistItem]) async throws { try await run("PlaylistAddNext", [items]) }

    /// PlaylistGet is the list of what plays.
    @discardableResult func playlistGet() async throws -> API.PlaylistState { try await call("PlaylistGet", []) }

    /// PlaylistPlay plays the file at a place of the list, or of those put next.
    func playlistPlay(_ index: Int, next: Bool) async throws { try await run("PlaylistPlay", [index, next]) }

    /// PlaylistSetMode changes how the list goes on: key "auto" (films: the next
    /// one follows), "shuffle" or "repeat" ("", "all", "one").
    func playlistSetMode(_ key: String, on: Bool, `repeat`: String) async throws { try await run("PlaylistSetMode", [key, on, `repeat`]) }

    /// PlaylistSetNext takes the files put next in a new order, some perhaps
    /// left out: places in the old one.
    func playlistSetNext(_ places: [Int]) async throws { try await run("PlaylistSetNext", [places]) }

    /// PlaylistStep plays the previous (-1) or next (1) file.
    @discardableResult func playlistStep(_ dir: Int) async throws -> Bool { try await call("PlaylistStep", [dir]) }

    /// PlexServers lists the servers a Plex account can use, each with the
    /// address that answered from here.
    @discardableResult func plexServers(_ token: String) async throws -> [API.PlexServer] { try await call("PlexServers", [token]) }

    /// PlexSignInCheck reports the account once the sign-in is confirmed (an
    /// empty token while it waits).
    @discardableResult func plexSignInCheck(_ id: Int) async throws -> API.PlexAccount { try await call("PlexSignInCheck", [id]) }

    /// PlexSignInStart begins signing in with a Plex account: the page opens
    /// AuthURL in the browser and asks PlexSignInCheck until it is confirmed.
    @discardableResult func plexSignInStart() async throws -> API.PlexPin { try await call("PlexSignInStart", []) }

    /// ProxySet keeps the setting 网络代理: "" (the system's), "off" or "custom"
    /// with an address. A custom one must answer; else nothing is kept and the
    /// text says why.
    @discardableResult func proxySet(_ mode: String, address: String) async throws -> String { try await call("ProxySet", [mode, address]) }

    /// RescanAllSources is ScanAllSources for the user's own refresh: it also
    /// reads the servers whose folders aren't due yet (Rescan).
    @discardableResult func rescanAllSources() async throws -> [API.MediaItem] { try await call("RescanAllSources", []) }

    @discardableResult func rescanFontFolder(_ folderID: String) async throws -> API.FontFolder { try await call("RescanFontFolder", [folderID]) }

    func saveExtensions(_ exts: [API.ExtensionItem]) async throws { try await run("SaveExtensions", [exts]) }

    func saveFavorites(_ ids: [String]) async throws { try await run("SaveFavorites", [ids]) }

    func saveFontFolders(_ folders: [API.FontFolder]) async throws { try await run("SaveFontFolders", [folders]) }

    func saveHdrDefaults(_ h: API.HdrToneMappingSettings) async throws { try await run("SaveHdrDefaults", [h]) }

    func saveHistory(_ entries: [API.HistoryEntry]) async throws { try await run("SaveHistory", [entries]) }

    /// SavePins stores the folders pinned to the sidebar.
    func savePins(_ pins: [API.SidebarPin]) async throws { try await run("SavePins", [pins]) }

    func saveProfiles(_ profiles: [API.LocalProfile], activeID: String) async throws { try await run("SaveProfiles", [profiles, activeID]) }

    func saveServers(_ servers: [API.MountServer]) async throws { try await run("SaveServers", [servers]) }

    func saveSettings(_ s: API.SoftwareSettings) async throws { try await run("SaveSettings", [s]) }

    func saveShortcuts(_ shortcuts: [API.FolderShortcut]) async throws { try await run("SaveShortcuts", [shortcuts]) }

    /// SaveSidebarOrder stores the order of the sidebar's pinned servers and
    /// folders (the page's keys, as shown). Keys of items the page doesn't show
    /// (a folder of another system) keep their place after those; keys of
    /// items that are gone are dropped.
    func saveSidebarOrder(_ keys: [String]) async throws { try await run("SaveSidebarOrder", [keys]) }

    func saveSubtitleDefaults(_ s: API.SubtitleStyleSettings) async throws { try await run("SaveSubtitleDefaults", [s]) }

    @discardableResult func scanAllSources() async throws -> [API.MediaItem] { try await call("ScanAllSources", []) }

    @discardableResult func scanFolder(_ folderPath: String, shortcutID: String) async throws -> [API.MediaItem] { try await call("ScanFolder", [folderPath, shortcutID]) }

    /// SearchClearIndex empties the file-name index (it fills again as folders
    /// are browsed and crawled, unless indexing is off).
    func searchClearIndex() async throws { try await run("SearchClearIndex", []) }

    /// SearchFileIndex returns the names of files and folders known on the
    /// user's shares and local folders. The first call of a run starts the
    /// background crawl of the home-page and pinned folders (those not crawled
    /// within 12 hours), one folder at a time.
    @discardableResult func searchFileIndex(_ since: Int) async throws -> API.SearchFiles { try await call("SearchFileIndex", [since]) }

    /// SearchIndexCount is how many names the index holds.
    @discardableResult func searchIndexCount() async throws -> Int { try await call("SearchIndexCount", []) }

    /// SearchMetaAll lists every scraped match (titles, people, genres) so the
    /// search finds films whose cards were never shown. Reads the cache only.
    @discardableResult func searchMetaAll() async throws -> [API.SearchMeta] { try await call("SearchMetaAll", []) }

    /// SearchPrefs reads the search's preferences.
    @discardableResult func searchPrefs() async throws -> API.SearchPrefsData { try await call("SearchPrefs", []) }

    /// SearchRecrawl crawls the home-page and pinned folders again now.
    func searchRecrawl() async throws { try await run("SearchRecrawl", []) }

    /// SearchResolveFile returns the playable item of an indexed file: its
    /// folder is listed again (src: "srv:<id>" or "sc:<id>").
    @discardableResult func searchResolveFile(_ src: String, p: String) async throws -> API.MediaItem { try await call("SearchResolveFile", [src, p]) }

    /// SearchSavePrefs stores the search's preferences (at most 20 recent searches).
    func searchSavePrefs(_ p: API.SearchPrefsData) async throws { try await run("SearchSavePrefs", [p]) }

    /// ServerMakeFolder makes a folder on one of the active account's servers
    /// (新建文件夹 in the sync folder picker). path is as browsing names folders.
    func serverMakeFolder(_ serverID: String, path: String) async throws { try await run("ServerMakeFolder", [serverID, path]) }

    /// SetAudioOutput keeps the choice and plays by it.
    func setAudioOutput(_ device: String, passthrough: Bool) async throws { try await run("SetAudioOutput", [device, passthrough]) }

    /// SetWatched marks files watched or not (标记为已看 / 标记为未看). A media
    /// server's items are marked on the server instead (MSSetPlayed).
    func setWatched(_ items: [API.WatchedItem], on: Bool) async throws { try await run("SetWatched", [items, on]) }

    /// SettingsReset puts one scope of the settings back to its defaults
    /// ("appearance", "general", "playback", "subtitle", "hdr", "fonts",
    /// "library", "lab" or "all"; see store.ResetSettings for what each covers
    /// and what is never touched), tells the open windows, and returns the new
    /// state for the library window. "agent" (AI 接入, data/agent.json) is the
    /// only scope that touches the agent API and its token; "all" leaves it.
    @discardableResult func settingsReset(_ scope: String) async throws -> API.BackendStatePayload { try await call("SettingsReset", [scope]) }

    /// SkipInfo returns the playing file's skip info.
    @discardableResult func skipInfo() async throws -> API.SkipInfo { try await call("SkipInfo", []) }

    /// SkipPlayNext plays the next episode of the queue (the outro's 下一集);
    /// false when there is none.
    @discardableResult func skipPlayNext() async throws -> Bool { try await call("SkipPlayNext", []) }

    /// SpeechGet is the panel's state now.
    @discardableResult func speechGet() async throws -> API.SpeechState { try await call("SpeechGet", []) }

    /// SpeechOptions changes what is spoken and the language it is translated
    /// into ("": it isn't), with the original as well or not; a run that is on
    /// goes on with them. Language and original are 字幕翻译's own settings.
    @discardableResult func speechOptions(_ lang: String, into: String, both: Bool) async throws -> API.SpeechState { try await call("SpeechOptions", [lang, into, both]) }

    /// SpeechStart writes down what is said in the film playing.
    @discardableResult func speechStart() async throws -> API.SpeechState { try await call("SpeechStart", []) }

    /// SpeechStop ends it; the lines written so far stay selectable.
    @discardableResult func speechStop() async throws -> API.SpeechState { try await call("SpeechStop", []) }

    /// SpeedTestCancel stops a running test.
    func speedTestCancel() async throws { try await run("SpeedTestCancel", []) }

    /// SpeedTestStart measures how fast MyPlayerGO can read from a server: the
    /// round trip of a tiny read, then how much a few seconds of reading as the
    /// player does bring in. path is a file, or a folder (its
    /// largest video is used). Progress arrives as SpeedTestEvent; it returns
    /// the test's id.
    @discardableResult func speedTestStart(_ serverID: String, path: String, isFile: Bool) async throws -> Int { try await call("SpeedTestStart", [serverID, path, isFile]) }

    @discardableResult func stills(_ q: API.StillsReq) async throws -> [API.Still] { try await call("Stills", [q]) }

    func subSyncCancel() async throws { try await run("SubSyncCancel", []) }

    @discardableResult func subSyncGet() async throws -> API.SubSyncState { try await call("SubSyncGet", []) }

    func subSyncRestore() async throws { try await run("SubSyncRestore", []) }

    func subSyncStart(_ extend: Bool) async throws { try await run("SubSyncStart", [extend]) }

    /// SubTransGet is the panel's state now.
    @discardableResult func subTransGet() async throws -> API.SubTransState { try await call("SubTransGet", []) }

    /// SubTransOptions changes the target language and whether the original
    /// shows too, and applies them to a translation that is on.
    @discardableResult func subTransOptions(_ lang: String, both: Bool) async throws -> API.SubTransState { try await call("SubTransOptions", [lang, both]) }

    /// SubTransStart translates the selected subtitle (or, while a translation
    /// shows, the one it was made of) with the settings as they are.
    @discardableResult func subTransStart() async throws -> API.SubTransState { try await call("SubTransStart", []) }

    /// SubTransStop gives up a translation under way; what is done stays.
    @discardableResult func subTransStop() async throws -> API.SubTransState { try await call("SubTransStop", []) }

    /// SubTransTest translates one line with the settings given (the page's,
    /// perhaps not saved yet) and returns it.
    @discardableResult func subTransTest(_ s: API.SoftwareSettings) async throws -> String { try await call("SubTransTest", [s]) }

    /// SubtitleFonts lists the fonts the text subtitles can use: the common
    /// system fonts that are installed on this machine (Chinese ones first), then
    /// the families of the user's enabled font folders.
    @discardableResult func subtitleFonts() async throws -> [API.SubtitleFont] { try await call("SubtitleFonts", []) }

    /// TestServer checks a server's address and credentials (it need not be
    /// saved yet).
    @discardableResult func testServer(_ srv: API.MountServer) async throws -> API.TestResult { try await call("TestServer", [srv]) }

    /// TicketCue is asked by the player page as a film nears its end (the
    /// last 5 %, or its end credits): whether to offer the pass in the player.
    @discardableResult func ticketCue() async throws -> API.TicketCueResult { try await call("TicketCue", []) }

    /// TicketDelete removes a pass and its poster.
    func ticketDelete(_ id: String) async throws { try await run("TicketDelete", [id]) }

    /// TicketExportPNG saves a pass the page rendered (a PNG, base64) where the
    /// user picks.
    @discardableResult func ticketExportPNG(_ b64: String, name: String) async throws -> API.TicketExportResult { try await call("TicketExportPNG", [b64, name]) }

    /// TicketFetchImage reads an image (a poster of the gateway or the web) as
    /// a data URL, so a pass not yet saved can be drawn into a canvas.
    @discardableResult func ticketFetchImage(_ src: String) async throws -> String { try await call("TicketFetchImage", [src]) }

    /// TicketImageBase is where the page loads a pass's cached poster from.
    @discardableResult func ticketImageBase() async throws -> String { try await call("TicketImageBase", []) }

    /// TicketList returns the passes, newest first.
    @discardableResult func ticketList() async throws -> [API.Ticket] { try await call("TicketList", []) }

    /// TicketReveal brings the library window forward with a saved pass (the
    /// player's 查看, while the film plays on).
    func ticketReveal(_ id: String) async throws { try await run("TicketReveal", [id]) }

    /// TicketSave adds a pass (empty ID) or updates one (its rating, review,
    /// colour). posterURL is the poster to keep with a new pass (a gateway
    /// address); it is copied into data/tickets so the pass outlives caches and
    /// servers. An extra player hands it to the main process (the one writer).
    @discardableResult func ticketSave(_ t: API.Ticket, posterURL: String) async throws -> API.Ticket { try await call("TicketSave", [t, posterURL]) }

    /// UpdateCheck checks for a newer version now (检查更新): it only reports
    /// it, nothing is downloaded.
    @discardableResult func updateCheck() async throws -> API.UpdateState { try await call("UpdateCheck", []) }

    /// UpdateGet returns the update state.
    @discardableResult func updateGet() async throws -> API.UpdateState { try await call("UpdateGet", []) }

    /// UpsertServer adds a server or replaces the one with its ID, and returns
    /// it tidied (address recomputed, defaults applied).
    @discardableResult func upsertServer(_ srv: API.MountServer) async throws -> API.MountServer { try await call("UpsertServer", [srv]) }

}
