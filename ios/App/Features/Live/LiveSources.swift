import SwiftUI
import UniformTypeIdentifiers

/// The playlists: how many channels, when read, what went wrong.
struct LiveSourceList: View {
    @State private var editing: API.Source?
    @State private var isAdding = false
    @State private var removing: API.Source?
    private let store = LiveStore.shared

    var body: some View {
        Group {
            if store.sources.isEmpty, store.state.value != nil {
                EmptyState(.tv, L("iptv.emptyTitle"), action: L("iptv.addPlaylist")) { isAdding = true }
            } else { list }
        }
        .background(.canvas)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { isAdding = true } label: { Label(L("iptv.addPlaylist"), icon: .plus, style: .line) }.accessibilityIdentifier("live.sources.add")
            }
        }
        .task { await store.load() }
        .sheet(item: $editing) { LiveSourceSheet(source: $0) }
        .sheet(isPresented: $isAdding) { LiveSourceSheet(source: nil) }
        .removesPlaylist($removing)
    }

    private var list: some View {
        List(store.sources) { s in
            Button { editing = s } label: { row(s) }
                .accessibilityIdentifier("source.\(s.name)")
                .swipeActions {
                    Button(role: .destructive) { removing = s } label: { Label(L("common.remove"), icon: .trash) }
                    Button { Task { await store.refresh(s.id) } } label: { Label(L("iptv.refresh"), icon: .rotateCw) }
                }
                .contextMenu {
                    Button { editing = s } label: { Label(L("iptv.menu.editSource"), icon: .pencil) }
                    Button { Task { await store.refresh(s.id) } } label: { Label(L("iptv.menu.refreshSource"), icon: .rotateCw) }
                    Section { Button(role: .destructive) { removing = s } label: { Label(L("iptv.menu.removeSource"), icon: .trash) } }
                }
        }
        .kitForm()
        .refreshable { await store.refresh() }
    }

    private func row(_ s: API.Source) -> some View {
        HStack(spacing: 14) {
            Icon(LiveFiles.isFile(s.url) ? .fileText : .tv, size: 24).foregroundStyle(.ink1).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: s.name).foregroundStyle(.ink1).lineLimit(1)
                if s.channelCount > 0 { Text(L("iptv.source.stats", ["channels": s.channelCount, "groups": s.groupCount])).font(.footnote).monospacedDigit().foregroundStyle(.ink3) }
                if !s.lastError.isEmpty { ErrorLine(LiveError.plain(s.lastError)) }
                else if !s.epgError.isEmpty { ErrorLine(L("iptv.source.epgFailed")) }
            }
            Spacer(minLength: 8)
            if store.busy.contains(s.id) { Spinner(size: 18).foregroundStyle(.ink3).blurFade() }
            Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
        }
        .contentShape(.rect)
        .motion(.quick, value: store.busy)
    }
}

private extension View {
    /// Asks before a playlist goes with its favourites.
    func removesPlaylist(_ source: Binding<API.Source?>, then: @escaping () -> Void = {}) -> some View {
        confirmationDialog(L("iptv.source.deleteTitle"), isPresented: Binding { source.wrappedValue != nil } set: { if !$0 { source.wrappedValue = nil } }, titleVisibility: .visible, presenting: source.wrappedValue) { s in
            Button(L("iptv.source.deleteConfirm"), role: .destructive) {
                Task {
                    do {
                        try await LiveStore.shared.remove(s)
                        Toast.show(L("iptv.toast.removed", ["name": s.name]), icon: .check)
                        then()
                    } catch { Toast.error(error.localizedDescription) }
                }
            }
        } message: { s in Text(L("iptv.source.deleteBody", ["name": s.name, "count": s.channelCount])) }
    }
}

/// Adding or editing on a sheet of its own.
struct LiveSourceSheet: View {
    let source: API.Source?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            LiveSourceEditor(source: source) { _ in dismiss() }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
    }
}

struct LiveSourceEditor: View {
    /// What it was; nil for a new one.
    let old: API.Source?
    let done: (API.Source?) -> Void
    @State private var draft: API.Source
    @State private var showsAdvanced: Bool
    @State private var picks = false
    @State private var isBusy = false
    @State private var error: String?
    @State private var removing: API.Source?
    @State private var saved = false
    @FocusState private var isTyping: Bool

    init(source: API.Source?, done: @escaping (API.Source?) -> Void) {
        old = source
        self.done = done
        _draft = State(initialValue: source ?? API.Source())
        _showsAdvanced = State(initialValue: !(source?.userAgent ?? "").isEmpty)
    }

