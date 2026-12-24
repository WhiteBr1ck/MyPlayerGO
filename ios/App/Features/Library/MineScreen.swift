import SwiftUI

/// The order of 我的, of this device. The pinned folders are the ones of the
/// desktop's sidebar and go along with the account.
@Observable
final class Mine {
    static let shared = Mine()
    enum Part: String, CaseIterable { case pins, history, tickets, favorites, downloads
        var title: String { switch self { case .pins: L("mine.pins"); case .history: L("nav.history"); case .tickets: L("ticket.wallet.tab"); case .favorites: L("nav.favorites"); case .downloads: L("nav.downloads") } }
        var icon: IconName { switch self { case .pins: .pin; case .history: .history; case .tickets: .ticket; case .favorites: .heart; case .downloads: .download } }
    }
    private(set) var order: [Part]

    init() {
        let kept = (UserDefaults.standard.stringArray(forKey: "mine.parts") ?? []).compactMap(Part.init)
        // A part that is new comes where it stands by itself.
        order = kept
        for (n, p) in Part.allCases.enumerated() where !kept.contains(p) { order.insert(p, at: min(n, order.count)) }
    }

    func setOrder(_ ids: [String]) { order = ids.compactMap(Part.init); UserDefaults.standard.set(order.map(\.rawValue), forKey: "mine.parts") }

    /// Until 23 December the phone kept pins of its own.
    func migrate(_ model: AppModel) async {
        struct Old: Decodable { var name: String, server: String, shortcut: String, path: String }
        guard let d = UserDefaults.standard.data(forKey: "mine.pins") else { return }
        var all = model.pins
        for (n, o) in ((try? JSONDecoder().decode([Old].self, from: d)) ?? []).enumerated() {
            var p = API.SidebarPin()
            (p.id, p.name, p.path) = (API.SidebarPin.newId(n), o.name, o.path)
            (p.kind, p.serverId) = o.server.isEmpty ? ("shortcut", o.shortcut) : ("server", o.server)
            if !all.contains(where: { $0.isSame(as: p) }) { all.append(p) }
        }
        do { if all != model.pins { try await model.savePins(all) }; UserDefaults.standard.removeObject(forKey: "mine.pins") } catch {}
    }
}

extension API.SidebarPin {
    static func newId(_ n: Int = 0) -> String { "pin-" + String(Int(Date.now.timeIntervalSince1970 * 1000) + n, radix: 36) }
    func isSame(as o: API.SidebarPin) -> Bool { kind == o.kind && serverId == o.serverId && path == o.path }
    var route: Route { kind == "shortcut" ? .shortcut(serverId, path: path) : .folder(server: serverId, path: path) }
}

extension AppModel {
    func isPinned(_ p: API.SidebarPin) -> Bool { pins.contains { $0.isSame(as: p) } }
    func togglePin(_ p: API.SidebarPin) async throws {
        var p = p
        p.id = API.SidebarPin.newId()
        try await savePins(isPinned(p) ? pins.filter { !$0.isSame(as: p) } : pins + [p])
    }
    /// Of a server that was removed there is nothing to open.
    var shownPins: [API.SidebarPin] { pins.filter { p in p.kind == "shortcut" ? shortcuts.contains { $0.id == p.serverId } : server(p.serverId) != nil } }
}

