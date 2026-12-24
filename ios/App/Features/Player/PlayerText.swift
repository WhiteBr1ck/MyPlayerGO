import Foundation
import PlayerEngine

/// How the player writes times, tracks and speeds.
enum PlayerText {
    /// "1:02:03", "2:03".
    static func time(_ seconds: Double) -> String {
        let s = Int(max(0, seconds.isFinite ? seconds : 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func speed(_ r: Double) -> String { (r * 100).rounded().remainder(dividingBy: 100) == 0 ? "\(Int(r.rounded()))×" : String(format: "%g×", (r * 100).rounded() / 100) }

    static func signed(_ seconds: Double) -> String {
        let r = (seconds * 100).rounded() / 100
        let digits = abs((r * 10).rounded() - r * 10) < 0.001 ? 1 : 2
        return (r > 0 ? "+" : "") + String(format: "%.\(digits)f", r == 0 ? 0 : r)
    }

    static func network(_ bytes: Double) -> String {
        if bytes >= 1_048_576 { return String(format: bytes >= 104_857_600 ? "%.0f MB/s" : "%.1f MB/s", bytes / 1_048_576) }
        return "\(Int((bytes / 1024).rounded())) KB/s"
    }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    private static let languages: [String: String] = [
        "chi": "zh", "zho": "zh", "zh": "zh", "cmn": "zh", "chs": "zh-Hans", "zh-hans": "zh-Hans", "zh-cn": "zh-Hans", "cht": "zh-Hant", "zh-hant": "zh-Hant", "zh-tw": "zh-Hant", "zh-hk": "zh-Hant",
        "yue": "yue", "eng": "en", "en": "en", "jpn": "ja", "ja": "ja", "kor": "ko", "ko": "ko", "fre": "fr", "fra": "fr", "fr": "fr", "ger": "de", "deu": "de", "de": "de",
        "spa": "es", "es": "es", "rus": "ru", "ru": "ru", "ita": "it", "it": "it", "tha": "th", "th": "th", "vie": "vi", "vi": "vi", "por": "pt", "pt": "pt",
    ]

    static func language(_ code: String?) -> String? {
        guard let code, !code.isEmpty, code != "und" else { return nil }
        if let k = languages[code.lowercased()] { return L("media.langs.\(k)") }
        return Language.shared.code.locale.localizedString(forIdentifier: code) ?? code.uppercased()
    }

    /// A title that only is a code ("chs") reads as the language.
    private static func name(_ title: String, _ code: String?, _ id: Int) -> String {
        if languages[title.trimmingCharacters(in: .whitespaces).lowercased()] != nil { return language(title.trimmingCharacters(in: .whitespaces)) ?? title }
        return title.isEmpty ? language(code) ?? L("media.trackN", ["id": id]) : title
    }

    static func name(_ t: AudioTrack) -> String { name(t.title, t.language, t.id) }
    static func name(_ t: SubtitleTrack) -> String { name(t.title, t.language, t.id) }

    static func details(_ t: AudioTrack) -> [String] {
        var all: [String] = []
        // Not 「中文」 under 「简体中文」.
        if !t.title.isEmpty, let l = language(t.language), !name(t).localizedCaseInsensitiveContains(l) { all.append(l) }
        all.append(PlaybackText.audio(t))
        all.append(PlaybackText.channels(t.channels, layout: t.layout))
        return all
    }

    private static let formats = ["ass": "ASS", "ssa": "SSA", "subrip": "SRT", "srt": "SRT", "webvtt": "WebVTT", "vtt": "WebVTT", "hdmv_pgs_subtitle": "PGS", "pgssub": "PGS", "dvd_subtitle": "VobSub", "dvdsub": "VobSub", "dvb_subtitle": "DVB", "dvbsub": "DVB", "mov_text": "TX3G"]

    static func details(_ t: SubtitleTrack) -> [String] {
        var all: [String] = []
        // Not 「中文」 under 「简体中文」.
        if !t.title.isEmpty, let l = language(t.language), !name(t).localizedCaseInsensitiveContains(l) { all.append(l) }
        all.append(formats[t.codec.lowercased()] ?? t.codec.uppercased().replacingOccurrences(of: "_", with: " "))
        if t.external != nil { all.append(L("media.flagExternal")) }
        if t.isForced { all.append(L("media.flagForced")) }
        if t.isDefault { all.append(L("media.flagDefault")) }
        return all
    }
}
