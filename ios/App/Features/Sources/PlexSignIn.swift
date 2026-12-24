import SafariServices
import SwiftUI

/// Signing in with a Plex account on plex.tv's page, then choosing one of its
/// servers, which fills in the address and the server's token.
struct PlexSignIn: View {
    @Binding var server: API.MountServer
    @State private var phase = Phase.idle
    @State private var page: Page?
    @State private var servers: [API.PlexServer] = []
    @State private var work: Task<Void, Never>?

    private enum Phase: Equatable { case idle, waiting, finding, done, failed(String) }
    struct Page: Identifiable { let url: URL; var id: URL { url } }

    var body: some View {
        Section(L("servers.editor.sectionAccount")) {
            Button(action: signIn) {
                HStack {
                    Text(L(server.password.isEmpty ? "servers.editor.plexSignIn" : "servers.editor.plexSignInAgain"))
                    Spacer()
                    if phase == .waiting || phase == .finding { Spinner(size: 18) }
                }
            }
            if !server.username.isEmpty, phase != .waiting {
                Label(L("servers.editor.plexSignedIn", ["user": server.username]), icon: .circleCheck).foregroundStyle(.ink2)
            }
            if case .failed(let text) = phase { ErrorLine(text) }
            if phase == .done, servers.isEmpty { Text(L("servers.editor.plexNoServers")).foregroundStyle(.ink3) }
            LabeledContent(L("servers.editor.plexToken")) {
                SecureField("X-Plex-Token", text: $server.password).multilineTextAlignment(.trailing)
            }
        }
        if !servers.isEmpty {
            Section(L("servers.editor.plexChooseServer")) {
                ForEach(servers, id: \.self) { s in
                    Button { pick(s) } label: {
                        HStack {
                            Text(verbatim: s.name).foregroundStyle(.ink1)
                            Spacer()
                            Text(note(s)).foregroundStyle(.ink3)
                            if server.password == s.token, server.host == s.host { Icon(.check, style: .line).foregroundStyle(.ink1) }
                        }
                    }
                    .disabled(!s.online)
                }
            }
        }
        EmptyView()
            .sheet(item: $page) { p in SafariPage(url: p.url).ignoresSafeArea() }
            .onDisappear { work?.cancel() }
    }

    private func note(_ s: API.PlexServer) -> String {
        if !s.online { return L("servers.editor.plexOffline") }
        if s.relay { return L("servers.editor.plexRelay") }
        return s.owned ? "" : L("servers.editor.plexShared")
    }

    private func pick(_ s: API.PlexServer) {
        withMotion(.layout) {
            (server.scheme, server.host, server.password) = (s.scheme, s.host, s.token)
            server.port = s.port == 32400 ? 0 : s.port
            if server.name.isEmpty { server.name = s.name }
            server.skipTlsVerify = false
        }
        Haptics.select()
    }

    private func signIn() {
        work?.cancel()
        servers = []
        phase = .waiting
        work = Task {
            do {
                let pin = try await Backend.shared.plexSignInStart()
                page = URL(string: pin.authUrl).map { Page(url: $0) }
                let end = Date.now.addingTimeInterval(600)
                while Date.now < end {
                    try await Task.sleep(for: .seconds(2))
                    // One failed question (the app was away) doesn't end the sign-in.
                    guard let account = try? await Backend.shared.plexSignInCheck(pin.id), !account.token.isEmpty else { continue }
                    page = nil
                    server.username = account.username
                    phase = .finding
                    let found = try await Backend.shared.plexServers(account.token)
                    withMotion(.layout) { servers = found; phase = .done }
                    let online = found.filter(\.online)
                    if online.count == 1, server.host.isEmpty { pick(online[0]) }
                    return
                }
                phase = .idle
            } catch is CancellationError {} catch { withMotion(.layout) { phase = .failed(error.localizedDescription) } }
        }
    }
}

struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_: SFSafariViewController, context: Context) {}
}
