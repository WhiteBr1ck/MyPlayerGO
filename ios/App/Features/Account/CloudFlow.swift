import SwiftUI

/// Finding the folder an account syncs through, and what happens there:
/// signing in to an account it holds, or putting this one into it.
@Observable
final class CloudFlow {
    enum Purpose { case signIn, enable, move }
    enum Page: Hashable {
        case newServer(API.MountServer)
        case folder(server: String, path: String)
        case account(API.RemoteAccount, API.LocalProfile)
        case conflict(API.RemoteAccount, API.LocalProfile)
    }
    let purpose: Purpose
    var path: [Page] = []
    /// A new account that goes into the folder at once (在这里创建账户).
    var creatingAt: Place?
    struct Place: Identifiable { let location: API.LocalProfile; var id: String { location.syncServerId + location.syncFolder } }

    init(_ p: Purpose) { purpose = p }

    static let kinds = ["WebDAV", "SMB", "SFTP", "NFS", "FTP"]
    var title: String { L(purpose == .signIn ? "account.signIn" : purpose == .move ? "account.cloudMoveTitle" : "account.cloudEnableTitle") }
}

struct CloudSheet: View {
    @State private var flow: CloudFlow
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init(_ purpose: CloudFlow.Purpose) { _flow = State(initialValue: CloudFlow(purpose)) }

    private var servers: [API.MountServer] { model.servers.filter { CloudFlow.kinds.contains($0.protocol) } }

    var body: some View {
        NavigationStack(path: $flow.path) {
            List {
                if !servers.isEmpty {
                    Section(L(flow.purpose == .signIn ? "account.syncWhereSignIn" : "account.syncWhere")) {
                        ForEach(servers) { s in
                            Button { flow.path.append(.folder(server: s.id, path: "/")) } label: { row(s.displayName, s.icon, detail: s.protocol) }.accessibilityIdentifier("sync.server.\(s.displayName)")
                        }
                    }
                }
                Section(L("account.addServerSection")) {
                    ForEach(CloudFlow.kinds, id: \.self) { k in
                        Button { flow.path.append(.newServer(ServerKind.of(k).draft())) } label: { row(k, ServerKind.of(k).icon) }.accessibilityIdentifier("sync.add.\(k)")
                    }
                }
            }
            .kitForm()
            .navigationTitle(flow.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .navigationDestination(for: CloudFlow.Page.self) { p in
                switch p {
                case .newServer(let s): ServerEditor(server: s, isNew: true) { saved in flow.path = [.folder(server: saved.id, path: "/")] }
                case .folder(let server, let path): SyncFolderPage(flow: flow, server: server, path: path, close: { dismiss() })
                case .account(let r, let at): SignInPage(account: r, location: at, close: { dismiss() })
                case .conflict(let r, let at): ConflictPage(account: r, location: at, close: { dismiss() })
                }
            }
        }
        .sheet(item: $flow.creatingAt) { p in AccountEditor(.create, cloudAt: p.location) { dismiss() } }
    }

    private func row(_ title: String, _ icon: IconName, detail: String? = nil) -> some View {
        HStack(spacing: 14) {
            RowLabel(title, icon: icon)
            Spacer(minLength: 8)
            if let detail { Text(verbatim: detail).foregroundStyle(.ink3) }
            Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
        }
        .contentShape(.rect)
    }
}

/// One folder of the server: the accounts in it, its folders, a new one.
private struct SyncFolderPage: View {
    let flow: CloudFlow
    let server, path: String
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var listing: Loadable<API.Listing> = .loading
    @State private var accounts: [API.RemoteAccount]?
    @State private var error: String?
    @State private var isBusy = false
    @State private var names = false
    @State private var name = ""
    private static let suggested = "MyPlayerGO"

