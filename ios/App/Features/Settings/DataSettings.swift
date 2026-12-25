import SwiftUI
import UniformTypeIdentifiers

struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @State private var picks = false
    @State private var picked: URL?
    @State private var exported: Exported?
    @State private var asksExport = false

    private struct Exported: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        @Bindable var model = model
        SettingsForm(.data) {
            Section(L("nav.history")) {
                SettingsAction(L("history.clearHistory"), icon: .trash, role: .destructive, value: "\(model.history.count)", confirm: L("prefs.clearHistoryAsk")) { try await model.saveHistory([]) }
                    .disabled(model.history.isEmpty)
                .setting("history.clearHistory")
                SettingsToggle(L("settings.search.historyLabel"), icon: .search, isOn: Binding { !model.settings.searchHistoryOff } set: { model.settings.searchHistoryOff = !$0 }).setting("settings.search.historyLabel")
            }
            Section(L("prefs.config")) {
                Button { asksExport = true } label: { RowLabel(L("prefs.export"), icon: .export) }.setting("prefs.export")
                    .confirmationDialog(L("prefs.export"), isPresented: $asksExport, titleVisibility: .visible) {
                        Button(L("prefs.exportWithout")) { share(secrets: false) }
                        Button(L("prefs.exportWith")) { share(secrets: true) }
                    }
                Button { picks = true } label: { RowLabel(L("prefs.import"), icon: .import) }.setting("prefs.import")
            }
            Section {
                SettingsAction(L("settings.reset.allLabel"), icon: .rotateCcw, role: .destructive, confirm: L("settings.reset.confirmAllTitle")) { try await reset() }
                    .setting("settings.reset.allLabel")
            }
        }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.json]) { if case .success(let u) = $0 { picked = u } }
        .confirmationDialog(L("prefs.importAsk"), isPresented: Binding { picked != nil } set: { if !$0 { picked = nil } }, titleVisibility: .visible, presenting: picked) { u in
            Button(L("prefs.import"), role: .destructive) { Task { do { try await take(u); Toast.show(L("prefs.imported"), icon: .check) } catch { Toast.error(error.localizedDescription) } } }
        }
        .sheet(item: $exported) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private func share(secrets: Bool) {
        Task { do { try await export(secrets: secrets) } catch { Toast.error(error.localizedDescription) } }
    }

    private func export(secrets: Bool) async throws {
        await model.saveNow()
        let file = URL.temporaryDirectory.appending(path: "myplayergo-config.json")
        try? FileManager.default.removeItem(at: file)
        try await Backend.shared.hostPick([file.path])
        guard try await !Backend.shared.exportConfig().isEmpty else { throw Backend.Failure(message: L("common.operationFailed")) }
        if !secrets { try Self.withoutSecrets(JSONSerialization.jsonObject(with: Data(contentsOf: file))).write(to: file) }
        exported = Exported(url: file)
    }

    /// No passwords, keys and tokens. The playlists of 电视直播 go too: their
    /// addresses often hold the login.
    static func withoutSecrets(_ config: Any) throws -> Data {
        let secret: Set<String> = ["password", "privateKey", "keyPassphrase", "syncPassword", "tmdbKey", "subTransKey", "assrtKey", "openSubKey", "danmakuServer", "iptv"]
        func clean(_ v: Any) -> Any {
            if let l = v as? [Any] { return l.map(clean) }
            guard let d = v as? [String: Any] else { return v }
            var out = d.filter { !secret.contains($0.key) }.mapValues(clean)
            if d["protocol"] != nil, let p = d["password"] as? String, !p.isEmpty { out["needsLogin"] = true }
            return out
        }
        return try JSONSerialization.data(withJSONObject: clean(config), options: [.prettyPrinted, .sortedKeys])
    }

    private func take(_ url: URL) async throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = URL.temporaryDirectory.appending(path: "import.json")
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.copyItem(at: url, to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        await model.saveNow()
        // A file of the desktop app names folders of that computer.
        let folder = model.settings.downloadDir
        try await Backend.shared.hostPick([file.path])
        model.receive(try await Backend.shared.importConfig())
        model.settings.downloadDir = folder
        model.settings.blurayMenuEnabled = false
        model.settings.multiInstance = false
        model.settings.proxyMode = ""
        await model.saveNow()
    }

    private func reset() async throws {
        await model.saveNow()
        let folder = model.settings.downloadDir, language = model.settings.language
        model.receive(try await Backend.shared.settingsReset("all"))
        // The desktop's defaults: a phone follows the system, and has its own folder.
        // The language stays: it is synced, and the PC would switch along.
        model.settings.theme = "system"
        model.settings.language = language
        model.settings.downloadDir = folder
        model.settings.blurayMenuEnabled = false
        await model.saveNow()
        Preferences.shared.reset()
        try await Backend.shared.hostSetDiskCache(Preferences.shared.diskCacheMb)
        Toast.show(L("settings.reset.doneAll"), icon: .check)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

struct AboutSettings: View {
    @State private var info: API.AppInfo?

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    private var repo: String { let r = info?.repoUrl ?? ""; return r.isEmpty ? "https://github.com/WhiteBr1ck/MyPlayerGO" : r }

    var body: some View {
        SettingsForm(.about) {
            Section {
                VStack(spacing: 12) {
                    Image("Brand").resizable().frame(width: 88, height: 88).clipShape(.rect(cornerRadius: 20)).accessibilityHidden(true)
                    VStack(spacing: 3) {
                        Text(verbatim: "MyPlayerGO").font(.pageTitle).foregroundStyle(.ink1)
                        Text(verbatim: L("settings.about.version", ["version": version])).font(.subheadline).foregroundStyle(.ink3).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                Button { Guide.shared.isReopened = true } label: { RowLabel(L("onboarding.reopen"), icon: .sparkles) }.setting("onboarding.reopen").accessibilityIdentifier("about.guide")
            }
            Section {
                LinkRow(L("settings.about.repoLabel"), repo, icon: .code).setting("settings.about.repoLabel")
                LinkRow(L("settings.about.feedbackLabel"), repo + "/issues", icon: .messageSquare)
                if !License.all.isEmpty { SettingsLink(L("prefs.licenses"), icon: .bookText) { LicenseList() }.setting("prefs.licenses") }
            }
        }
        .task { info = try? await Backend.shared.appInfo() }
    }
}

/// `Resources/Licenses.json`: [{"name", "license", "url", "text"}].
nonisolated struct License: Decodable, Identifiable, Sendable {
    var name: String
    var license: String?
    var url: String?
    var text: String?
    var id: String { name }
    static let all: [License] = Bundle.main.url(forResource: "Licenses", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([License].self, from: $0) } ?? []
}

private struct LicenseList: View {
    var body: some View {
        List(License.all) { l in
            SettingsLink(l.name, value: l.license) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let u = l.url.flatMap(URL.init) { Link(u.absoluteString, destination: u).font(.footnote) }
                        Text(verbatim: l.text ?? "").font(.system(.footnote, design: .monospaced)).foregroundStyle(.ink2).textSelection(.enabled)
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(.canvas).navigationTitle(l.name).navigationBarTitleDisplayMode(.inline)
            }
        }
        .kitForm()
        .navigationTitle(L("prefs.licenses")).navigationBarTitleDisplayMode(.inline)
    }
}
