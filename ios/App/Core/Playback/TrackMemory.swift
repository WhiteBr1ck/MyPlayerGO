import Foundation

/// The tracks chosen for a film, and for the show it belongs to, so the next
/// episode starts with the same ones.
nonisolated struct TrackMemory: Codable {
    struct Choice: Codable, Equatable {
        var audioLanguage: String?
        var audioTitle: String?
        var audioTrack: Int?
        var subtitleLanguage: String?
        var subtitleTitle: String?
        var subtitleTrack: Int?
        var subtitlesOff = false
        var audioDelay = 0.0
        var subtitleDelay = 0.0
        var used = Date()
    }

    private var choices: [String: Choice] = [:]

    private static var file: URL? {
        try? Folders.make(.applicationSupportDirectory, "player").appending(path: "tracks.json")
    }

    static func load() -> TrackMemory {
        guard let file, let data = try? Data(contentsOf: file),
              let m = try? JSONDecoder().decode(TrackMemory.self, from: data) else { return TrackMemory() }
        return m
    }

    func choice(for path: String) -> Choice? { choices[Self.key(path)] }

    /// What was chosen in another file of the same folder: languages count,
    /// track numbers and delays are the file's own.
    func neighbour(of path: String) -> Choice? {
        guard var c = choices[Self.folder(path)] else { return nil }
        c.audioTrack = nil
        c.subtitleTrack = nil
        c.audioDelay = 0
        c.subtitleDelay = 0
        return c
    }

    mutating func remember(_ choice: Choice, for path: String) {
        var c = choice
        c.used = Date()
        choices[Self.key(path)] = c
        choices[Self.folder(path)] = c
        if choices.count > 2000 {
            for (k, _) in choices.sorted(by: { $0.value.used < $1.value.used }).prefix(400) { choices[k] = nil }
        }
        if let file = Self.file, let data = try? JSONEncoder().encode(self) { try? data.write(to: file, options: .atomic) }
    }

    /// Without a login token in it.
    private static func key(_ path: String) -> String {
        guard var c = URLComponents(string: path), c.scheme?.hasPrefix("http") == true else { return path }
        c.queryItems = c.queryItems?.filter { !["api_key", "x-plex-token", "x-emby-token"].contains($0.name.lowercased()) }
        return c.string ?? path
    }

    private static func folder(_ path: String) -> String { "/" + (key(path) as NSString).deletingLastPathComponent }
}
