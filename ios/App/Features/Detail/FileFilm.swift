import PlayerEngine
import SwiftUI

/// What the page of a file looks up besides its match.
@Observable
final class FileFacts {
    private var sharp: (of: String, address: String)?

    /// The wide picture of a match, the large one once it is here.
    func backdrop(of m: API.MetaView?) -> String {
        guard let m, !m.backdropUrl.isEmpty else { return "" }
        return sharp?.of == m.backdropUrl ? sharp!.address : m.backdropUrl
    }

    /// The match's picture at its full size.
    func sharpen(_ key: String, _ m: API.MetaView?) async {
        guard let small = m?.backdropUrl, !small.isEmpty, sharp?.of != small else { return }
        if let b = try? await Backend.shared.metaBackdrop(key), !b.isEmpty {
            _ = await ImageStore.shared.load(b, pixels: 1800)
            if !Task.isCancelled { withMotion(.fade) { sharp = (small, b) } }
        }
    }
}

/// A film (every version of it), or one episode, made of files.
struct FileFilmScreen: View {
    let item: API.MediaItem
    @State private var facts = FileFacts()
    @State private var picked: String?
    @State private var tracks = TrackChoice()
    @State private var match: MatchRequest?
    @State private var shown: API.MediaItem?
    @State private var way = 1
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session

    /// Another episode came into the page.
    init(item: API.MediaItem, isPicked: Bool = false) {
        self.item = item
        _picked = State(initialValue: isPicked ? item.path : nil)
    }

    private func exchange() {
        let all = LibraryStore.shared.work(of: item)?.files ?? [], old = shown ?? item
        way = (all.firstIndex { $0.path == item.path } ?? 0) < (all.firstIndex { $0.path == old.path } ?? 0) ? -1 : 1
        withAnimation(Motion.isReduced ? .easeOut(duration: 0.18) : .smooth(duration: 0.42)) { shown = item; picked = nil; tracks = TrackChoice() }
    }

    var body: some View {
        page(shown ?? item).onAppear { if shown == nil { shown = item } }.onChange(of: item.path) { exchange() }
    }

    private func page(_ item: API.MediaItem) -> some View {
        let work = LibraryStore.shared.work(of: item)
        let versions = work.map { $0.isShow ? [item] : $0.files } ?? [item]
        let file = versions.first { $0.path == picked } ?? model.going(versions) ?? versions.first { $0.path == item.path } ?? item
        let slot = MetaStore.shared.slot(for: file)
        let m = slot.meta, i = file.dressed(with: m)
        let isEpisode = m?.kind == "tv" && (m?.episode ?? 0) > 0
        let own = model.settings.showScrapedTitle
        let still = m?.stillUrl ?? ""
        return DetailPage(title: isEpisode && own ? m!.title : i.title, backdrop: isEpisode && !still.isEmpty ? still : m?.backdropUrl.isEmpty == false ? facts.backdrop(of: m) : file.backdropUrl,
                   poster: i.posterUrl, logo: own ? m?.logoUrl ?? "" : "", isLogoSettled: slot.isKnown, awaitsArt: awaitsMatch(file, m), icon: isEpisode ? .tv : file.hasBlurayMenu ? .disc : .film, subject: item.path) { l in
            Exchange(id: item.path, way: way, alignment: l.centered ? .top : .topLeading) { head(file, m, versions, isEpisode, l) }
        } content: { l in
            let story = isEpisode && !(m?.episodeOverview.isEmpty ?? true) ? m!.episodeOverview : m?.overview ?? ""
            Exchange(id: item.path, way: way, alignment: .topLeading, spacing: 32) { Story(tagline: isEpisode ? "" : m?.tagline ?? "", text: story, layout: l) }
            if let g = m?.genres, !g.isEmpty { ChipFlow(items: g.map { x in .init(name: x) { router.search(x) } }).padding(.horizontal, l.margin) }
            if slot.isKnown, m == nil || m!.isRemoved, file.isScrapable, model.settings.scrapeEnabled { unmatched(file, l, isRemoved: m != nil || slot.isRemoved) }
            if isEpisode, let work, work.isShow, work.files.count > 1 {
                Shelf(L("detail.episodes"), .thumb, items: work.files) { f in FileEpisodeCard(file: f).opacity(f.path == file.path ? 0.5 : 1) }
            }
            if let m { PeopleShelf(people: FilePeople.of(m), layout: l) }
            StillsShelf(of: slot.isKnown ? .init(file: file, m) : nil)
            FactRows(rows: rows(file, m), layout: l)
            MediaInfoSection(file: file, details: FileDetails.shared.slot(for: file).details, layout: l, target: .file(file))
        }
        .task(id: file.path + (m?.backdropUrl ?? "")) { if !isEpisode { await facts.sharpen(MetaStore.key(file), m) } }
        // The one shown first, then the others: their names tell them apart.
        .task(id: [file.path] + versions.map(\.path)) { await FileDetails.shared.load([file] + versions.filter { $0.path != file.path }, beside: session) }
        .onChange(of: file.path) { tracks = TrackChoice() }
        .sheet(item: $match) { MatchSheet(request: $0) }
    }

