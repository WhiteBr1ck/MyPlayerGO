import SwiftUI

/// The folders and films of a server, or of a folder on the phone.
struct BrowserScreen: View {
    @State private var browser: BrowserModel
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.sideBarEdge) private var barEdge

    init(_ place: BrowserModel.Place, path: String) { _browser = State(initialValue: BrowserModel(place, path: path)) }

    private var isRoot: Bool { browser.path.isEmpty || browser.path == "/" }
    private var title: String {
        if let t = browser.state.value?.title, !t.isEmpty, !isRoot { return t }
        switch browser.place {
        case .server(let id): if isRoot { return model.servers.first { $0.id == id }?.displayName ?? "" }
        case .shortcut(let id): if isRoot { return model.shortcuts.first { $0.id == id }?.name ?? "" }
        }
        return (browser.path as NSString).lastPathComponent
    }

    var body: some View {
        // The list is there from the start, and its rows fade into it.
        content.overlay { LoadingContent(browser.state, retry: { Task { await browser.load() } }) { _ in EmptyView() } skeleton: { skeleton } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaBar(edge: .top, spacing: 0) { PageSearch(text: $browser.filter, prompt: L("sources.filter")) }
            .toolbar { MoreItem(edge: barEdge) { menu } }
            .task { await browser.load() }
    }

    @ViewBuilder private var content: some View {
        let folders = browser.shown(browser.folders), files = browser.shown(browser.files), images = browser.shown(browser.pictures)
        let none = folders.isEmpty && files.isEmpty && images.isEmpty
        if browser.state.value != nil, none, browser.filter.isEmpty {
            EmptyState(.folderOpen, L("sources.emptyFolder"))
        } else if browser.look == .poster {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if !folders.isEmpty {
                        PosterGrid(items: folders) { f in FolderCard(entry: f, place: browser.place) { open(f) } menu: { folderMenu(f) } }
                    }
                    if !files.isEmpty {
                        PosterGrid(items: files) { f in if let m = f.media { FilmCard(item: m) { show(m) } menu: { fileMenu(m) } } }
                    }
                    if !images.isEmpty { PictureGrid(all: images.compactMap(Picture.init), isTitled: !folders.isEmpty || !files.isEmpty) }
                }
                .padding(.vertical, Space.m)
            }
            .refreshable { await reload() }
            .overlay { nothing(none && !browser.filter.isEmpty) }
        } else {
            let all = Dictionary((folders + files + images).map { ($0.id, $0) }) { a, _ in a }
            let pictures = images.compactMap(Picture.init)
            KitList(sections: [.init(id: "folders", rows: folders.map(row)), .init(id: "files", rows: files.map(row)), .init(id: "pictures", rows: images.map(row))],
                    open: { id in
                        guard let f = all[id] else { return }
                        if let p = Picture(f) { PictureViewer.open(pictures, at: p) } else if let m = f.media { show(m) } else { open(f) }
                    },
                    refresh: reload, covered: PageSearch.height) { id in
                guard let f = all[id] else { return nil }
                // A tree of its own: it needs what the lines look up.
                let line = Group {
                    if let p = Picture(f) { PictureLine(entry: f, picture: p) } else if let m = f.media { FileLine(entry: f, item: m).contextMenu { fileMenu(m) } } else { FolderLine(entry: f, place: browser.place).contextMenu { folderMenu(f) } }
                }
                return AnyView(line.environment(model).environment(router).environment(session))
            }
            .ignoresSafeArea()
            .overlay { nothing(none && !browser.filter.isEmpty) }
        }
    }

    private func row(_ f: API.Entry) -> KitRow { KitRow(id: f.id, title: f.name, icon: .folder, moves: false) }
    private func reload() async { FolderCovers.shared.refresh(); await browser.load() }
    @ViewBuilder private func nothing(_ on: Bool) -> some View { if on { EmptyState(.search, L("sources.noMatch")).allowsHitTesting(false) } }

    @ViewBuilder private var skeleton: some View {
        if browser.look == .poster { ScrollView { GridSkeleton() }.scrollDisabled(true) } else {
            List { ForEach(0..<9, id: \.self) { i in
                HStack(spacing: 14) { Bone(width: 28).frame(height: 28); Bone(width: CGFloat(120 + (i * 53) % 130)).frame(height: 14) }.frame(height: 36)
            } }
            .kitForm().scrollDisabled(true)
        }
    }

    @ViewBuilder private var menu: some View {
            Picker(L("browser.viewModeLabel"), selection: $browser.look.animation(.default)) {
                Label(L("browser.view.list"), icon: .list).tag(BrowserModel.Look.list)
                Label(L("browser.view.poster"), icon: .grid).tag(BrowserModel.Look.poster)
            }
            Picker(L("browser.sortMode"), selection: $browser.order.animation(.default)) {
                ForEach(BrowserModel.Order.allCases, id: \.self) { Text(L("browser.sort.\($0.rawValue)")).tag($0) }
            }
            Picker(L("browser.sortMode"), selection: $browser.descending.animation(.default)) {
                Text(L("browser.sortAsc")).tag(false)
                Text(L("browser.sortDesc")).tag(true)
            }
            if !isRoot { Section { homeButton(path: browser.path); pinButton(title, browser.path) } }
            if case .server(let id) = browser.place { Section { Button { router.sheet = .speedTest(.init(label: title, server: id, path: browser.path.isEmpty ? "/" : browser.path)) } label: { Label(L("servers.speedTest"), icon: .gauge) } } }
            if case .server(let id) = browser.place, isRoot {
                Section { Button { router.sheet = .editServer(id) } label: { Label(L("browser.editConnection"), icon: .pencil) } }
            }
    }

    // MARK: Actions

    private func open(_ f: API.Entry) {
        switch browser.place {
        case .server(let id): router.push(.folder(server: id, path: f.path))
        case .shortcut(let id): router.push(.shortcut(id, path: f.path))
        }
    }

    /// A film has its page first; music plays.
    private func show(_ m: API.MediaItem) {
        guard !m.isAudio else { play(m); return }
        PlayerSession.folder = browser.queue
        router.push(.picked(m), zoom: "browse/" + m.path)
    }

    private func play(_ m: API.MediaItem, fromStart: Bool = false) {
        session.play(MetaStore.shared.dressed(m), in: browser.queue, fromStart: fromStart)
    }

    /// The folder's films show on the home page.
    @ViewBuilder private func homeButton(path: String) -> some View {
        if case .server(let id) = browser.place, let s = model.servers.first(where: { $0.id == id }) {
            let on = s.libraryPaths.contains(path)
            Button {
                var list = model.servers
                guard let i = list.firstIndex(where: { $0.id == id }) else { return }
                if on { list[i].libraryPaths.removeAll { $0 == path } } else { list[i].libraryPaths.append(path) }
                perform { try await model.saveServers(list) }
            } label: { Label(L(on ? "browser.removeThisFromHome" : "browser.addThisToHome"), icon: .home) }
        }
    }

    /// Of what lies on a server.
    @ViewBuilder private func speedButton(_ name: String, _ path: String, isFile: Bool) -> some View {
        if case .server(let id) = browser.place {
            Button { router.sheet = .speedTest(.init(label: name, server: id, path: path, isFile: isFile)) } label: { Label(L("servers.speedTest"), icon: .gauge) }
        }
    }

    private func pinButton(_ name: String, _ path: String) -> some View {
        var p = API.SidebarPin()
        (p.name, p.path) = (name, path)
        switch browser.place { case .server(let id): (p.kind, p.serverId) = ("server", id); case .shortcut(let id): (p.kind, p.serverId) = ("shortcut", id) }
        let on = model.isPinned(p)
        return Button { perform { try await model.togglePin(p) } } label: { Label(L(on ? "mine.unpin" : "mine.pin"), icon: on ? .pinOff : .pin) }
    }

    @ViewBuilder private func folderMenu(_ f: API.Entry) -> some View {
        homeButton(path: f.path)
        pinButton(f.name, f.path)
        speedButton(f.name, f.path, isFile: false)
        Button {
            perform {
                let p = browser.place.cover
                let r = try await Backend.shared.metaScrapeFolder(p.kind, id: p.id, path: f.path, force: false)
                Toast.show(L("sources.queued", ["count": r.queued]), icon: .sparkles)
            }
        } label: { Label(L("sources.scrapeFolder"), icon: .sparkles) }
    }

    @ViewBuilder private func fileMenu(_ m: API.MediaItem) -> some View {
        Button { play(m) } label: { Label(L("common.play"), icon: .play) }
        Button { play(m, fromStart: true) } label: { Label(L("sources.playFromStart"), icon: .rotateCcw) }
        if !m.isAudio { InfoButton(.file(m)) }
        speedButton(MetaStore.fileName(m.path), m.path, isFile: true)
        watchedButton(m)
        let isFavorite = model.isFavorite(m.id)
        Button { perform { try await model.setFavorite(m.id, !isFavorite) } } label: { Label(L("nav.favorites"), icon: .heart, style: isFavorite ? .solid : .line) }
        if case .server = browser.place {
            Button {
                perform {
                    try await Downloads.shared.start([API.DownloadRequest(MetaStore.shared.dressed(m))])
                    Toast.show(L("sources.downloadStarted"), icon: .download)
                }
            } label: { Label(L("common.download"), icon: .download) }
        }
    }

    private func watchedButton(_ m: API.MediaItem) -> some View {
        let on = model.isWatched(m)
        return Button {
            perform {
                try await Backend.shared.setWatched([API.WatchedItem(m)], on: !on)
            }
        } label: { Label(L(on ? "sources.markUnwatched" : "sources.markWatched"), icon: on ? .eyeOff : .eye) }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { Toast.error(error.localizedDescription) } }
    }
}

