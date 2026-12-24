import Foundation

/// Calls of ios/backend/extra.go: what only the iOS app needs.
nonisolated extension Backend {
    /// Answers the next file dialog of a service: pick the files first, then
    /// call the method that asks for one (`danmakuOpenFile` …).
    func hostPick(_ paths: [String]) async throws { try await run("HostPick", [paths]) }
    func hostSetLight(_ light: Bool) async throws { try await run("HostSetLight", [light]) }
    /// The HTTP proxy, "" none.
    func hostSetProxy(_ proxy: String) async throws { try await run("HostSetProxy", [proxy]) }
    /// How much of the films watched is kept on the phone, in MB; 0 is off.
    func hostSetDiskCache(_ megabytes: Int) async throws { try await run("HostSetDiskCache", [megabytes]) }
    /// In bytes.
    func hostDiskCacheSize() async throws -> Int { try await call("HostDiskCacheSize", []) }
    /// The phone's time zone, when it isn't the one of the start any more.
    @MainActor func followTimeZone() async {
        let now = TimeZone.autoupdatingCurrent.identifier
        guard now != Self.zone else { return }
        if (try? await run("HostSetTimeZone", [now])) != nil { Self.zone = now }
    }
    /// The one the backend has.
    @MainActor static var zone = ""
    func hostClearCache() async throws { try await run("HostClearCache", []) }
    /// What the desktop app does as it quits.
    func hostTerminate() async throws { try await run("HostTerminate", []) }
}