    private var isFile: Bool { LiveFiles.isFile(draft.url) }
    private var address: String { draft.url.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                if isFile {
                    HStack(spacing: 14) {
                        RowLabel(LiveFiles.name(draft.url), icon: .fileText)
                        Spacer(minLength: 8)
                        Button { withMotion(.layout) { put("") } } label: { Icon(.circleX, size: 22).foregroundStyle(.ink3).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(L("common.remove"))
                    }
                } else {
                    TextField(L("live.address"), text: $draft.url, prompt: Text(verbatim: "https://example.com/playlist.m3u").foregroundStyle(.ink4), axis: .vertical)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().focused($isTyping).lineLimit(1...4)
                        .accessibilityIdentifier("live.address")
                        .onChange(of: draft.url) { _, u in if u.contains("\n") { draft.url = u.replacingOccurrences(of: "\n", with: ""); isTyping = false } }
                }
                Button { picks = true } label: { RowLabel(L("iptv.source.pickFile"), icon: .folder).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
            } header: { Text(L("iptv.source.url")) } footer: { if let error { ErrorLine(error).padding(.top, 2).blurFade().accessibilityIdentifier("live.error") } }
            Section {
                field("iptv.source.name", $draft.name, L("common.optional"), id: "name").textInputAutocapitalization(.words)
                field("live.guideAddress", $draft.epgUrl, L(draft.playlistEpg.isEmpty ? "common.optional" : "live.fromPlaylist"), id: "epg").keyboardType(.URL)
                if !isFile {
                    SettingsPicker(L("iptv.source.refreshEvery"), selection: $draft.refreshHours,
                                   [(6, L("iptv.source.every6h")), (12, L("iptv.source.every12h")), (0, L("iptv.source.daily")), (168, L("iptv.source.weekly")), (-1, L("iptv.source.never"))])
                }
            }
            Section {
                DisclosureGroup(L("sources.advanced"), isExpanded: $showsAdvanced) { field("iptv.source.userAgent", $draft.userAgent, L("common.default"), id: "agent") }.tint(.primary)
            }
            if let old {
                Section {
                    if old.channelCount > 0 { SettingsValue(L("live.channels"), "\(old.channelCount)") }
                    if old.epgChannels > 0 { SettingsValue(L("live.guideFor"), "\(old.epgChannels)") }
                    if old.updatedAt > 0 { SettingsValue(L("live.updated"), LiveTime.day(Date(ms: old.updatedAt)) + " " + LiveTime.clock(old.updatedAt)) }
                    if !old.epgError.isEmpty { VStack(alignment: .leading, spacing: 4) { Text(L("iptv.source.epgFailed")).foregroundStyle(.ink1); ErrorLine(LiveError.plain(old.epgError)) } }
                }
                Section { Button(L("iptv.source.delete"), role: .destructive) { removing = old }.foregroundStyle(.bad).accessibilityIdentifier("live.delete") }
            }
        }
        .kitForm()
        .disabled(isBusy)
        .navigationTitle(L(old == nil ? "iptv.source.addTitle" : "iptv.source.editTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isBusy)
        .toolbar {
            SteadyItem(placement: .confirmationAction) {
                if isBusy { Spinner(size: 20).foregroundStyle(.ink2).accessibilityLabel(L("iptv.source.loading")) } else {
                    Button(role: .confirm) { save() }.disabled(address.isEmpty).accessibilityIdentifier("live.save")
                }
            }
        }
        .onAppear {
            if old == nil { isTyping = true } else if let e = old?.lastError, !e.isEmpty { error = LiveError.plain(e) }
        }
        .onDisappear {
            // A file picked but not kept.
            if !saved, isFile, draft.url != old?.url { LiveFiles.remove(draft.url) }
        }
        .fileImporter(isPresented: $picks, allowedContentTypes: Self.types) { r in
            guard case .success(let u) = r else { return }
            Task { await pick(u) }
        }
        .removesPlaylist($removing) { done(nil) }
    }

    private static let types: [UTType] = [UTType("public.m3u-playlist"), UTType(filenameExtension: "m3u"), UTType(filenameExtension: "m3u8"), .plainText, .data].compactMap { $0 }

    private func field(_ key: String, _ text: Binding<String>, _ prompt: String, id: String) -> some View {
        LabeledContent(L(key)) {
            TextField(L(key), text: text, prompt: Text(verbatim: prompt).foregroundStyle(.ink4)).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("live." + id)
        }
    }

    /// Another file takes the place of one picked before.
    private func put(_ url: String) {
        if isFile, draft.url != old?.url { LiveFiles.remove(draft.url) }
        draft.url = url
        error = nil
    }

    private func pick(_ url: URL) async {
        do {
            let copy = try LiveFiles.keep(url)
            try await Backend.shared.hostPick([copy])
            let path = try await Backend.shared.iptvPickPlaylistFile()
            withMotion(.layout) { put(path) }
        } catch { withMotion(.layout) { self.error = error.localizedDescription } }
    }

    private func save() {
        isTyping = false
        var s = draft
        s.url = address
        if !isFile, !s.url.contains("://") { s.url = "http://" + s.url }
        withMotion(.layout) { isBusy = true; error = nil }
        Task {
            do {
                let kept = try await LiveStore.shared.save(s)
                saved = true
                if let u = old?.url, u != kept.url { LiveFiles.remove(u) }
                Haptics.success()
                Toast.show(old == nil ? L("iptv.toast.added", ["name": kept.name, "count": kept.channelCount]) : L("iptv.toast.saved", ["name": kept.name]), icon: .check)
                done(kept)
            } catch {
                Haptics.error()
                // An edited playlist is kept as it is now, with its error.
                if old != nil { saved = true }
                withMotion(.layout) { isBusy = false; self.error = error.localizedDescription }
            }
        }
    }
}
