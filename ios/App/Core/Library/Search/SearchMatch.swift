import Foundation

// The desktop's search matcher (frontend/src/lib/search/match.ts and cjk.ts):
// text is folded (case, full-width forms, accents, Traditional to Simplified,
// punctuation to spaces), a query is split into terms plus a year and a
// season and episode, and each term has to match some field: as a part of
// it, as pinyin (in full or by initials, "xjcy" for 星际穿越), or, for Latin
// words, with a typo or two. Text is kept in UTF-16, as there.

typealias Units16 = [UInt16]

/// Traditional to Simplified, and the toneless readings of a character.
nonisolated struct CJK: Sendable {
    let simplified: [UInt32: UInt32]
    let readings: [UInt32: [Units16]]

    static let shared: CJK = {
        guard let u = Bundle.main.url(forResource: "cjk", withExtension: "txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { return CJK(simplified: [:], readings: [:]) }
        return CJK(table: s)
    }()

    private init(simplified: [UInt32: UInt32], readings: [UInt32: [Units16]]) { self.simplified = simplified; self.readings = readings }

    init(table: String) {
        let lines = table.split(separator: "\n", omittingEmptySubsequences: false)
        var ts: [UInt32: UInt32] = [:], py: [UInt32: [Units16]] = [:]
        if lines.count > 2 { for (a, b) in zip(lines[1].unicodeScalars, lines[2].unicodeScalars) { ts[a.value] = b.value } }
        for group in lines.first?.split(separator: "|") ?? [] {
            let u = group.unicodeScalars
            let letters = u.prefix { (97...122).contains($0.value) }
            let syllable = letters.map { UInt16($0.value) }
            for c in u.dropFirst(letters.count) { py[c.value, default: []].append(syllable) }
        }
        self.init(simplified: ts, readings: py)
    }

    static func isHan(_ c: UInt32) -> Bool {
        (0x4E00...0x9FFF).contains(c) || (0x3400...0x4DBF).contains(c) || (0x20000...0x2EBEF).contains(c) || (0xF900...0xFAFF).contains(c)
    }
}

nonisolated enum SearchText {
    private static let special: [String: String] = ["ß": "ss", "æ": "ae", "œ": "oe", "ø": "o", "đ": "d", "ł": "l", "þ": "th", "ı": "i"]

    /// One character folded; nothing, a space or several.
    private static func fold(_ u: Unicode.Scalar, into out: (UInt32) -> Void) {
        let c = u.value
        if c < 128 {
            switch c {
            case 65...90: out(c + 32)
            case 97...122, 48...57: out(c)
            // Apostrophes join: Schindler's, schindlers.
            case 39: break
            default: out(32)
            }
            return
        }
        if CJK.isHan(c) { out(CJK.shared.simplified[c] ?? c); return }
        if (0xFF01...0xFF5E).contains(c) { fold(Unicode.Scalar(c - 0xFEE0)!, into: out); return }
        if c == 0x2019 || c == 0x2018 { return }
        if (0x3000...0x303F).contains(c) || (0x2000...0x206F).contains(c) || c == 0xB7 || c == 0x30FB || (0xFF5F...0xFF65).contains(c) || c == 0xA0 { out(32); return }
        let lower = String(u).lowercased()
        if let s = special[lower] { s.unicodeScalars.forEach { out($0.value) }; return }
        func bare(_ s: String) -> [Unicode.Scalar] { s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) } }
        if (0xC0...0x24F).contains(c) || (0x1E00...0x1EFF).contains(c) { bare(lower).forEach { out($0.value) }; return }
        let k = lower.precomposedStringWithCompatibilityMapping
        if k == lower { lower.unicodeScalars.forEach { out($0.value) }; return }
        for s in bare(k.lowercased()) { if s.value < 128 { fold(s, into: out) } else { out(s.value) } }
    }

    /// Folded for matching; spaces collapse. With each unit's place in `s`.
    static func foldWithMap(_ s: String) -> (f: Units16, map: [Int]) {
        var f = Units16(), map: [Int] = [], space = true, at = 0
        f.reserveCapacity(s.utf16.count)
        map.reserveCapacity(s.utf16.count)
        for u in s.unicodeScalars {
            fold(u) { v in
                if v == 32 {
                    if space { return }
                    space = true
                } else { space = false }
                if v > 0xFFFF { f.append(UInt16(0xD800 + ((v - 0x10000) >> 10))); map.append(at); f.append(UInt16(0xDC00 + ((v - 0x10000) & 0x3FF))) } else { f.append(UInt16(v)) }
                map.append(at)
            }
            at += u.value > 0xFFFF ? 2 : 1
        }
        if f.last == 32 { f.removeLast(); map.removeLast() }
        return (f, map)
    }

    static func mask(_ u: Units16) -> UInt32 {
        var m: UInt32 = 0
        for c in u where c >= 97 && c <= 122 { m |= 1 << UInt32(c - 97) }
        return m
    }

    static func fold(_ s: String) -> String { String(decoding: foldWithMap(s).f, as: UTF16.self) }

    // MARK: Season and episode

    /// "12", "十二", "二十三"; 0 when it isn't a number.
    static func number(_ s: Substring) -> Int {
        if let n = Int(s) { return n }
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        var total = 0, now = 0
        for c in s {
            if c == "十" { total += (now == 0 ? 1 : now) * 10; now = 0 } else if c == "百" { total += (now == 0 ? 1 : now) * 100; now = 0 }
            else if let d = digits[c] { now = d } else { return 0 }
        }
        return total + now
    }

    struct Pattern: @unchecked Sendable { let re: NSRegularExpression; var s = 0; var e = 0 }
    static let patterns: [Pattern] = {
        let n = "(\\d{1,3}|[零〇一二两三四五六七八九十百]{1,4})"
        func p(_ s: String, s season: Int = 0, e: Int = 0) -> Pattern { Pattern(re: try! NSRegularExpression(pattern: s), s: season, e: e) }
        return [p("(?:^| )s(\\d{1,2}) ?e(?:p ?)?(\\d{1,4})(?= |$)", s: 1, e: 2), p("(?:^| )(\\d{1,2})x(\\d{2,3})(?= |$)", s: 1, e: 2), p("第 ?\(n) ?季 ?第 ?\(n) ?[集话話]", s: 1, e: 2),
                p("(?:^| )season ?(\\d{1,2})(?= |$)", s: 1), p("(?:^| )s(\\d{1,2})(?= |$)", s: 1), p("第 ?\(n) ?季", s: 1),
                p("(?:^| )(?:episode|ep|e)(?: )?(\\d{1,4})(?= |$)", e: 1), p("第 ?\(n) ?[集话話]", e: 1)]
    }()

    /// The markers in folded text, and the text without them.
    static func seasonEpisode(_ f: String) -> (season: Int, episode: Int, rest: String) {
        var season = 0, episode = 0, rest = f
        guard f.utf8.contains(where: { (48...57).contains($0) }) || f.contains("第") else { return (0, 0, f) }
        for p in patterns {
            if (p.s > 0 && season > 0) || (p.e > 0 && episode > 0) { continue }
            guard let m = p.re.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)), let all = Range(m.range, in: rest) else { continue }
            if p.s > 0, let r = Range(m.range(at: p.s), in: rest) { season = number(rest[r]) }
            if p.e > 0, let r = Range(m.range(at: p.e), in: rest) { episode = number(rest[r]) }
            rest = (rest[..<all.lowerBound] + " " + rest[all.upperBound...]).split(separator: " ").joined(separator: " ")
        }
        return (season, episode, rest)
    }
}

