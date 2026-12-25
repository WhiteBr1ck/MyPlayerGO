import Foundation
import Observation

/// Data the backend downloads once for a feature (on the desktop these are
/// the extensions). On the phone the feature is simply there: what it needs
/// comes at its first use, with `progress` in place.
///
/// Before the first call of a feature: `try await Extensions.shared.need(.subtitleTranslation)`.
/// It returns at once when everything is there; its error is in plain words.
@Observable
final class Extensions {
    static let shared = Extensions()

    /// Only what is data and works on iOS.
    enum Feature: String { case subtitleTranslation = "ext-subtitle-translate" }

    /// 0 to 1 while a feature's data comes; nil: nothing does.
    private(set) var progress: [Feature: Double] = [:]
    @ObservationIgnored private var ready: Set<Feature> = []
    @ObservationIgnored private var running: [Feature: Task<Void, Error>] = [:]

    init() {
        Task { [weak self] in
            for await p in Backend.shared.events(API.Events.extensionProgress) {
                guard let self, let f = Feature(rawValue: p.id), progress[f] != nil else { continue }
                // Checking and unpacking are the last bit.
                let part = p.phase == "download" ? (p.total > 0 ? Double(p.bytes) / Double(p.total) * 0.95 : 0) : ["error", "stopped"].contains(p.phase) ? 0 : 1
                if part > progress[f] ?? 0 { withMotion(.quick) { self.progress[f] = part } }
            }
        }
    }

    func need(_ f: Feature) async throws {
        if ready.contains(f) { return }
        if let t = running[f] { return try await t.value }
        let t = Task {
            defer { running[f] = nil; withMotion(.quick) { progress[f] = nil } }
            var all = try await Backend.shared.getState().extensions
            if let i = all.firstIndex(where: { $0.id == f.rawValue }), all[i].installed {
                // Switched off by a configuration of the desktop app.
                if !all[i].enabled { all[i].enabled = true; try await Backend.shared.saveExtensions(all) }
                ready.insert(f)
                return
            }
            withMotion(.quick) { progress[f] = 0 }
            do { try await Backend.shared.extensionInstall(f.rawValue) } catch { throw Backend.Failure(message: Self.plain(error.localizedDescription)) }
            ready.insert(f)
        }
        running[f] = t
        try await t.value
    }

    /// The net's own words ("Get https://…: dial tcp: lookup …") say nothing to people.
    static func plain(_ raw: String) -> String {
        let s = raw.lowercased()
        let net = ["dial tcp", "no such host", "refused", "unreachable", "timeout", "timed out", "deadline", "eof", "reset", "tls", "x509", "offline", "http "]
        return net.contains { s.contains($0) } ? L("live.needsNetwork") : raw
    }
}
