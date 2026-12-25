import SwiftUI

struct AppearanceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        @Bindable var own = Preferences.shared
        SettingsForm(.appearance) {
            Section(L("settings.appearance.groupTheme")) {
                ThemePicker().padding(.vertical, 8).setting("settings.appearance.modeLabel")
            }
            Section(L("settings.appearance.groupAccent")) { AccentPalette(selection: $model.settings.accent).padding(.vertical, 8).setting("settings.appearance.groupAccent") }
            Section(L("settings.general.homeStyleLabel")) { HomeStylePicker().listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)).setting("settings.general.homeStyleLabel") }
            Section {
                SettingsPicker(L("settings.general.languageLabel"), icon: .languages, selection: Binding { Language.Code(setting: model.settings.language).rawValue } set: { model.settings.language = $0 }, Language.Code.allCases.map { ($0.rawValue, $0.name) }).setting("settings.general.languageLabel")
                SettingsToggle(L("prefs.formats"), icon: .hd, isOn: $own.showsFormats).setting("prefs.formats")
                if UIDevice.current.userInterfaceIdiom != .pad { SettingsToggle(L("prefs.tabBar"), icon: .panelBottom, isOn: $own.tabBarMinimizes).setting("prefs.tabBar") }
            }
        }
    }
}

/// 浅色, 深色, 跟随系统; the frame glides.
struct ThemePicker: View {
    @Environment(AppModel.self) private var model
    @Namespace private var space

    var body: some View {
        HStack(spacing: 12) {
            theme("system", L("settings.appearance.system"))
            theme("light", L("settings.appearance.light"))
            theme("dark", L("settings.appearance.dark"))
        }
    }

    private func theme(_ id: String, _ name: String) -> some View {
        let on = model.settings.theme == id
        return Button {
            Haptics.select()
            withMotion(.glide) { model.settings.theme = id }
        } label: {
            VStack(spacing: 10) {
                ThemeSketch(kind: id)
                    .padding(4)
                    .overlay {
                        if on { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(model.accent.color, lineWidth: 2.5).matchedGeometryEffect(id: "frame", in: space) }
                    }
                Text(verbatim: name).font(.system(.footnote, weight: on ? .semibold : .regular)).foregroundStyle(on ? .ink1 : .ink2).lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("theme.\(id)")
    }
}

/// The app in small, light, dark or half and half.
private struct ThemeSketch: View {
    let kind: String
    var body: some View {
        ZStack {
            if kind != "dark" { page(.light) }
            if kind == "dark" { page(.dark) }
            if kind == "system" { page(.dark).mask { HStack(spacing: 0) { Color.clear; Color.black } } }
        }
        .aspectRatio(0.78, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.hairlineStrong, lineWidth: 0.5) }
    }

    private func page(_ s: ColorScheme) -> some View {
        GeometryReader { g in
            let w = g.size.width, u = w / 20
            VStack(alignment: .leading, spacing: u * 1.3) {
                Capsule().fill(.ink1).frame(width: w * 0.34, height: u * 1.3)
                RoundedRectangle(cornerRadius: u).fill(.controlPressed).frame(height: w * 0.36)
                HStack(spacing: u) { ForEach(0..<3) { _ in RoundedRectangle(cornerRadius: u * 0.8).fill(.controlPressed).aspectRatio(2 / 3, contentMode: .fit) } }
                Spacer(minLength: 0)
            }
            .padding(u * 1.8)
            .frame(width: w, height: g.size.height, alignment: .top)
            .background(.canvas)
        }
        .environment(\.colorScheme, s)
    }
}

/// The presets and a colour of one's own; the ring glides.
struct AccentPalette: View {
    @Binding var selection: String
    @Namespace private var space
    @Environment(\.self) private var environment

    private var isCustom: Bool { !Accent.presets.contains { $0.id == selection } }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 36), spacing: 0), count: 7), spacing: 8) {
            ForEach(Accent.presets) { p in
                let on = selection == p.id || (selection.isEmpty && p.id == "graphite")
                Button { pick(p.id) } label: {
                    swatch(Accent(p.id).color, on: on).overlay { if on { Icon(.check, size: 18).fontWeight(.bold).foregroundStyle(Accent(p.id).onColor).blurFade() } }
                }
                .buttonStyle(PressStyle(scale: 0.9))
                .accessibilityLabel(L(p.nameKey)).accessibilityAddTraits(on ? .isSelected : [])
            }
            ColorPicker(L("accent.customColor"), selection: Binding { isCustom ? Accent(selection).color : Color(hex: "#5b5bd6") } set: { c in
                let r = c.resolve(in: environment)
                selection = RGB(r: Double(r.red) * 255, g: Double(r.green) * 255, b: Double(r.blue) * 255).hex
            }, supportsOpacity: false)
            .labelsHidden()
            .frame(width: 44, height: 44)
            .overlay { if isCustom { ring } }
        }
        .animation(Motion.glide.animation, value: selection)
    }

    private var ring: some View { Circle().strokeBorder(Accent(selection).color, lineWidth: 2.5).matchedGeometryEffect(id: "ring", in: space).frame(width: 44, height: 44) }

    private func swatch(_ c: Color, on: Bool) -> some View {
        Circle().fill(c).frame(width: 32, height: 32).frame(width: 44, height: 44).overlay { if on { ring } }.contentShape(.circle)
    }

    private func pick(_ id: String) { Haptics.select(); withMotion(.glide) { selection = id } }
}