// MARK: - Rows and cards

private struct FolderLine: View {
    let entry: API.Entry
    let place: BrowserModel.Place
    var body: some View {
        HStack(spacing: 14) {
            CoverIcon(entry: entry, place: place)
            Text(verbatim: entry.name).foregroundStyle(.ink1).lineLimit(2)
            Spacer(minLength: 8)
            if entry.childCount > 0 { Text(verbatim: "\(entry.childCount)").monospacedDigit().foregroundStyle(.ink3) }
            Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
        }
        .contentShape(.rect)
    }
}

private struct CoverIcon: View {
    let entry: API.Entry
    let place: BrowserModel.Place
    var body: some View {
        let slot = FolderCovers.shared.slot(place.cover, entry.path)
        let poster = entry.posterUrl.isEmpty ? slot.cover?.posterUrl ?? slot.cover?.film?.posterUrl ?? "" : entry.posterUrl
        ZStack {
            if poster.isEmpty { Icon(entry.kind == "share" ? .server : entry.kind == "disc" ? .disc : .folder, size: 26).foregroundStyle(.ink2) } else {
                RemoteImage(poster, icon: .folder).frame(width: 30, height: 42).clipShape(.rect(cornerRadius: 5))
            }
        }
        .frame(width: 32, height: 42)
        .motion(.fade, value: poster)
        .onAppear { if entry.kind == "folder" { FolderCovers.shared.want(place.cover, entry.path) } }
        .onDisappear { FolderCovers.shared.leave(place.cover, entry.path) }
    }
}

