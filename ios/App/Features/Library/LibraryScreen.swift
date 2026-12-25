import SwiftUI

extension API.MountServer {
    var isBad: Bool { needsLogin || status == "error" }
    var state: String { needsLogin ? L("sources.needsLogin") : status == "error" ? L("sources.offline") : self.protocol }
}

/// The films and shows of a folder, as a wall.
struct FolderWallScreen: View {
    let id: String, name: String
    @AppStorage("wall.files.order") private var order = "added"
    @AppStorage("wall.files.filter") private var filter = ""
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let shelf = LibraryStore.shared.shelves.first { $0.id == id }
        let works = arranged(shelf?.works ?? [])
        Group {
            if works.isEmpty { EmptyState(.film, L(filter.isEmpty ? "home.emptyShelf" : "ms.libNoMatch"), action: filter.isEmpty ? nil : L("library.clearFilters")) { filter = "" } } else {
                ScrollView { PosterGrid(items: works) { WorkCard(work: $0, space: "files") }.padding(.vertical, Space.m) }.fastScroller(works.count) { place(works, $0) }
            }
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .refreshable { await LibraryStore.shared.scan(byUser: true) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(L("browser.sortMode"), selection: $order.animation(Motion.layout.animation)) { ForEach(["added", "name", "premiere", "rating"], id: \.self) { Text(verbatim: L("ms.sorts." + $0)).tag($0) } }
                    Picker(L("library.filter"), selection: $filter.animation(Motion.layout.animation)) {
                        Text(verbatim: L("ms.filters.all")).tag("")
                        Text(verbatim: L("ms.filters.unplayed")).tag("unplayed")
                        Text(verbatim: L("ms.filters.favorite")).tag("favorite")
                    }
                    if let shelf { Section { Button { router.push(shelf.route) } label: { Label(L("menus.openFolder"), icon: .folderOpen) } } }
                } label: { Label(L("browser.sortMode"), icon: .sort, style: .line) }
            }
        }
    }

    /// What the scroller says: what the wall is sorted by.
    private func place(_ all: [Work], _ i: Int) -> String {
        guard all.indices.contains(i) else { return "" }
        let w = all[i], m = MetaStore.shared.known(w.sample)
        switch order {
        case "name": return Pinyin.initial(WorkLook(w, meta: m, cover: nil).title)
        case "premiere": let y = m?.year ?? w.sample.year; return y > 0 ? String(y) : ""
        case "rating": return (m?.rating ?? 0) > 0 ? String(format: "%.1f", m!.rating) : ""
        default: return w.added > 0 ? Date(timeIntervalSince1970: Double(w.added) / 1000).formatted(.dateTime.year().month(.twoDigits)) : ""
        }
    }

    private func arranged(_ all: [Work]) -> [Work] {
        let l = switch filter {
        case "unplayed": all.filter { w in w.files.contains { !model.isWatched($0) } }
        case "favorite": all.filter { w in w.files.contains { model.isFavorite($0.id) } }
        default: all
        }
        guard order != "added" else { return l.sorted { $0.added > $1.added } }
        let look = l.map { w in (w, MetaStore.shared.known(w.sample)) }
        switch order {
        case "name": return look.map { ($0.0, WorkLook($0.0, meta: $0.1, cover: nil).title) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map(\.0)
        case "premiere": return look.sorted { ($0.1?.year ?? $0.0.sample.year) > ($1.1?.year ?? $1.0.sample.year) }.map(\.0)
        default: return look.sorted { ($0.1?.rating ?? 0) > ($1.1?.rating ?? 0) }.map(\.0)
        }
    }
}
