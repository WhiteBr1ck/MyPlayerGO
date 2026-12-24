import SwiftUI

/// What is being downloaded and what is here.
struct DownloadsScreen: View {
    @Environment(PlayerSession.self) private var session
    @Environment(\.accent) private var accent
    @State private var removing: API.DownloadItem?
    @State private var opened: API.DownloadItem?
    private let downloads = Downloads.shared

    var body: some View {
        Group {
            if downloads.state.items.isEmpty {
                if downloads.isLoaded { EmptyState(.download, L("downloads.emptyTitle")) } else { Color.clear }
            } else { list }
        }
        .navigationTitle(L("nav.downloads"))
        .toolbar { if !downloads.active.isEmpty { ToolbarItem(placement: .primaryAction) { menu } } }
        .task { await downloads.load() }
        .confirmationDialog(removing.map { L("downloads.deleteTitle", ["title": $0.title]) } ?? "", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible) {
            Button(L("downloads.delete"), role: .destructive) { if let r = removing { run { try await Backend.shared.downloadDelete(r.id) } } }
        }
        .sheet(item: $opened) { DownloadedFolder(item: $0) }
    }

    private var list: some View {
        List {
            if !downloads.active.isEmpty {
                Section {
                    ForEach(downloads.active) { d in
                        ActiveRow(item: d) { toggle(d) }
                            .swipeActions { Button(L("downloads.cancel"), role: .destructive) { run { try await Backend.shared.downloadCancel(d.id) } }.tint(.red) }
                            .contextMenu {
                                Button { toggle(d) } label: { Label(L(d.toggleKey), icon: d.toggleIcon) }
                                Button(role: .destructive) { run { try await Backend.shared.downloadCancel(d.id) } } label: { Label(L("downloads.cancel"), icon: .trash) }
                            }
                    }
                } header: { Text(L("downloads.sectionActive")) } footer: { if downloads.state.pausedForPlayback { Text(L("downloads.pausedForPlayback")) } }
            }
            if !downloads.done.isEmpty {
                Section {
                    ForEach(downloads.done) { d in
                        Button { play(d) } label: { DoneRow(item: d) }
                            .swipeActions { Button(L("common.remove"), role: .destructive) { removing = d }.tint(.red) }
                            .contextMenu {
                                Button { play(d) } label: { Label(L("common.play"), icon: .play) }
                                Button(role: .destructive) { removing = d } label: { Label(L("downloads.delete"), icon: .trash) }
                            }
                            .accessibilityIdentifier("download.\(d.title)")
                    }
                } header: { Text(L("downloads.sectionDone")) } footer: { Text(L("downloads.free", ["size": size(downloads.state.freeBytes)])) }
            }
        }
        .kitForm()
    }

    private var menu: some View {
        let going = downloads.active.contains { $0.state == "downloading" || $0.state == "queued" }
        return Button {
            run { going ? try await Backend.shared.downloadsPauseAll() : try await Backend.shared.downloadsResumeAll() }
            if !going { downloads.keepGoing() }
        } label: { Label(L(going ? "downloads.pauseAll" : "downloads.resumeAll"), icon: going ? .pause : .play, style: .line) }
    }

    private func toggle(_ d: API.DownloadItem) {
        Haptics.tap()
        run {
            if d.isGoing { try await Backend.shared.downloadPause(d.id) } else {
                try await Backend.shared.downloadResume(d.id)
                downloads.keepGoing()
            }
        }
    }

    /// The address it came from: the backend plays the copy on the phone, and
    /// the history and the server's progress stay those of the original.
    private func play(_ d: API.DownloadItem) {
        if d.folder, !d.disc { opened = d; return }
        session.play(d.media)
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { Toast.error(error.localizedDescription) } }
    }
}

private func size(_ n: Int) -> String { Int64(n).formatted(.byteCount(style: .file)) }

extension API.DownloadItem {
    /// A file nothing is known of goes by its own name, as in its folder.
    var name: String { posterUrl.isEmpty && remoteId.isEmpty && !folder && !path.isEmpty ? MetaStore.fileName(path) : title }
    var isGoing: Bool { state == "downloading" || state == "queued" }
    var progress: Double { total > 0 ? min(1, Double(bytes) / Double(total)) : 0 }
    var toggleKey: String { isGoing ? "downloads.pause" : state == "failed" ? "downloads.retry" : "downloads.resume" }
    var toggleIcon: IconName { isGoing ? .pause : state == "failed" ? .rotateCw : .play }

