import BackgroundTasks
import Foundation
import Observation
import UIKit

/// The download queue: its state from the backend, and what keeps it going
/// when the app leaves the screen.
@Observable
final class Downloads {
    static let shared = Downloads()

    private(set) var state = API.DownloadsState()
    private(set) var isLoaded = false
    @ObservationIgnored private var keeper: BGContinuedProcessingTask?
    @ObservationIgnored private var isRegistered = false
    private static var taskID: String { (Bundle.main.bundleIdentifier ?? "") + ".downloads" }

    /// Those iOS stopped, not the user: they go on once the app is back.
    @ObservationIgnored private var pausedBySystem: [String] {
        get { UserDefaults.standard.stringArray(forKey: "downloads.pausedBySystem") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "downloads.pausedBySystem") }
    }

    private func goOn() async {
        let ids = pausedBySystem
        pausedBySystem = []
        for d in active where ids.contains(d.id) && d.state == "paused" { try? await Backend.shared.downloadResume(d.id) }
        if let s = try? await Backend.shared.downloadsGet() { take(s) }
        keepGoing()
    }

    init() {
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.willEnterForegroundNotification) { await self?.goOn() }
        }
        Task { [weak self] in
            for await s in Backend.shared.events(API.Events.downloads) { self?.take(s) }
        }
    }

    func load() async { if let s = try? await Backend.shared.downloadsGet() { take(s) } }

    /// Once, as the app starts.
    func start() async {
        await load()
        await goOn()
    }

    var active: [API.DownloadItem] { state.items.filter { $0.state != "done" } }
    var done: [API.DownloadItem] { state.items.filter { $0.state == "done" } }

    /// The download of a film, by its server's item or its address.
    func item(for m: API.MediaItem) -> API.DownloadItem? {
        state.items.first { $0.serverId == m.serverId && (!m.remoteId.isEmpty ? $0.remoteId == m.remoteId : $0.path == m.path) }
    }

    func start(_ requests: [API.DownloadRequest]) async throws {
        take(try await Backend.shared.downloadsStart(requests))
        keepGoing()
    }

    private func take(_ s: API.DownloadsState) {
        let same = s.items.map { $0.id + $0.state } == state.items.map { $0.id + $0.state }
        if same { state = s } else { withMotion(.layout) { state = s } }
        isLoaded = true
        report()
    }

    // MARK: In the background

    /// Asks iOS to let the queue go on when the app leaves the screen; it
    /// shows the progress itself. Refused: they go on when the app is back.
    func keepGoing() {
        guard keeper == nil, active.contains(where: { $0.state == "downloading" || $0.state == "queued" }) else { return }
        if !isRegistered {
            isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: .main) { task in
                MainActor.assumeIsolated {
                    guard let task = task as? BGContinuedProcessingTask else { return }
                    Downloads.shared.keeper = task
                    task.progress.totalUnitCount = 1000
                    task.expirationHandler = {
                        Task { @MainActor in
                            Downloads.shared.keeper = nil
                            Downloads.shared.pausedBySystem = Downloads.shared.active.filter(\.isGoing).map(\.id)
                            try? await Backend.shared.downloadsPauseAll()
                            task.setTaskCompleted(success: false)
                        }
                    }
                    Downloads.shared.report()
                }
            }
        }
        guard isRegistered else { return }
        let r = BGContinuedProcessingTaskRequest(identifier: Self.taskID, title: L("downloads.sectionActive"), subtitle: active.first?.title ?? "")
        r.strategy = .queue
        try? BGTaskScheduler.shared.submit(r)
    }

    private func report() {
        guard let keeper else { return }
        let going = active.filter { $0.state == "downloading" || $0.state == "queued" }
        guard let first = going.first else {
            keeper.progress.completedUnitCount = 1000
            keeper.setTaskCompleted(success: true)
            self.keeper = nil
            return
        }
        let total = going.reduce(0) { $0 + max($1.total, $1.bytes) }, bytes = going.reduce(0) { $0 + $1.bytes }
        if total > 0 { keeper.progress.completedUnitCount = Int64(Double(bytes) / Double(total) * 999) }
        keeper.updateTitle(L("downloads.summaryActive", ["count": going.count]), subtitle: first.title)
    }
}
