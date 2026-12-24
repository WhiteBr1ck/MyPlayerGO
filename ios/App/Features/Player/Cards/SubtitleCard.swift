import PlayerEngine
import SwiftUI
import UniformTypeIdentifiers

/// Tracks, the second subtitle, delay, size and position; the look and the
/// translation on pages of their own, the search on a sheet.
struct SubtitleCard: View {
    let ui: PlayerUI
    private enum Page { case main, style, translation }
    @State private var page = Page.main
    @State private var picksFile = false

    var body: some View {
        ZStack(alignment: .top) {
            switch page {
            case .main: SubtitleMain(ui: ui, wide: ui.isWideCard, style: { go(.style) }, translate: { go(.translation) }, pickFile: { picksFile = true }).blurFade()
            case .style: SubtitleStylePage { page = .main }.blurFade()
            case .translation: TranslationPage(ui: ui) { page = .main }.blurFade()
            }
        }
        .fileImporter(isPresented: $picksFile, allowedContentTypes: PlayerFiles.subtitles) { r in
            guard case .success(let url) = r, let file = PlayerFiles.keep(url), let s = PlayerSession.subtitle(file.path), let t = ui.engine.addSubtitle(s) else { return }
            ui.engine.selectSubtitleTrack(t.id)
            ui.session.rememberTracks()
        }
    }

    private func go(_ p: Page) { withMotion(.layout) { page = p } }
}

/// Files the user picks in the player.
enum PlayerFiles {
    static let subtitles: [UTType] = ["srt", "ass", "ssa", "vtt", "sup", "sub", "idx"].compactMap { UTType(filenameExtension: $0) }
    static let comments: [UTType] = [.xml, .json] + ["ass"].compactMap { UTType(filenameExtension: $0) }

    /// A copy of its own: the right to read the original ends.
    static func keep(_ url: URL) -> URL? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let to = try Folders.make(.cachesDirectory, "picked").appending(path: url.lastPathComponent)
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.copyItem(at: url, to: to)
            return to
        } catch { Toast.error(error.localizedDescription); return nil }
    }
}

private struct SubtitleMain: View {
    let ui: PlayerUI
    let wide: Bool
    let style: () -> Void
    let translate: () -> Void
    let pickFile: () -> Void

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) { CardTitle(title: L("player.cards.subtitle")); SubtitleTracks(ui: ui).padding(.bottom, 12) }.frame(maxWidth: .infinity)
                VStack(spacing: 0) { SubtitleAdjust(ui: ui).padding(.top, 16); CardLine(); links }.padding(.bottom, 10).frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 0) {
                CardTitle(title: L("player.cards.subtitle"))
                SubtitleTracks(ui: ui)
                CardLine()
                SubtitleAdjust(ui: ui)
                CardLine()
                links
            }
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder private var links: some View {
        let e = ui.engine
        if e.subtitleTracks.count > 1 {
            Menu {
                MenuChoice(L("pl.second"), Binding { e.selectedSecondarySubtitleTrack } set: { e.selectSubtitleTrack($0, for: .secondary) },
                           [(nil, L("common.off"))] + e.subtitleTracks.filter { $0.id != e.selectedSubtitleTrack && !$0.isDrawnBySystem }.map { (Optional($0.id), ([PlayerText.name($0)] + PlayerText.details($0).suffix(1)).joined(separator: "  ")) })
            } label: {
                CardLinkLabel(title: L("pl.second"), value: e.subtitleTracks.first { $0.id == e.selectedSecondarySubtitleTrack }.map { PlayerText.name($0) } ?? L("common.off"), mark: .chevronsUpDown)
            }
            .accessibilityIdentifier("player.subtitles.second")
        }
        CardLink(title: L("player.subStyle.title"), action: style).accessibilityIdentifier("player.subtitles.style")
        if ui.session.kind == .video { CardLink(title: L("onlineSubs.title")) { ui.show(.onlineSubtitles) }.accessibilityIdentifier("player.subtitles.online") }
        if e.subtitleTracks.contains(where: { $0.kind != .bitmap }) { CardLink(title: L("subTrans.title"), action: translate).accessibilityIdentifier("player.subtitles.translate") }
        CardLink(title: L("player.tracksCard.loadExternalSub"), leads: false, action: pickFile)
    }
}

