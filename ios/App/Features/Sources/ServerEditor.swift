import SwiftUI
import UniformTypeIdentifiers

/// A server's address and sign-in: new, or one that exists.
struct ServerEditor: View {
    @State var server: API.MountServer
    let isNew: Bool
    let onSave: (API.MountServer) -> Void

    @Environment(AppModel.self) private var model
    @State private var result: API.TestResult?
    @State private var isTesting = false
    @State private var showsDetail = false
    @State private var showsAdvanced = false
    @State private var picksKey = false
    @FocusState private var focus: Field?

    private enum Field { case host, port, path, user, password }
    private var kind: ServerKind { .of(server.protocol) }

    var body: some View {
        Form {
            if server.protocol == "Plex" { PlexSignIn(server: $server) }
            address
            if server.protocol != "Plex", server.protocol != "NFS" { account }
            Section { field("servers.editor.name", text: $server.name, prompt: server.host.isEmpty ? kind.id : server.host, id: "name").autocorrectionDisabled(false) }
            advanced
            Section {
                if let result { ResultRows(result: result, showsDetail: $showsDetail) { share in
                    server.path = share
                    test()
                } }
                Button(action: test) {
                    HStack {
                        Text(L(isTesting ? "servers.editor.testing" : "servers.editor.testConnection"))
                        Spacer()
                        if isTesting { Spinner(size: 18) }
                    }
                }
                .disabled(isTesting || server.host.isEmpty)
                .accessibilityIdentifier("server.test")
            }
        }
        .kitForm()
        .toggleStyle(KitToggle())
        .navigationTitle(isNew ? kind.id : (server.name.isEmpty ? server.host : server.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) { save() }
                    .disabled(server.host.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("server.save")
            }
        }
        .onAppear { if isNew, server.host.isEmpty, server.protocol != "Plex" { focus = .host } }
        .onChange(of: server) { old, new in if old.address == new.address, result != nil, !isTesting, old.name == new.name { withMotion(.layout) { result = nil } } }
        .fileImporter(isPresented: $picksKey, allowedContentTypes: [.data, .text]) { r in
            guard case .success(let u) = r else { return }
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            if let key = try? String(contentsOf: u, encoding: .utf8) { server.privateKey = key }
        }
    }

    // MARK: Sections

    private var address: some View {
        Section(L("servers.editor.sectionAddress")) {
            field("servers.editor.host", text: $server.host, prompt: kind.id == "WebDAV" ? "dav.example.com" : "nas.local", id: "host", field: .host)
                .keyboardType(.URL)
                .onSubmit(split)
            LabeledContent(L("servers.editor.port")) {
                TextField(String(kind.defaultPort(server.scheme)), text: number($server.port))
                    .keyboardType(.digits).multilineTextAlignment(.trailing).focused($focus, equals: .port)
                    .accessibilityIdentifier("server.port")
            }
            field(kind.pathLabel, text: $server.path, prompt: kind.pathPrompt.isEmpty ? L("common.optional") : kind.pathPrompt, id: "path", field: .path)
            if kind.usesHTTP { Toggle(L("sources.https"), isOn: scheme("https", "http")) }
            if kind.id == "FTP" { Toggle(L("sources.ftps"), isOn: scheme("ftps", "ftp")) }
        }
    }

    private var account: some View {
        Section(L("servers.editor.sectionAccount")) {
            field("servers.editor.username", text: $server.username, prompt: L("common.optional"), id: "user", field: .user)
            LabeledContent(L(kind.isMedia ? "servers.editor.passwordOrApiKey" : "servers.editor.password")) {
                SecureField(L("common.optional"), text: $server.password)
                    .textContentType(.oneTimeCode).multilineTextAlignment(.trailing).focused($focus, equals: .password)
                    .submitLabel(.go).onSubmit(test)
                    .accessibilityIdentifier("server.password")
            }
            if kind.id == "SFTP" {
                Button { picksKey = true } label: {
                    LabeledContent(L("servers.editor.privateKey")) {
                        Text(L(server.privateKey.isEmpty ? "sources.keyFile" : "servers.editor.keyPasted")).foregroundStyle(.ink3)
                    }
                    .foregroundStyle(.ink1)
                }
                if !server.privateKey.isEmpty {
                    LabeledContent(L("servers.editor.keyPassphrase")) { SecureField(L("common.optional"), text: $server.keyPassphrase).multilineTextAlignment(.trailing) }
                    Button(L("servers.editor.clear"), role: .destructive) { withMotion(.layout) { server.privateKey = ""; server.keyPassphrase = "" } }
                }
            }
        }
    }

