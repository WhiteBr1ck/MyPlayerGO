import PlayerEngine
import SwiftUI

/// What really happens, once a second; never more than the engine knows.
/// It can be moved and closes with its own button.
struct StatisticsPanel: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @Environment(PlayerSession.self) private var session
    @GestureState private var moving = CGSize.zero
    @State private var size = CGSize.zero

    var body: some View {
        ZStack(alignment: .topLeading) {
            if ui.showsStatistics {
                panel
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(place(moving))
                    .gesture(DragGesture().updating($moving) { v, s, _ in s = v.translation }.onEnded { v in ui.statisticsPlace = place(v.translation); })
                    .blurFade()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func place(_ d: CGSize) -> CGSize {
        let at = ui.statisticsPlace ?? CGSize(width: metrics.leading, height: metrics.top + 54)
        return CGSize(width: min(max(at.width + d.width, 8), max(8, metrics.size.width - size.width - 8)), height: min(max(at.height + d.height, 8), max(8, metrics.size.height - size.height - 8)))
    }

    private var panel: some View {
        let s = ui.engine.statistics, d = ui.engine.details
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(verbatim: L("player.stats.title")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { withMotion(.fade) { ui.showsStatistics = false } } label: { Icon(.x, size: 15).frame(width: 32, height: 26).contentShape(.rect) }
                    .buttonStyle(PressStyle(scale: 0.88)).accessibilityLabel(L("common.close")).accessibilityIdentifier("player.statistics.close")
            }
            if let v = d?.video {
                row("player.stats.resolution", "\(v.width) × \(v.height)" + (v.frameRate.map { String(format: "  %.3f fps", $0) } ?? ""))
                row("player.stats.codec", [PlaybackText.name(v.codec), v.profile ?? ""].filter { !$0.isEmpty }.joined(separator: "  "))
                row("player.stats.dynamicRange", range(v, s))
            }
            if let s {
                row("pl.stat.path", L("pl.stat.\(s.path.rawValue)"))
                if d?.video != nil, s.videoDecoder != .unknown { row("player.stats.decode", [L(s.videoDecoder == .hardware ? "pl.stat.hardware" : "pl.stat.softwareDecoder"), name(s.videoDecoderName)].filter { !$0.isEmpty }.joined(separator: "  ")) }
                if let f = s.framesPerSecond { row("player.stats.liveFps", String(format: "%.1f fps", f)) }
                if let n = s.droppedFrames { row("pl.stat.dropped", "\(n)", warns: n > 0) }
            }
            if let a = d?.audio.first(where: { $0.id == ui.engine.selectedAudioTrack }) {
                row("player.stats.secAudio", "\(PlaybackText.audio(a))  \(PlaybackText.channels(a.channels, layout: a.layout))")
                if let s, let o = output(s.audio) { row("pl.stat.output", o, warns: s.audio == .unplayable) }
            }
            if let s {
                if let b = s.bitrate ?? s.averageBitrate {
                    let average = s.averageBitrate.map { "  " + L("player.info.avg", ["val": String(format: "%.1f Mbps", $0)]) } ?? ""
                    row(s.bitrate == nil ? "pl.stat.average" : "pl.stat.bitrate", String(format: "%.1f Mbps", b) + (s.bitrate == nil ? "" : average))
                }
                if let b = s.bufferSeconds { row("player.stats.cache", L("player.delay.seconds", ["sec": String(format: "%.0f", b)]) + (s.cacheBytes.map { $0 > 0 ? "  " + PlayerText.size($0) : "" } ?? "")) }
                row("player.stats.readSpeed", session.networkSpeed > 0 || s.networkThroughput == nil ? PlayerText.network(session.networkSpeed) : String(format: "%.0f Mbps", s.networkThroughput!))
                if let m = s.memoryMB { row("pl.stat.memory", "\(m) MB") }
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 14).padding(.trailing, 8).padding(.top, 6).padding(.bottom, 12)
        .frame(width: min(330, metrics.size.width - 24))
        .playerBed(RoundedRectangle(cornerRadius: 20, style: .continuous), isDense: true)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .contain).accessibilityIdentifier("player.statistics")
    }

    private func row(_ key: String, _ value: String, warns: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: L(key)).foregroundStyle(.white.opacity(0.55)).fixedSize()
            Spacer(minLength: 0)
            Text(verbatim: value).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(warns ? Color(hex: "#FFB86B") : .white)
        }
        .font(.system(size: 11, weight: .medium)).padding(.trailing, 6)
        .accessibilityElement(children: .combine)
    }

    /// Without the decoder's own "(HW)": whether it is one is said before it.
    private func name(_ s: String?) -> String { (s ?? "").replacingOccurrences(of: #" \((HW|SW)\)"#, with: "", options: .regularExpression) }

    /// 「Dolby Vision Profile 7 FEL，曲线折叠，以 Profile 8.1 播放」.
    private func range(_ v: VideoDetails, _ s: PlaybackStatistics?) -> String {
        if let p = s?.profile7 {
            let what = PlaybackText.profile7(p)
            return "Dolby Vision Profile 7" + (what.hasPrefix("FEL") || what.hasPrefix("MEL") ? " " : L("common.commaSep")) + what
        }
        let own = PlaybackText.dynamicRange(v)
        guard let s, s.presentedRange != v.dynamicRange else { return own }
        let name = switch s.presentedRange { case .sdr: "SDR"; case .hdr10: "HDR10"; case .hdr10Plus: "HDR10+"; case .hlg: "HLG"; case .dolbyVision: "Dolby Vision" }
        return own + L("player.stats.rangeOut", ["out": name])
    }

    private func output(_ a: PlaybackStatistics.Audio) -> String? {
        switch a {
        case .none: nil
        case .passthrough: L("pl.stat.passthrough")
        case .converted(let c): c.map { L("pl.stat.converted", ["codec": PlaybackText.name($0)]) } ?? L("pl.stat.convertedUnknown")
        case .decoded: L("pl.stat.decoded")
        case .system: L("pl.stat.system")
        case .unplayable: L("pl.stat.unplayable")
        }
    }
}
