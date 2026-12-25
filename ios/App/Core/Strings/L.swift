import Foundation
import Observation

/// The interface's language: the one chosen in the settings, kept by the
/// backend ("zh-CN", "zh-TW", "en-US").
@Observable
final class Language {
    static let shared = Language()

    enum Code: String, CaseIterable, Identifiable {
        case chinese = "zh-CN"
        case traditional = "zh-TW"
        case english = "en-US"
        var id: String { rawValue }
        var name: String { switch self { case .chinese: "简体中文"; case .traditional: "繁體中文"; case .english: "English" } }
        var locale: Locale { switch self { case .chinese: Locale(identifier: "zh-Hans"); case .traditional: Locale(identifier: "zh-Hant-TW"); case .english: Locale(identifier: "en") } }
    }

    var code: Code = .preferred {
        didSet { StringTable.shared.set(column: code.column) }
    }

    init() { StringTable.shared.set(column: Code.preferred.column) }
}

extension Language.Code {
    /// Its place in the tables.
    nonisolated var column: Int { switch self { case .chinese: 0; case .english: 1; case .traditional: 2 } }

    /// The language for a setting: a PC of the same account may be set to one
    /// that this version doesn't have yet.
    init(setting: String) { self = Self(rawValue: setting) ?? (setting.hasPrefix("en") ? .english : .chinese) }

    /// What the phone is set to; Chinese when it is neither.
    static var preferred: Language.Code {
        of(Locale.preferredLanguages.first ?? "zh")
    }

    /// "zh-Hant-TW", "zh-HK", "en-GB": what a phone may say.
    static func of(_ first: String) -> Language.Code {
        if first.hasPrefix("en") { return .english }
        // "zh-Hant-TW", "zh-HK": what the phone says without a script, too.
        let l = Locale.Language(identifier: first).maximalIdentifier
        return l.hasPrefix("zh-Hant") ? .traditional : .chinese
    }
}

/// Every text of the app: Resources/Strings/*.json, {"key": ["中文", "English", "繁體中文"]}.
/// `desktop.json` is written from the desktop app's tables; each feature
/// has a file of its own, whose keys win.
nonisolated final class StringTable: @unchecked Sendable {
    static let shared = StringTable()

    let entries: [String: [String]]
    private let lock = NSLock()
    private var column = 0

    init(bundle: Bundle = .main) {
        var all: [String: [String]] = [:]
        let files = (bundle.urls(forResourcesWithExtension: "json", subdirectory: "Strings") ?? [])
            + (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
        let sorted = files.sorted { a, _ in a.lastPathComponent == "desktop.json" }
        for file in sorted {
            guard let data = try? Data(contentsOf: file),
                  let table = try? JSONDecoder().decode([String: [String]].self, from: data) else { continue }
            all.merge(table) { _, new in new }
        }
        entries = all
    }

    func set(column c: Int) { lock.withLock { column = c } }

    func text(_ key: String) -> String {
        let i = lock.withLock { column }
        guard let row = entries[key] else {
            assertionFailure("no text for \(key)")
            return key
        }
        return i < row.count ? row[i] : (row.first ?? key)
    }
}

/// The text of `key` in the interface's language, `{name}` filled in;
/// `{count, plural, one {# item} other {# items}}` as in the desktop's tables.
nonisolated func L(_ key: String, _ values: KeyValuePairs<String, any CustomStringConvertible & Sendable> = [:]) -> String {
    var s = StringTable.shared.text(key)
    for (name, value) in values {
        s = plural(s, name, value.description)
        s = s.replacingOccurrences(of: "{\(name)}", with: value.description)
    }
    return s
}

private nonisolated func plural(_ text: String, _ name: String, _ value: String) -> String {
    guard let start = text.range(of: "{\(name), plural,") else { return text }
    var depth = 1
    var end = start.upperBound
    while end < text.endIndex {
        if text[end] == "{" { depth += 1 } else if text[end] == "}" { depth -= 1; if depth == 0 { break } }
        end = text.index(after: end)
    }
    guard end < text.endIndex else { return text }
    let body = text[start.upperBound..<end]
    func form(_ which: String) -> Substring? {
        guard let r = body.range(of: which + " {"), let close = body[r.upperBound...].firstIndex(of: "}") else { return nil }
        return body[r.upperBound..<close]
    }
    let chosen = (value == "1" ? form("one") : nil) ?? form("other") ?? ""
    let filled = text.replacingCharacters(in: start.lowerBound...end, with: chosen.replacingOccurrences(of: "#", with: value))
    return plural(filled, name, value)
}
