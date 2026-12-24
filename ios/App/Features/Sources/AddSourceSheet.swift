import SwiftUI
import UniformTypeIdentifiers

/// 添加媒体来源: servers nearby, kinds of servers, folders and files of the phone.
struct AddSourceSheet: View {
    /// Servers only, and nothing opens afterwards: for the 欢迎引导.
    var added: ((API.MountServer) -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var discovery = NetworkDiscovery()
    @State private var draft: Draft?
    @State private var picks: Pick?
    @State private var resolving: String?
    @State private var isAskingURL = false
    @State private var url = ""
    @State private var addsPlaylist = false
    @State private var copied: [URL] = []

    struct Draft: Identifiable, Hashable { let id = UUID(); var server: API.MountServer }
    enum Pick: Identifiable { case folder, file; var id: Self { self } }

    var body: some View {
        NavigationStack {
            List {
                if !discovery.servers.isEmpty {
                    Section(L("sources.nearby")) {
                        ForEach(discovery.servers) { f in
                            Button { choose(f) } label: {
                                row(f.name, ServerKind.of(f.protocol).icon, mark: ServerKind.of(f.protocol).mark, detail: f.protocol, isBusy: resolving == f.id)
                            }
                        }
                    }
                }
                Section(L("nav.servers")) { kinds(ServerKind.media) }
                Section(L("sources.fileServers")) {
                    kinds(ServerKind.files)
                    PasteRow { open($0) }
                }
                if added == nil {
                    Section(L("iptv.nav")) {
                        Button { addsPlaylist = true } label: { row(L("iptv.source.url"), .tv, detail: "M3U") }.accessibilityIdentifier("add.IPTV")
                    }
                    Section(L("sources.onPhone")) {
                        ForEach(copied, id: \.self) { u in
                            Button { add(u) } label: { row(u == .documentsDirectory ? "MyPlayerGO" : u.lastPathComponent, .folder) }
                                .accessibilityIdentifier("add.copied." + u.lastPathComponent)
                        }
                        Button { picks = .folder } label: { row(L("sources.pickFolder"), .folder) }
                            .accessibilityIdentifier("add.folder")
                        Button { picks = .file } label: { row(L("sources.openFile"), .fileVideo) }
                        Button { isAskingURL = true } label: { row(L("sources.openURL"), .link) }
                    }
                }
            }
            .kitForm()
            .navigationTitle(L("sources.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .navigationDestination(isPresented: $addsPlaylist) { LiveSourceEditor(source: nil) { if $0 != nil { Task { await LiveStore.shared.show() } } } }
            .navigationDestination(item: $draft) { d in ServerEditor(server: d.server, isNew: true) { saved in done(saved) } }
        }
        .task { discovery.start(); copied = Self.copied(model.shortcuts) }
        .onDisappear { discovery.stop() }
        .fileImporter(isPresented: Binding { picks != nil } set: { if !$0 { picks = nil } },
                      allowedContentTypes: picks == .folder ? [.folder] : [.movie, .audio, .data]) { picked($0) }
        .alert(L("sources.openURL"), isPresented: $isAskingURL) {
            TextField("https://", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            Button(L("common.cancel"), role: .cancel) {}
            Button(L("common.play")) {
                guard let u = URL(string: url.trimmingCharacters(in: .whitespaces)), u.scheme != nil else { return }
                dismiss()
                router.play?(u.absoluteString, "")
            }
        }
    }

    private func kinds(_ all: [ServerKind]) -> some View {
        ForEach(all) { k in
            Button { draft = Draft(server: k.draft()) } label: { row(k.id, k.icon, mark: k.mark) }
                .accessibilityIdentifier("add.\(k.id)")
        }
    }

    private func row(_ title: String, _ icon: IconName, mark: String? = nil, detail: String? = nil, isBusy: Bool = false) -> some View {
        HStack(spacing: 14) {
            RowLabel(title, icon: icon, mark: mark)
            Spacer(minLength: 8)
            if isBusy { Spinner(size: 16) } else if let detail { Text(verbatim: detail).foregroundStyle(.ink3) }
            Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
        }
        .contentShape(.rect)
    }

    private func choose(_ f: NetworkDiscovery.Found) {
        guard resolving == nil else { return }
        resolving = f.id
        Task {
            var s = ServerKind.of(f.protocol).draft()
            if let at = await discovery.resolve(f) {
                s.host = at.host
                s.port = at.port == ServerKind.of(f.protocol).defaultPort(f.scheme) ? 0 : at.port
            }
            s.name = f.name
            if !f.scheme.isEmpty { s.scheme = f.scheme }
            resolving = nil
            draft = Draft(server: s)
        }
    }

    private func open(_ address: String) {
        guard let kind = ServerKind.detect(address) else { Toast.error(L("sources.unknownAddress")); return }
        Task {
            var s = ServerKind.of(kind).draft()
            if let p = try? await Backend.shared.parseServerAddress(kind, address: address) {
                (s.host, s.port, s.path) = (p.host, p.port, p.path)
                if !p.scheme.isEmpty { s.scheme = p.scheme }
            }
            draft = Draft(server: s)
        }
    }

    private func done(_ s: API.MountServer) {
        if let added { dismiss(); added(s); return }
        // Closes the sheet as well.
        router.go(.library, .server(s.id))
    }

    private func picked(_ result: Result<URL, Error>) {
        let wantsFolder = picks == .folder
        picks = nil
        guard case .success(let url) = result else { return }
        guard wantsFolder else { dismiss(); router.open(url: url); return }
        add(url)
    }

    /// Folders that came over the cable into the app's own one, and that one if
    /// films lie in it. Files shows it empty for a while after an installation.
    private static func copied(_ known: [API.FolderShortcut]) -> [URL] {
        let docs = URL.documentsDirectory
        let all = (try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: [.isDirectoryKey, .contentTypeKey], options: .skipsHiddenFiles)) ?? []
        func isFolder(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        let folders = all.filter { isFolder($0) && $0.lastPathComponent != "Downloads" && $0.lastPathComponent != "Inbox" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let hasFilms = all.contains { !isFolder($0) }
        return ((hasFilms ? [docs] : []) + folders).filter { u in !known.contains { $0.name == u.lastPathComponent && $0.id.hasPrefix("dev-") } }
    }

    private func add(_ url: URL) {
        Task {
            do {
                let s = try DeviceFolders.shared.add(url)
                try await model.saveShortcuts(model.shortcuts + [s])
                router.go(.library, .shortcut(s.id, path: ""))
            } catch { Toast.error(error.localizedDescription) }
        }
    }
}

/// The system's paste button, so no permission is asked for.
private struct PasteRow: View {
    let use: (String) -> Void
    var body: some View {
        HStack(spacing: 14) {
            RowLabel(L("sources.pasted"), icon: .clipboard)
            Spacer()
            PasteButton(payloadType: String.self) { all in if let s = all.first { use(s) } }
                .labelStyle(.iconOnly).buttonBorderShape(.capsule).tint(.secondary).controlSize(.small)
        }
    }
}
