import Observation
import SwiftUI

/// 剧照 of films and shows, looked for once: beside the film, at its media
/// server, at TMDB.
@Observable
final class Stills {
    static let shared = Stills()
    @Observable final class Slot { fileprivate(set) var list: [Picture] = [] }
    @ObservationIgnored private var slots: [API.StillsReq: Slot] = [:]

    func slot(_ of: API.StillsReq) -> Slot {
        if let s = slots[of] { return s }
        let s = Slot()
        // The film was matched meanwhile: what lay beside it stays until the new list is there.
        if !of.path.isEmpty, let old = slots.first(where: { $0.key.path == of.path && $0.key.serverId == of.serverId && $0.key.show == of.show })?.value { s.list = old.list }
        slots[of] = s
        Task {
            guard let l = try? await Backend.shared.stills(of) else { slots[of] = nil; return }
            let new = l.map(Picture.init)
            if new != s.list { withMotion(.layout) { s.list = new } }
        }
        return s
    }
}

/// A row of them on the page; nothing when there are none.
struct StillsShelf: View {
    let of: API.StillsReq?
    var body: some View {
        if let of {
            let all = Stills.shared.slot(of).list
            if !all.isEmpty { Shelf(L("detail.stills"), .thumb, items: all) { PictureTile(picture: $0, all: all, shape: .thumb, radius: Radius.card) }.transition(.opacity) }
        }
    }
}

extension API.StillsReq {
    /// Of a file, with its match; `show`: of the whole show.
    init?(file f: API.MediaItem, _ m: API.MetaView?, show: Bool = false) {
        guard f.isRealFile, !f.path.isEmpty else { return nil }
        self.init()
        (serverId, path, self.show) = (f.serverId, f.path, show)
        if let m, !m.isRemoved { key = MetaStore.key(f); if !show { (season, episode) = (m.season, m.episode) } }
    }

    /// Of a media server's film, show or episode.
    init(_ d: API.ItemDetail) {
        self.init()
        (backdrops, tmdbId, kind) = (d.backdrops, d.tmdbId, d.type == "Series" ? "tv" : "movie")
    }
}