// MARK: - Queries

nonisolated struct SearchQuery: Sendable, Equatable {
    struct Term: Sendable, Equatable {
        var text: Units16
        /// Only letters and digits after a letter: may be pinyin.
        var letters: Bool
        /// A Latin word long enough to forgive typos in.
        var fuzzy: Bool
        /// The letters in it: a field without one of them can't contain it.
        var mask: UInt32
        var typos: Int { text.count >= 8 ? 2 : 1 }
    }
    var raw: String
    var terms: [Term] = []
    var year = 0, season = 0, episode = 0

    init(_ raw: String) {
        self.raw = raw
        let se = SearchText.seasonEpisode(SearchText.fold(raw))
        (season, episode) = (se.season, se.episode)
        for t in se.rest.split(separator: " ") {
            if year == 0, t.count == 4, t.hasPrefix("19") || t.hasPrefix("20"), let y = Int(t) { year = y; continue }
            let u = Units16(t.utf16)
            func isLetter(_ c: UInt16) -> Bool { (97...122).contains(c) }
            let all = u.allSatisfy(isLetter)
            terms.append(Term(text: u, letters: isLetter(u[0]) && u.allSatisfy { isLetter($0) || (48...57).contains($0) }, fuzzy: all && u.count >= 4, mask: SearchText.mask(u)))
        }
    }

    var isEmpty: Bool { terms.isEmpty && year == 0 && season == 0 && episode == 0 }

    /// What to ask TMDB, one after the other until something is found: a number
    /// may be the year, or belong to the title (1917, Wonder Woman 1984).
    var online: [(text: String, year: Int)] {
        let words = terms.map { String(decoding: $0.text, as: UTF16.self) }.joined(separator: " ")
        if year == 0 { return words.isEmpty ? [] : [(words, 0)] }
        if words.isEmpty { return [(String(year), 0)] }
        return [(words, year), (words + " " + String(year), 0)]
    }
}

