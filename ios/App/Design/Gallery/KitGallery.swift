#if DEBUG
import SwiftUI

/// Everything of the kit in all its states. Launch with `-gallery`
/// (`-gallery buttons` opens at a part).
struct KitGallery: View {
    enum Part: String, CaseIterable, Identifiable { case cards, wall, buttons, badges, states, text, rows, icons, colors; var id: String { rawValue } }
    @State private var path: [Part]
    @State private var accent = "graphite"
    @State private var scheme: ColorScheme?
    @Namespace private var zoom

    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains("-gallery") }

    init() {
        let a = ProcessInfo.processInfo.arguments
        let part = a.firstIndex(of: "-gallery").flatMap { $0 + 1 < a.count ? Part(rawValue: a[$0 + 1]) : nil }
        _path = State(initialValue: part.map { [$0] } ?? [])
        if let i = a.firstIndex(of: "-accent"), i + 1 < a.count { _accent = State(initialValue: a[i + 1]) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List(Part.allCases) { NavigationLink($0.rawValue.capitalized, value: $0) }
                .kitForm()
                .navigationTitle("Kit")
                .navigationDestination(for: Part.self) { p in
                    page(p).background(.canvas).navigationTitle(p.rawValue.capitalized).navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            Menu {
                                MenuChoice("Accent", $accent, Accent.presets.map { ($0.id, L($0.nameKey)) })
                                MenuChoice("Theme", $scheme, [(nil, "System"), (.light, "Light"), (.dark, "Dark")])
                            } label: { Label("Look", icon: .palette) }
                        }
                }
        }
        .environment(\.accent, Accent(accent))
        .environment(\.zoomSpace, zoom)
        .tint(Accent(accent).ink)
        .preferredColorScheme(scheme)
    }

    @ViewBuilder private func page(_ p: Part) -> some View {
        switch p {
        case .cards: CardsPage()
        case .wall: WallPage()
        case .buttons: ButtonsPage()
        case .badges: BadgesPage()
        case .states: StatesPage()
        case .text: TextPage()
        case .rows: RowsPage()
        case .icons: IconsPage()
        case .colors: ColorsPage()
        }
    }
}

private struct Sample: Identifiable, Hashable {
    let id: Int
    static let titles = ["流浪地球 2", "Dune: Part Two", "千与千寻", "Blade Runner 2049", "花样年华", "The Grand Budapest Hotel", "寄生虫", "Oppenheimer", "卧虎藏龙", "Interstellar", "重庆森林", "Mad Max: Fury Road"]
    var title: String { Self.titles[id % 12] }
    var year: String { "\(1994 + id % 31)" }
    static func some(_ n: Int, from: Int = 0) -> [Sample] { (from..<from + n).map(Sample.init) }
}

private struct CardsPage: View {
    @State private var open: Sample?
    @State private var watched = false
    @State private var progress = 0.35
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                Shelf("继续观看", .thumb, items: Sample.some(8)) { s in
                    ThumbCard(s.title, subtitle: "第 \(s.id + 1) 集", image: s.id == 3 ? nil : SampleArt.still(s.id), progress: 0.2 + Double(s.id) * 0.09) {}
                }
                Shelf("电影", items: Sample.some(12), more: {}) { s in
                    PosterCard(s.title, subtitle: s.year, image: s.id == 4 ? nil : SampleArt.poster(s.id), progress: s.id == 0 ? progress : 0, watched: s.id == 1 || (s.id == 0 && watched),
                               count: s.id == 2 ? 12 : 0, badges: s.id == 1 ? [Feature(.resolution, "4K"), .hdr10] : [], zoom: "films/\(s.id)") {
                        if s.id == 0 { watched.toggle(); progress = watched ? 0 : 0.35 } else { open = s }
                    } menu: {
                        Button {} label: { Label("播放", icon: .play) }
                        Button {} label: { Label("标记为已看", icon: .circleCheck) }
                        Button {} label: { Label("收藏", icon: .heart) }
                        Button(role: .destructive) {} label: { Label("移除", icon: .trash) }
                    }
                }
                Shelf("专辑", .square, items: Sample.some(8, from: 3)) { s in SquareCard(s.title, subtitle: s.year, image: s.id == 5 ? nil : SampleArt.poster(s.id)) {} }
            }
            .padding(.vertical, 16)
        }
        .navigationDestination(item: $open) { s in
            ScrollView {
                RemoteImage(SampleArt.poster(s.id)).aspectRatio(2 / 3, contentMode: .fit)
                Text(s.title).font(.display)
            }
            .ignoresSafeArea(edges: .top).background(.canvas).zoomDestination("films/\(s.id)")
        }
    }
}

private struct WallPage: View {
    private let items = Sample.some(5000)
    var body: some View {
        ScrollView {
            PosterGrid(items: items, image: { SampleArt.poster($0.id) }) { s in
                PosterCard("\(s.id) \(s.title)", subtitle: s.year, image: SampleArt.poster(s.id), watched: s.id % 7 == 3) {}
            }
            .padding(.vertical, 16)
        }
    }
}

