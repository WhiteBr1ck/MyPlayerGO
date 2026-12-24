import Charts
import SwiftUI

/// How fast this phone reads from a server or a folder of it.
struct SpeedTestSheet: View {
    let target: SpeedTarget
    @State private var now = API.SpeedTestProgress()
    @State private var samples: [Sample] = []
    @State private var id = 0
    @State private var run = 0
    @State private var picked: Double?
    @Environment(\.accent) private var accent

    private struct Sample: Identifiable, Hashable { var at: Double, speed: Double; var id: Double { at } }
    private var isDone: Bool { now.phase == "done" || now.phase == "error" }

    var body: some View {
        SheetPage(L("servers.speedTest")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: target.label).font(.system(.headline)).foregroundStyle(.ink1).lineLimit(1)
                        Text(verbatim: now.file.isEmpty ? " " : now.file).font(.footnote).foregroundStyle(.ink3).lineLimit(1).truncationMode(.middle)
                    }
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text(verbatim: now.mbps > 0 ? text(now.mbps) : "0").font(.system(size: 62, weight: .semibold, design: .rounded)).rolling(now.mbps).foregroundStyle(now.mbps > 0 ? .ink1 : .ink4).accessibilityIdentifier("speed.value")
                        Text(verbatim: "MB/s").font(.system(.title3, weight: .medium)).foregroundStyle(.ink3)
                        Spacer()
                        if !isDone { Spinner(size: 22).foregroundStyle(.ink3).blurFade() }
                    }
                    .accessibilityElement(children: .combine)
                    chart
                    if now.phase == "error" { ErrorLine(now.error.isEmpty ? L("tools.phases.error") : now.error.withoutTrace) }
                    HStack(spacing: 10) {
                        tile(L("speed.rate"), now.mbps > 0 ? "\(Int((now.mbps * 8.388608).rounded()))" : "—", "Mbps")
                        tile(L("speed.peak"), now.peakMbps > 0 ? text(now.peakMbps) : "—", "MB/s")
                        tile(L("tools.latency"), now.latencyMs > 0 ? (now.latencyMs < 10 ? String(format: "%.1f", now.latencyMs) : "\(Int(now.latencyMs.rounded()))") : "—", "ms")
                    }
                    PrimaryButton(L("tools.retest"), icon: .rotateCw) { run += 1 }.frame(maxWidth: .infinity).disabled(!isDone).opacity(isDone ? 1 : 0.4).motion(.quick, value: isDone).accessibilityIdentifier("speed.again")
                }
                .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize).background(.canvas)
        }
        .presentationDetents([.large])
        .task(id: run) { await measure() }
        .onDisappear { Task { try? await Backend.shared.speedTestCancel() } }
    }

    private func text(_ v: Double) -> String { v >= 100 ? "\(Int(v.rounded()))" : String(format: "%.1f", v) }

    /// One line of six seconds: how evenly it comes.
    private var chart: some View {
        let top = max(1, (samples.map(\.speed).max() ?? 0) * 1.15), at = picked.flatMap { p in samples.min { abs($0.at - p) < abs($1.at - p) } }
        return Chart {
            ForEach(samples) { s in
                AreaMark(x: .value("s", s.at), y: .value("MB/s", s.speed)).foregroundStyle(LinearGradient(colors: [accent.color.opacity(0.2), accent.color.opacity(0)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone)
                LineMark(x: .value("s", s.at), y: .value("MB/s", s.speed)).foregroundStyle(accent.color).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round)).interpolationMethod(.monotone)
            }
            if let at {
                RuleMark(x: .value("s", at.at)).foregroundStyle(.hairlineStrong).lineStyle(.init(lineWidth: 1))
                PointMark(x: .value("s", at.at), y: .value("MB/s", at.speed)).symbolSize(70).foregroundStyle(accent.color)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text(verbatim: text(at.speed) + " MB/s").font(.system(.caption, weight: .semibold)).monospacedDigit().foregroundStyle(.ink1).padding(.horizontal, 8).padding(.vertical, 4).background(.raised, in: .capsule)
                    }
            }
        }
        .chartXScale(domain: 0...6).chartYScale(domain: 0...top)
        .chartXSelection(value: $picked)
        .chartXAxis { AxisMarks(values: [0, 2, 4, 6]) { v in AxisValueLabel(anchor: v.as(Int.self) == 6 ? .topTrailing : v.as(Int.self) == 0 ? .topLeading : .top) { if let n = v.as(Int.self) { Text(verbatim: "\(n) s").foregroundStyle(.ink3) } } } }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in AxisGridLine().foregroundStyle(.hairline); AxisValueLabel { if let n = v.as(Double.self) { Text(verbatim: n == n.rounded() ? "\(Int(n))" : String(format: "%.1f", n)).foregroundStyle(.ink3) } } } }
        .frame(height: 170)
        .animation(.linear(duration: 0.25), value: samples)
        .accessibilityLabel(L("tools.readSpeed"))
    }

    private func tile(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.caption).foregroundStyle(.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value).font(.system(.title3, weight: .semibold)).monospacedDigit().foregroundStyle(.ink1).contentTransition(.numericText()).motion(.quick, value: value)
                Text(verbatim: unit).font(.caption2).foregroundStyle(.ink3)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.raised, in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func measure() async {
        withMotion(.quick) { now = API.SpeedTestProgress(); samples = []; picked = nil }
        let events = Backend.shared.events(API.Events.speedTest)
        do { id = try await Backend.shared.speedTestStart(target.server, path: target.path, isFile: target.isFile) } catch { now.phase = "error"; now.error = error.localizedDescription; return }
        var last = (bytes: 0, ms: 0)
        for await p in events where p.id == id {
            withMotion(.quick) { now = p }
            if p.phase == "reading" || p.phase == "done", p.elapsedMs - last.ms >= 200 {
                // What came since the last look, not the mean so far.
                samples.append(.init(at: min(6, Double(p.elapsedMs) / 1000), speed: Double(p.bytes - last.bytes) / 1_048_576 / (Double(p.elapsedMs - last.ms) / 1000)))
                last = (p.bytes, p.elapsedMs)
            }
            if p.phase == "done" { Haptics.success(); return }
            if p.phase == "error" { Haptics.error(); return }
        }
    }
}

struct SpeedTarget: Hashable { var label: String, server: String, path = "/", isFile = false }