private struct SubtitleTracks: View {
    let ui: PlayerUI
    @Namespace private var space
    var body: some View {
        let e = ui.engine
        VStack(spacing: 2) {
            CardRow(title: L("common.off"), isOn: e.selectedSubtitleTrack == nil, space: space) { e.selectSubtitleTrack(nil); ui.session.rememberTracks() }
                .accessibilityIdentifier("player.subtitle.off")
            ForEach(e.subtitleTracks) { t in
                CardRow(title: PlayerText.name(t), details: PlayerText.details(t), isOn: t.id == e.selectedSubtitleTrack, space: space) {
                    if e.selectedSecondarySubtitleTrack == t.id { e.selectSubtitleTrack(nil, for: .secondary) }
                    e.selectSubtitleTrack(t.id)
                    ui.session.rememberTracks()
                }
                .accessibilityIdentifier("player.subtitle.\(t.id)")
            }
        }
        .padding(.horizontal, 8)
    }
}

/// What people change while they watch.
private struct SubtitleAdjust: View {
    let ui: PlayerUI
    @Environment(AppModel.self) private var model
    var body: some View {
        let e = ui.engine, s = model.subtitleStyle
        VStack(spacing: 2) {
            FlatSlider(title: L("player.subStyle.globalScale"), value: Double(s.globalScale == 0 ? 100 : s.globalScale), range: 50...200, step: 5, home: 100, text: { "\(Int($0))%" }, held: { ui.isAdjusting = $0 }) { model.subtitleStyle.globalScale = Int($0) }
            FlatSlider(title: L("player.subStyle.position"), value: Double(s.verticalPos == 0 ? 100 : s.verticalPos), range: 40...100, home: 100, text: { "\(Int($0))%" }, held: { ui.isAdjusting = $0 }) { model.subtitleStyle.verticalPos = Int($0) }
            DelayStepper(title: L("player.delay.label"), value: e.subtitleDelay, step: 0.1) { e.subtitleDelay = $0; ui.session.rememberTracks() }
        }
    }
}

/// The look, with the picture in sight. All of it is in the settings.
private struct SubtitleStylePage: View {
    let back: () -> Void
    @Environment(AppModel.self) private var model
    private let colors = ["#BEBEBE", "#FFFFFF", "#FFE066", "#8FD3FF", "#A8E6A1"]

    var body: some View {
        @Bindable var model = model
        let s = model.subtitleStyle
        VStack(spacing: 2) {
            CardBack(title: L("player.subStyle.title"), action: back)
            FlatSlider(title: L("player.subStyle.fontSize"), value: Double(s.fontSize), range: 24...72, text: { "\(Int($0))" }) { model.subtitleStyle.fontSize = Int($0) }
            HStack(spacing: 4) {
                Text(verbatim: L("player.subStyle.color")).font(.system(.callout)).foregroundStyle(.white)
                Spacer(minLength: 8)
                ForEach(colors, id: \.self) { c in
                    let on = s.textColor.caseInsensitiveCompare(c) == .orderedSame
                    Button { Haptics.select(); withMotion(.glide) { model.subtitleStyle.textColor = c } } label: {
                        Circle().fill(Color(hex: c)).frame(width: 22, height: 22).frame(width: 34, height: 40)
                            .overlay { if on { Circle().strokeBorder(.white, lineWidth: 2).frame(width: 31, height: 31).matchedGeometryEffect(id: "ring", in: space) } }.contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(c).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.leading, 20).padding(.trailing, 14)
            CardToggle(title: L("player.subStyle.bold"), isOn: s.bold) { model.subtitleStyle.bold = $0 }
            CardToggle(title: L("player.subStyle.outline"), isOn: s.outline) { v in withMotion(.layout) { model.subtitleStyle.outline = v } }
            if s.outline, !s.background {
                FlatSlider(title: L("player.subStyle.thickness"), value: s.outlineWidth, range: 0.5...5, step: 0.1, text: { String(format: "%.1f", $0) }) { model.subtitleStyle.outlineWidth = ($0 * 10).rounded() / 10 }.blurFade()
            }
            CardToggle(title: L("player.subStyle.shadow"), isOn: s.shadow) { model.subtitleStyle.shadow = $0 }
            CardToggle(title: L("player.subStyle.background"), isOn: s.background) { v in withMotion(.layout) { model.subtitleStyle.background = v } }
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: L("player.subStyle.groupSecondary")).font(.system(.callout)).foregroundStyle(.white).padding(.horizontal, 20)
                CardChoice(options: [("top", L("player.subStyle.secondaryTop")), ("bottom", L("player.subStyle.secondaryBottom"))], value: s.secondaryPos == "bottom" ? "bottom" : "top") { model.subtitleStyle.secondaryPos = $0 }
            }
            .padding(.top, 6)
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: L("player.subStyle.assLabel")).font(.system(.callout)).foregroundStyle(.white).padding(.horizontal, 20)
                CardChoice(options: [("text-only", L("player.subStyle.assTextOnly")), ("force-all", L("player.subStyle.assForceAll"))], value: s.assOverrideScope == "force-all" ? "force-all" : "text-only") { model.subtitleStyle.assOverrideScope = $0 }
            }
            .padding(.top, 10)
        }
        .padding(.bottom, 16)
    }
    @Namespace private var space
}