private struct Block<C: View>: View {
    let title: String
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.footnote.weight(.semibold)).foregroundStyle(.ink3)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ButtonsPage: View {
    @State private var playing = false
    @State private var loved = true
    @State private var tab = 0
    @State private var view = 1
    @State private var seconds = 10
    @State private var sheet = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Block(title: "RoundButton") {
                    HStack(spacing: 14) {
                        RoundButton(playing ? .pause : .play, "Play", size: .large, look: .filled) { playing.toggle() }
                        RoundButton(.heart, "Favourite", isOn: loved) { loved.toggle() }
                        RoundButton(.download, "Download", isBusy: playing) {}
                        RoundButton(.trash, "Remove") {}.disabled(true)
                        RoundButton(.x, "Close", size: .small) {}
                    }
                    HStack(spacing: 14) {
                        RoundButton(playing ? .pause : .play, "Play", size: .large, look: .onPicture) { playing.toggle() }
                        RoundButton(.subtitles, "Subtitles", look: .onPicture) {}
                        RoundButton(.airplay, "AirPlay", look: .onPicture, isOn: loved) { loved.toggle() }
                        RoundButton(.x, "Close", size: .small, look: .onPicture) {}
                    }
                    .environment(\.iconStyle, .line)
                    .padding(14).background { RemoteImage(SampleArt.still(2)) }.clipShape(.rect(cornerRadius: Radius.card))
                }
                Block(title: "PrimaryButton  SoftButton") {
                    FlowLayout(spacing: 10) {
                        PrimaryButton("播放", icon: playing ? .pause : .play) { playing.toggle() }
                        SoftButton("预告片", icon: .clapperboard) {}
                        SoftButton("从头播放") {}
                        PrimaryButton("停用") {}.disabled(true)
                    }
                    PrimaryButton("继续观看", icon: .play, wide: true) {}
                }
                Block(title: "AsyncButton") {
                    AsyncButton("连接", icon: .link) { try await Task.sleep(for: .seconds(1.2)) }
                    AsyncButton("登录", look: .soft, wide: true) {
                        try await Task.sleep(for: .seconds(0.8)); throw Backend.Failure(message: "密码不对")
                    }
                }
                Block(title: "Segmented") {
                    Segmented($tab, [(0, "剧集"), (1, "相关"), (2, "详情")])
                    Segmented($view, icons: [(0, "网格", .grid), (1, "列表", .list)], wide: true)
                }
                Block(title: "SeekIcon") {
                    HStack(spacing: 22) {
                        SeekIcon(.back, seconds, size: 40); SeekIcon(.forward, seconds, size: 40); SeekIcon(.forward, 60)
                        SoftButton("+5") { seconds = seconds >= 60 ? 1 : seconds + 5 }
                    }
                }
                Block(title: "Toast  Sheet") {
                    HStack { SoftButton("已复制") { Toast.show("已复制", icon: .check) }; SoftButton("出错") { Toast.error("连不上服务器") }; SoftButton("Sheet") { sheet = true } }
                }
            }
            .padding(20)
        }
        .fittedSheet(isPresented: $sheet) {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: "选择版本").font(.section)
                ForEach(0..<3) { Text(verbatim: "版本 \($0)").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                PrimaryButton("播放", wide: true) { sheet = false }
            }
            .padding(24)
        }
    }
}

private struct BadgesPage: View {
    private let all: [Feature] = [.init(.resolution, "8K"), .init(.resolution, "4K"), .init(.resolution, "1080P"), .init(.resolution, "720P"), .dolbyVision, .hdr10plus, .hdr10, .hlg, .atmos, .truehd, .digitalPlus, .digital,
                                  .dtsx, .dtshd, .dts, .imax, .init(.ratio, "2.39:1"), .init(.ratio, "4:3"), .init(.channels, "7.1"), .init(.channels, "5.1")]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Block(title: "regular") { BadgeRow(all).foregroundStyle(.ink1) }
                Block(title: "small") { BadgeRow(all, size: .small).foregroundStyle(.ink2) }
                Block(title: "on a picture") {
                    BadgeRow(all).foregroundStyle(.white).padding(16).background { RemoteImage(SampleArt.still(7)) }.clipShape(.rect(cornerRadius: Radius.card))
                }
                Block(title: "large") {
                    HStack(spacing: 14) { Badge(.init(.resolution, "4K")); Badge(.dolbyVision); Badge(.atmos) }.scaleEffect(2.2, anchor: .topLeading).frame(height: 60, alignment: .topLeading)
                    HStack(spacing: 14) { Badge(.dtsx); Badge(.dtshd); Badge(.imax) }.scaleEffect(2.2, anchor: .topLeading).frame(height: 60, alignment: .topLeading)
                }
            }
            .padding(20)
        }
    }
}