    @ViewBuilder private func head(_ f: API.MediaItem, _ m: API.MetaView?, _ versions: [API.MediaItem], _ isEpisode: Bool, _ l: DetailLayout) -> some View {
        let center = l.centered
        let p = model.progress(of: f), going = p > 0.02 && p < Continue.done ? p : 0
        let known = FileDetails.shared.slot(for: f).details
        let length = [Int(model.entry(of: f)?.durationSec ?? 0), f.durationSec, Int(known?.duration ?? 0)].first { $0 > 0 } ?? 0
        let year = m?.year ?? f.dressed(with: nil).year
        let watched = model.isWatched(f), liked = model.isFavorite(f.id)
        if isEpisode, let m {
            VStack(alignment: center ? .center : .leading, spacing: 3) {
                Text(verbatim: m.episodeTitle.isEmpty || !model.settings.showScrapedTitle ? f.title : m.episodeTitle).font(.system(.title3, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(center ? .center : .leading)
                Text(verbatim: L("detail.seasonEpisode", ["season": m.season, "episode": m.episode])).font(.system(.subheadline, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
        }
        FactsAndScores(isWide: l.isWide) {
            FactLine(facts: [year > 0 ? String(year) : "", !l.isWide && going > 0 && length > 0 ? Clock.left(Int(Double(length) * (1 - going))) : Clock.runtime(length > 0 ? length : (m?.runtimeMin ?? 0) * 60)], certificate: m?.officialRating ?? "", centered: center)
            ScoreLine(scores: Score.all(own: m?.rating ?? 0, from: m.map { MatchSource.name($0.source) } ?? ""), awaits: awaitsMatch(f, m), centered: center)
        }
        SpecRow(hasBadges: !FileBadges.features(f).isEmpty, hasChoices: true, isWide: l.isWide) { FileBadges(file: f, centered: center) } choices: { choices(f, versions) }
        ActionRow(fills: !l.isWide) {
            PlayButton(title: L(going > 0 ? "detail.resume" : "common.play"), detail: going > 0 && length > 0 ? Clock.left(Int(Double(length) * (1 - going))) : "", progress: going, wide: !l.isWide) { session.play(file: f, tracks: tracks) }
        } discs: {
            HeartButton(isOn: liked) { model.toggleFavorite(f.id) }
            RoundButton(.check, L(watched ? "ms.markUnplayed" : "ms.markPlayed"), isOn: watched) { model.setWatched([f], !watched) }.accessibilityIdentifier("detail.watched")
            if model.canDownload(f) { DownloadDisc(item: MetaStore.shared.dressed(f)) }
            DetailMenu {
                if going > 0 { Button { session.play(file: f, fromStart: true, tracks: tracks) } label: { Label(L("detail.fromStart"), icon: .rotateCcw) } }
                MatchMenu(files: [f], request: $match)
                InfoButton(.file(f))
                Button { Task { await Tickets.shared.offer(TicketSource.of(f)) } } label: { Label(L("ticket.make"), icon: .ticket) }
                Section {
                    if let r = f.folderRoute { Button { router.push(r) } label: { Label(L("menus.openFolder"), icon: .folderOpen) } }
                    Button { UIPasteboard.general.string = MetaStore.shared.dressed(f).title; Toast.show(L("common.copied"), icon: .check) } label: { Label(L("detail.copyName"), icon: .copy) }
                }
            }
        }
        if model.canDownload(f) { DownloadNote(item: f) }
    }

    /// The match is still looked for: its place is kept.
    private func awaitsMatch(_ f: API.MediaItem, _ m: API.MetaView?) -> Bool {
        let slot = MetaStore.shared.slot(for: f)
        return m == nil && f.isScrapable && !slot.isRemoved && (!slot.isKnown || MetaStore.shared.isRunning)
    }

    /// Version, audio, subtitles. 字幕 is always there (files beside the film
    /// have some too), so the line keeps its place while the file is read.
    @ViewBuilder private func choices(_ f: API.MediaItem, _ versions: [API.MediaItem]) -> some View {
        let d = FileDetails.shared.slot(for: f).details
        let audio = d?.audio ?? [], subs = d?.subtitles ?? []
        let names = MediaNames.distinct(versions.map(name), versions.map { v in [v.path.lowercased().hasSuffix(".iso") ? "ISO" : v.hasBlurayMenu ? "BDMV" : (v.path as NSString).pathExtension.uppercased(), v.sizeBytes > 0 ? Bytes.text(v.sizeBytes) : ""] })
        if versions.count > 1 {
            ChoiceIcon(icon: .layers, label: L("detail.version"), value: names[versions.firstIndex { $0.path == f.path } ?? 0], isSet: picked == f.path) {
                ForEach(Array(zip(names, versions)), id: \.1.path) { n, v in MenuOption(n, MetaStore.fileName(v.path), isOn: v.path == f.path) { withMotion(.quick) { picked = v.path } } }
            }
            .accessibilityIdentifier("detail.version")
        }
        if audio.count > 1 {
            ChoiceIcon(icon: .audioLines, label: L("detail.audio"), value: tracks.audio.flatMap { audio.indices.contains($0) ? PlayerText.name(audio[$0]) : nil } ?? L("detail.auto"), isSet: tracks.audio != nil) {
                MenuOption(L("detail.auto"), isOn: tracks.audio == nil) { tracks.audio = nil }
                ForEach(Array(audio.enumerated()), id: \.offset) { n, t in MenuOption(PlayerText.name(t), PlayerText.details(t).joined(separator: "  "), isOn: tracks.audio == n) { tracks.audio = n } }
            }
            .accessibilityIdentifier("detail.audio")
            .transition(.opacity)
        }
        ChoiceIcon(icon: .subtitles, label: L("detail.subtitles"), value: subtitleName(subs), isSet: tracks.subtitle != .automatic) {
            MenuOption(L("detail.auto"), isOn: tracks.subtitle == .automatic) { tracks.subtitle = .automatic }
            MenuOption(L("detail.noSubtitles"), isOn: tracks.subtitle == .off) { tracks.subtitle = .off }
            ForEach(Array(subs.enumerated()), id: \.offset) { n, t in MenuOption(PlayerText.name(t), PlayerText.details(t).joined(separator: "  "), isOn: tracks.subtitle == .track(n)) { tracks.subtitle = .track(n) } }
        }
        .accessibilityIdentifier("detail.subtitles")
    }

    private func subtitleName(_ subs: [SubtitleTrack]) -> String {
        switch tracks.subtitle { case .automatic: L("detail.auto"); case .off: L("detail.subtitlesOff"); case .track(let n): subs.indices.contains(n) ? PlayerText.name(subs[n]) : L("detail.subtitles"); case .beside: L("detail.subtitles") }
    }

    private func name(_ f: API.MediaItem) -> String {
        let parts = FileBadges.features(f).filter { [.imax, .resolution, .dolbyVision, .hdr10plus, .hdr10, .hlg].contains($0.kind) }.map { $0.kind == .dolbyVision ? "Dolby Vision" : $0.label }
        let disc = f.hasBlurayMenu || f.path.lowercased().hasSuffix(".iso") ? [L("common.disc")] : []
        return parts.isEmpty && disc.isEmpty ? (f.container.isEmpty ? (f.path as NSString).pathExtension.uppercased() : f.container) : (parts + disc).joined(separator: " ")
    }

    private func unmatched(_ f: API.MediaItem, _ l: DetailLayout, isRemoved: Bool) -> some View {
        let looks = !isRemoved && MetaStore.shared.isRunning
        return VStack(alignment: l.centered ? .center : .leading, spacing: 14) {
            HStack(spacing: 10) {
                if looks { Spinner(size: 18).blurFade() }
                Text(verbatim: L(looks ? "detail.looking" : isRemoved ? "match.unmatched" : "detail.unmatched")).contentTransition(.opacity)
            }
            .font(.callout).foregroundStyle(.ink2)
            if !looks { SoftButton(L("match.titleFix"), icon: .search) { match = .init(item: f) }.transition(.opacity) }
        }
        .motion(.fade, value: looks)
        .frame(maxWidth: .infinity, alignment: l.centered ? .center : .leading).padding(.horizontal, l.margin)
    }

    private func rows(_ f: API.MediaItem, _ m: API.MetaView?) -> [FactRows.Row] {
        var out: [FactRows.Row] = []
        if let d = m?.directors, !d.isEmpty { out.append(.init(label: L("ms.factDirector"), values: d.prefix(4).map { x in (x, { router.push(.person(server: "", id: "", name: x)) }) })) }
        if let s = m?.studios, !s.isEmpty { out.append(.init(label: L("ms.factStudio"), values: s.prefix(4).map { ($0, nil) })) }
        if let m, !m.originalTitle.isEmpty, m.originalTitle != m.title { out.append(.init(label: L("match.fieldOriginalTitle"), values: [(m.originalTitle, nil)])) }
        if let m, !m.source.isEmpty, !m.isRemoved { out.append(.init(label: L("detail.source"), values: [(MatchSource.name(m.custom ? "custom" : m.source), nil)])) }
        if let s = model.server(f.serverId) { out.append(.init(label: L("detail.location"), values: [(s.displayName, nil)])) }
        return out
    }
}

/// One of a few choices in a menu, with a line below its name. (A `Picker`
/// makes two rows of it.)
struct MenuOption: View {
    let name: String, detail: String, isOn: Bool
    let pick: () -> Void
    init(_ name: String, _ detail: String = "", isOn: Bool, pick: @escaping () -> Void) { self.name = name; self.detail = detail; self.isOn = isOn; self.pick = pick }
    var body: some View {
        Toggle(isOn: Binding { isOn } set: { _ in pick() }) {
            Text(verbatim: name)
            if !detail.isEmpty { Text(verbatim: detail) }
        }
    }
}

/// The badges of a file: what it says of itself, until then what its name says.
/// The line keeps its height while nothing is known.
struct FileBadges: View {
    let file: API.MediaItem
    let centered: Bool

    static func features(_ f: API.MediaItem) -> [Feature] {
        FileDetails.shared.slot(for: f).details.map { Feature.of($0, name: MetaStore.fileName(f.path)) } ?? MediaNames.features(ofFile: f)
    }

    var body: some View {
        let all = Self.features(file)
        ZStack(alignment: centered ? .center : .leading) {
            Badge(.hdr10).hidden()
            Lines(spacing: 6, lineSpacing: 6, centered: centered) { ForEach(all) { Badge($0).transition(.opacity) } }.foregroundStyle(.white)
        }
    }
}

enum FilePeople {
    /// The picture of an episode; sources without stills lend the show's.
    static func still(_ m: API.MetaView?, _ f: API.MediaItem) -> String {
        [m?.stillUrl ?? "", m?.backdropUrl ?? "", f.backdropUrl, f.posterUrl, m?.posterUrl ?? ""].first { !$0.isEmpty } ?? ""
    }

    /// Files know only the name: the page asks every media server for it.
    static func of(_ m: API.MetaView) -> [PersonTile] {
        m.cast.enumerated().map { n, p in PersonTile(id: "\(n)/\(p.name)", name: p.name, role: p.role, image: p.imageUrl, route: .person(server: "", id: "", name: p.name)) }
    }
}

extension Router {
    /// The search with these words in it.
    func search(_ words: String) { query = words; go(.search) }
}

extension API.MediaItem {
    /// The folder a file lies in, for the browser.
    var folderRoute: Route? {
        guard !path.isEmpty, remoteId.isEmpty else { return nil }
        if !shortcutId.isEmpty {
            guard let s = AppModel.shared.shortcuts.first(where: { $0.id == shortcutId }), path.hasPrefix(s.path) else { return nil }
            return .shortcut(shortcutId, path: (path as NSString).deletingLastPathComponent)
        }
        guard !serverId.isEmpty, serverId != "local", !libraryPath.isEmpty else { return nil }
        return .folder(server: serverId, path: showPath.isEmpty ? libraryPath : showPath)
    }
}

struct FileEpisodeCard: View {
    let file: API.MediaItem
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    var body: some View {
        let m = MetaStore.shared.slot(for: file).meta
        let zoom = "episode/" + file.path
        let p = model.progress(of: file)
        ThumbCard(m.map { ($0.episode > 0 ? "\($0.episode). " : "") + ($0.episodeTitle.isEmpty ? file.title : $0.episodeTitle) } ?? file.title, subtitle: Clock.runtime((m?.runtimeMin ?? 0) * 60),
                  image: FilePeople.still(m, file), icon: .tv, progress: p > 0.02 && p < Continue.done ? p : 0, watched: model.isWatched(file), zoom: zoom) {
            router.push(.file(file), zoom: zoom)
        } menu: { FileMenu(file: file) }
    }
}

/// What can be done with one file.
struct FileMenu: View {
    let file: API.MediaItem
    var opens = true
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    var body: some View {
        Button { session.play(file: file) } label: { Label(L("common.play"), icon: .play) }
        Button { session.play(file: file, fromStart: true) } label: { Label(L("detail.fromStart"), icon: .rotateCcw) }
        if opens { Button { router.push(.file(file)) } label: { Label(L("home.openPage"), icon: .info) } }
        InfoButton(.file(file))
        Section {
            let on = model.isWatched(file), liked = model.isFavorite(file.id)
            Button { model.setWatched([file], !on) } label: { Label(L(on ? "ms.markUnplayed" : "ms.markPlayed"), icon: on ? .eyeOff : .eye) }
            Button { model.toggleFavorite(file.id) } label: { Label(L(liked ? "detail.unfavorite" : "detail.favorite"), icon: liked ? .heartMinus : .heart) }
            if model.canDownload(file) { Button { model.download([MetaStore.shared.dressed(file)]) } label: { Label(L("common.download"), icon: .download) } }
        }
    }
}

/// `.file` leads here: a film, an episode, or a show.
struct FileItemScreen: View {
    let item: API.MediaItem
    var isPicked = false
    var body: some View {
        if item.kind == Work.showKind { FileShowScreen(item) }
        else if !item.remoteId.isEmpty { ServerFilmScreen(item.serverItem) }
        else { FileFilmScreen(item: item, isPicked: isPicked) }
    }
}

extension API.MediaItem {
    /// A media server's item that only the history knows.
    var serverItem: API.MSItem {
        var i = API.MSItem()
        (i.id, i.serverId, i.type, i.name, i.posterUrl, i.backdropUrl) = (remoteId, serverId, "Movie", title, posterUrl, backdropUrl)
        return i
    }
}
