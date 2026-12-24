import SwiftUI

/// What the rows of the page need: where they play and what they open.
@Observable
final class LivePage {
    enum Sheet: Identifiable {
        case guide(API.ChannelView), programme(API.ChannelView, API.Programme), edit(API.Source), add, sources, groups
        var id: String {
            switch self {
            case .guide(let c): "guide" + c.id
            case .programme(let c, let p): "programme\(c.id)\(p.start)"
            case .edit(let s): "edit" + s.id
            case .add: "add"
            case .sources: "sources"
            case .groups: "groups"
            }
        }
    }
    let store = LiveStore.shared
    @ObservationIgnored var session: PlayerSession!
    var sheet: Sheet?

    func play(_ c: API.ChannelView) {
        Haptics.tap()
        // It plays already: back to the picture.
        if session.channelId == c.id, session.problem == nil { session.isPresented = true; return }
        session.playChannel(c.asChannel, group: store.playGroup)
    }
}

/// 电视直播.
struct LiveScreen: View {
    @Environment(PlayerSession.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var type
    @State private var page = LivePage()
    @State private var folding: CGFloat?
    @Environment(\.sideBarEdge) private var barEdge

    /// Set before the first row asks for it.
    private var ready: LivePage { page.session = session; return page }

    var body: some View {
        let page = ready, store = page.store
        @Bindable var bound = store
        @Bindable var sheets = page
        LoadingContent(store.state, retry: { Task { await store.load() } }) { _ in
            content(page).id(store.showsGuide).transition(.opacity)
        } skeleton: { LiveSkeleton() }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaBar(edge: .top, spacing: 0) {
            if store.query.isEmpty, !store.index.channels.isEmpty { GroupBar(page: page) }
        }
        .navigationTitle(L("iptv.nav"))
        .toolbarTitleDisplayMode(.inline)
        .searchable(text: $bound.query, placement: width == .regular ? .automatic : height == .compact ? .toolbar : .navigationBarDrawer(displayMode: .always), prompt: L("iptv.searchPlaceholder"))
        .searchToolbarBehavior(height == .compact ? .minimize : .automatic)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { withMotion(.fade) { store.showsGuide.toggle() } } label: { Label(L("live.guide"), icon: .calendarDays, style: .line) }
                    .accessibilityAddTraits(store.showsGuide ? .isSelected : [])
                    .accessibilityIdentifier("live.guide")
                if barEdge == nil { Menu { menu(page) } label: { Label(L("common.more"), icon: .moreHorizontal, style: .line) }.accessibilityIdentifier("live.more") }
            }
            if barEdge != nil { MoreItem(edge: barEdge) { menu(page) } }
        }
        .task { await store.run() }
        .sheet(item: $sheets.sheet) { LiveSheet(sheet: $0, page: page) }
    }

    @ViewBuilder private func content(_ page: LivePage) -> some View {
        let store = page.store
        if store.shown.isEmpty { empty(page) }
        else if store.showsGuide {
            if width == .regular || height == .compact { GuideGrid(page: page, isSmall: height == .compact) } else { GuideList(page: page) }
        } else if (store.look ?? (width == .regular ? .grid : .list)) == .grid { grid(page) } else { list(page) }
    }

    private func list(_ page: LivePage) -> some View {
        List {
            LiveProblems(page: page)
            ForEach(page.store.shown) { c in
                LiveRow(channel: c, page: page)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(c.id == page.store.shown.first?.id ? .hidden : .automatic, edges: .top)
                    .listRowInsets(.init(top: 10, leading: 16, bottom: 10, trailing: 16))
                    .alignmentGuide(.listRowSeparatorLeading) { _ in type.isAccessibilitySize ? 0 : 106 }
                    .swipeActions(edge: .leading) {
                        let on = page.store.isFavorite(c.id)
                        Button { page.store.toggleFavorite(c) } label: { Label(L(on ? "iptv.menu.unfavorite" : "iptv.menu.favorite"), icon: on ? .heartMinus : .heart) }.tint(.pink)
                    }
                    .contextMenu { ChannelMenu(channel: c, page: page) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .id(page.store.list)
        .transition(.opacity)
        .refreshable { await page.store.refresh() }
    }

    private func grid(_ page: LivePage) -> some View {
        ScrollView {
            VStack(spacing: Space.m) {
                LiveProblems(page: page).padding(.horizontal, Space.margin(width))
                LazyVGrid(columns: gridColumns(width == .regular ? 200 : 158, spacing: 14, folding: folding), spacing: 22) {
                    ForEach(page.store.shown) { c in LiveCard(channel: c, page: page).contextMenu { ChannelMenu(channel: c, page: page) } }
                }
                .foldingWidth($folding)
                .padding(.horizontal, Space.margin(width))
            }
            .padding(.vertical, Space.m)
        }
        .id(page.store.list)
        .transition(.opacity)
        .refreshable { await page.store.refresh() }
    }

    @ViewBuilder private func empty(_ page: LivePage) -> some View {
        let store = page.store, q = store.query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { EmptyState(.searchX, L("iptv.noResults", ["q": q])) }
        else if store.sources.isEmpty { EmptyState(.tv, L("iptv.emptyTitle"), action: L("iptv.addPlaylist")) { page.sheet = .add } }
        else if store.list == "fav:" { EmptyState(.heart, L("iptv.noFavorites")) }
        else if store.list == "recent:" { EmptyState(.history, L("iptv.noRecent")) }
        else {
            // Only a playlist that couldn't be read, or is being read.
            VStack(spacing: Space.l) {
                if store.busy.isEmpty { LiveProblems(page: page) } else { Spinner(size: 26).foregroundStyle(.ink3); Text(L("iptv.source.loading")).font(.callout).foregroundStyle(.ink2) }
            }
            .padding(Space.xl).frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func menu(_ page: LivePage) -> some View {
        let store = page.store
            if !store.showsGuide {
                MenuChoice(L("live.look"), Binding { store.look ?? (width == .regular ? .grid : .list) } set: { store.look = $0 }, [(LiveStore.Look.list, L("iptv.viewList")), (.grid, L("iptv.viewGrid"))])
            }
            Section {
                Button { Task { await store.refresh() } } label: { Label(L("iptv.refreshAll"), icon: .rotateCw) }.disabled(!store.busy.isEmpty)
                Button { page.sheet = .sources } label: { Label(L("live.playlists"), icon: .list) }
                Button { page.sheet = .add } label: { Label(L("iptv.addPlaylist"), icon: .plus) }
            }
    }
}

/// Playlists that couldn't be read, with a way to try again.
struct LiveProblems: View {
    let page: LivePage
    var body: some View {
        ForEach(page.store.sources.filter { !$0.lastError.isEmpty }) { s in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: s.name).font(.label).foregroundStyle(.ink1).lineLimit(1)
                    ErrorLine(LiveError.plain(s.lastError))
                }
                Spacer(minLength: 8)
                RoundButton(.rotateCw, L("common.retry"), size: .small, isBusy: page.store.busy.contains(s.id)) { Task { await page.store.refresh(s.id) } }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(.raised, in: .rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.hairline, lineWidth: 0.5) }
            .contentShape(.rect)
            .onTapGesture { page.sheet = .edit(s) }
            .listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(.init(top: 6, leading: 16, bottom: 6, trailing: 16))
        }
    }
}

private struct LiveSkeleton: View {
    var body: some View {
        VStack(spacing: 24) {
            ForEach(0..<8, id: \.self) { _ in
                HStack(spacing: 14) {
                    Bone(width: 92, height: 56, radius: Radius.thumb)
                    VStack(alignment: .leading, spacing: 10) { Bone(width: 130, height: 13); Bone(height: 10); Bone(width: 100, height: 9) }
                }
            }
        }
        .padding(16).padding(.top, 50)
    }
}

/// What opens over the page.
struct LiveSheet: View {
    let sheet: LivePage.Sheet
    let page: LivePage
    var body: some View {
        switch sheet {
        case .guide(let c): ChannelGuideSheet(channel: c, page: page)
        case .programme(let c, let p): ProgrammeSheet(channel: c, programme: p, page: page)
        case .edit(let s): LiveSourceSheet(source: s)
        case .add: LiveSourceSheet(source: nil)
        case .sources: SheetPage(L("live.playlists")) { LiveSourceList() }
        case .groups: GroupSheet(page: page)
        }
    }
}
