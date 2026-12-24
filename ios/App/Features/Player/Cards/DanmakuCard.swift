import SwiftUI

/// 弹幕: on or off, what they come from, how they look.
struct DanmakuCard: View {
    let ui: PlayerUI
    private enum Page { case main, style, server }
    @State private var page = Page.main
    @State private var state = API.DanmakuState()
    @State private var picksFile = false
    @State private var refused: String?
    @Environment(PlayerSession.self) private var session

    var body: some View {
        ZStack(alignment: .top) {
            switch page {
            case .main: main.blurFade()
            case .style: DanmakuStylePage(style: state.style, back: { page = .main }).blurFade()
            case .server: VStack(spacing: 0) { CardBack(title: L("danmaku.server")) { page = .main }; ServerForm { withMotion(.layout) { page = .main } } }.padding(.bottom, 14).blurFade()
            }
        }
        .task {
            if let s = try? await Backend.shared.danmakuGet() { state = s }
            // `onChange` misses the last of two changes within a frame.
            var known = session.danmaku
            for await s in Observations({ session.danmaku }) where s != known { known = s; withMotion(.layout) { state = s } }
        }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: PlayerFiles.comments) { r in
            guard case .success(let url) = r, let f = PlayerFiles.keep(url) else { return }
            run { try await Backend.shared.hostPick([f.path]); try await Backend.shared.danmakuOpenFile() }
        }
    }

    private var isBusy: Bool { state.on && (state.phase == "matching" || state.phase == "loading") }
    private var line: String {
        guard state.on else { return L("danmaku.off") }
        return switch state.phase {
        case "matching": L("danmaku.matching")
        case "loading": L("danmaku.loading")
        case "ready": L("danmaku.count", ["count": state.count])
        case "none": L("pl.danmaku.none")
        case "error": state.error
        default: ""
        }
    }

    @ViewBuilder private var main: some View {
        let name = state.file.isEmpty ? [state.anime, state.episode].filter { !$0.isEmpty }.joined(separator: "  ") : (state.file as NSString).lastPathComponent
        VStack(spacing: 0) {
            Toggle(isOn: Binding { state.on } set: { on in Haptics.select(); run { try await Backend.shared.danmakuSetOn(on) } }) {
                Text(verbatim: L("danmaku.title")).font(.system(.headline, weight: .semibold)).foregroundStyle(.white)
            }
            .tint(Color(white: 0.62)).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
            .accessibilityIdentifier("player.danmaku.on")
            if !state.server, state.file.isEmpty {
                ServerForm {}
            } else {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: name.isEmpty ? L("danmaku.noMatch") : name).font(.system(.callout, weight: .medium)).foregroundStyle(.white).lineLimit(2)
                        HStack(spacing: 6) {
                            if isBusy { Spinner(size: 13).blurFade() }
                            Text(verbatim: line).monospacedDigit().contentTransition(.opacity)
                        }
                        .font(.caption).foregroundStyle(state.phase == "error" && state.on ? Color(hex: "#FFB86B") : .white.opacity(0.62))
                    }
                    Spacer(minLength: 0)
                    if state.server, state.on {
                        Button { run { try await Backend.shared.danmakuReload() } } label: { Icon(.rotateCw, size: 18).foregroundStyle(.white).frame(width: 34, height: 34).background(.white.opacity(0.13), in: .circle).frame(width: 40, height: 40) }
                            .buttonStyle(PressStyle(scale: 0.88)).accessibilityLabel(L("danmaku.reload"))
                    }
                }
                .padding(.leading, 20).padding(.trailing, 12).padding(.vertical, 6)
                DelayStepper(title: L("player.delay.label"), value: Double(state.offsetMs) / 1000, step: 0.5, range: -600...600) { s in
                    state.offsetMs = Int(s * 1000)
                    run { try await Backend.shared.danmakuSetOffset(Int(s * 1000)) }
                }
            }
            if let refused { CardNote(text: refused, isError: true).blurFade() }
            CardLine()
            if state.server { CardLink(title: L("danmaku.change")) { ui.show(.danmakuSearch(state.query)) }.accessibilityIdentifier("player.danmaku.change") }
            CardLink(title: L("danmaku.style")) { go(.style) }.accessibilityIdentifier("player.danmaku.style")
            CardLink(title: L("danmaku.openFile"), leads: false) { picksFile = true }
            if state.server { CardLink(title: L("danmaku.server")) { go(.server) } }
        }
        .padding(.bottom, 10)
    }

    private func go(_ p: Page) { withMotion(.layout) { page = p } }

    private func run(_ work: @escaping () async throws -> Void) {
        refused = nil
        Task { do { try await work() } catch { withMotion(.layout) { refused = error.localizedDescription } } }
    }
}

private struct ServerForm: View {
    let done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var isBusy = false
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("", text: $address, prompt: Text(verbatim: "http://192.168.1.10:9321/token").foregroundStyle(.white.opacity(0.35)))
                    .font(.system(.callout)).foregroundStyle(.white).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).submitLabel(.go).onSubmit(save)
                    .padding(.horizontal, 14).frame(height: 40).background(.white.opacity(0.1), in: .capsule)
                    .accessibilityLabel(L("danmaku.server"))
                Button(action: save) { ZStack { if isBusy { Spinner(size: 18) } else { Icon(.arrowRight, size: 18) } }.foregroundStyle(.black).frame(width: 40, height: 40).background(.white, in: .circle) }
                    .buttonStyle(PressStyle(scale: 0.88)).disabled(isBusy || address.isEmpty).accessibilityLabel(L("danmaku.connect"))
            }
            .padding(.horizontal, 16)
            if let error { CardNote(text: error, isError: true).blurFade() }
        }
        .padding(.vertical, 6)
        .onAppear { if address.isEmpty { address = model.settings.danmakuServer } }
    }
    private func save() {
        isBusy = true
        Task {
            do { try await Backend.shared.danmakuSetServer(address.trimmingCharacters(in: .whitespaces)); done() } catch { withMotion(.layout) { self.error = error.localizedDescription } }
            isBusy = false
        }
    }
}