// MARK: - Documents

nonisolated struct SearchField {
    var text: String
    /// 1 a title, about 0.85 another title, 0.6 a person, 0.3 a path.
    var weight: Float
    var pinyin = false
    var fuzzy = false
    /// Counts only with a season or episode (the show's title of an episode).
    var context = false
    init(_ t: String, _ w: Float, pinyin: Bool = false, fuzzy: Bool = false, context: Bool = false) { text = t; weight = w; self.pinyin = pinyin; self.fuzzy = fuzzy; self.context = context }
    static func title(_ t: String, _ w: Float = 1, context: Bool = false) -> SearchField { .init(t, w, pinyin: true, fuzzy: true, context: context) }
}

/// Every Latin word of the documents once: a query measures each word once.
nonisolated final class Vocabulary {
    private(set) var words: [Units16] = []
    private var ids: [Units16: Int32] = [:]
    func id(_ w: Units16) -> Int32 {
        if let i = ids[w] { return i }
        let i = Int32(words.count)
        words.append(w)
        ids[w] = i
        return i
    }
}

nonisolated struct PreparedDoc {
    struct Unit {
        /// The readings of a character, or the character itself.
        var options: [Units16]
        var isHan: Bool
        var at: Int
    }
    struct Field {
        var f: Units16
        var weight: Float
        var units: [Unit]
        /// The letters its readings start with; the letters in it.
        var mask: UInt32
        var letters: UInt32
        /// Every letter its readings can spell.
        var spells: UInt32
        var words: [Int32]
        var context: Bool
    }
    var fields: [Field] = []
    var year: Int, season: Int, episode: Int

    init(_ input: [SearchField], year: Int = 0, season: Int = 0, episode: Int = 0, readsNumbers: Bool = false, vocabulary: Vocabulary) {
        (self.year, self.season, self.episode) = (year, season, episode)
        for i in input where !i.text.isEmpty {
            let f = SearchText.foldWithMap(i.text).f
            guard !f.isEmpty else { continue }
            let (units, mask) = i.pinyin ? Self.units(f) : ([], 0)
            var words: [Int32] = []
            if i.fuzzy { for w in f.split(separator: 32) where w.count >= 3 && w.allSatisfy({ (97...122).contains($0) }) { words.append(vocabulary.id(Array(w))) } }
            fields.append(Field(f: f, weight: i.weight, units: units, mask: mask, letters: SearchText.mask(f), spells: units.reduce(0) { m, u in u.options.reduce(m) { $0 | SearchText.mask($1) } }, words: words, context: i.context))
        }
        if readsNumbers, season == 0, episode == 0, let first = fields.first {
            let se = SearchText.seasonEpisode(String(decoding: first.f, as: UTF16.self))
            (self.season, self.episode) = (se.season, se.episode)
        }
    }

    /// The characters with their readings; none when nothing can be read.
    static func units(_ f: Units16) -> ([Unit], UInt32) {
        var out: [Unit] = [], mask: UInt32 = 0, reads = false, i = 0
        while i < f.count {
            let at = i
            var c = UInt32(f[i])
            if (0xD800...0xDBFF).contains(c), i + 1 < f.count { c = 0x10000 + ((c - 0xD800) << 10) + (UInt32(f[i + 1]) - 0xDC00); i += 1 }
            i += 1
            if c == 32 { continue }
            if CJK.isHan(c) {
                let r = CJK.shared.readings[c] ?? []
                out.append(Unit(options: r, isHan: true, at: at))
                if !r.isEmpty { reads = true }
                for s in r { mask |= 1 << UInt32(s[0] - 97) }
            } else if (97...122).contains(c) || (48...57).contains(c) {
                out.append(Unit(options: [[UInt16(c)]], isHan: false, at: at))
                if c >= 97 { mask |= 1 << (c - 97) }
            } else { out.append(Unit(options: [], isHan: false, at: at)) }
        }
        return reads ? (out, mask) : ([], 0)
    }
}

// MARK: - Matching