/// 翻译字幕: the selected subtitle into another language, shown as it comes.
private struct TranslationPage: View {
    let ui: PlayerUI
    let back: () -> Void
    @Environment(PlayerSession.self) private var session
    /// The session's own, not a copy: of two changes within a frame a copy
    /// missed the last one, and the card never said that it was done.
    private var state: API.SubTransState { session.translation }
    @State private var refused: String?
    private static let languages = [("zh-CN", "zhCN"), ("zh-TW", "zhTW"), ("en", "en"), ("ja", "ja"), ("ko", "ko"), ("fr", "fr"), ("de", "de"), ("es", "es"), ("ru", "ru"), ("pt", "pt"), ("it", "it"), ("vi", "vi"), ("th", "th")]

    private var isBusy: Bool { state.phase == "reading" || state.phase == "translating" }
    /// What a translation needs comes once, at the first one.
    private var loading: Double? { Extensions.shared.progress[.subtitleTranslation] }
    private var part: Double { loading ?? (state.total > 0 ? Double(state.done) / Double(state.total) : 0) }
    private var note: (String, Bool)? {
        if let refused { return (refused, true) }
        if loading != nil { return (L("subTrans.preparing"), false) }
        switch state.phase {
        case "error": return (state.error, true)
        case "reading": return (L("subTrans.reading"), false)
        case "translating": return (L("subTrans.progress", ["done": state.done, "total": state.total]), false)
        case "done": return (L("subTrans.done"), false)
        default: return nil
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            CardBack(title: L("subTrans.title"), action: back)
            Menu {
                MenuChoice(L("subTrans.target"), Binding { state.lang } set: { l in run { try await Backend.shared.subTransOptions(l, both: state.both) } }, Self.languages.map { ($0.0, L("subTrans.lang.\($0.1)")) })
            } label: {
                CardLinkLabel(title: L("subTrans.target"), value: Self.languages.first { $0.0 == state.lang }.map { L("subTrans.lang.\($0.1)") } ?? state.lang, mark: .chevronsUpDown)
            }
            CardToggle(title: L("subTrans.both"), isOn: state.both) { b in run { try await Backend.shared.subTransOptions(state.lang, both: b) } }
            HStack {
                Text(verbatim: state.engine == "ai" ? (state.model.isEmpty ? L("subTrans.custom") : state.model) : L("subTrans.microsoft")).font(.footnote).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
                Spacer(minLength: 12)
                Button { run { isBusy ? try await Backend.shared.subTransStop() : try await start() } } label: {
                    PlayerCapsuleLabel(title: L(isBusy ? "common.stop" : state.phase == "error" ? "common.retry" : "subTrans.start"))
                }
                .buttonStyle(PressStyle()).disabled(loading != nil).opacity(loading != nil ? 0.5 : 1).accessibilityIdentifier("player.translate.start")
            }
            .padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 6)
            if isBusy || loading != nil {
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: g.size.width * part)
                    }
                }
                .frame(height: 5).padding(.horizontal, 20).padding(.top, 4).blurFade()
            }
            if let (text, bad) = note { CardNote(text: text, isError: bad).blurFade() }
        }
        .padding(.bottom, 12)
        .motion(.layout, value: state)
        .motion(.layout, value: loading == nil)
        .task(id: session.request?.displayPath) { try? await session.translation { try await Backend.shared.subTransGet() } }
    }

    private func start() async throws -> API.SubTransState {
        try await Extensions.shared.need(.subtitleTranslation)
        return try await Backend.shared.subTransStart()
    }

    private func run(_ work: @escaping () async throws -> API.SubTransState) {
        refused = nil
        Task { do { try await session.translation(from: work) } catch { withMotion(.layout) { refused = error.localizedDescription } } }
    }
}