/// 我的: the pinned folders, what was played, what one likes, what is here.
struct MineScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.zoomSpace) private var zoom
    @Environment(\.accent) private var accent
    @State private var arranges = false
    private let mine = Mine.shared

    var body: some View {
        KitBoard(sections: mine.order.compactMap(section), card: { AnyView(card($0, $1).environment(model).environment(router).environment(session).environment(\.zoomSpace, zoom).environment(\.accent, accent)) },
                 refresh: { await model.refresh(); await Downloads.shared.load() })
            .ignoresSafeArea()
            .navigationTitle(L("shell.mine"))
            .toolbar { ToolbarItem(placement: .primaryAction) { Button { arranges = true } label: { Label(L("mine.arrange"), icon: .sliders, style: .line) }.accessibilityIdentifier("mine.arrange") } }
            .sheet(isPresented: $arranges) {
                SheetPage(L("mine.arrange")) {
                    KitList(sections: [
                        .init(id: "parts", title: model.shownPins.isEmpty ? "" : L("mine.sections"), rows: mine.order.filter { $0 != .pins || !model.shownPins.isEmpty }.map { KitRow(id: $0.rawValue, title: $0.title, icon: $0.icon, opens: false) }),
                        .init(id: "pins", title: L("mine.pins"), rows: model.shownPins.map { KitRow(id: $0.id, title: $0.name, icon: .folder, detail: place($0), opens: false) }),
                    ], move: { part, ids in
                        if part == "parts" { mine.setOrder(ids) } else {
                            // Those that don't show here keep their places at the end.
                            let shown = ids.compactMap { id in model.pins.first { $0.id == id } }
                            save { try await model.savePins(shown + model.pins.filter { p in !ids.contains(p.id) }) }
                        }
                    }).ignoresSafeArea(edges: .bottom)
                }
                .presentationDetents([.medium, .large])
            }
            .task { await Downloads.shared.load(); await mine.migrate(model); await LibraryStore.shared.load() }
            .accessibilityIdentifier("library")
    }

    private func save(_ work: @escaping () async throws -> Void) { Task { do { try await work() } catch { Toast.error(error.localizedDescription) } } }
    private func place(_ p: API.SidebarPin) -> String { model.server(p.serverId)?.displayName ?? "" }

    // MARK: What there is

    private var played: [API.HistoryEntry] { Array(model.history.sorted { $0.playedAt > $1.playedAt }.prefix(20)) }
    private var loads: [API.DownloadItem] { Array((Downloads.shared.active + Downloads.shared.done).prefix(20)) }

    private func section(_ p: Mine.Part) -> BoardSection? {
        switch p {
        case .pins:
            let l = model.shownPins
            return l.isEmpty ? nil : BoardSection(id: p.rawValue, title: p.title, shape: .tiles, items: l.map(\.id))
        case .history: return BoardSection(id: p.rawValue, title: p.title, shape: .shelf(.thumb), items: played.map(\.key), empty: (p.icon, L("history.emptyTitle"))) { router.push(.history) }
        case .tickets: return BoardSection(id: p.rawValue, title: p.title, shape: .shelf(.poster), items: Tickets.shared.all.prefix(20).map(\.id), empty: (p.icon, L("ticket.wallet.emptyTitle"))) { router.push(.tickets) }
        case .favorites: return BoardSection(id: p.rawValue, title: p.title, shape: .shelf(.poster), items: HomeContent.favorites(model).prefix(24).map(\.id), empty: (p.icon, L("favorites.emptyTitle"))) { router.push(.favorites) }
        case .downloads: return BoardSection(id: p.rawValue, title: p.title, detail: downloads, shape: .shelf(.poster), items: loads.map(\.id), empty: (p.icon, L("downloads.emptyTitle"))) { router.push(.downloads) }
        }
    }

    @ViewBuilder private func card(_ part: String, _ id: String) -> some View {
        switch Mine.Part(rawValue: part) {
        case .pins: if let p = model.pins.first(where: { $0.id == id }) { PinTile(pin: p, place: place(p)) { router.push(p.route) } remove: { save { try await model.togglePin(p) } } }
        case .history: if let h = played.first(where: { $0.key == id }) { HistoryCard(entry: h) { save { try await model.saveHistory(model.history.filter { $0 != h }) } } }
        case .tickets: TicketCard(id: id)
        case .favorites: if let t = HomeContent.favorites(model).first(where: { $0.id == id }) { TileCard(tile: t, space: "mine") }
        case .downloads: DownloadCard(id: id)
        case nil: EmptyView()
        }
    }

    /// What is on its way.
    private var downloads: String {
        let all = Downloads.shared, going = all.active.filter(\.isGoing)
        if !going.isEmpty {
            let total = going.reduce(0) { $0 + $1.total }, bytes = going.reduce(0) { $0 + $1.bytes }
            return L("mine.downloading", ["count": going.count]) + (total > 0 ? "  \(min(100, bytes * 100 / total))%" : "")
        }
        if all.active.contains(where: { $0.state == "failed" }) { return L("downloads.failed") }
        return all.active.isEmpty ? "" : L("downloads.paused")
    }
}

private struct PinTile: View {
    let pin: API.SidebarPin
    let place: String
    let open: () -> Void, remove: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Icon(.folder, size: 24).foregroundStyle(.ink1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: pin.name).font(.system(.subheadline, weight: .medium)).foregroundStyle(.ink1)
                    if !place.isEmpty { Text(verbatim: place).font(.caption).foregroundStyle(.ink3) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 62).background(.raised, in: .rect(cornerRadius: 18, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 18, style: .continuous))
        .contextMenu { Button(role: .destructive, action: remove) { Label(L("mine.unpin"), icon: .pinOff) } }
        .accessibilityElement(children: .combine).accessibilityIdentifier("pin." + pin.name)
    }
}

struct HistoryCard: View {
    let entry: API.HistoryEntry
    let remove: () -> Void
    @Environment(PlayerSession.self) private var session
    @Environment(Router.self) private var router
    var body: some View {
        let h = HistoryLook(entry)
        MediaCard(.thumb, h.title, subtitle: [h.episode.split(separator: " ").first.map(String.init) ?? "", h.rest].filter { !$0.isEmpty }.joined(separator: "  "),
                  artwork: Artwork(image: h.image, icon: h.raw.isAudio ? .music : .film, progress: h.isDone ? 0 : h.progress, watched: h.isDone, logo: h.logo), play: h.raw.isAudio ? nil : { h.play(session) }) { h.raw.isAudio ? h.play(session) : h.open(router) } menu: { HistoryMenu(look: h, remove: remove) }
    }
}

private struct DownloadCard: View {
    let id: String
    @Environment(PlayerSession.self) private var session
    @Environment(Router.self) private var router
    var body: some View {
        // Looks itself: the numbers change all the time.
        if let d = (Downloads.shared.active + Downloads.shared.done).first(where: { $0.id == id }) {
            let isHere = Downloads.shared.done.contains { $0.id == id }
            MediaCard(.poster, d.name, subtitle: isHere ? (d.episodeLabel.isEmpty ? Bytes.text(max(d.bytes, d.total)) : d.episodeLabel) : d.isGoing ? "\(Int(d.progress * 100))%" : L(d.state == "failed" ? "downloads.failed" : "downloads.paused"),
                      artwork: Artwork(image: d.posterUrl, icon: d.folder ? .folder : .film, progress: isHere ? 0 : max(0.01, d.progress))) {
                // A folder, and what isn't here yet, is on the page.
                if isHere, !d.folder || d.disc { session.play(d.media) } else { router.push(.downloads) }
            } menu: { EmptyView() }
        }
    }
}