    private var location: API.LocalProfile { .init(server: server, folder: path) }
    private var folders: [API.Entry] { (listing.value?.entries ?? []).filter { $0.media == nil && ["folder", "share"].contains($0.kind) } }
    /// Only the server's shares: nothing can be kept beside them.
    private var isShares: Bool { listing.value?.entries.contains { $0.kind == "share" } == true }
    private var isTop: Bool { path == "/" && !isShares }
    private var suggestion: API.Entry? { isTop || flow.path.count == 2 ? folders.first { $0.name.caseInsensitiveCompare(Self.suggested) == .orderedSame } : nil }

    var body: some View {
        List {
            if let error { Section { ErrorLine(error) } }
            switch listing {
            case .loading: Section { HStack { Spacer(); Spinner(size: 22).foregroundStyle(.ink3); Spacer() }.listRowBackground(Color.clear) }
            case .failed(let m): Section { ErrorLine(m); Button(L("common.retry")) { Task { await load() } } }
            case .loaded:
                if let accounts, !accounts.isEmpty { Section(L("account.inFolder")) { ForEach(accounts) { account($0) } } }
                Section(L("account.folders")) {
                    if isTop, suggestion == nil {
                        Button { make(Self.suggested) } label: { RowLabel(L("account.createSuggested"), icon: .folderPlus) }.disabled(isBusy).accessibilityIdentifier("sync.suggested")
                    }
                    if let s = suggestion { folder(s, isSuggested: true) }
                    ForEach(folders.filter { $0.path != suggestion?.path }) { folder($0, isSuggested: false) }
                    if folders.isEmpty, !isTop { Text(L("account.noSubfolders")).foregroundStyle(.ink3) }
                }
            }
        }
        .kitForm()
        .navigationTitle(path == "/" ? model.server(server)?.displayName ?? "" : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if listing.value != nil, !isShares {
                ToolbarItem(placement: .primaryAction) { Button { name = ""; names = true } label: { Label(L("account.newFolder"), icon: .folderPlus, style: .line) } }
            }
        }
        .safeAreaBar(edge: .bottom) { if listing.value != nil { bottom } }
        .alert(L("account.newFolder"), isPresented: $names) {
            TextField(L("account.newFolderPlaceholder"), text: $name)
            Button(L("common.cancel"), role: .cancel) {}
            Button(L("account.create")) { make(name) }
        }
        .task { await load() }
        .disabled(isBusy)
        .interactiveDismissDisabled(isBusy)
    }

    @ViewBuilder private var bottom: some View {
        if isShares { Text(L("account.pickShare")).font(.footnote).foregroundStyle(.ink2).padding(.bottom, 12) } else if accounts != nil {
            if flow.purpose == .signIn {
                // Nobody here yet: an account can begin in this folder.
                if accounts?.isEmpty == true {
                    VStack(spacing: 10) {
                        Text(L("account.noAccountsHere")).font(.footnote).foregroundStyle(.ink2)
                        if !model.settings.accountEnabled { SoftButton(L("account.create.fromFolder"), icon: .userPlus, wide: true) { flow.creatingAt = .init(location: location) }.accessibilityIdentifier("sync.createHere") }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 12)
                }
            } else {
                Button { Task { await use() } } label: { CapsuleLabel(title: L("account.useThisFolder"), icon: .check, isBusy: isBusy) }
                    .buttonStyle(CapsuleStyle(look: .primary, wide: true)).padding(.horizontal, 20).padding(.bottom, 12).accessibilityIdentifier("sync.use")
            }
        }
    }

    private func folder(_ e: API.Entry, isSuggested: Bool) -> some View {
        Button { flow.path.append(.folder(server: server, path: e.path)) } label: {
            HStack(spacing: 14) {
                RowLabel(e.name, icon: isSuggested ? .folderStar : .folder)
                Spacer(minLength: 8)
                if isSuggested { Text(L("account.suggested")).font(.footnote).foregroundStyle(.ink3) }
                Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
            }
            .contentShape(.rect)
        }
        .accessibilityIdentifier("sync.folder.\(e.name)")
    }

