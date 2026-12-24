import SwiftUI

/// The style editor: the picture stays in sight, the rows go under it.
struct SubtitleSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.verticalSizeClass) private var height
    @State private var touchesSecond = false

    var body: some View {
        @Bindable var model = model
        let s = $model.subtitleStyle, style = model.subtitleStyle
        SettingsForm(.subtitles) {
            Section(L("player.subStyle.groupText")) {
                SettingsLink(L("player.subStyle.font"), value: style.fontFamily.isEmpty ? L("common.default") : style.fontFamily) { FontList(family: s.fontFamily) }.setting("player.subStyle.font")
                SettingsSlider(L("player.subStyle.fontSize"), value: s.fontSize, in: 24...72) { "\($0)" }.setting("player.subStyle.fontSize")
                SwatchRow(title: L("player.subStyle.color"), hex: s.textColor, colors: ["#BEBEBE", "#FFFFFF", "#FFE066", "#8FD3FF", "#A8E6A1"]).setting("player.subStyle.color")
                SettingsToggle(L("player.subStyle.bold"), isOn: s.bold).setting("player.subStyle.bold")
                SettingsToggle(L("player.subStyle.italic"), isOn: s.italic).setting("player.subStyle.italic")
            }
            if !style.background {
                Section {
                    SettingsToggle(L("player.subStyle.outline"), isOn: s.outline).setting("player.subStyle.outline")
                    if style.outline {
                        SettingsSlider(L("player.subStyle.thickness"), value: s.outlineWidth, in: 0.5...5, step: 0.1) { String(format: "%.1f", $0) }
                        SwatchRow(title: L("player.subStyle.outlineColor"), hex: s.outlineColor, colors: ["#000000", "#2B2B2B", "#14233F", "#3F1414"])
                    }
                }
                Section {
                    SettingsToggle(L("player.subStyle.shadow"), isOn: s.shadow).setting("player.subStyle.shadow")
                    if style.shadow { SettingsSlider(L("player.subStyle.distance"), value: s.shadowOffset, in: 0.5...4, step: 0.1) { String(format: "%.1f", $0) } }
                }
            }
            Section {
                SettingsToggle(L("player.subStyle.background"), isOn: s.background).setting("player.subStyle.background")
                if style.background {
                    SettingsSlider(L("player.subStyle.opacity"), value: Binding { style.backgroundOpacity == 0 ? 60 : style.backgroundOpacity } set: { model.subtitleStyle.backgroundOpacity = $0 }, in: 20...100, step: 5) { "\($0)%" }
                }
            }
            Section { SettingsSlider(L("player.subStyle.position"), value: s.verticalPos, in: 60...100) { "\($0)%" }.setting("player.subStyle.position") }
            Section(L("player.subStyle.groupSecondary")) {
                SettingsPicker(L("player.subStyle.position"), selection: Binding { style.secondaryPos == "bottom" ? "bottom" : "top" } set: { model.subtitleStyle.secondaryPos = $0; touchesSecond = true },
                               [("top", L("player.subStyle.secondaryTop")), ("bottom", L("player.subStyle.secondaryBottom"))]).setting("player.subStyle.groupSecondary")
                SettingsToggle(L("prefs.previewSecond"), isOn: $touchesSecond)
            }
            Section(L("player.subStyle.groupAll")) {
                SettingsSlider(L("player.subStyle.globalScale"), value: s.globalScale, in: 50...200, step: 5) { "\($0)%" }
                SettingsPicker(L("player.subStyle.assLabel"), selection: Binding { style.assOverrideScope == "text-only" ? "text-only" : "force-all" } set: { model.subtitleStyle.assOverrideScope = $0 },
                               [("text-only", L("player.subStyle.assTextOnly")), ("force-all", L("player.subStyle.assForceAll"))]).setting("player.subStyle.assLabel")
                SettingsToggle(L("player.subStyle.hdrPeakLimit"), isOn: s.sdrPeak).setting("player.subStyle.hdrPeakLimit")
                if style.sdrPeak {
                    SettingsSlider(L("player.subStyle.subBrightness"), value: Binding { style.sdrPeakLevel == 0 ? 100 : style.sdrPeakLevel } set: { model.subtitleStyle.sdrPeakLevel = $0 }, in: 10...100) { "\($0)%" }
                }
            }
            Section { SettingsToggle(L("settings.playback.autoExternalSubLabel"), isOn: $model.settings.autoLoadExternalSub).setting("settings.playback.autoExternalSubLabel") }
            Section {
                SettingsAction(L("common.restoreDefault"), icon: .rotateCcw) {
                    await model.saveNow()
                    let fresh = try await Backend.shared.settingsReset("subtitle")
                    withMotion(.layout) { model.receive(fresh) }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if height != .compact {
                SubtitlePreview(style: style, second: touchesSecond)
                    .clipShape(.rect(cornerRadius: Radius.card))
                    .frame(maxWidth: 460)
                    .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
                    .background(.canvas)
            }
        }
    }
}

/// A few colours, then any.
struct SwatchRow: View {
    let title: String
    @Binding var hex: String
    let colors: [String]
    @Namespace private var space
    @Environment(\.self) private var environment
    @Environment(\.accent) private var accent

    private func same(_ c: String) -> Bool { hex.caseInsensitiveCompare(c) == .orderedSame }
    private var isCustom: Bool { !colors.contains(where: same) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { label; Spacer(minLength: 12); swatches }
            VStack(alignment: .leading, spacing: 10) { label; swatches }
        }
    }
    private var label: some View { Text(verbatim: title).foregroundStyle(.ink1).lineLimit(1) }
    private var ring: some View { Circle().strokeBorder(accent.color, lineWidth: 2).matchedGeometryEffect(id: "ring", in: space) }
    private var swatches: some View {
        HStack(spacing: 4) {
            ForEach(colors, id: \.self) { c in
                Button { Haptics.select(); withMotion(.glide) { hex = c } } label: {
                    Circle().fill(Color(hex: c)).overlay { Circle().strokeBorder(Color.wash(0.3, 0.2), lineWidth: 0.75) }.frame(width: 24, height: 24)
                        .frame(width: 34, height: 34).overlay { if same(c) { ring } }.contentShape(.circle)
                }
                .buttonStyle(PressStyle(scale: 0.9))
                .accessibilityLabel(c).accessibilityAddTraits(same(c) ? .isSelected : [])
            }
            ColorPicker(title, selection: Binding { Color(hex: hex) } set: { c in
                let r = c.resolve(in: environment)
                hex = RGB(r: Double(r.red) * 255, g: Double(r.green) * 255, b: Double(r.blue) * 255).hex.uppercased()
            }, supportsOpacity: false).labelsHidden().frame(width: 34, height: 34).overlay { if isCustom { ring.padding(-2) } }
        }
    }
}

