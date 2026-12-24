import PlayerEngine
import SwiftUI

@main
struct MyPlayerGOApp: App {
    @State private var startup = Startup()
    @State private var model = AppModel.shared
    @State private var router = Router.shared
    @Environment(\.scenePhase) private var phase
    #if DEBUG
    @State private var hasOpened = false
    #endif

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if KitGallery.isAsked { KitGallery() } else if PlayerDemo.isAsked { PlayerDemo() } else { content }
                #else
                content
                #endif
            }
            .task {
                #if DEBUG
                // `-open myplayergo://settings/subtitles`: without the system's question.
                let a = ProcessInfo.processInfo.arguments
                // `-open "documents:Film.mkv"`: a file in the app's Documents.
                if !hasOpened, let i = a.firstIndex(of: "-open"), i + 1 < a.count {
                    // Once: this runs again when a page over the whole screen goes.
                    hasOpened = true
                    let name = a[i + 1]
                    let u = name.hasPrefix("documents:") ? URL.documentsDirectory.appending(path: String(name.dropFirst(10))) : URL(string: name)
                    if let u { router.open(url: u) }
                }
                #endif
                await startup.start()
            }
            .onOpenURL { router.open(url: $0) }
        }
        .commands { AppCommands(model: model, router: router, session: startup.session) }
        .onChange(of: phase) { old, now in
            guard let session = startup.session else { return }
            switch now {
            case .background:
                let position = session.appWillLeave(), settings = Task { await model.saveNow() }
                Accounts.shared.leaving(after: [position, settings])
            case .active where startup.wasAway:
                startup.wasAway = false
                Accounts.shared.cameBack(after: session.appCameBack())
            default: break
            }
            if now == .background { startup.wasAway = true }
        }
    }

    private var content: some View {
        ZStack {
            // The launch screen's colour until the first page is there.
            Color("LaunchBackground").ignoresSafeArea()
            switch startup.state {
            case .starting: EmptyView()
            case .failed(let message):
                StartError(message: message) { Task { await startup.start() } }.transition(.opacity)
            case .ready(let session):
                RootView().environment(session).environment(model).environment(router).transition(.opacity)
            }
        }
        .motion(.fade, value: startup.state.isReady)
    }
}

/// Backend, player and data, in this order.
@Observable
final class Startup {
    enum State {
        case starting, failed(String), ready(PlayerSession)
        var isReady: Bool { if case .ready = self { true } else { false } }
    }
    private(set) var state = State.starting
    @ObservationIgnored var wasAway = false
    @ObservationIgnored private var isRunning = false

    var session: PlayerSession? { if case .ready(let s) = state { s } else { nil } }

    func start() async {
        guard !isRunning, session == nil else { return }
        isRunning = true
        defer { isRunning = false }
        state = .starting
        let launch = Launch()
        launch.start()
        if case .failed(let m) = launch.phase { state = .failed(m); return }
        do {
            let model = AppModel.shared, router = Router.shared
            #if DEBUG
            try await DebugSetup.servers()
            #endif
            try await model.load()
            let folders = DeviceFolders.shared.restore(model.shortcuts)
            if folders != model.shortcuts { try await model.saveShortcuts(folders) }
            Guide.shared.begin(model)
            let session = PlayerSession(engine: try AetherPlaybackEngine())
            router.play = { path, title in session.play(path: path, title: title) }
            router.addSubtitle = { url in
                guard session.isActive, session.kind == .video, let s = PlayerSession.subtitle(url.path), let t = session.engine.addSubtitle(s) else { return false }
                session.engine.selectSubtitleTrack(t.id)
                return true
            }
            state = .ready(session)
            NetworkWatch.shared.start()
            await Downloads.shared.start()
        } catch { state = .failed(error.localizedDescription) }
    }
}

private struct StartError: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Icon(.database, size: 52).foregroundStyle(.ink3)
            Text(verbatim: L("shell.startFailed")).font(.pageTitle).foregroundStyle(.ink1)
            Text(verbatim: message).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center).textSelection(.enabled)
            PrimaryButton(L("common.retry"), icon: .rotateCw, action: retry).padding(.top, 8)
        }
        .padding(Space.xl).frame(maxWidth: 460)
    }
}