nonisolated enum SearchMatch {
    struct PinyinHit { var start: Int, end: Int, isFull: Bool }

    /// Letters against readings: each character takes its syllable or the
    /// start of it, in one run.
    static func pinyin(_ units: [PreparedDoc.Unit], _ q: Units16) -> PinyinHit? {
        guard q.count >= 2 else { return nil }
        // Repeated characters can't blow it up.
        var budget = 4000

        func walk(_ ui: Int, _ qi: Int, _ han: Int, _ full: Bool) -> (Int, Bool)? {
            budget -= 1
            if budget < 0 { return nil }
            // One syllable's beginning alone is noise.
            if qi == q.count { return han == 0 || (!full && han < 2) ? nil : (ui, full) }
            guard ui < units.count else { return nil }
            let u = units[ui]
            guard u.isHan else { return u.options.first?[0] == q[qi] ? walk(ui + 1, qi + 1, han, full) : nil }
            for r in u.options {
                let most = min(r.count, q.count - qi)
                var common = 0
                while common < most, r[common] == q[qi + common] { common += 1 }
                while common >= 1 {
                    if let x = walk(ui + 1, qi + common, han + 1, full && common == r.count) { return x }
                    common -= 1
                }
            }
            return nil
        }

        for s in units.indices where units[s].options.contains(where: { $0[0] == q[0] }) {
            if let h = walk(s, 0, 0, true) { return PinyinHit(start: s, end: h.0, isFull: h.1) }
        }
        return nil
    }

    /// Edits between two words, swapped neighbours count once; `most` + 1 once it is more.
    static func distance(_ a: some RandomAccessCollection<UInt16>, _ b: some RandomAccessCollection<UInt16>, most: Int) -> Int {
        let a = Array(a), b = Array(b)
        if abs(a.count - b.count) > most { return most + 1 }
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var before = [Int](), last = Array(0...b.count)
        for i in 1...a.count {
            var now = [i], least = i
            for j in 1...b.count {
                var v = min(last[j] + 1, now[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, before[j - 2] + 1) }
                now.append(v)
                least = min(least, v)
            }
            if least > most { return most + 1 }
            (before, last) = (last, now)
        }
        return last[b.count]
    }

    /// Of a word as a whole, or of its start while it is still typed (+0.5).
    static func wordDistance(_ term: Units16, _ word: some RandomAccessCollection<UInt16>, most: Int) -> Float {
        var d = Float(most + 1)
        if abs(word.count - term.count) <= most { d = Float(distance(term, word, most: most)) }
        if d > Float(most), term.count >= 5, word.count > term.count { d = Float(distance(term, word.prefix(term.count), most: most)) + 0.5 }
        return d
    }

    private static func find(_ needle: Units16, in f: Units16, from: Int = 0) -> Int? {
        let n = needle.count, m = f.count
        guard n > 0, n <= m - from else { return nil }
        return f.withUnsafeBufferPointer { f in
            needle.withUnsafeBufferPointer { q in
                let first = q[0]
                var i = from
                while i <= m - n {
                    if f[i] == first {
                        var k = 1
                        while k < n, f[i + k] == q[k] { k += 1 }
                        if k == n { return i }
                    }
                    i += 1
                }
                return nil
            }
        }
    }

    private static func partScore(_ f: Units16, _ t: Units16) -> Float {
        guard let i = find(t, in: f) else { return 0 }
        let starts = i == 0 || f[i - 1] == 32, latin = t[0] < 128
        // "an" isn't in "planet".
        if latin, !starts, t.count <= 2 { return 0 }
        var s: Float = latin && !starts ? 0.7 : 1
        if i == 0 { s += f.count == t.count ? 0.8 : 0.4 } else if starts { s += 0.25 }
        return s + 0.3 * Float(t.count) / Float(f.count)
    }

    /// How near each word of the vocabulary is to each term, for one query:
    /// what a hit on it counts, 0 for most. Empty when no word is near.
    struct Distances {
        fileprivate let near: [[Float]]
        init(_ q: SearchQuery, _ v: Vocabulary) {
            near = q.terms.map { t in
                guard t.fuzzy else { return [] }
                var out = [Float](repeating: 0, count: v.words.count), any = false
                for (n, w) in v.words.enumerated() {
                    let x = wordDistance(t.text, w, most: t.typos)
                    if x > Float(t.typos) + 0.5 { continue }
                    out[n] = x <= 1 ? 0.55 : x <= 1.5 ? 0.5 : x <= 2 ? 0.4 : 0.35
                    any = true
                }
                return any ? out : []
            }
        }
    }

    /// 0: no match.
    static func score(_ d: PreparedDoc, _ q: SearchQuery, _ distances: Distances) -> Float {
        if q.season > 0, d.season != q.season { return 0 }
        if q.episode > 0, d.episode != q.episode { return 0 }
        let context = q.season > 0 || q.episode > 0
        var total: Float = 0
        if q.year > 0 {
            if d.year == q.year { total += 0.6 } else {
                let y = Units16(String(q.year).utf16)
                var best: Float = 0
                for f in d.fields where !f.context || context { if find(y, in: f.f) != nil { best = max(best, 0.4 * f.weight) } }
                if best == 0 { return 0 }
                total += best
            }
        }
        for (n, t) in q.terms.enumerated() {
            var best: Float = 0
            for f in d.fields where t.mask & ~f.letters == 0 && (!f.context || context) { best = max(best, partScore(f.f, t.text) * f.weight) }
            if best == 0, t.letters, t.text.count >= 2 {
                let bit: UInt32 = 1 << UInt32(t.text[0] - 97)
                for f in d.fields where !f.units.isEmpty && f.mask & bit != 0 && t.mask & ~f.spells == 0 && (!f.context || context) {
                    guard let h = pinyin(f.units, t.text) else { continue }
                    var s: Float = h.isFull ? 0.85 : 0.7
                    if h.start == 0 { s += h.end == f.units.count ? 0.5 : 0.2 }
                    best = max(best, s * f.weight)
                }
            }
            if best == 0, t.fuzzy {
                let near = distances.near[n]
                if !near.isEmpty {
                    for f in d.fields where !f.words.isEmpty && (!f.context || context) {
                        for w in f.words where near[Int(w)] > 0 { best = max(best, near[Int(w)] * f.weight) }
                    }
                }
            }
            if best == 0 { return 0 }
            total += best
        }
        if q.terms.isEmpty, q.year == 0 { return context ? 0.5 : 0 }
        return total
    }

    /// The parts of `text` the query matched, as UTF-16 offsets.
    static func highlight(_ text: String, _ q: SearchQuery) -> [Range<Int>] {
        guard !text.isEmpty else { return [] }
        let (f, map) = SearchText.foldWithMap(text)
        let source = Array(text.utf16)
        var out: [Range<Int>] = []
        func mark(_ a: Int, _ b: Int) {
            guard a < b, b <= map.count else { return }
            let last = map[b - 1]
            out.append(map[a]..<last + ((0xD800...0xDBFF).contains(source[last]) ? 2 : 1))
        }
        var terms = q.terms.map(\.text)
        if q.year > 0 { terms.append(Units16(String(q.year).utf16)) }
        var units: [PreparedDoc.Unit]?
        for (n, t) in terms.enumerated() {
            if var i = find(t, in: f) {
                while true { mark(i, i + t.count); guard let next = find(t, in: f, from: i + t.count) else { break }; i = next }
                continue
            }
            guard n < q.terms.count else { continue }
            let term = q.terms[n]
            if term.letters {
                if units == nil { units = PreparedDoc.units(f).0 }
                if let h = pinyin(units!, t) {
                    for u in units![h.start..<h.end] { mark(u.at, u.at + ((0xD800...0xDBFF).contains(f[u.at]) ? 2 : 1)) }
                    continue
                }
            }
            if term.fuzzy {
                var at = 0
                for w in f.split(separator: 32, omittingEmptySubsequences: false) {
                    if w.count >= 3, wordDistance(t, w, most: term.typos) <= Float(term.typos) + 0.5 { mark(at, at + w.count) }
                    at += w.count + 1
                }
            }
        }
        if q.season > 0 || q.episode > 0 {
            let s = String(decoding: f, as: UTF16.self), ns = s as NSString
            for p in SearchText.patterns where (q.season > 0 && p.s > 0) || (q.episode > 0 && p.e > 0) {
                for m in p.re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                    if q.season > 0, p.s > 0, SearchText.number(Substring(ns.substring(with: m.range(at: p.s)))) != q.season { continue }
                    if q.episode > 0, p.e > 0, SearchText.number(Substring(ns.substring(with: m.range(at: p.e)))) != q.episode { continue }
                    mark(m.range.location + (f[m.range.location] == 32 ? 1 : 0), m.range.location + m.range.length)
                }
            }
        }
        var merged: [Range<Int>] = []
        for r in out.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let l = merged.last, r.lowerBound <= l.upperBound { merged[merged.count - 1] = l.lowerBound..<max(l.upperBound, r.upperBound) } else { merged.append(r) }
        }
        return merged
    }
}
