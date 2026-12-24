import Foundation

/// How far a file was watched, by the rules of the desktop.
extension AppModel {
    func entry(of item: API.MediaItem) -> API.HistoryEntry? {
        item.remoteId.isEmpty ? history.first { $0.path == item.path } ?? history.first { !item.id.isEmpty && $0.mediaId == item.id } : nil
    }

    /// 0...1: the history knows it for files, a media server for its own items.
    func progress(of item: API.MediaItem) -> Double {
        if let h = entry(of: item), h.durationSec > 0 { return min(1, h.positionSec / h.durationSec) }
        return item.progress
    }

    /// The version of a film that was left half way last.
    func going(_ versions: [API.MediaItem]) -> API.MediaItem? {
        guard versions.count > 1 else { return nil }
        return versions.compactMap { v in entry(of: v).map { (v, $0) } }
            .filter { $0.1.durationSec > 0 && $0.1.positionSec > $0.1.durationSec * 0.02 && $0.1.positionSec < $0.1.durationSec * Continue.done }
            .max { $0.1.playedAt < $1.1.playedAt }?.0
    }

    func isWatched(_ item: API.MediaItem) -> Bool {
        if item.watched { return true }
        return watched.contains(item.id)
    }
}

extension API.WatchedItem {
    init(_ m: API.MediaItem) {
        self.init()
        (id, path, remote) = (m.id, m.path, !m.remoteId.isEmpty)
    }
}

extension API.DownloadRequest {
    init(_ m: API.MediaItem) {
        self.init()
        (serverId, path, streamUrl, remoteId, mediaId) = (m.serverId, m.path, m.streamUrl, m.remoteId, m.id)
        (title, originalTitle, year, kind, episodeLabel) = (m.title, m.originalTitle, m.year, m.kind, m.episodeLabel)
        (posterUrl, backdropUrl, durationSec, sizeBytes) = (m.posterUrl, m.backdropUrl, Double(m.durationSec), m.sizeBytes)
    }
}