    @ViewBuilder private var advanced: some View {
        Section {
            DisclosureGroup(L("sources.advanced"), isExpanded: $showsAdvanced) {
                if kind.usesHTTP || kind.id == "FTP" { Toggle(L("servers.editor.skipTls"), isOn: $server.skipTlsVerify) }
                if kind.usesHTTP { field("User-Agent", text: $server.userAgent, prompt: L("common.default"), id: "agent", isKey: false) }
                if kind.id == "NFS" {
                    numberRow("UID", $server.uid, "0")
                    numberRow("GID", $server.gid, "0")
                    numberRow(L("servers.editor.mountPort"), $server.mountPort, L("servers.editor.auto"))
                }
                if kind.id == "SFTP", !server.hostKey.isEmpty {
                    LabeledContent(L("servers.editor.hostKey")) {
                        Text(verbatim: server.hostKey).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                    }
                    Button(L("servers.editor.clear"), role: .destructive) { server.hostKey = "" }
                }
                field("servers.editor.remark", text: $server.remark, prompt: L("common.optional"), id: "remark")
            }
            .tint(.primary)
        }
    }

    // MARK: Rows

    private func field(_ key: String, text: Binding<String>, prompt: String, id: String, field: Field? = nil, isKey: Bool = true) -> some View {
        LabeledContent(isKey ? L(key) : key) {
            TextField(prompt, text: text)
                .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: field ?? .port)
                .accessibilityIdentifier("server.\(id)")
        }
    }

    private func numberRow(_ title: String, _ value: Binding<Int>, _ prompt: String) -> some View {
        LabeledContent(title) { TextField(prompt, text: number(value)).keyboardType(.digits).multilineTextAlignment(.trailing) }
    }

    private func number(_ v: Binding<Int>) -> Binding<String> {
        Binding { v.wrappedValue == 0 ? "" : String(v.wrappedValue) } set: { v.wrappedValue = min(Int($0.filter(\.isNumber)) ?? 0, 65535) }
    }

    private func scheme(_ on: String, _ off: String) -> Binding<Bool> {
        Binding { server.scheme == on } set: { server.scheme = $0 ? on : off }
    }

    // MARK: Doing

    /// A whole address in the host field is split into its parts.
    private func split() {
        guard server.host.contains("/") || server.host.contains(":") || server.host.contains("\\") else { return }
        let raw = server.host
        Task {
            guard let p = try? await Backend.shared.parseServerAddress(server.protocol, address: raw), !p.host.isEmpty else { return }
            server.host = p.host
            if p.port > 0 { server.port = p.port }
            if !p.path.isEmpty { server.path = p.path }
            if !p.scheme.isEmpty { server.scheme = p.scheme }
        }
    }

    private func test() {
        focus = nil
        guard !server.host.isEmpty, !isTesting else { return }
        isTesting = true
        let s = server
        Task {
            let r = (try? await Backend.shared.testServer(s)) ?? API.TestResult()
            if r.ok, !r.hostKey.isEmpty, server.hostKey.isEmpty { server.hostKey = r.hostKey }
            r.ok ? Haptics.success() : Haptics.error()
            withMotion(.layout) { isTesting = false; result = r; showsDetail = false }
        }
    }

    private func save() {
        focus = nil
        var s = server
        s.host = s.host.trimmingCharacters(in: .whitespaces)
        if s.name.trimmingCharacters(in: .whitespaces).isEmpty { s.name = s.host }
        Task {
            do {
                let saved = try await Backend.shared.upsertServer(s)
                await model.refresh()
                // An empty field: iOS would ask to save the password, over
                // the server that opens now.
                (server.username, server.password) = ("", "")
                try? await Task.sleep(for: .milliseconds(60))
                onSave(saved)
            } catch { Toast.error(error.localizedDescription) }
        }
    }
}

/// What a test found, with the shares to choose from.
private struct ResultRows: View {
    let result: API.TestResult
    @Binding var showsDetail: Bool
    let choose: (String) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Icon(result.ok ? .circleCheck : .circleAlert)
            Text(result.ok ? L("sources.connected", ["ms": result.latencyMs]) : result.message).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(result.ok ? .ok : .bad)
        .accessibilityIdentifier(result.ok ? "server.ok" : "server.failed")
        if !result.ok, !result.detail.isEmpty {
            DisclosureGroup(L("servers.editor.techDetail"), isExpanded: $showsDetail) {
                Text(verbatim: result.detail).font(.caption.monospaced()).foregroundStyle(.ink2).textSelection(.enabled)
            }
            .tint(.primary)
        }
        if !result.shares.isEmpty {
            Picker(L("servers.editor.chooseShare"), selection: Binding { "" } set: { choose($0) }) {
                Text(verbatim: "").tag("")
                ForEach(result.shares, id: \.self) { Text(verbatim: $0).tag($0) }
            }
        }
    }
}

/// Editing from the list of servers.
struct EditServerSheet: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            if let s = model.servers.first(where: { $0.id == id }) {
                ServerEditor(server: s, isNew: false) { _ in dismiss() }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            }
        }
    }
}