private struct DanmakuStylePage: View {
    @State var style: API.DanmakuStyle
    let back: () -> Void
    @AppStorage("danmakuDensity") private var density = 100
    @State private var saving: Task<Void, Never>?

    init(style: API.DanmakuStyle, back: @escaping () -> Void) { _style = State(initialValue: style); self.back = back }

    var body: some View {
        VStack(spacing: 2) {
            CardBack(title: L("danmaku.style"), action: back)
            slider("danmaku.size", \.size, 50...200, 100)
            slider("danmaku.opacity", \.opacity, 10...100, 80)
            slider("danmaku.speed", \.speed, 50...200, 100)
            FlatSlider(title: L("pl.danmaku.density"), value: Double(density), range: 10...100, step: 10, text: { "\(Int($0))%" }) { density = Int($0) }
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: L("danmaku.area")).font(.system(.callout)).foregroundStyle(.white).padding(.horizontal, 20)
                CardChoice(options: [(25, "1/4"), (50, L("danmaku.half")), (75, "3/4"), (100, L("danmaku.full"))], value: style.area == 0 ? 50 : style.area) { style.area = $0; save() }
            }
            .padding(.vertical, 6)
            CardToggle(title: L("danmaku.scroll"), isOn: !style.hideScroll) { style.hideScroll = !$0; save() }
            CardToggle(title: L("danmaku.top"), isOn: !style.hideTop) { style.hideTop = !$0; save() }
            CardToggle(title: L("danmaku.bottom"), isOn: !style.hideBottom) { style.hideBottom = !$0; save() }
        }
        .padding(.bottom, 12)
    }

    private func slider(_ key: String, _ path: WritableKeyPath<API.DanmakuStyle, Int>, _ range: ClosedRange<Double>, _ home: Double) -> some View {
        FlatSlider(title: L(key), value: style[keyPath: path] == 0 ? home : Double(style[keyPath: path]), range: range, step: 5, home: home, text: { "\(Int($0))%" }) { style[keyPath: path] = Int($0); save() }
    }

    private func save() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(160))
            if !Task.isCancelled { try? await Backend.shared.danmakuSetStyle(style) }
        }
    }
}

/// 更换匹配: a title, then its episode.
struct DanmakuSearchSheet: View {
    @State var query: String
    @State private var list: Loadable<[API.Anime]> = .loading
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetPage(L("danmaku.change")) {
            List {
                switch list {
                case .loading: HStack { Spacer(); Spinner(size: 24).foregroundStyle(.ink3); Spacer() }.listRowBackground(Color.clear)
                case .failed(let m): ErrorLine(m)
                case .loaded(let all):
                    if all.isEmpty { EmptyState(.messageSquare, L("danmaku.noResults")).listRowBackground(Color.clear).listRowSeparator(.hidden) }
                    ForEach(all, id: \.bangumi) { a in
                        NavigationLink { Episodes(anime: a) { dismiss() } } label: {
                            LabeledContent { Text(verbatim: a.type).foregroundStyle(.ink3) } label: { Text(verbatim: a.title).foregroundStyle(.ink1) }
                        }
                    }
                }
            }
            .kitForm()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("danmaku.query"))
            .onSubmit(of: .search) { Task { await search() } }
        }
        .task { await search() }
    }

    private func search() async {
        guard !query.isEmpty else { list = .loaded([]); return }
        withMotion(.fade) { list = .loading }
        do { let l = try await Backend.shared.danmakuSearch(query); withMotion(.fade) { list = .loaded(l) } } catch { withMotion(.fade) { list = .failed(error.localizedDescription) } }
    }

    private struct Episodes: View {
        let anime: API.Anime
        let done: () -> Void
        @State private var list: Loadable<API.DanmakuEpisodes> = .loading
        var body: some View {
            ScrollViewReader { r in
                List {
                    switch list {
                    case .loading: HStack { Spacer(); Spinner(size: 24).foregroundStyle(.ink3); Spacer() }.listRowBackground(Color.clear)
                    case .failed(let m): ErrorLine(m)
                    case .loaded(let e):
                        if e.list.isEmpty { EmptyState(.messageSquare, L("danmaku.noEpisodes")).listRowBackground(Color.clear) }
                        ForEach(e.list) { x in
                            Button { Task { do { try await Backend.shared.danmakuPick(anime.bangumi, e: x); Haptics.success(); done() } catch { Toast.error(error.localizedDescription) } } } label: {
                                HStack { Text(verbatim: x.title).foregroundStyle(.ink1); Spacer(); if x.id == e.current { Icon(.check, size: 20).foregroundStyle(.ink1) } }.contentShape(.rect)
                            }
                            .id(x.id)
                        }
                    }
                }
                .kitForm()
                .navigationTitle(anime.title).navigationBarTitleDisplayMode(.inline)
                .task {
                    do { let e = try await Backend.shared.danmakuEpisodesOf(anime.bangumi); list = .loaded(e); if e.current != 0 { r.scrollTo(e.current, anchor: .center) } } catch { list = .failed(error.localizedDescription) }
                }
            }
        }
    }
}
