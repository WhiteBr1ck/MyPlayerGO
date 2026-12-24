import PlayerEngine
import SwiftUI

/// 在线字幕: every source is asked at once; what is picked shows at once.
struct OnlineSubtitlesSheet: View {
    let ui: PlayerUI
    @State private var film: API.OnlineSubFilm?
    @State private var query = ""
    @State private var sources: [Source] = []
    @State private var found: [String: [API.SubfindResult]] = [:]
    @State private var hasAnswer = false
    @State private var working: String?
    @State private var picked: String?
    @State private var saved: Set<String> = []
    @State private var note: (text: String, isError: Bool)?
    @State private var run = 0

    private struct Source: Identifiable { var id: String; var ready: Bool; var on: Bool; var isBusy = false; var error: String? }

    private var rows: [API.SubfindResult] { found.values.joined().sorted { $0.score > $1.score } }
    private var isBusy: Bool { sources.contains { $0.isBusy } }
    private static func name(_ id: String) -> String { id == "xunlei" ? L("onlineSubs.xunlei") : id == "assrt" ? L("onlineSubs.assrt") : "OpenSubtitles" }

    var body: some View {
        SheetPage(L("onlineSubs.title")) {
            List {
                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(sources) { s in
                            let on = s.on && s.ready
                            Button { toggle(s) } label: {
                                HStack(spacing: 6) {
                                    if s.isBusy { Spinner(size: 14).blurFade() } else if s.error != nil { Icon(.circleAlert, size: 15).blurFade() } else if on { Icon(.check, size: 15).blurFade() }
                                    Text(verbatim: Self.name(s.id))
                                    if on, !s.isBusy, s.error == nil, hasAnswer { Text(verbatim: "\(found[s.id]?.count ?? 0)").monospacedDigit().opacity(0.6) }
                                }
                                .font(.system(.footnote, weight: .medium)).foregroundStyle(on ? .ink1 : .ink3)
                                .padding(.horizontal, 13).frame(minHeight: 34).background(on ? .controlPressed : .control, in: .capsule).contentShape(.capsule)
                            }
                            .buttonStyle(PressStyle()).disabled(!s.ready).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    let locked = sources.filter { !$0.ready }.map { Self.name($0.id) }
                    if !locked.isEmpty { Text(verbatim: "\(locked.joined(separator: L("common.listSep")))  \(L("onlineSubs.needKey"))").font(.footnote).foregroundStyle(.ink3) }
                    ForEach(sources.filter { $0.error != nil }) { s in ErrorLine("\(Self.name(s.id))  \(s.error!)") }
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                if !rows.isEmpty {
                    Section { ForEach(rows) { row($0) } }
                } else if hasAnswer, !isBusy {
                    EmptyState(.subtitles, L(sources.contains { $0.on && $0.ready } ? "onlineSubs.empty" : "onlineSubs.noSource")).padding(.top, 30)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }
            .kitForm()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("onlineSubs.query"))
            .onSubmit(of: .search) { search() }
            .motion(.layout, value: rows.map(\.id))
            .safeAreaInset(edge: .bottom) {
                if let note {
                    Text(verbatim: note.text).font(.footnote.weight(.medium)).foregroundStyle(note.isError ? .bad : .ink1).multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 11).glassEffect(.regular, in: .capsule).padding(.bottom, 8).blurFade()
                }
            }
        }
        .task { await start() }
    }

    private func row(_ r: API.SubfindResult) -> some View {
        HStack(spacing: 12) {
            Button { apply(r, save: false) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: r.name).font(.callout).foregroundStyle(.ink1).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        if r.best { Text(verbatim: L("onlineSubs.fits")).foregroundStyle(.ok) }
                        if let l = PlayerText.language(r.lang) { Text(verbatim: l) }
                        Text(verbatim: r.ext.uppercased())
                        if r.durationSec > 0 { Text(verbatim: PlayerText.time(r.durationSec)).monospacedDigit() }
                        Text(verbatim: Self.name(r.source))
                    }
                    .font(.caption).foregroundStyle(.ink3).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            ZStack {
                if working == r.id { Spinner(size: 20).foregroundStyle(.ink2).blurFade() }
                else if saved.contains(r.id) { Icon(.check, size: 20).foregroundStyle(.ok).accessibilityLabel(L("onlineSubs.saved")).blurFade() }
                else { RoundButton(.save, L("common.save"), size: .small) { apply(r, save: true) }.blurFade() }
            }
            .frame(width: 44, height: 44)
        }
        .listRowBackground(picked == r.id ? Color.controlPressed : Color.raised)
        .accessibilityElement(children: .contain).accessibilityAddTraits(picked == r.id ? .isSelected : [])
    }

    private func start() async {
        do {
            film = try await Backend.shared.onlineSubPlaying()
            sources = try await Backend.shared.onlineSubSources().map { Source(id: $0.id, ready: $0.ready, on: $0.on) }
            search()
        } catch { say(error.localizedDescription, isError: true); hasAnswer = true }
    }

    private func search() {
        run += 1
        found = [:]; hasAnswer = false
        let on = sources.filter { $0.on && $0.ready }
        for s in on { ask(s.id) }
        if on.isEmpty { hasAnswer = true }
    }

    private func ask(_ id: String) {
        guard let film, let i = sources.firstIndex(where: { $0.id == id }) else { return }
        let mine = run
        withMotion(.quick) { sources[i].isBusy = true; sources[i].error = nil }
        Task {
            do {
                let r = try await Backend.shared.onlineSubSearch(film, query: query.trimmingCharacters(in: .whitespaces), src: id)
                guard mine == run else { return }
                if query.isEmpty { query = r.query }
                withMotion(.layout) { found[id] = r.list; hasAnswer = true }
            } catch {
                guard mine == run else { return }
                withMotion(.layout) { hasAnswer = true; if let i = sources.firstIndex(where: { $0.id == id }) { sources[i].error = error.localizedDescription } }
            }
            if let i = sources.firstIndex(where: { $0.id == id }) { withMotion(.quick) { sources[i].isBusy = false } }
        }
    }

    private func toggle(_ s: Source) {
        guard let i = sources.firstIndex(where: { $0.id == s.id }) else { return }
        let on = !s.on
        withMotion(.quick) { sources[i].on = on; sources[i].error = nil; if !on { found[s.id] = nil } }
        Task { try? await Backend.shared.onlineSubSetSource(s.id, on: on) }
        if on { ask(s.id) }
    }

    private func apply(_ r: API.SubfindResult, save: Bool) {
        guard working == nil else { return }
        withMotion(.quick) { working = r.id }
        Task {
            do {
                let to = try await Backend.shared.onlineSubApply(r.id, save: save)
                Haptics.success()
                withMotion(.layout) { picked = r.id; if save { saved.insert(r.id) } }
                say(save ? L(to.place == "beside" ? "onlineSubs.savedBeside" : "onlineSubs.savedApp") : L("onlineSubs.inUse"), isError: false)
            } catch { say(error.localizedDescription, isError: true) }
            withMotion(.quick) { working = nil }
        }
    }

    private func say(_ text: String, isError: Bool) {
        withMotion(.layout) { note = (text, isError) }
        Task {
            try? await Task.sleep(for: .seconds(isError ? 5 : 2.5))
            if note?.text == text { withMotion(.layout) { note = nil } }
        }
    }
}
