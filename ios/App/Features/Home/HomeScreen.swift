import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var isEditing = false
    @State private var size = CGSize(width: 402, height: 874)
    @State private var side = EdgeInsets()
    @State private var fold: CGFloat?
    /// It takes longer than a moment: the places of what comes show.
    @State private var isSlow = false
    @State private var edge = BoardEdge()
    @State private var film = FilmPull()
    private let hero = HomeHero(), around = Surroundings()

    private var hasSources: Bool { !model.servers.isEmpty || !model.shortcuts.isEmpty || !model.history.isEmpty }

    var body: some View {
        Group {
            if Preferences.shared.homeStyle == .welcome { WelcomeScreen().transition(.opacity) } else if hasSources { content.id(HomeContent.isMerged).transition(.opacity) } else {
                EmptyState(.library, L("home.empty"), action: L("sources.add")) { router.sheet = .addServer }.accessibilityIdentifier("home.empty")
            }
        }
        .navigationTitle(L("shell.home"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            if Preferences.shared.homeStyle == .library, let now = HomeContent.current(model) { ToolbarItem(placement: .topBarLeading) { LibrarySwitch(now: now) } }
        }
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        .sheet(isPresented: $isEditing) { HomeEditSheet() }
        .motion(.fade, value: Preferences.shared.homeStyle)
        .task(id: sources + Preferences.shared.homeStyle.rawValue) { await refresh(olderThan: 60) }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("-meter") { FrameMeter.shared.start() }; await DebugSetup.show()
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-rollto"), i + 1 < args.count { try? await Task.sleep(for: .seconds(5)); await FrameMeter.shared.roll(to: Double(args[i + 1])) }
            if args.contains("-roll") { try? await Task.sleep(for: .seconds(9)); await FrameMeter.shared.roll() } }
        #endif
        // What played moved on, here or on another device.
        .onChange(of: model.history.first?.playedAt) { Task { await goesOn() } }
        .onChange(of: phase) { _, p in if p == .active { Task { await refresh(olderThan: 60) } } }
    }

    private var sources: String { model.servers.map { $0.id + $0.libraryPaths.joined() }.joined() + model.shortcuts.map(\.path).joined() }

    private func reload() async {
        async let a: Void = LibraryStore.shared.scan(byUser: true)
        async let b: Void = refresh(olderThan: 0, all: true)
        _ = await (a, b)
    }

    /// The servers get a moment to take in the report of what was played.
    private func goesOn() async {
        await LibraryStore.shared.load()
        try? await Task.sleep(for: .seconds(1.2))
        await withTaskGroup(of: Void.self) { g in for s in model.mediaServers { g.addTask { await MediaServers.shared.refreshContinue(s.id) } } }
    }

    private func refresh(olderThan age: Double, all: Bool = false) async {
        await withTaskGroup(of: Void.self) { g in
            g.addTask { await LibraryStore.shared.load() }
            for s in model.mediaServers { g.addTask { await MediaServers.shared.refresh(s.id, olderThan: age, all: all) } }
        }
        for s in HomeContent.shelves(model) { if case .server(let v) = s.source { await MediaServers.shared.refreshRow(v) } }
    }

    private var content: some View {
        let layout = HomeLayout.shared
        let goOn = HomeContent.goOn(model)
        let next = HomeContent.nextUp(model)
        let all = HomeContent.shelves(model)
        let shelves = all.filter { !layout.hidden.contains($0.id) }
        let heroes = HeroItem.items(model, shelves: shelves)
        let favorites = layout.hidden.contains("favorites") ? [] : HomeContent.favorites(model)
        var rows: [BoardRow] = []
        if HomeContent.isMerged, !shelves.isEmpty { rows.append(BoardRow("libraries", L("home.mediaCenter.myMedia"), .thumb, items: shelves) { HomeLibraryCard(shelf: $0) }) }
        if !goOn.isEmpty { rows.append(BoardRow("continue", L("home.continueWatching"), .thumb, items: goOn, more: model.history.isEmpty ? nil : { router.push(.history) }) { ContinueCard(entry: $0) }) }
        if !next.isEmpty { rows.append(BoardRow("next", L("home.mediaCenter.nextUp"), .thumb, items: next.map(Tile.server)) { TileCard(tile: $0, shape: .thumb, space: "next") }) }
        for s in shelves {
            let tiles = s.tiles
            guard !tiles.isEmpty else { continue }
            // Two servers may both have a 电影.
            let title = HomeContent.isMerged && !s.place.isEmpty && model.mediaServers.count > 1 ? L("home.libraryWhere", ["name": s.name, "where": s.place]) : s.name
            rows.append(BoardRow(s.id, title, s.shape, items: tiles, more: { router.push(s.route) }) { TileCard(tile: $0, shape: s.shape, space: s.id) })
        }
        if !favorites.isEmpty { rows.append(BoardRow("favorites", L("nav.favorites"), items: favorites, more: { router.push(.favorites) }) { TileCard(tile: $0, space: "favorites") }) }
        let isBare = all.isEmpty, waits = isBare && isWaiting && (expects || !model.mediaServers.isEmpty)
        // 继续观看 comes first and is wide: its place is too, unless it is there already.
        if waits, isSlow { rows.append(BoardRow(waiting: "1", goOn.isEmpty ? .thumb : .poster)); rows.append(BoardRow(waiting: "2", .poster)) }
        if !waits { rows.append(BoardRow("footer") { footer(isBare: isBare) }) }
        return KitBoard("home", rows: rows, around: around, hero: hero(heroes, height: heroHeight, isWide: size.width > 660, side: side, fold: fold, waits: waits), edge: edge, film: film, refresh: reload)
            .ignoresSafeArea()
            .overlay { FilmPullView(film: film, refresh: reload) }
            .task(id: heroes.isEmpty) { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { film.prepare() } }
            .accessibilityAction(named: L("home.pull.refresh")) { Task { await reload() } }
            .accessibilityAction(named: L("home.pull.film")) { film.start() }
            .lightStatusBar(until: edge, !heroes.isEmpty)
            .task(id: waits) { isSlow = false; guard waits else { return }; try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { isSlow = true } }
            .task(id: heroes.map(\.image)) { ImageStore.shared.prefetch(heroes.map(\.image), pixels: 1800) }
            .onGeometryChange(for: CGSize.self) { $0.pageSize } action: { size = $0 }
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets.sides } action: { side = $0 }
            .onGeometryChange(for: CGFloat?.self) { $0.bookFold } action: { x in withMotion(.layout) { fold = x } }
    }

    /// Tall on a phone, a band on an iPad or in landscape.
    private var heroHeight: CGFloat { size.width > size.height ? max(300, size.height * 0.82) : width == .regular ? size.height * 0.52 : min(size.height * 0.7, size.width * 1.5) }

    /// Something is on the page, but its servers haven't told what yet.
    private var expects: Bool {
        model.servers.contains { !$0.libraryPaths.isEmpty } || !model.shortcuts.isEmpty
    }
    private var isWaiting: Bool {
        !LibraryStore.shared.hasLoaded || LibraryStore.shared.isScanning || model.mediaServers.contains { let h = MediaServers.shared.home($0.id); return h.value == nil && (h.isLoading || h.error == nil) }
    }
    /// Who didn't answer, and why.
    private var troubles: [String] {
        model.servers.compactMap { s in (LibraryStore.shared.failures[s.id] ?? (s.isMediaServer ? MediaServers.shared.home(s.id).error : nil)).map { "\(s.displayName): \($0)" } }
    }

    @ViewBuilder private func footer(isBare: Bool) -> some View {
        if isBare, !troubles.isEmpty {
            VStack(spacing: Space.l) {
                Icon(.server, size: 52).foregroundStyle(.ink3)
                ForEach(troubles, id: \.self) { Text(verbatim: $0).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center) }
                AsyncButton(L("common.retry"), icon: .rotateCw) { await reload() }.accessibilityIdentifier("home.retry")
            }
            .frame(maxWidth: 420).frame(maxWidth: .infinity).padding(Space.xl).padding(.top, 60)
        } else if isBare, HomeContent.libraries(model).isEmpty, !model.servers.isEmpty, model.mediaServers.isEmpty {
            // Only file servers and no folder of them here yet.
            VStack(spacing: Space.l) {
                Text(verbatim: L("home.noShelves")).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center)
                PrimaryButton(L("common.browse"), icon: .folder) { router.go(.files) }
            }
            .frame(maxWidth: .infinity).padding(Space.xl)
        } else if isBare {
            VStack(spacing: Space.l) {
                Text(verbatim: L("home.noShelves")).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center)
                PrimaryButton(L("home.choose"), icon: .libraryPlus) { isEditing = true }.accessibilityIdentifier("home.choose")
            }
            .frame(maxWidth: .infinity).padding(Space.xl)
        } else {
            SoftButton(L("home.edit"), icon: .sliders) { isEditing = true }.frame(maxWidth: .infinity).padding(.top, 4).accessibilityIdentifier("home.edit")
        }
    }
}

