import PlayerEngine
import SwiftUI

struct PlaybackSettings: View {
    @Environment(AppModel.self) private var model
    private static let delays = ["1", "2", "3", "5", "never"]

    var body: some View {
        @Bindable var model = model
        @Bindable var own = Preferences.shared
        SettingsForm(.playback) {
            Section(L("prefs.group.controls")) {
                SettingsPicker(L("prefs.controlStyle"), icon: .sliders, selection: $own.controlStyle, [(.flat, L("prefs.controlStyle.flat")), (.glass, L("prefs.controlStyle.glass"))]).setting("prefs.controlStyle")
                SettingsLink(L("prefs.gestures"), icon: .handTap, value: own.gestures ? "" : L("common.off")) { GestureSettings() }.setting("prefs.gestures").accessibilityIdentifier("prefs.gestures")
                SettingsPicker(L("prefs.hideControls"), icon: .eyeOff, selection: Binding { let v = model.settings.fullscreenHideChrome; return Self.delays.contains(v) ? v : "3" } set: { model.settings.fullscreenHideChrome = $0 },
                               Self.delays.map { ($0, Int($0).map { L("settings.playback.seekSeconds", ["n": $0]) } ?? L("settings.playback.hideChromeNever")) }).setting("prefs.hideControls")
            }
            Section(L("settings.playback.groupSeek")) {
                SeekRow(title: L("settings.playback.seekBackLabel"), direction: .back, seconds: $model.settings.seekBackSec).setting("settings.playback.seekBackLabel")
                SeekRow(title: L("settings.playback.seekForwardLabel"), direction: .forward, seconds: $model.settings.seekForwardSec).setting("settings.playback.seekForwardLabel")
            }
            Section(L("settings.sections.playback")) {
                SettingsPicker(L("settings.playback.endActionLabel"), icon: .stop, selection: $model.settings.endAction,
                               [("pause", L("settings.playback.endPause")), ("loop", L("settings.playback.endLoop")), ("close", L("common.close"))]).setting("settings.playback.endActionLabel")
                SettingsToggle(L("settings.playback.autoNextLabel"), icon: .skipForward, isOn: $model.settings.autoNext).setting("settings.playback.autoNextLabel")
                SettingsPicker(L("settings.playback.musicEndLabel"), icon: .music, selection: Binding { model.settings.musicEnd == "stop" ? "stop" : "next" } set: { model.settings.musicEnd = $0 },
                               [("next", L("settings.playback.musicEndNext")), ("stop", L("settings.playback.musicEndStop"))]).setting("settings.playback.musicEndLabel")
                SettingsToggle(L("settings.playback.lyricsLabel"), icon: .quote, isOn: Binding { !model.settings.lyricsOff } set: { model.settings.lyricsOff = !$0 }).setting("settings.playback.lyricsLabel")
                SettingsToggle(L("settings.playback.lyricsOnlineLabel"), icon: .globe, isOn: Binding { !model.settings.lyricsOnlineOff } set: { model.settings.lyricsOnlineOff = !$0 }).setting("settings.playback.lyricsOnlineLabel")
                SettingsToggle(L("settings.playback.rememberProgressLabel"), icon: .history, isOn: $model.settings.rememberProgress).setting("settings.playback.rememberProgressLabel")
                SettingsPicker(L("prefs.minimizing"), icon: .minimize, selection: $own.minimizing, Preferences.Minimizing.allCases.map { ($0, L("prefs.minimizing.\($0.rawValue)")) }).setting("prefs.minimizing")
                SettingsToggle(L("ticket.settingLabel"), icon: .ticket, isOn: Binding { !model.settings.ticketPromptOff } set: { model.settings.ticketPromptOff = !$0 }).setting("ticket.settingLabel")
                SettingsToggle(L("prefs.background"), icon: .headphones, isOn: $own.playsInBackground).setting("prefs.background")
                SettingsToggle(L("prefs.pip"), icon: .pictureInPicture, isOn: $own.startsPiPOnLeaving).setting("prefs.pip")
            }
            Section(L("skip.settings.group")) {
                SettingsToggle(L("skip.settings.autoIntro"), icon: .fastForward, isOn: $model.settings.skipAutoIntro).setting("skip.settings.autoIntro")
                SettingsToggle(L("skip.settings.autoOutro"), icon: .fastForward, isOn: $model.settings.skipAutoOutro).setting("skip.settings.autoOutro")
                SettingsToggle(L("skip.settings.next"), icon: .skipForward, isOn: $model.settings.skipNext).setting("skip.settings.next")
            }
            Section(L("settings.playback.groupLang")) {
                SettingsLink(L("settings.playback.prefAudioLabel"), icon: .audioLines, value: TrackLanguages.summary(model.settings.audioLangs)) {
                    LanguageOrder(title: L("settings.playback.prefAudioLabel"), languages: $model.settings.audioLangs, allowsOriginal: true)
                }
                .setting("settings.playback.prefAudioLabel")
                SettingsLink(L("settings.playback.prefSubLabel"), icon: .subtitles, value: TrackLanguages.summary(model.settings.subLangs)) {
                    LanguageOrder(title: L("settings.playback.prefSubLabel"), languages: $model.settings.subLangs, allowsOriginal: false)
                }
                .setting("settings.playback.prefSubLabel")
            }
            Section("Dolby Vision Profile 7") {
                SettingsPicker(L("prefs.fel"), icon: .layers, selection: $own.felHandling, FELHandling.available.map { ($0, L("prefs.fel.\($0.rawValue)")) }).setting("prefs.fel")
            }
        }
    }
}