    var media: API.MediaItem {
        var m = API.MediaItem()
        (m.id, m.serverId, m.path, m.remoteId) = (mediaId, serverId, path, remoteId)
        (m.title, m.originalTitle, m.year, m.kind, m.episodeLabel) = (title, originalTitle, year, kind, episodeLabel)
        (m.posterUrl, m.backdropUrl, m.durationSec, m.hasBlurayMenu, m.isRealFile) = (posterUrl, backdropUrl, Int(durationSec), disc, true)
        return m
    }
}

private struct Cover: View {
    let item: API.DownloadItem
    var body: some View {
        RemoteImage(item.posterUrl, icon: item.folder ? .folder : .film).frame(width: 44, height: 66).clipShape(.rect(cornerRadius: 7, style: .continuous))
    }
}

private struct ActiveRow: View {
    let item: API.DownloadItem
    let toggle: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Cover(item: item)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: item.name).foregroundStyle(.ink1).lineLimit(2)
                Group {
                    if item.state == "failed" { Text(note).foregroundStyle(.bad).lineLimit(2) } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note)
                            // Keeps its place: the row doesn't change its height with the numbers.
                            Text(verbatim: pace.isEmpty ? " " : pace).foregroundStyle(item.isGoing && !item.error.isEmpty ? .warn : .ink3)
                        }
                        .foregroundStyle(.ink3).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .font(.footnote).monospacedDigit()
            }
            Spacer(minLength: 8)
            Button(action: toggle) {
                ZStack {
                    Circle().stroke(.control, lineWidth: 3)
                    Circle().trim(from: 0, to: item.progress).stroke(.ink1, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)).motion(.fade, value: item.progress)
                    Icon(item.toggleIcon, style: .solid, size: 14).foregroundStyle(.ink1)
                }
                .frame(width: 34, height: 34).padding(5).contentShape(.circle).padding(.trailing, -5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L(item.toggleKey))
        }
    }

    private var note: String {
        switch item.state {
        case "failed": return item.error.isEmpty ? L("downloads.failed") : item.error
        case "queued": return L("downloads.queued")
        case "paused": return L("downloads.paused") + "  " + amount
        default: return amount
        }
    }
    /// How fast, and how long yet; or that the server is gone and it tries again.
    private var pace: String {
        if item.isGoing, !item.error.isEmpty { return item.error }
        guard item.state == "downloading", item.speed > 0 else { return "" }
        var s = size(Int(item.speed)) + "/s"
        let left = Double(item.total - item.bytes) / item.speed
        if item.total > 0 { s += "  " + (left < 60 ? L("downloads.etaUnderMinute") : L("downloads.eta", ["time": Duration.seconds(left).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(Language.shared.code.locale))])) }
        return s
    }
    private var amount: String { item.total > 0 ? size(item.bytes) + " / " + size(item.total) : size(item.bytes) }
}

private struct DoneRow: View {
    let item: API.DownloadItem
    var body: some View {
        HStack(spacing: 14) {
            Cover(item: item)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: item.name).foregroundStyle(.ink1).lineLimit(2)
                HStack(spacing: 10) {
                    if !item.episodeLabel.isEmpty { Text(verbatim: item.episodeLabel) }
                    if item.folder, item.files > 0 { Text(L("downloads.filesCount", ["count": item.files])) }
                    Text(verbatim: size(max(item.bytes, item.total)))
                }
                .font(.footnote).monospacedDigit().foregroundStyle(.ink3)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

/// The films of a downloaded folder.
private struct DownloadedFolder: View {
    let item: API.DownloadItem
    @Environment(PlayerSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var files: [API.DownloadFile] = []

    var body: some View {
        SheetPage(item.title) {
            List(files, id: \.localPath) { f in
                Button {
                    let all = files.map(media)
                    dismiss()
                    session.play(media(f), in: all)
                } label: {
                    HStack(spacing: 14) {
                        RowLabel(f.name, icon: .fileVideo)
                        Spacer(minLength: 8)
                        Text(verbatim: size(f.size)).font(.footnote).monospacedDigit().foregroundStyle(.ink3)
                    }
                    .contentShape(.rect)
                }
            }
            .kitForm()
        }
        .task { files = (try? await Backend.shared.downloadFiles(item.id)) ?? [] }
    }

    private func media(_ f: API.DownloadFile) -> API.MediaItem {
        var m = API.MediaItem()
        m.serverId = item.serverId
        m.path = f.path.isEmpty ? f.localPath : f.path
        m.id = m.path
        m.title = f.name
        m.isRealFile = true
        return m
    }
}