/// Which media library the home shows, with its maker's mark.
private struct LibrarySwitch: View {
    let now: API.MountServer
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.mediaServers.count > 1 {
            Menu {
                Picker(L("home.library"), selection: Binding { now.id } set: { id in Haptics.select(); withMotion(.fade) { HomeLayout.shared.server = id } }) {
                    ForEach(model.mediaServers) { s in Label(s.displayName, image: s.mark ?? "").tag(s.id) }
                }
            } label: { name(chevron: true) }
            .accessibilityIdentifier("home.library")
        } else { name(chevron: false) }
    }
    private func name(chevron: Bool) -> some View {
        HStack(spacing: 8) {
            if let m = now.mark { Image(m).resizable().scaledToFit().frame(width: 20, height: 20) }
            Text(verbatim: now.displayName).font(.system(.subheadline, weight: .semibold)).lineLimit(1).frame(maxWidth: 170).fixedSize()
            if chevron { Icon(.chevronDown, style: .line, size: 13) }
        }
        .padding(.horizontal, 6)
    }
}

/// Order, what is hidden, and the libraries that could come onto the page.
struct HomeEditSheet: View {
    @Environment(AppModel.self) private var model
    private let layout = HomeLayout.shared

    var body: some View {
        let all = HomeContent.libraries(model)
        let added = layout.arranged(all.filter { HomeContent.isAdded($0, model) }) { $0.id }
        let rest = all.filter { !HomeContent.isAdded($0, model) }
        SheetPage(L("home.edit")) {
            List {
                Section(L("settings.general.homeStyleLabel")) { HomeStylePicker().listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)).moveDisabled(true) }
                if !added.isEmpty {
                    Section(L("home.shelves")) {
                        ForEach(added) { s in
                            HStack(spacing: 12) {
                                name(s)
                                Spacer(minLength: 8)
                                if case .server(let v) = s.source, !HomeContent.isCurrent(v, model) {
                                    Button { withMotion(.layout) { model.setOnHome(v.serverId, "/" + v.id, false) } } label: { Icon(.circleMinus, size: 22).foregroundStyle(.ink3) }
                                        .buttonStyle(.plain).accessibilityLabel(L("menus.removeFromHome"))
                                } else { eye(s.id) }
                            }
                        }
                        .onMove { from, to in
                            var ids = added.map(\.id)
                            ids.move(fromOffsets: from, toOffset: to)
                            withMotion(.layout) { layout.setOrder(ids) }
                        }
                    }
                }
                Section {
                    HStack { RowLabel(L("nav.favorites"), icon: .heart); Spacer(); eye("favorites") }.moveDisabled(true)
                }
                if !rest.isEmpty {
                    Section(L("home.addable")) {
                        ForEach(rest) { s in
                            Button {
                                guard case .server(let v) = s.source else { return }
                                withMotion(.layout) { layout.setOrder(added.map(\.id) + [s.id]); layout.setHidden(s.id, false); model.setOnHome(v.serverId, "/" + v.id, true) }
                            } label: {
                                HStack(spacing: 12) { name(s); Spacer(minLength: 8); Icon(.circlePlus, size: 22).foregroundStyle(.ink1) }.contentShape(.rect)
                            }
                            .accessibilityIdentifier("home.add." + s.name)
                        }
                        .moveDisabled(true)
                    }
                }
            }
            .kitForm()
            .environment(\.editMode, .constant(.active))
        }
        .presentationDetents([.medium, .large])
    }

    private func name(_ s: HomeShelf) -> some View {
        HStack(spacing: 14) {
            Icon(s.icon, size: 24).foregroundStyle(.ink2)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: s.name).foregroundStyle(.ink1)
                if !s.place.isEmpty, s.place != s.name { Text(verbatim: s.place).font(.footnote).foregroundStyle(.ink3) }
            }
        }
        .opacity(layout.hidden.contains(s.id) ? 0.45 : 1)
    }

    private func eye(_ id: String) -> some View {
        let on = !layout.hidden.contains(id)
        return Button { Haptics.select(); withMotion(.layout) { layout.setHidden(id, on) } } label: { Icon(on ? .eye : .eyeOff, size: 22).foregroundStyle(on ? .ink1 : .ink3) }
            .buttonStyle(.plain).accessibilityLabel(L(on ? "common.hide" : "common.show"))
    }
}

struct HomeStylePicker: View {
    var body: some View {
        @Bindable var own = Preferences.shared
        Segmented($own.homeStyle, Preferences.HomeStyle.allCases.map { ($0, L("home.styles.\($0.rawValue)")) }, wide: true).accessibilityIdentifier("home.style")
    }
}