    @ViewBuilder private func account(_ r: API.RemoteAccount) -> some View {
        let isHere = model.profiles.contains { $0.syncEnabled && $0.syncId == r.id }
        let row = RemoteAccountRow(account: r, note: isHere ? L("account.alreadyHere") : nil, leads: flow.purpose == .signIn && !isHere)
        if flow.purpose == .signIn, !isHere {
            Button { flow.path.append(.account(r, location)) } label: { row }.accessibilityIdentifier("sync.account.\(r.username)")
        } else { row }
    }

    // MARK: Doing

    private func load() async {
        if listing.value == nil { listing = .loading }
        do {
            let l = try await Backend.shared.listDirectory(server, path: path)
            withMotion(.fade) { listing = .loaded(l) }
            guard !isShares else { return }
            let found = try await Backend.shared.accountListRemote(location)
            withMotion(.layout) { accounts = found }
        } catch is CancellationError {} catch {
            // The folder is there; only its accounts couldn't be read.
            withMotion(.layout) { if listing.value == nil { listing = .failed(error.localizedDescription) } else { self.error = error.localizedDescription } }
        }
    }

    private func make(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"[\\/:*?"<>|]+"#, with: "", options: .regularExpression)
        guard !clean.isEmpty else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            let to = (path == "/" ? "" : path) + "/" + clean
            do {
                try await Backend.shared.serverMakeFolder(server, path: to)
                flow.path.append(.folder(server: server, path: to))
                await load()
            } catch { withMotion(.layout) { self.error = error.localizedDescription } }
        }
    }

    /// Never merges on its own: an account of the same name is asked about.
    private func use() async {
        let me = model.profile
        if let same = accounts?.first(where: { AccountText.username($0.username).lowercased() == AccountText.username(me?.username ?? "").lowercased() && $0.id != me?.syncId }) {
            flow.path.append(.conflict(same, location))
            return
        }
        withMotion(.quick) { isBusy = true; error = nil }
        defer { withMotion(.quick) { isBusy = false } }
        do {
            model.receive(try await Backend.shared.accountCloudEnable(location, mode: "new", username: ""))
            Haptics.success()
            close()
        } catch { Haptics.error(); withMotion(.layout) { self.error = error.localizedDescription } }
    }
}

/// An account in a sync folder.
struct RemoteAccountRow: View {
    let account: API.RemoteAccount
    var note: String?
    var leads = false
    var body: some View {
        HStack(spacing: 14) {
            Avatar(profile: .init(account), size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: account.name).foregroundStyle(.ink1).lineLimit(1)
                Text(verbatim: note ?? account.username).font(.footnote).foregroundStyle(.ink3).lineLimit(1)
            }
            Spacer(minLength: 8)
            if account.hasPassword { Icon(.lock, size: 18).foregroundStyle(.ink3).accessibilityLabel(L("settings.account.password")) }
            if leads { Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4) }
        }
        .contentShape(.rect)
    }
}

private struct AccountHead: View {
    let account: API.RemoteAccount
    var body: some View {
        VStack(spacing: 10) {
            Avatar(profile: .init(account), size: 84)
            Text(verbatim: account.name).font(.pageTitle).foregroundStyle(.ink1).multilineTextAlignment(.center)
            Text(verbatim: account.username).font(.subheadline).foregroundStyle(.ink3)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
    }
}

/// 登录云端账户. A device with records of its own is asked what becomes of them.
private struct SignInPage: View {
    let account: API.RemoteAccount
    let location: API.LocalProfile
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var password = ""
    @State private var asks = false
    @State private var busy: String?
    @State private var error: String?
    @FocusState private var isTyping: Bool

