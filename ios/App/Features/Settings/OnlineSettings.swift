import SwiftUI

struct TranslationSettings: View {
    @Environment(AppModel.self) private var model
    @State private var answer = ""

    private static let formats: [(String, String, base: String)] = [
        ("openai", "OpenAI Chat Completions", "https://api.openai.com/v1"), ("openai-responses", "OpenAI Responses", "https://api.openai.com/v1"),
        ("anthropic", "Anthropic Messages", "https://api.anthropic.com/v1"), ("gemini", "Google Gemini", "https://generativelanguage.googleapis.com/v1beta"),
    ]
    private static let languages = [("zh-CN", "zhCN"), ("zh-TW", "zhTW"), ("en", "en"), ("ja", "ja"), ("ko", "ko"), ("fr", "fr"), ("de", "de"), ("es", "es"), ("ru", "ru"), ("pt", "pt"), ("it", "it"), ("vi", "vi"), ("th", "th")]

    var body: some View {
        @Bindable var model = model
        let format = Self.formats.first { $0.0 == model.settings.subTransProtocol } ?? Self.formats[0]
        SettingsForm(.translation) {
            Section {
                SettingsPicker(L("subTrans.engine"), icon: .languages, selection: Binding { model.settings.subTransEngine == "ai" ? "ai" : "" } set: { model.settings.subTransEngine = $0; answer = "" },
                               [("", L("subTrans.microsoft")), ("ai", L("subTrans.custom"))]).setting("subTrans.engine")
                SettingsPicker(L("subTrans.target"), icon: .type, selection: Binding { model.settings.subTransLang.isEmpty ? (model.settings.language == "en-US" ? "en" : model.settings.language) : model.settings.subTransLang } set: { model.settings.subTransLang = $0 },
                               Self.languages.map { ($0.0, L("subTrans.lang.\($0.1)")) }).setting("subTrans.target")
                SettingsToggle(L("subTrans.both"), icon: .layers, isOn: $model.settings.subTransBoth).setting("subTrans.both")
            }
            if model.settings.subTransEngine == "ai" {
                Section(L("subTrans.custom")) {
                    SettingsPicker(L("subTrans.protocol"), selection: Binding { format.0 } set: { model.settings.subTransProtocol = $0 }, Self.formats.map { ($0.0, $0.1) })
                    LabeledField(L("subTrans.baseUrl"), text: $model.settings.subTransBaseUrl, prompt: format.base).keyboardType(.URL)
                    LabeledField(L("subTrans.model"), text: $model.settings.subTransModel)
                    SettingsSecret("API Key", text: $model.settings.subTransKey)
                }
            }
            Section {
                SettingsAction(L("subTrans.test"), icon: .play) {
                    let s = model.settings
                    answer = ""
                    try await Extensions.shared.need(.subtitleTranslation)
                    let a = try await Backend.shared.subTransTest(s)
                    withMotion(.layout) { answer = a }
                }
                if !answer.isEmpty { Text(verbatim: answer).foregroundStyle(.ink2).blurFade() }
            }
        }
    }
}

/// A name and a field, the field at the right.
struct LabeledField: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    init(_ title: String, text: Binding<String>, prompt: String = "") { self.title = title; _text = text; self.prompt = prompt }
    var body: some View {
        LabeledContent {
            TextField(title, text: $text, prompt: Text(verbatim: prompt).foregroundStyle(.ink4)).multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } label: { Text(verbatim: title).foregroundStyle(.ink1) }
    }
}

struct OnlineSubtitleSettings: View {
    @Environment(AppModel.self) private var model
    @State private var sources: [API.OnlineSubSource] = []

    var body: some View {
        @Bindable var model = model
        SettingsForm(.online) {
            Section(L("prefs.subSources")) {
                ForEach(sources) { s in
                    SettingsToggle(name(s.id), icon: .subtitles, isOn: Binding { s.on } set: { on in
                        if let i = sources.firstIndex(where: { $0.id == s.id }) { sources[i].on = on }
                        // The list in the settings follows by itself.
                        Task {
                            do { try await Backend.shared.onlineSubSetSource(s.id, on: on) } catch { Toast.error(error.localizedDescription); await load() }
                        }
                    })
                }
            }
            Section(L("onlineSubs.assrtKey")) { SettingsSecret(L("settings.scrape.pasteKeyPlaceholder"), text: $model.settings.assrtKey).setting("onlineSubs.assrtKey") }
            Section(L("onlineSubs.openSubKey")) { SettingsSecret(L("settings.scrape.pasteKeyPlaceholder"), text: $model.settings.openSubKey).setting("onlineSubs.openSubKey") }
            Section(L("onlineSubs.getKey")) {
                LinkRow(L("onlineSubs.assrt"), "https://assrt.net/usercp.php")
                LinkRow("OpenSubtitles", "https://www.opensubtitles.com/consumers")
            }
        }
        .task { await load() }
    }
    private func load() async { if let l = try? await Backend.shared.onlineSubSources() { withMotion(.fade) { sources = l } } }
    private func name(_ id: String) -> String { id == "xunlei" ? L("onlineSubs.xunlei") : id == "assrt" ? L("onlineSubs.assrt") : id.lowercased().hasPrefix("opensub") ? "OpenSubtitles" : id }
}

