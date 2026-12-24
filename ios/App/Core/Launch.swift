import Foundation
import Observation
import UIKit

/// Starts the backend with the app's folders.
@Observable
final class Launch {
    enum Phase: Equatable { case starting, ready, failed(String) }
    private(set) var phase = Phase.starting

    func start() {
        guard phase == .starting else { return }
        do {
            #if DEBUG
            try DebugSetup.clear()
            #endif
            try Backend.shared.start(Self.config())
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    static func config() throws -> Backend.Config {
        let fm = FileManager.default
        let data = try Folders.make(.applicationSupportDirectory, "data")
        let caches = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        // Films would fill the user's iCloud backup.
        var downloads = try Folders.make(.documentDirectory, "Downloads")
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? downloads.setResourceValues(values)
        Backend.zone = TimeZone.current.identifier
        return Backend.Config(
            dataDir: data.path, cacheDir: caches.path, downloadDir: downloads.path,
            container: NSHomeDirectory(), language: Language.Code.preferred.rawValue, device: UIDevice.current.model,
            timeZone: Backend.zone, light: UITraitCollection.current.userInterfaceStyle != .dark,
            memoryLimitMb: 400, diskCacheMb: UserDefaults.standard.object(forKey: "diskCacheMb") as? Int ?? 2048)
    }
}

nonisolated enum Folders {
    static func make(_ base: FileManager.SearchPathDirectory, _ name: String) throws -> URL {
        let url = try FileManager.default.url(for: base, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
