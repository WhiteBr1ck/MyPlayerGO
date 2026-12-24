import Foundation

/// Languages of subtitle files by their names, and comparing language codes.
nonisolated enum SubtitleLanguage {
    private static let names: [(String, [String])] = [
        ("zh-Hans", ["chs", "sc", "gb", "zh-hans", "zh-cn", "zhs", "简体", "简中", "简"]),
        ("zh-Hant", ["cht", "tc", "big5", "zh-hant", "zh-tw", "zh-hk", "zht", "繁體", "繁体", "繁中", "繁"]),
        ("zh", ["zh", "zho", "chi", "cn", "chinese", "中文", "中字", "双语", "chs&eng", "chs_eng"]),
        ("en", ["en", "eng", "english", "英文", "英语"]),
        ("ja", ["ja", "jpn", "jp", "japanese", "日文", "日语"]),
        ("ko", ["ko", "kor", "korean", "韩文", "韩语"]),
        ("fr", ["fr", "fre", "fra", "french"]),
        ("de", ["de", "ger", "deu", "german"]),
        ("es", ["es", "spa", "spanish"]),
        ("ru", ["ru", "rus", "russian"]),
        ("it", ["it", "ita", "italian"]),
        ("pt", ["pt", "por", "portuguese"]),
        ("th", ["th", "tha", "thai"]),
        ("vi", ["vi", "vie", "vietnamese"]),
    ]

    static func guess(from stem: String) -> String? {
        let parts = stem.lowercased().split { ".[]() _".contains($0) }.map(String.init).suffix(4).reversed()
        for p in parts {
            for (code, all) in names where all.contains(p) { return code }
        }
        return nil
    }

    /// Whether a track's language is the wanted one ("zh-Hans" takes "chi").
    static func matches(_ track: String?, _ wanted: String) -> Bool {
        guard let track, !track.isEmpty else { return false }
        let a = normal(track), b = normal(wanted)
        if a == b { return true }
        let (x, y) = (a.split(separator: "-"), b.split(separator: "-"))
        return x.first == y.first && (x.count == 1 || y.count == 1)
    }

    private static func normal(_ code: String) -> String {
        let c = code.lowercased()
        return (names.first { $0.1.contains(c) || $0.0.lowercased() == c }?.0 ?? c).lowercased()
    }
}