/// Opens a page in the browser.
struct LinkRow: View {
    let title: String, address: String
    var icon: IconName?
    init(_ title: String, _ address: String, icon: IconName? = nil) { self.title = title; self.address = address; self.icon = icon }
    var body: some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                HStack { RowLabel(title, icon: icon); Spacer(); Icon(.arrowUpRight, size: 18).foregroundStyle(.ink4) }.contentShape(.rect)
            }
        }
    }
}

struct DanmakuSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("danmakuDensity") private var density = 100
    @State private var server = ""
    @State private var word = ""

    var body: some View {
        @Bindable var model = model
        SettingsForm(.danmaku) {
            Section(L("danmaku.server")) {
                TextField(L("danmaku.server"), text: $server, prompt: Text(verbatim: "https://")).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().setting("danmaku.server")
                if server.trimmingCharacters(in: .whitespaces) != model.settings.danmakuServer {
                    SettingsAction(L(server.isEmpty ? "common.remove" : "danmaku.connect"), icon: server.isEmpty ? .trash : .link) {
                        await model.saveNow()
                        try await Backend.shared.danmakuSetServer(server)
                        await model.refresh()
                        server = model.settings.danmakuServer
                        Haptics.success()
                    }
                }
            }
            if !model.settings.danmakuServer.isEmpty {
                Section { SettingsToggle(L("danmaku.title"), icon: .messageSquare, isOn: Binding { !model.settings.danmakuOff } set: { model.settings.danmakuOff = !$0 }) }
            }
            Section(L("danmaku.style")) {
                percent("danmaku.size", \.size, 100, 50...200, step: 10)
                percent("danmaku.opacity", \.opacity, 80, 10...100, step: 5)
                percent("danmaku.speed", \.speed, 100, 50...200, step: 10)
                SettingsSlider(L("pl.danmaku.density"), value: $density, in: 10...100, step: 10) { "\($0)%" }.setting("pl.danmaku.density")
                SettingsPicker(L("danmaku.area"), selection: Binding { let a = model.settings.danmaku.area; return a == 0 ? 50 : a } set: { model.settings.danmaku.area = $0 },
                               [(25, "25%"), (50, L("danmaku.half")), (75, "75%"), (100, L("danmaku.full"))]).setting("danmaku.area")
            }
            Section {
                shows("danmaku.scroll", \.hideScroll); shows("danmaku.top", \.hideTop); shows("danmaku.bottom", \.hideBottom)
            }
            Section(L("danmaku.words")) {
                HStack {
                    TextField(L("danmaku.words"), text: $word).onSubmit(add).submitLabel(.done)
                    if !word.isEmpty { Button(action: add) { Icon(.circlePlus, size: 24).foregroundStyle(.ink1) }.buttonStyle(.plain).accessibilityLabel(L("common.add")).blurFade() }
                }
                .motion(.quick, value: word.isEmpty).setting("danmaku.words")
                ForEach(model.settings.danmaku.words, id: \.self) { Text(verbatim: $0).foregroundStyle(.ink1) }
                    .onDelete { model.settings.danmaku.words.remove(atOffsets: $0) }
            }
        }
        .onAppear { server = model.settings.danmakuServer }
    }

    private func add() {
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return }
        withMotion(.layout) { if !model.settings.danmaku.words.contains(w) { model.settings.danmaku.words.insert(w, at: 0) }; word = "" }
    }
    /// 0 stands for the default.
    private func percent(_ key: String, _ path: WritableKeyPath<API.DanmakuStyle, Int>, _ normal: Int, _ range: ClosedRange<Int>, step: Int) -> some View {
        SettingsSlider(L(key), value: Binding { let v = model.settings.danmaku[keyPath: path]; return v == 0 ? normal : v } set: { model.settings.danmaku[keyPath: path] = $0 }, in: range, step: step) { "\($0)%" }.setting(key)
    }
    private func shows(_ key: String, _ path: WritableKeyPath<API.DanmakuStyle, Bool>) -> some View {
        SettingsToggle(L(key), isOn: Binding { !model.settings.danmaku[keyPath: path] } set: { model.settings.danmaku[keyPath: path] = !$0 })
    }
}
