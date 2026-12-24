import Foundation
import PlayerEngine

/// The tracks picked on a film's page, before it plays.
struct TrackChoice: Hashable {
    enum Subtitle: Hashable { case automatic, off, track(Int), beside(Int) }
    // `beside`: which of the files a server has beside the film.
    /// Which of the file's audio tracks, counted from 0.
    var audio: Int?
    var subtitle = Subtitle.automatic
    var isAutomatic: Bool { audio == nil && subtitle == .automatic }
}

extension PlayerSession {
    /// Plays something of a media server: a film (or a version of it), or the
    /// episode to go on with of a series or season.
    func play(_ item: API.MSItem, source: API.MSSource? = nil, fromStart: Bool = false, tracks: TrackChoice = TrackChoice()) {
        Haptics.tap()
        Task {
            do {
                // A version picked by hand is that one, not the one last seen.
                guard let t = source == nil ? try await MediaServers.shared.target(item) : (item, []), var m = (source == nil && t.item.twinKey == nil ? MediaServers.shared.live(t.item) : t.item).playItem else {
                    Toast.error(L("detail.nothingPlayable"))
                    return
                }
                // Another version is a file of its own: same item, same place.
                if let source, !source.streamUrl.isEmpty {
                    m.streamUrl = source.address
                    m.hasBlurayMenu = source.disc
                    m.container = source.disc ? "ISO" : source.container.uppercased()
                }
                play(m, in: t.list.compactMap(\.playItem), fromStart: fromStart)
                choose(tracks, for: m)
            } catch { Toast.error(error.localizedDescription) }
        }
    }

    /// The folder a page was opened from: what comes after a file that is in no series.
    static var folder: [API.MediaItem] = []

    /// Plays a file with its match's names, among the files it belongs to.
    func play(file item: API.MediaItem, in list: [API.MediaItem] = [], fromStart: Bool = false, tracks: TrackChoice = TrackChoice()) {
        Haptics.tap()
        let store = MetaStore.shared
        let folder = Self.folder.contains { $0.path == item.path } ? Self.folder : []
        let all = list.isEmpty ? LibraryStore.shared.work(of: item).flatMap { $0.isShow ? $0.files : nil } ?? folder : list
        play(store.dressed(item).asEpisode(store.known(item)), in: all.map { i in store.known(i).map { i.dressed(with: $0).asEpisode($0) } ?? i }, fromStart: fromStart)
        choose(tracks, for: item)
    }

    /// Once the file is open its tracks are known.
    private func choose(_ c: TrackChoice, for item: API.MediaItem) {
        guard !c.isAutomatic else { return }
        Task {
            for _ in 0..<300 {
                try? await Task.sleep(for: .milliseconds(100))
                guard self.item?.id == item.id, problem == nil else { return }
                // What played before may still be there while this one opens.
                guard !isOpening, engine.state.isActive, !engine.audioTracks.isEmpty else { continue }
                if let a = c.audio, engine.audioTracks.indices.contains(a) { engine.selectAudioTrack(engine.audioTracks[a].id) }
                switch c.subtitle {
                case .automatic: break
                case .off: engine.selectSubtitleTrack(nil)
                case .track(let n):
                    let inside = engine.subtitleTracks.filter { $0.external == nil }
                    if inside.indices.contains(n) { engine.selectSubtitleTrack(inside[n].id) }
                case .beside(let n): await waitBeside(n, item)
                }
                rememberTracks()
                if c.subtitle == .off { await staysOff(item) }
                return
            }
        }
    }

    /// A file of the server comes once the film plays.
    private func waitBeside(_ n: Int, _ item: API.MediaItem) async {
        for _ in 0..<200 {
            guard self.item?.id == item.id, problem == nil else { return }
            if let t = engine.subtitleTracks.first(where: { $0.external.map(Self.order) == n }) { engine.selectSubtitleTrack(t.id); return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The subtitles beside the film come once it plays, and the first of them
    /// switches itself on: not after 关闭 was chosen.
    private func staysOff(_ item: API.MediaItem) async {
        var beside = engine.subtitleTracks.count { $0.external != nil }
        for _ in 0..<200 {
            try? await Task.sleep(for: .milliseconds(100))
            guard self.item?.id == item.id, problem == nil else { return }
            let now = engine.subtitleTracks.count { $0.external != nil }
            guard now > beside else { continue }
            beside = now
            if engine.subtitleTracks.contains(where: { $0.id == engine.selectedSubtitleTrack && $0.external != nil }) { engine.selectSubtitleTrack(nil); rememberTracks() }
        }
    }
}

extension API.MediaItem {
    /// As the player titles an episode: the show, S01E02.
    func asEpisode(_ m: API.MetaView?) -> API.MediaItem {
        guard let m, m.kind == "tv", m.episode > 0 else { return self }
        var i = self
        if AppModel.shared.settings.showScrapedTitle { i.originalTitle = m.title }
        return i
    }
}

extension AppModel {
    func setWatched(_ items: [API.MediaItem], _ on: Bool) {
        Haptics.tap()
        Task {
            do { try await Backend.shared.setWatched(items.map(API.WatchedItem.init), on: on) } catch { Toast.error(error.localizedDescription) }
        }
    }

    func toggleFavorite(_ id: String) {
        Haptics.tap()
        Task { do { try await setFavorite(id, !isFavorite(id)) } catch { Toast.error(error.localizedDescription) } }
    }

    /// A folder or library on the home page, or not.
    func setOnHome(_ server: String, _ path: String, _ on: Bool) {
        var list = servers
        guard let i = list.firstIndex(where: { $0.id == server }) else { return }
        if on { if !list[i].libraryPaths.contains(path) { list[i].libraryPaths.append(path) } } else { list[i].libraryPaths.removeAll { $0 == path } }
        Haptics.tap()
        Task {
            do { try await saveServers(list); await LibraryStore.shared.load() } catch { Toast.error(error.localizedDescription) }
        }
    }

    func isOnHome(_ server: String, _ path: String) -> Bool { self.server(server)?.libraryPaths.contains(path) ?? false }

    func download(_ items: [API.MediaItem]) {
        Task {
            do {
                try await Downloads.shared.start(items.map(API.DownloadRequest.init))
                Haptics.success()
                Toast.show(L("downloads.toastAdded"), icon: .download)
            } catch { Toast.error(error.localizedDescription) }
        }
    }

    func canDownload(_ i: API.MediaItem) -> Bool { !i.serverId.isEmpty && i.serverId != "local" && i.shortcutId.isEmpty && server(i.serverId) != nil }
}