private struct FileLine: View {
    let entry: API.Entry
    let item: API.MediaItem
    @Environment(AppModel.self) private var model
    @Environment(PlayerSession.self) private var session


    var body: some View {
        let shown = MetaStore.shared.dressed(item)
        let progress = model.progress(of: item)
        let known = item.isAudio ? nil : FileDetails.shared.slot(for: item).details
        let length = known?.duration ?? Double(item.durationSec)
        let features = !Preferences.shared.showsFormats ? [] : known.map { Feature.of($0, name: entry.name) } ?? MediaNames.features(ofFile: item)
        HStack(spacing: 14) {
            ZStack {
                if shown.posterUrl.isEmpty { Icon(item.isAudio ? .music : .fileVideo, size: 26).foregroundStyle(.ink2) } else {
                    RemoteImage(shown.posterUrl, icon: .film).frame(width: 30, height: 42).clipShape(.rect(cornerRadius: 5))
                }
            }
            .frame(width: 32, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.name).foregroundStyle(.ink1).lineLimit(2)
                HStack(spacing: 10) {
                    Text(Int64(entry.size), format: .byteCount(style: .file)).monospacedDigit()
                    if length > 0 { Text(verbatim: Clock.short(Int(length))).monospacedDigit() }
                    if progress > 0, progress < 0.97 { ProgressView(value: progress).tint(.ink2).frame(width: 60) }
                }
                .font(.footnote).foregroundStyle(.ink3)
                if !entry.date.isEmpty { Text(verbatim: entry.date).font(.footnote).monospacedDigit().foregroundStyle(.ink3) }
                if !features.isEmpty { HStack(spacing: 5) { ForEach(features.prefix(4)) { Badge($0, size: .small) } }.foregroundStyle(.ink2).padding(.top, 1) }
            }
            Spacer(minLength: 8)
            if model.isWatched(item) { Icon(.circleCheck, size: 18).foregroundStyle(.ink3).transition(.opacity) }
        }
        .contentShape(.rect)
        .motion(.fade, value: shown.posterUrl)
        // Only of what stays on the screen, and never beside a film that plays.
        .task {
            guard !item.isAudio, FileDetails.shared.slot(for: item).details == nil else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { await FileDetails.shared.load([item], beside: session) }
        }
    }
}

