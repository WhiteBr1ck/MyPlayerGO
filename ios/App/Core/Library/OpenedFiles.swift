import Foundation

/// Files opened from Files or another app. iOS lets the app read them again
/// later (from 继续观看) only with the bookmark made when they were opened.
final class OpenedFiles {
    static let shared = OpenedFiles()

    private struct Mark: Codable { var data: Data; var used: Date }
    private var marks: [String: Mark]
    private var open: URL?

    private static var file: URL? {
        try? Folders.make(.applicationSupportDirectory, "player").appending(path: "files.json")
    }

    init() {
        let saved = Self.file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Mark].self, from: $0) }
        marks = saved ?? [:]
    }

    /// Call while the file may be read.
    func remember(_ url: URL) {
        guard let data = try? url.bookmarkData() else { return }
        marks[url.path] = Mark(data: data, used: .now)
        for (k, _) in marks.sorted(by: { $0.value.used > $1.value.used }).dropFirst(300) { marks[k] = nil }
        save()
    }

    /// Where the file at `path` is now, readable if iOS allows it.
    func access(_ path: String) -> String {
        guard let mark = marks[path] else { return path }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: mark.data, bookmarkDataIsStale: &stale) else { return path }
        let old = open
        open = url.startAccessingSecurityScopedResource() ? url : nil
        old?.stopAccessingSecurityScopedResource()
        marks[path]?.used = .now
        if stale, let fresh = try? url.bookmarkData() { marks[path]?.data = fresh }
        save()
        return url.path
    }

    private func save() {
        if let f = Self.file, let d = try? JSONEncoder().encode(marks) { try? d.write(to: f, options: .atomic) }
    }
}