/// The fonts of iOS and of the user's folders, each in its own letters.
private struct FontList: View {
    @Binding var family: String
    @State private var fonts: [API.SubtitleFont] = []
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if query.isEmpty { row("", L("common.default")) }
            ForEach(fonts.filter { query.isEmpty || $0.label.localizedCaseInsensitiveContains(query) }, id: \.family) { row($0.family, $0.label) }
        }
        .kitForm()
        .searchable(text: $query)
        .navigationTitle(L("player.subStyle.font")).navigationBarTitleDisplayMode(.inline)
        .task {
            var all = (try? await Backend.shared.subtitleFonts()) ?? []
            let known = Set(all.map { $0.family.lowercased() })
            for f in UIFont.familyNames.sorted(by: { a, b in (Self.isChinese(a) ? 0 : 1, a) < (Self.isChinese(b) ? 0 : 1, b) }) where !known.contains(f.lowercased()) {
                var s = API.SubtitleFont(); s.family = f; s.label = f; all.append(s)
            }
            fonts = all
        }
    }

    private static func isChinese(_ family: String) -> Bool {
        guard let n = UIFont.fontNames(forFamilyName: family).first else { return false }
        let f = CTFontCreateWithName(n as CFString, 12, nil)
        var c: [UniChar] = Array("永".utf16), g: [CGGlyph] = [0]
        return CTFontGetGlyphsForCharacters(f, &c, &g, 1)
    }

    private func row(_ id: String, _ label: String) -> some View {
        Button { withMotion(.quick) { family = id } } label: {
            HStack {
                Text(verbatim: label).font(id.isEmpty ? .body : .custom(id, size: 17, relativeTo: .body)).foregroundStyle(.ink1)
                Spacer()
                if family == id { Icon(.check, size: 20).foregroundStyle(.ink1).blurFade() }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(family == id ? .isSelected : [])
    }
}
