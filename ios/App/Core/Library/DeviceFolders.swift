import Foundation

/// Folders on the phone (Files, iCloud Drive, other apps) that the user
/// added. iOS lets the app into them only with the bookmark made when they
/// were picked; the backend knows them as local shortcuts.
final class DeviceFolders {
    static let shared = DeviceFolders()

    private var bookmarks: [String: Data] = [:]
    private var open: [String: URL] = [:]

    private static var file: URL? {
        try? Folders.make(.applicationSupportDirectory, "player").appending(path: "folders.json")
    }

    /// Opens the folders again after a start; paths that moved are updated.
    func restore(_ shortcuts: [API.FolderShortcut]) -> [API.FolderShortcut] {
        if let f = Self.file, let d = try? Data(contentsOf: f), let b = try? JSONDecoder().decode([String: Data].self, from: d) { bookmarks = b }
        var list = shortcuts
        for (i, s) in shortcuts.enumerated() {
            guard let data = bookmarks[s.id] else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale), url.startAccessingSecurityScopedResource() else { continue }
            open[s.id] = url
            list[i].path = url.path
            if stale, let fresh = try? url.bookmarkData() { bookmarks[s.id] = fresh }
        }
        save()
        return list
    }

    /// Makes a shortcut of a folder picked in Files.
    func add(_ url: URL) throws -> API.FolderShortcut {
        guard url.startAccessingSecurityScopedResource() || FileManager.default.isReadableFile(atPath: url.path) else {
            throw Backend.Failure(message: L("sources.folderDenied"))
        }
        var s = API.FolderShortcut()
        s.id = "dev-" + String(Int(Date.now.timeIntervalSince1970 * 1000), radix: 36)
        s.name = url.lastPathComponent
        s.path = url.path
        bookmarks[s.id] = try url.bookmarkData()
        open[s.id] = url
        save()
        return s
    }

    func remove(_ id: String) {
        open.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
        bookmarks[id] = nil
        save()
    }

    private func save() {
        if let f = Self.file, let d = try? JSONEncoder().encode(bookmarks) { try? d.write(to: f, options: .atomic) }
    }
}
