import SwiftUI

/// Whose media information is asked for, without playing it.
enum MediaInfoTarget: Hashable {
    case file(API.MediaItem)
    /// `version`: the one its page shows, "" for the first.
    case item(API.MSItem, version: String = "")
}

/// 媒体信息 in a menu.
struct InfoButton: View {
    let target: MediaInfoTarget
    @Environment(Router.self) private var router
    init(_ target: MediaInfoTarget) { self.target = target }
    var body: some View {
        Button { router.sheet = .mediaInfo(target) } label: { Label(L("detail.mediaInfo"), icon: .fileVideo) }
    }
}

/// What a file is: container, picture, every sound and subtitle, where it lies.
struct MediaInfoSheet: View {
    let target: MediaInfoTarget
    @State private var sources: [API.MSSource]?
    @State private var version = ""
    @State private var error: String?
    @Environment(PlayerSession.self) private var session

    var body: some View {
        SheetPage(L("detail.mediaInfo")) {
            List {
                switch target {
                case .file(let f):
                    let s = FileDetails.shared.slot(for: f)
                    name(MetaStore.fileName(f.path))
                    cards(MediaInfoSection(file: f, details: s.details, layout: .none).cards)
                    if s.details == nil, FileDetails.canRead(f), !s.isSilent { waits }
                    place(f.path)
                case .item:
                    if let sources {
                        if let one = sources.first(where: { $0.id == version }) ?? sources.first {
                            if sources.count > 1 {
                                Picker(L("detail.version"), selection: $version) { ForEach(sources, id: \.id) { Text(verbatim: $0.name.isEmpty ? ServerFilmScreen.name($0) : $0.name).tag($0.id) } }
                            }
                            let all = MediaInfoSection(source: one, layout: .none)
                            name(all.name)
                            cards(all.cards)
                            place(one.path)
                        } else { EmptyState(.info, L("player.info.waitingData")).listRowBackground(Color.clear) }
                    } else if let error { ErrorLine(error) } else { waits }
                }
            }
            .kitForm()
            .textSelection(.enabled)
            .accessibilityIdentifier("mediainfo")
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
    }

    private var waits: some View { HStack { Spacer(); Spinner(size: 22); Spacer() }.listRowBackground(Color.clear) }

    @ViewBuilder private func name(_ n: String) -> some View {
        if !n.isEmpty { Section { Text(verbatim: n).font(.callout).foregroundStyle(.ink1) } }
    }

    private func cards(_ all: [MediaInfoSection.Card]) -> some View {
        ForEach(all) { c in
            Section(c.tag.isEmpty ? c.title : c.title + "  " + c.tag) {
                ForEach(Array(c.rows.filter { !$0.0.isEmpty && !$0.1.isEmpty }.enumerated()), id: \.offset) { _, r in SettingsValue(r.0, r.1) }
            }
        }
    }

    @ViewBuilder private func place(_ p: String) -> some View {
        if !p.isEmpty { Section(L("detail.path")) { Text(verbatim: p.removingPercentEncoding ?? p).font(.footnote).foregroundStyle(.ink2) } }
    }

    private func load() async {
        switch target {
        case .file(let f): await FileDetails.shared.load([f], beside: session)
        case .item(let i, let v):
            do {
                let d = try await Backend.shared.mediaServerDetail(i.serverId, itemID: i.id)
                version = d.sources.contains { $0.id == v } ? v : d.sources.first?.id ?? ""
                withMotion(.fade) { sources = d.sources }
            } catch is CancellationError {} catch { withMotion(.fade) { self.error = error.localizedDescription } }
        }
    }
}
