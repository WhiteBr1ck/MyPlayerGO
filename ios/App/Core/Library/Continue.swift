import Foundation

/// What to go on with: one row for files and media servers.
struct ContinueEntry: Identifiable, Hashable {
    enum Content: Hashable { case file(API.MediaItem), server(API.MSItem) }
    /// The film or show it is of.
    var id: String
    var content: Content
    var progress: Double
    /// Seconds to its end; 0 when it isn't known.
    var left: Int
    var playedAt: Double
    /// Nothing of it was seen yet: the episode after the last one watched.
    var isNext = false
}

enum Continue {
    static let done = 0.95

    /// Newest first, each film or show once.
    static func entries(history: [API.HistoryEntry], library: LibraryStore, resume: [API.MSItem], servers: [API.MountServer], dismissed: [String: Double]) -> [ContinueEntry] {
        var all: [ContinueEntry] = []
        let remote = Set(servers.filter(\.isMediaServer).map(\.id))
        var played: [String: Double] = [:]
        var seen = Set<String>()

        for h in history {
            if remote.contains(h.serverId) || !h.remoteId.isEmpty {
                if !h.remoteId.isEmpty { played[h.serverId + "|" + h.remoteId] = max(played[h.serverId + "|" + h.remoteId] ?? 0, Double(h.playedAt)) }
                continue
            }
            guard h.durationSec > 0, !h.path.isEmpty, h.isKnown(to: servers) else { continue }
            let item = library.item(id: h.mediaId, path: h.path) ?? API.MediaItem(history: h)
            guard !item.isAudio else { continue }
            let key = library.showKey(item)
            guard seen.insert(key).inserted else { continue }
            let at = h.positionSec / h.durationSec
            if at >= 0.02, at <= done {
                all.append(.init(id: key, content: .file(item), progress: at, left: Int(h.durationSec - h.positionSec), playedAt: Double(h.playedAt)))
            } else if at > done, let w = library.work(of: item), w.isShow, let i = w.files.firstIndex(where: { $0.isSame(as: item) }), i + 1 < w.files.count {
                all.append(.init(id: key, content: .file(w.files[i + 1]), progress: 0, left: 0, playedAt: Double(h.playedAt), isNext: true))
            }
        }

        // The server says the order, not when: what was played here has its
        // time, the others stand with the one before them.
        var last = Double.greatestFiniteMagnitude
        var served: [ContinueEntry] = []
        for i in resume where !i.played {
            let key = i.serverId + "|" + (i.seriesId.isEmpty ? i.id : i.seriesId)
            guard seen.insert(key).inserted else { continue }
            if let t = played[i.serverId + "|" + i.id] { last = t }
            served.append(.init(id: key, content: .server(i), progress: i.progress, left: max(0, i.runtimeSec - i.positionSec), playedAt: last))
        }
        let newest = all.first?.playedAt ?? 0
        for n in served.indices where served[n].playedAt == .greatestFiniteMagnitude { served[n].playedAt = newest + 1 }

        return (all + served)
            .filter { e in dismissed[e.id].map { e.playedAt > $0 && e.playedAt != newest + 1 } ?? true }
            .sorted { $0.playedAt > $1.playedAt }
    }
}

extension API.HistoryEntry {
    /// Its server is still there (or it is a file of this device).
    func isKnown(to servers: [API.MountServer]) -> Bool {
        serverId.isEmpty || serverId == "local" || servers.contains { $0.id == serverId }
    }
}

extension API.MediaItem {
    /// An item for an entry whose file isn't in the library.
    init(history h: API.HistoryEntry) {
        self.init()
        (id, path, serverId, container, hdrFormat) = (h.mediaId, h.path, h.serverId, h.container, h.hdrFormat)
        title = Self.prettyTitle(h.title.isEmpty ? MetaStore.fileName(h.path) : h.title)
        (durationSec, isRealFile, remoteId) = (Int(h.durationSec), true, h.remoteId)
        progress = h.durationSec > 0 ? h.positionSec / h.durationSec : 0
        hasBlurayMenu = h.container == "BDMV" || h.container == "ISO"
        kind = isAudio ? "music" : "movie"
        if path.lowercased().hasPrefix("http"), AppModel.shared.server(serverId)?.protocol == "WebDAV" { streamUrl = "/stream/webdav/" }
    }

    /// Without the ending of a file's name.
    nonisolated static func prettyTitle(_ s: String) -> String {
        let e = (s as NSString).pathExtension
        return (2...4).contains(e.count) && e.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } && e.contains(where: \.isLetter) ? (s as NSString).deletingPathExtension : s
    }
}
