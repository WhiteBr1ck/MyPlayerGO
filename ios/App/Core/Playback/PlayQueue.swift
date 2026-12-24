import Foundation

/// What plays before and after: the folder, season or album something was
/// played from, in the order it was shown.
struct PlayQueue: Equatable {
    private(set) var items: [API.MediaItem] = []
    private(set) var index = 0

    init() {}

    /// `list` as shown; only what is of the item's kind stays (songs with
    /// songs, films with films), and disc images don't chain.
    init(_ item: API.MediaItem, in list: [API.MediaItem]) {
        let audio = item.isAudio
        let all = list.filter { $0.isRealFile && $0.isAudio == audio && !$0.path.lowercased().hasSuffix(".iso") }
        guard all.count > 1, let i = all.firstIndex(where: { $0.isSame(as: item) }) else {
            items = [item]
            return
        }
        items = all
        index = i
    }

    var current: API.MediaItem? { items.indices.contains(index) ? items[index] : nil }
    var next: API.MediaItem? { items.indices.contains(index + 1) ? items[index + 1] : nil }
    var previous: API.MediaItem? { index > 0 && items.indices.contains(index - 1) ? items[index - 1] : nil }

    mutating func move(to item: API.MediaItem) {
        if let i = items.firstIndex(where: { $0.isSame(as: item) }) { index = i }
    }
}

nonisolated extension API.MediaItem {
    private static let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "alac", "wav", "aif", "aiff", "ape", "ogg", "oga", "opus", "wma", "dsf", "dff", "wv"]

    var isAudio: Bool { Self.audioExtensions.contains((path as NSString).pathExtension.lowercased()) }

    func isSame(as other: API.MediaItem) -> Bool {
        (!id.isEmpty && id == other.id) || (!path.isEmpty && path == other.path)
    }

    /// What the backend plays: the stable address, or a media server's stream.
    var playablePath: String {
        let gateway = ["/stream/smb/", "/stream/webdav/", "/stream/rfs/"].contains { streamUrl.contains($0) }
        return streamUrl.isEmpty || gateway ? path : streamUrl
    }

    var playerTitle: String {
        episodeLabel.isEmpty ? title : "\(originalTitle.isEmpty ? title : originalTitle) \(episodeLabel)"
    }
}
