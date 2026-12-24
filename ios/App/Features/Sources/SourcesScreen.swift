import SwiftUI

/// 媒体库: every server and folder that was added, with state, order, editing
/// and removing.
struct SourcesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var removing: Source?

    enum Source: Identifiable {
        case server(API.MountServer), folder(API.FolderShortcut)
        var id: String { switch self { case .server(let s): s.id; case .folder(let f): f.id } }
        var name: String { switch self { case .server(let s): s.displayName; case .folder(let f): f.name } }
    }

    var body: some View {
        Group {
            if model.servers.isEmpty, model.shortcuts.isEmpty {
                EmptyState(.server, L("sources.empty"), action: L("sources.add")) { router.sheet = .addServer }
            } else { list }
        }
        .navigationTitle(L("common.library"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { router.sheet = .addServer } label: { Label(L("sources.add"), icon: .plus, style: .line) }.accessibilityIdentifier("sources.add")
            }
        }
        .confirmationDialog(L("sources.deleteAsk", ["name": removing?.name ?? ""]), isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible) {
            Button(L("common.remove"), role: .destructive) { if let r = removing { remove(r) } }
        }
    }

    private var list: some View {
        KitList(sections: [
            .init(id: "servers", title: L("common.server"), rows: model.servers.map { s in KitRow(id: s.id, title: s.displayName, icon: s.icon, mark: s.mark, detail: s.state, isBad: s.isBad) }),
            .init(id: "folders", title: L("sources.onPhone"), rows: model.shortcuts.map { KitRow(id: $0.id, title: $0.name, icon: .folder) }),
        ], open: { id in
            router.push(model.shortcuts.contains { $0.id == id } ? .shortcut(id, path: "") : .server(id))
        }, actions: { id in
            if let s = model.server(id) {
                return [.init(title: L("servers.speedTest"), icon: .gauge) { router.sheet = .speedTest(.init(label: s.displayName, server: id)) }, .init(title: L("browser.editConnection"), icon: .pencil) { router.sheet = .editServer(id) }, .init(title: L("common.remove"), icon: .trash, isDestructive: true) { removing = .server(s) }]
            }
            return model.shortcuts.first { $0.id == id }.map { f in [.init(title: L("common.remove"), icon: .trash, isDestructive: true) { removing = .folder(f) }] } ?? []
        }, move: { section, ids in
            func place(_ id: String) -> Int { ids.firstIndex(of: id) ?? .max }
            if section == "servers" {
                let l = model.servers.sorted { place($0.id) < place($1.id) }
                save { try await model.saveServers(l) }
            } else {
                let l = model.shortcuts.sorted { place($0.id) < place($1.id) }
                save { try await model.saveShortcuts(l) }
            }
        }, refresh: { await model.refresh() })
        .ignoresSafeArea()
        .accessibilityIdentifier("files")
    }

    private func remove(_ s: Source) {
        save {
            switch s {
            case .server(let v):
                try await Backend.shared.deleteServer(v.id)
                await model.refresh()
            case .folder(let f):
                DeviceFolders.shared.remove(f.id)
                try await model.saveShortcuts(model.shortcuts.filter { $0.id != f.id })
            }
        }
    }

    private func save(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { Toast.error(error.localizedDescription) } }
    }
}