/// 1 to 60 seconds or a keyframe (-1), on a wheel that opens in place.
struct SeekRow: View {
    let title: String
    let direction: SeekIcon.Direction
    @Binding var seconds: Int
    @State private var isOpen = false

    var body: some View {
        VStack(spacing: 0) {
            Button { withMotion(.layout) { isOpen.toggle() } } label: {
                HStack(spacing: 14) {
                    Group {
                        if seconds > 0 { SeekIcon(direction, seconds, size: 28) } else { Icon(direction == .back ? .stepBack : .stepForward, style: .line, size: 24) }
                    }
                    .foregroundStyle(.ink1).frame(width: 26, height: 26)
                    Text(verbatim: title).foregroundStyle(.ink1)
                    Spacer()
                    Text(verbatim: name(seconds)).foregroundStyle(isOpen ? .ink1 : .ink2).contentTransition(.numericText(value: Double(seconds)))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isOpen {
                Picker(title, selection: $seconds.animation(Motion.quick.animation)) {
                    Text(verbatim: L("settings.playback.seekKeyframe")).tag(-1)
                    ForEach(1...60, id: \.self) { Text(verbatim: name($0)).tag($0) }
                }
                .pickerStyle(.wheel).frame(height: 150).clipped().transition(.opacity)
            }
        }
    }
    private func name(_ n: Int) -> String { n > 0 ? L("settings.playback.seekSeconds", ["n": n]) : L("settings.playback.seekKeyframe") }
}

enum TrackLanguages {
    static let all = ["orig", "zh-Hans", "zh-Hant", "yue", "en", "ja", "ko", "fr", "de", "es", "it", "ru", "th", "pt"]
    static func name(_ id: String) -> String { all.contains(id) ? L("media.langs.\(id)") : id }
    static func summary(_ ids: [String]) -> String { ids.isEmpty ? L("settings.playback.followFileDefault") : ids.map(name).joined(separator: L("common.listSep")) }
}

/// Preferred languages in their order: drag, remove, add.
struct LanguageOrder: View {
    let title: String
    @Binding var languages: [String]
    let allowsOriginal: Bool

    private var rest: [String] { TrackLanguages.all.filter { !languages.contains($0) && (allowsOriginal || $0 != "orig") } }

    var body: some View {
        List {
            Section {
                if languages.isEmpty { Text(verbatim: L("settings.playback.followFileDefault")).foregroundStyle(.ink3) }
                ForEach(languages, id: \.self) { l in
                    HStack { Text(verbatim: TrackLanguages.name(l)).foregroundStyle(.ink1); Spacer() }
                }
                .onMove { languages.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { languages.remove(atOffsets: $0) }
            }
            Section(L("settings.playback.addLang")) {
                ForEach(rest, id: \.self) { l in
                    Button { withMotion(.layout) { languages.append(l) } } label: {
                        HStack { Text(verbatim: TrackLanguages.name(l)).foregroundStyle(.ink1); Spacer(); Icon(.plus, size: 20).foregroundStyle(.ink3) }.contentShape(.rect)
                    }
                }
            }
        }
        .kitForm()
        .environment(\.editMode, .constant(.active))
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