private struct StatesPage: View {
    @State private var state: Loadable<Int> = .loading
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    SoftButton("200 ms") { load(0.2) }; SoftButton("2 s") { load(2) }; SoftButton("Error") { state = .failed("服务器没有回应") }
                }
                .padding(.horizontal, 20)
                LoadingContent(state, retry: { load(1) }) { n in
                    Shelf("电影", items: Sample.some(8, from: n)) { s in PosterCard(s.title, subtitle: s.year, image: SampleArt.poster(s.id)) {} }
                } skeleton: { ShelfSkeleton() }
                .frame(minHeight: 260)
                ShelfSkeleton(shape: .thumb)
                EmptyState(.server, "还没有服务器", action: "添加") {}.frame(height: 260)
            }
            .padding(.vertical, 20)
        }
    }
    private func load(_ s: Double) { state = .loading; Task { try? await Task.sleep(for: .seconds(s)); state = .loaded(2) } }
}

private struct TextPage: View {
    private let long = "在不久的将来，太阳急速老化膨胀，地球面临被吞没的灭顶之灾。为拯救地球，人类在地球表面建造上万座行星发动机，以逃离太阳系寻找新的家园。然而宇宙之路危机四伏，为了拯救地球，流浪地球时代的年轻人再次挺身而出，展开争分夺秒的生死之战。一场跨越两千五百年的宇宙迁徙由此开始，每个人都必须做出自己的选择。"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Block(title: "ExpandableText") { ExpandableText(long, lines: 3).font(.callout).foregroundStyle(.ink2) }
                Block(title: "ExpandableText, short") { ExpandableText("一句话。", lines: 3).font(.callout).foregroundStyle(.ink2) }
                Block(title: "Type") {
                    Text(verbatim: "display 大标题").font(.display); Text(verbatim: "pageTitle 页标题").font(.pageTitle); Text(verbatim: "section 栏目").font(.section)
                    Text(verbatim: "label 名称").font(.label); Text(verbatim: "body 正文").font(.body); Text(verbatim: "cardTitle 卡片").font(.cardTitle); Text(verbatim: "cardDetail 卡片第二行").font(.cardDetail).foregroundStyle(.ink3)
                }
            }
            .padding(20)
        }
    }
}

private struct RowsPage: View {
    @State private var on = true
    @State private var pick = 1
    @State private var size = 48
    @State private var key = "abcdef"
    var body: some View {
        Form {
            Section {
                SettingsToggle("后台播放", icon: .headphones, isOn: $on)
                SettingsPicker("播放结束", icon: .circleDot, selection: $pick, [(1, "暂停"), (2, "循环"), (3, "关闭")])
                SettingsLink("字幕", icon: .subtitles, value: "简体中文") { Text(verbatim: "…") }
                SettingsValue("版本", icon: .info, "0.1.0")
            }
            Section { SettingsSlider("字号", value: $size, in: 20...90) { "\($0)" }; SettingsSecret("密钥", text: $key) }
            Section {
                SettingsAction("清除缓存", icon: .trash, role: .destructive, value: "1.2 GB") { try await Task.sleep(for: .seconds(1)) }
                SettingsAction("检查更新", icon: .rotateCw) { try await Task.sleep(for: .seconds(1)); throw Backend.Failure(message: "连不上 GitHub") }
            }
        }
        .kitForm()
    }
}

private struct IconsPage: View {
    @State private var line = false
    @State private var find = ""
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 16) {
                ForEach(IconName.allCases.filter { find.isEmpty || $0.rawValue.contains(find.lowercased()) }, id: \.self) { n in
                    VStack(spacing: 6) {
                        Icon(n, size: 30).foregroundStyle(.ink1)
                        Text(verbatim: n.rawValue).font(.system(size: 9)).foregroundStyle(.ink3).lineLimit(1)
                    }
                }
            }
            .padding(16)
        }
        .searchable(text: $find)
        .environment(\.iconStyle, line ? .line : .duotone)
        .onAppear { line = ProcessInfo.processInfo.arguments.contains("-line") }
        .toolbar { Button(line ? "Duotone" : "Line") { line.toggle() } }
    }
}

private struct ColorsPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array([("canvas", Color.canvas), ("raised", .raised), ("sunken", .sunken), ("control", .control), ("hairline", .hairline), ("ink1", .ink1), ("ink2", .ink2), ("ink3", .ink3), ("ink4", .ink4), ("ok", .ok), ("warn", .warn), ("bad", .bad)].enumerated()), id: \.offset) { _, c in
                    HStack { RoundedRectangle(cornerRadius: 8).fill(c.1).stroke(.hairlineStrong, lineWidth: 0.5).frame(width: 60, height: 34); Text(verbatim: c.0) }
                }
                ForEach(Accent.presets) { p in
                    let a = Accent(p.id)
                    HStack(spacing: 8) {
                        ForEach(Array([a.color, a.ink, a.soft, a.control].enumerated()), id: \.offset) { _, c in RoundedRectangle(cornerRadius: 8).fill(c).frame(width: 44, height: 30) }
                        Text(verbatim: "Aa").foregroundStyle(a.onColor).padding(6).background(a.color, in: .capsule); Text(verbatim: p.id)
                    }
                }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