    var body: some View {
        Form {
            Section { AccountHead(account: account).listRowBackground(Color.clear) }
            if account.hasPassword, !asks {
                Section(L("settings.account.password")) {
                    SecureField(L("settings.account.password"), text: $password).textContentType(.oneTimeCode).focused($isTyping).submitLabel(.go).onSubmit { if !password.isEmpty { run("") } }.accessibilityIdentifier("sync.password")
                }
            }
            Section {
                VStack(spacing: 12) {
                    if asks {
                        Text(L("account.signInAsk")).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center).padding(.bottom, 4)
                        button("account.mergeHere", .primary, "merge")
                        button("account.addAsNew", .soft, "new")
                    } else { button("account.signInBtn", .primary, "").disabled(account.hasPassword && password.isEmpty) }
                    if let error { ErrorLine(error).blurFade() }
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear).listRowInsets(.init())
        }
        .kitForm()
        .navigationTitle(L("account.signIn"))
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy != nil)
        .interactiveDismissDisabled(busy != nil)
        .onAppear { if account.hasPassword { isTyping = true } }
    }

    private func button(_ key: String, _ look: CapsuleStyle.Look, _ mode: String) -> some View {
        Button { run(mode) } label: { CapsuleLabel(title: L(key), isBusy: busy == mode) }.buttonStyle(CapsuleStyle(look: look, wide: true)).accessibilityIdentifier(key)
    }

    private func run(_ mode: String) {
        isTyping = false
        withMotion(.layout) { busy = mode; error = nil }
        Task {
            await model.saveNow()
            do {
                let r = try await Backend.shared.accountSignIn(location, remoteID: account.id, pass: password, mode: mode)
                if r.ask { withMotion(.layout) { asks = true; busy = nil }; return }
                await model.refresh()
                await model.refreshLive()
                password = ""
                Haptics.success()
                close()
            } catch {
                Haptics.error()
                withMotion(.layout) { busy = nil; self.error = error.localizedDescription }
            }
        }
    }
}

/// The folder has an account of this 用户名: merged, or this one under another.
private struct ConflictPage: View {
    let account: API.RemoteAccount
    let location: API.LocalProfile
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var saves = false
    @State private var name = ""
    @State private var busy: String?
    @State private var error: String?

    var body: some View {
        Form {
            Section { AccountHead(account: account).listRowBackground(Color.clear) }
            if saves {
                Section(L("account.newUsername")) { TextField(L("account.newUsername"), text: $name).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("sync.username") }
            }
            Section {
                VStack(spacing: 12) {
                    if saves { button("account.saveAsNewConfirm", .primary, "new").disabled(AccountText.username(name).isEmpty) } else {
                        Text(L("account.cloudConflict", ["name": account.username])).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center).padding(.bottom, 4)
                        button("account.merge", .primary, "merge")
                        SoftButton(L("account.saveAsNew"), wide: true) { withMotion(.layout) { saves = true; error = nil } }.accessibilityIdentifier("account.saveAsNew")
                    }
                    if let error { ErrorLine(error).blurFade() }
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear).listRowInsets(.init())
        }
        .kitForm()
        .navigationTitle(L("account.cloudSection"))
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy != nil)
        .interactiveDismissDisabled(busy != nil)
        .onAppear { if name.isEmpty { name = (model.profile?.username ?? "") + "_2" } }
    }

    private func button(_ key: String, _ look: CapsuleStyle.Look, _ mode: String) -> some View {
        Button {
            withMotion(.layout) { busy = mode; error = nil }
            Task {
                await model.saveNow()
                do {
                    model.receive(try await Backend.shared.accountCloudEnable(location, mode: mode, username: mode == "new" ? name : ""))
                    Haptics.success()
                    close()
                } catch { Haptics.error(); withMotion(.layout) { busy = nil; self.error = error.localizedDescription } }
            }
        } label: { CapsuleLabel(title: L(key), isBusy: busy == mode) }
            .buttonStyle(CapsuleStyle(look: look, wide: true)).accessibilityIdentifier(key)
    }
}