private extension API.Entry {
    var date: String {
        guard modTime > 0 else { return "" }
        // Milliseconds; some servers' lists say seconds.
        let d = Date(timeIntervalSince1970: Double(modTime) / (modTime > 100_000_000_000 ? 1000 : 1))
        return d.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Language.shared.code.locale))
    }
}

private struct PictureLine: View {
    let entry: API.Entry
    let picture: Picture
    var body: some View {
        HStack(spacing: 14) {
            RemoteImage(picture.thumb, icon: .image).frame(width: 42, height: 42).clipShape(.rect(cornerRadius: 6)).background { PictureSpot(id: picture.id) }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.name).foregroundStyle(.ink1).lineLimit(2)
                HStack(spacing: 10) {
                    Text(Int64(entry.size), format: .byteCount(style: .file))
                    if !entry.date.isEmpty { Text(verbatim: entry.date) }
                }
                .font(.footnote).monospacedDigit().foregroundStyle(.ink3)
            }
            Spacer(minLength: 8)
        }
        .contentShape(.rect)
    }
}

/// The pictures of a folder, close together.
private struct PictureGrid: View {
    let all: [Picture]
    let isTitled: Bool
    @Environment(\.horizontalSizeClass) private var width
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isTitled { SectionTitle(L("browser.picturesHeading")) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: width == .regular ? 140 : 104), spacing: 6)], spacing: 6) {
                ForEach(all) { PictureTile(picture: $0, all: all) }
            }
        }
        .padding(.horizontal, Space.margin(width))
    }
}

private struct FolderCard<M: View>: View {
    let entry: API.Entry
    let place: BrowserModel.Place
    let open: () -> Void
    @ViewBuilder let menu: () -> M
    var body: some View {
        let slot = FolderCovers.shared.slot(place.cover, entry.path)
        PosterCard(entry.name, subtitle: entry.year > 0 ? String(entry.year) : "", image: entry.posterUrl.isEmpty ? slot.cover?.posterUrl ?? "" : entry.posterUrl, icon: .folder, action: open, menu: menu)
            .onAppear { if entry.kind == "folder" { FolderCovers.shared.want(place.cover, entry.path) } }
            .onDisappear { FolderCovers.shared.leave(place.cover, entry.path) }
    }
}

private struct FilmCard<M: View>: View {
    let item: API.MediaItem
    let open: () -> Void
    @ViewBuilder let menu: () -> M
    @Environment(AppModel.self) private var model
    var body: some View {
        let i = MetaStore.shared.dressed(item)
        PosterCard(i.title, subtitle: i.episodeLabel.isEmpty ? (i.year > 0 ? String(i.year) : "") : i.episodeLabel, image: i.posterUrl, progress: model.progress(of: item), watched: model.isWatched(item), zoom: "browse/" + item.path, action: open, menu: menu)
    }
}
