import SwiftUI

/// 欢迎页: a greeting, what to begin with, the servers, what was played last.
struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.zoomSpace) private var zoom
    @Environment(\.accent) private var accent
    @State private var picks: Pick?
    private enum Pick { case film, folder }

    private var played: [API.HistoryEntry] { Array(model.history.sorted { $0.playedAt > $1.playedAt }.prefix(20)) }

    var body: some View {
        KitBoard(sections: sections, card: { AnyView(card($0, $1).environment(model).environment(router).environment(session).environment(\.zoomSpace, zoom).environment(\.accent, accent)) }, refresh: { await model.refresh() })
            .ignoresSafeArea()
            .navigationTitle(L("shell.home")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
            .fileImporter(isPresented: Binding { picks != nil } set: { if !$0 { picks = nil } }, allowedContentTypes: picks == .folder ? [.folder] : [.movie, .audio, .data]) { r in
                let folder = picks == .folder
                picks = nil
                guard case .success(let url) = r else { return }
                guard folder else { router.open(url: url); return }
                Task {
                    do {
                        let s = try DeviceFolders.shared.add(url)
                        try await model.saveShortcuts(model.shortcuts + [s])
                        router.go(.library, .shortcut(s.id, path: ""))
                    } catch { Toast.error(error.localizedDescription) }
                }
            }
            .accessibilityIdentifier("home.welcome")
    }

    private var sections: [BoardSection] {
        var out = [BoardSection(id: "hello", title: "", shape: .full, items: ["hello"]), BoardSection(id: "begin", title: "", shape: .full, items: ["begin"])]
        if !model.servers.isEmpty || !model.shortcuts.isEmpty { out.append(.init(id: "servers", title: L("common.library"), shape: .tiles, items: model.servers.map(\.id) + model.shortcuts.map(\.id)) { router.go(.files) }) }
        if !played.isEmpty { out.append(.init(id: "played", title: L("home.welcome.recentlyPlayed"), shape: .shelf(.thumb), items: played.map(\.key)) { router.push(.history) }) }
        return out
    }

    @ViewBuilder private func card(_ part: String, _ id: String) -> some View {
        switch part {
        case "hello": hello
        case "begin":
            HStack(spacing: 10) {
                begin(.fileVideo, L("sources.openFile")) { picks = .film }
                begin(.folderPlus, L("welcome.folder")) { picks = .folder }
                begin(.server, L("welcome.server")) { router.sheet = .addServer }
            }
        case "servers":
            if let s = model.server(id) { Tile(icon: s.icon, mark: s.mark, title: s.displayName, detail: s.state, isBad: s.isBad) { router.push(.server(s.id)) } }
            else if let f = model.shortcuts.first(where: { $0.id == id }) { Tile(icon: .folder, title: f.name) { router.push(.shortcut(f.id, path: "")) } }
        default: if let h = played.first(where: { $0.key == id }) { HistoryCard(entry: h) { Task { try? await model.saveHistory(model.history.filter { $0 != h }) } } }
        }
    }

    private var hello: some View {
        TimelineView(.everyMinute) { t in
            let hour = Calendar.current.component(.hour, from: t.date), locale = Language.shared.code.locale
            let greeting = L("home.greetings." + (hour < 5 ? "lateNight" : hour < 11 ? "morning" : hour < 13 ? "noon" : hour < 18 ? "afternoon" : "evening"))
            let name = model.account?.name ?? ""
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: greeting + (name.isEmpty ? "" : L("common.commaSep") + name)).font(.system(.largeTitle, weight: .bold)).foregroundStyle(.ink1).minimumScaleFactor(0.7).lineLimit(2)
                    Text(verbatim: t.date.formatted(.dateTime.month(.wide).day().weekday(.wide).locale(locale))).font(.subheadline).foregroundStyle(.ink3)
                }
                Spacer(minLength: 0)
                if let p = model.account { Avatar(profile: p, size: 56) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func begin(_ i: IconName, _ s: String, _ go: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); go() } label: {
            VStack(alignment: .leading, spacing: 18) {
                Icon(i, size: 30)
                Text(verbatim: s).font(.system(.subheadline, weight: .semibold)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .foregroundStyle(.ink1).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.raised, in: .rect(cornerRadius: 22, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
    }

    private struct Tile: View {
        let icon: IconName
        var mark: String?
        let title: String
        var detail = ""
        var isBad = false
        let open: () -> Void
        var body: some View {
            Button(action: open) {
                HStack(spacing: 12) {
                    if let mark { Image(mark).resizable().scaledToFit().frame(width: 26, height: 26) } else { Icon(icon, size: 24).foregroundStyle(.ink1) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: title).font(.system(.subheadline, weight: .medium)).foregroundStyle(.ink1)
                        if !detail.isEmpty { Text(verbatim: detail).font(.caption).foregroundStyle(isBad ? .bad : .ink3) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 62).background(.raised, in: .rect(cornerRadius: 18, style: .continuous)).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
        }
    }
}

extension API.HistoryEntry { var key: String { "\(playedAt)|\(mediaId)|\(path)" } }

/// A library of 媒体中心: a server's own card, or a folder with the picture of its newest film.
struct HomeLibraryCard: View {
    let shelf: HomeShelf
    @Environment(Router.self) private var router
    var body: some View {
        switch shelf.source {
        case .server(let v): LibraryCard(view: v)
        case .files(let s):
            let picture = s.works.lazy.compactMap { MetaStore.shared.slot(for: $0.sample).meta?.backdropUrl }.first { !$0.isEmpty }
            MediaCard(.thumb, shelf.name, subtitle: L("home.itemCount", ["count": s.works.count]), artwork: Artwork(image: picture, icon: .folder)) { router.push(shelf.route) } menu: { EmptyView() }
        }
    }
}
