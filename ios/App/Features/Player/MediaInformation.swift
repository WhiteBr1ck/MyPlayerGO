import PlayerEngine
import SwiftUI

/// What the file is, as the desktop's 媒体信息 lays it out.
struct MediaInformationSheet: View {
    let ui: PlayerUI
    @State private var rates: API.FileRates?
    @Environment(PlayerSession.self) private var session

    var body: some View {
        SheetPage(L("player.cards.info")) {
            List {
                if let d = ui.engine.details {
                    if let v = d.video { Section(L("player.stats.secPicture")) { picture(v) } }
                    ForEach(Array(d.audio.enumerated()), id: \.element.id) { i, t in
                        Section(d.audio.count > 1 ? "\(L("player.info.audio")) \(i + 1)" : L("player.info.audio")) { audio(t, rate: rates?.audio.indices.contains(i) == true ? rates!.audio[i] : 0) }
                    }
                    if !d.subtitles.isEmpty {
                        Section(L("player.cards.subtitle")) { ForEach(d.subtitles) { t in SettingsValue(PlayerText.name(t), PlayerText.details(t).joined(separator: "  ")) } }
                    }
                    Section(L("player.stats.file")) { file(d) }
                } else { EmptyState(.info, L("player.info.waitingData")).listRowBackground(Color.clear) }
            }
            .kitForm()
        }
        .task { rates = try? await Backend.shared.playerFileRates() }
    }

    @ViewBuilder private func picture(_ v: VideoDetails) -> some View {
        SettingsValue(L("player.info.resolution"), "\(v.width) × \(v.height)")
        if let f = v.frameRate, f > 0 { SettingsValue(L("player.info.fps"), String(format: "%.3f fps", f)) }
        SettingsValue(L("player.info.videoCodec"), [PlaybackText.name(v.codec), v.profile ?? ""].filter { !$0.isEmpty }.joined(separator: "  "))
        let r = rates?.video ?? 0
        if r > 0 { SettingsValue(L("player.info.videoBitrate"), rates!.videoAbout ? L("player.info.about", ["val": PlayerText.bits(r)]) : PlayerText.bits(r)) } else if v.bitrate > 0 { SettingsValue(L("player.info.videoBitrate"), PlayerText.bits(Double(v.bitrate))) }
        SettingsValue(L("player.info.dynamicRange"), PlayerText.range(v))
        SettingsValue(L("player.info.gamut"), PlayerText.color(v.primaries) ?? L("player.info.untagged"))
        SettingsValue(L("player.info.transfer"), PlayerText.color(v.transfer) ?? L("player.info.untagged"))
        if let b = v.bitDepth { SettingsValue(L("pl.info.bitDepth"), "\(b) bit") }
        if let s = v.scan { SettingsValue(L("pl.info.scan"), L(s == .interlaced ? "pl.info.interlaced" : "pl.info.progressive")) }
    }

    @ViewBuilder private func audio(_ t: AudioTrack, rate: Double) -> some View {
        SettingsValue(L("pl.info.track"), [PlayerText.name(t), t.title.isEmpty ? "" : PlayerText.language(t.language) ?? ""].filter { !$0.isEmpty }.joined(separator: "  "))
        SettingsValue(L("player.stats.codec"), PlaybackText.audio(t))
        SettingsValue(L("pl.info.channels"), PlaybackText.channels(t.channels, layout: t.layout))
        if t.sampleRate > 0 { SettingsValue(L("pl.info.sampleRate"), String(format: "%g kHz", Double(t.sampleRate) / 1000) + (t.bitDepth > 0 ? "  \(t.bitDepth) bit" : "")) }
        let r = rate > 0 ? rate : Double(t.bitrate)
        if r > 0 { SettingsValue(L("player.info.audioBitrate"), PlayerText.bits(r)) }
    }

    @ViewBuilder private func file(_ d: MediaDetails) -> some View {
        if let c = d.container { SettingsValue(L("pl.info.container"), PlayerText.name(c)) }
        if d.duration > 0 { SettingsValue(L("pl.info.duration"), PlayerText.time(d.duration)) }
        if let s = d.fileSize, s > 0 { SettingsValue(L("detail.size"), PlayerText.size(s)) }
        if let b = d.bitrate, b > 0 { SettingsValue(L("pl.info.bitrate"), PlayerText.bits(Double(b))) }
        if let p = session.item?.path, !p.isEmpty { SettingsValue(L("detail.path"), p.removingPercentEncoding ?? p) }
    }
}

extension PlayerText {
    static func bits(_ b: Double) -> String { b >= 1e6 ? String(format: "%.1f Mbps", b / 1e6) : "\(Int((b / 1e3).rounded())) kbps" }

    static func name(_ c: Container) -> String {
        switch c {
        case .matroska: "Matroska (MKV)"
        case .webm: "WebM"
        case .mp4: "MP4"
        case .mpegTS: "MPEG-TS"
        case .mpegPS: "MPEG-PS"
        case .avi: "AVI"
        case .flv: "Flash Video (FLV)"
        case .wmv: "Windows Media (ASF)"
        case .hls: "HLS"
        case .dash: "MPEG-DASH"
        case .ogg: "Ogg"
        case .other(let s): s.uppercased()
        }
    }

    /// The desktop's full sentence of the range, the level counted in.
    static func range(_ v: VideoDetails) -> String {
        switch v.dynamicRange {
        case .sdr: return L("media.sdrFull")
        case .hdr10: return L("media.hdr10Full")
        case .hdr10Plus: return L("media.hdr10plusFull")
        case .hlg: return L("media.hlgFull")
        case .dolbyVision:
            guard let d = v.dolbyVision else { return "Dolby Vision" }
            let key: String? = switch (d.profile, d.compatibilityID ?? -1) {
            case (4, _): "media.dvP4"
            case (5, _): "media.dvP5"
            case (7, _): d.enhancementLayer == .fel ? "media.dvP7Fel" : d.enhancementLayer == .mel ? "media.dvP7Mel" : "media.dvP7"
            case (8, 1): "media.dvP81"
            case (8, 2): "media.dvP82"
            case (8, 4): "media.dvP84"
            case (9, _): "media.dvP9"
            case (10, _): "media.dvP10"
            default: nil
            }
            guard let key else { return PlaybackText.dynamicRange(v) }
            return L(key, ["lv": d.level.map { L("media.doviLevel", ["level": $0]) } ?? ""])
        }
    }

    static func color(_ s: String?) -> String? {
        switch s {
        case nil, "", "unknown", "reserved": nil
        case "bt709": "BT.709"
        case "bt2020": "BT.2020"
        case "smpte170m", "bt470bg": "BT.601"
        case "smpte432": "Display P3"
        case "smpte431": "DCI-P3"
        case "smpte2084": L("media.transferPq")
        case "arib-std-b67": L("media.transferHlg")
        case "bt2020-10", "bt2020-12": "BT.2020"
        case "iec61966-2-1": "sRGB"
        case let other?: other.uppercased()
        }
    }
}
