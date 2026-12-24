import SwiftUI

/// Year, runtime, age rating … with gaps between them.
struct FactLine: View {
    var facts: [String] = []
    var certificate = ""
    var centered: Bool

    var body: some View {
        Lines(spacing: 13, lineSpacing: 6, centered: centered) {
            ForEach(facts.filter { !$0.isEmpty }, id: \.self) { Text(verbatim: $0) }
            if !certificate.isEmpty {
                Text(verbatim: certificate).font(.system(.caption, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 1.5)
                    .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.45), lineWidth: 1) }
            }
        }
        .frame(minHeight: 20)
        .font(.system(.subheadline, weight: .medium)).monospacedDigit()
        .foregroundStyle(.white.opacity(0.82))
    }
}

/// Tagline and story.
struct Story: View {
    let tagline: String
    let text: String
    let layout: DetailLayout
    var body: some View {
        if !tagline.isEmpty || !text.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !tagline.isEmpty { Text(verbatim: tagline).font(.system(.headline)).foregroundStyle(.ink1) }
                if !text.isEmpty { ExpandableText(text, lines: 4).font(.system(.callout)).lineSpacing(4).foregroundStyle(.white.opacity(0.78)) }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, layout.margin)
        }
    }
}

/// Names one can press: genres, tags.
struct ChipFlow: View {
    struct Item: Identifiable { var id: String { name }; let name: String; let action: (() -> Void)? }
    let items: [Item]
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items) { i in
                let label = Text(verbatim: i.name).font(.system(.footnote, weight: .medium)).foregroundStyle(.ink1).padding(.horizontal, 13).frame(minHeight: 32).background(.control, in: .capsule)
                if let action = i.action { Button(action: action) { label }.buttonStyle(PressStyle()) } else { label }
            }
        }
    }
}

struct PersonTile: Identifiable, Hashable {
    var id: String
    var name: String, role: String, image: String
    var route: Route?
}

/// The faces of the cast and crew.
struct PeopleShelf: View {
    let people: [PersonTile]
    let layout: DetailLayout
    @Environment(Router.self) private var router
    var body: some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(L("detail.castAndCrew")).padding(.horizontal, layout.margin)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) { ForEach(people) { p in PersonFace(person: p) } }
                }
                .contentMargins(.horizontal, layout.margin, for: .scrollContent)
                .scrollIndicators(.hidden).scrollClipDisabled()
            }
        }
    }
}

struct PersonFace: View {
    let person: PersonTile
    var side: CGFloat = 86
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let face = VStack(spacing: 8) {
            ZStack {
                Circle().fill(.control)
                if person.image.isEmpty { Text(verbatim: String(person.name.prefix(1))).font(.system(size: side * 0.36, weight: .semibold)).foregroundStyle(.ink3) }
                else { RemoteImage(person.image, icon: .user, alignment: .top) }
            }
            .frame(width: side, height: side).clipShape(.circle)
            .zoomSource(person.route == nil ? nil : "person/" + person.id)
            VStack(spacing: 1) {
                Text(verbatim: person.name).font(.cardTitle).foregroundStyle(.ink1)
                Text(verbatim: person.role.isEmpty ? " " : person.role).font(.cardDetail).foregroundStyle(.ink3)
            }
            .lineLimit(type.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.center)
        }
        .frame(width: type.isAccessibilitySize ? side * 1.7 : side + 14)
        .contentShape(.rect)
        if let route = person.route { Button { router.push(route) } label: { face }.buttonStyle(PressStyle()).accessibilityElement(children: .combine) }
        else { face.accessibilityElement(children: .combine) }
    }
}

/// Label and value lines; values may lead somewhere.
struct FactRows: View {
    struct Row: Identifiable { var id: String { label }; let label: String; var values: [(String, (() -> Void)?)] }
    let rows: [Row]
    let layout: DetailLayout
    @Environment(\.dynamicTypeSize) private var type

    /// Two short ones share a line; a long one has its own.
    private var lines: [[Row]] {
        guard !type.isAccessibilitySize else { return rows.map { [$0] } }
        func isShort(_ r: Row) -> Bool { r.values.reduce(0) { n, v in n + 2 + v.0.unicodeScalars.reduce(0) { $0 + ($1.isASCII ? 1 : 2) } } <= (layout.isWide ? 40 : 22) }
        var out: [[Row]] = [], short = rows.filter(isShort)
        while !short.isEmpty { out.append(Array(short.prefix(2))); short.removeFirst(min(2, short.count)) }
        return out + rows.filter { !isShort($0) }.map { [$0] }
    }

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(lines, id: \.first?.id) { l in
                    HStack(alignment: .top, spacing: 20) { ForEach(l) { one($0) }; if l.count == 1, lines.first?.count == 2, l[0].values.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) } }
                }
            }
            .padding(.horizontal, layout.margin)
        }
    }

    private func one(_ r: Row) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: r.label).font(.footnote).foregroundStyle(.ink3)
            Lines(spacing: 14, lineSpacing: 2) {
                ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in
                    if let go = v.1 { Button(action: go) { Text(verbatim: v.0).foregroundStyle(.ink1).contentShape(.rect) }.buttonStyle(PressStyle()) } else { Text(verbatim: v.0).foregroundStyle(.ink1) }
                }
            }
            .font(.system(.subheadline, weight: .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// What the file is made of, in four lines of one panel, however many tracks
/// it has; a press shows every one of them with all that is known.
struct MediaInfoSection: View {
    struct Card: Identifiable { var id: String, title: String, tag = "", rows: [(String, String)] }
    /// One line: what counts most, the rest smaller below, how many there are.
    struct Line: Identifiable { var id: String, icon: IconName, label: String, main: String, more: [String] = [], count = 0 }
    let name: String
    var cards: [Card]
    var lines: [Line] = []
    let layout: DetailLayout
    var target: MediaInfoTarget?
    @Environment(Router.self) private var router: Router?

    init(source: API.MSSource, layout: DetailLayout, target: MediaInfoTarget? = nil) {
        self.layout = layout; self.target = target
        name = source.path.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? source.name
        func all(_ type: String) -> [(offset: Int, element: API.MSStream)] { Array(source.streams.filter { $0.type == type }.enumerated()) }
        cards = [Card(id: "file", title: L("detail.fileInfo"), rows: [(L("detail.container"), MediaNames.container(source.container)), (L("detail.size"), source.size > 0 ? Bytes.text(source.size) : ""), (L("ms.streamBitrate"), source.bitrate > 0 ? MediaNames.rate(source.bitrate) : "")])]
        cards += all("Video").map { Card(id: "video\($0.offset)", title: L("ms.streamVideo"), rows: Self.picture($0.element)) }
        cards += all("Audio").map { Card(id: "audio\($0.offset)", title: MediaNames.track($0.element), tag: $0.element.isDefault ? L("media.flagDefault") : "", rows: Self.sound($0.element)) }
        let subs = all("Subtitle").map(\.element), sounds = all("Audio").map(\.element)
        if !subs.isEmpty { cards.append(Card(id: "subtitles", title: L("ms.subtitlesCount", ["count": subs.count]), rows: subs.map { (MediaNames.track($0), MediaNames.trackDetail($0)) })) }
        if let v = all("Video").first?.element {
            lines.append(.init(id: "video", icon: .film, label: L("ms.streamVideo"), main: [v.width > 0 ? "\(v.width) × \(v.height)" : "", Self.short(MediaNames.range(v))].filter { !$0.isEmpty }.joined(separator: "  "),
                               more: [Self.short(MediaNames.video(v.codec, profile: "")), v.bitDepth > 0 ? "\(v.bitDepth) bit" : "", v.frameRate > 0 ? String(format: "%g fps", v.frameRate) : "", v.bitRate > 0 ? MediaNames.rate(v.bitRate) : ""]))
        }
        lines += Self.sounds(sounds.map { (MediaNames.track($0), Self.short(MediaNames.audio($0)), Self.short(MediaNames.channels($0.channels, layout: $0.channelLayout)), $0.isDefault) })
        lines += Self.words(subs.map { PlayerText.language($0.language) ?? MediaNames.track($0) })
        lines.append(Self.file(MediaNames.container(source.container), source.size, 0, source.bitrate))
    }

    /// "HEVC (H.265)" is HEVC where there is little room.
    static func short(_ s: String) -> String { String(s.prefix { $0 != "(" && $0 != "（" }).trimmingCharacters(in: .whitespaces) }

    static func sounds(_ all: [(name: String, codec: String, channels: String, isDefault: Bool)]) -> [Line] {
        guard let first = all.first(where: \.isDefault) ?? all.first else { return [] }
        var seen: Set = [first.name], others: [String] = []
        for t in all where seen.insert(t.name).inserted { others.append(t.name) }
        return [.init(id: "audio", icon: .audioLines, label: L("detail.audio"), main: [first.codec, first.channels].filter { !$0.isEmpty }.joined(separator: "  "), more: [first.name] + some(others, 2), count: all.count)]
    }

    /// Subtitles by their languages, each once.
    static func words(_ all: [String]) -> [Line] {
        guard !all.isEmpty else { return [] }
        var seen = Set<String>()
        let names = all.filter { seen.insert($0).inserted }
        return [.init(id: "subtitles", icon: .subtitles, label: L("detail.subtitles"), main: names.prefix(2).joined(separator: "  "), more: some(Array(names.dropFirst(2)), 4), count: all.count)]
    }

    static func file(_ container: String, _ size: Int, _ length: Double, _ rate: Int) -> Line {
        .init(id: "file", icon: .fileVideo, label: L("detail.fileInfo"), main: [size > 0 ? Bytes.text(size) : "", rate > 0 ? MediaNames.rate(rate) : ""].filter { !$0.isEmpty }.joined(separator: "  "),
              more: [container, length > 0 ? PlayerText.time(length) : ""])
    }

    private static func some(_ l: [String], _ n: Int) -> [String] { l.count > n + 1 ? l.prefix(n) + ["+\(l.count - n)"] : l }

    var body: some View {
        let action: (() -> Void)? = target == nil ? nil : { open() }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(L("detail.mediaInfo"), action: action)
                if !name.isEmpty { Text(verbatim: name).font(.footnote).foregroundStyle(.ink3).lineLimit(2).textSelection(.enabled) }
            }
            Button { open() } label: {
                panel.background(.white.opacity(0.06), in: .rect(cornerRadius: 18, style: .continuous)).contentShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(PressStyle(scale: 0.985))
            .accessibilityIdentifier("detail.mediainfo")
        }
        .padding(.horizontal, layout.margin)
    }

    @ViewBuilder private var panel: some View {
        let shown = lines.filter { l in !l.main.isEmpty || l.more.contains { !$0.isEmpty } }
        let half = (shown.count + 1) / 2
        if layout.isWide {
            HStack(alignment: .top, spacing: 0) {
                column(Array(shown.prefix(half)))
                Rectangle().fill(.white.opacity(0.08)).frame(width: 0.5).padding(.vertical, 14)
                column(Array(shown.dropFirst(half)))
            }
            .fixedSize(horizontal: false, vertical: true)
        } else { column(shown) }
    }

    private func open() { if let target { router?.sheet = .mediaInfo(target) } }

    private func column(_ l: [Line]) -> some View {
        VStack(spacing: 0) {
            ForEach(l) { x in
                if x.id != l.first?.id { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 52) }
                row(x).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func row(_ x: Line) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Icon(x.icon, size: 22).foregroundStyle(.ink2).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: x.main.isEmpty ? x.label : x.main).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.ink1).lineLimit(2)
                let more = x.more.filter { !$0.isEmpty }
                if !more.isEmpty { Lines(spacing: 12, lineSpacing: 2) { ForEach(Array(more.enumerated()), id: \.offset) { Text(verbatim: $0.element).lineLimit(1) } }.font(.footnote).foregroundStyle(.ink3) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if x.count > 1 { Text(verbatim: String(x.count)).font(.system(.subheadline, weight: .medium)).foregroundStyle(.ink3) }
        }
        .monospacedDigit()
        .padding(.horizontal, 14).padding(.vertical, 13)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([x.label, x.main].joined(separator: " ") + " " + x.more.joined(separator: " "))
    }

    private static func picture(_ s: API.MSStream) -> [(String, String)] {
        [(L("ms.streamCodec"), MediaNames.video(s.codec, profile: s.profile)),
         (L("ms.streamRes"), s.width > 0 ? "\(s.width) × \(s.height)" : ""),
         (L("ms.streamRange"), MediaNames.range(s)),
         (L("ms.streamAspect"), Feature.ratio(s.width, s.height)?.label ?? "16:9"),
         (L("ms.streamBitDepth"), s.bitDepth > 0 ? "\(s.bitDepth) bit" : ""),
         (L("ms.streamGamut"), s.colorPrimaries.isEmpty ? "" : MediaNames.gamut(s.colorPrimaries)),
         (L("ms.streamFps"), s.frameRate > 0 ? String(format: "%g fps", s.frameRate) : ""),
         (L("ms.streamBitrate"), s.bitRate > 0 ? MediaNames.rate(s.bitRate) : "")]
    }

    private static func sound(_ s: API.MSStream) -> [(String, String)] {
        [(L("ms.streamCodec"), MediaNames.audio(s)), (L("ms.streamChannels"), MediaNames.channels(s.channels, layout: s.channelLayout)),
         (L("ms.streamSampleRate"), s.sampleRate > 0 ? String(format: "%g kHz", Double(s.sampleRate) / 1000) : ""),
         (L("ms.streamBitrate"), s.bitRate > 0 ? MediaNames.rate(s.bitRate) : "")]
    }
}

/// The seasons, the chosen one on a bed that glides.
struct SeasonBar: View {
    struct Season: Identifiable, Hashable { var id: String; var name: String; var left: Int }
    let seasons: [Season]
    @Binding var selection: String
    let layout: DetailLayout
    @Namespace private var space
    @Environment(\.accent) private var accent

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(seasons) { s in
                        let on = s.id == selection
                        Button {
                            guard !on else { return }
                            Haptics.select()
                            withMotion(.glide) { selection = s.id; reader.scrollTo(s.id, anchor: .center) }
                        } label: {
                            HStack(spacing: 7) {
                                Text(verbatim: s.name)
                                if s.left > 0 { Text(verbatim: "\(s.left)").font(.system(.caption, weight: .semibold)).monospacedDigit().opacity(0.6) }
                            }
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(on ? accent.onColor : .ink2)
                            .padding(.horizontal, 15).frame(minHeight: 36)
                            .background { if on { Capsule().fill(accent.color).matchedGeometryEffect(id: "bed", in: space) } }
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("season.\(s.id)")
                        .id(s.id)
                    }
                }
                .padding(3).background(.control, in: .capsule)
            }
            .contentMargins(.horizontal, layout.margin, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onAppear { reader.scrollTo(selection, anchor: .center) }
        }
    }
}

/// An episode: still, number and title, runtime, story, how far it was seen.
/// A press on the still plays, on the words opens its page.
struct EpisodeRow<M: View>: View {
    let number: Int
    let title: String
    let image: String
    var detail: [String] = []
    var overview = ""
    var progress = 0.0
    var watched = false
    var isNext = false
    let play: () -> Void
    let open: () -> Void
    @ViewBuilder let menu: () -> M
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accent) private var accent

    var body: some View {
        let stacked = type.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            Button(action: play) {
                Artwork(image: image, shape: .thumb, icon: .tv, progress: progress, watched: watched, radius: 10)
                    .frame(width: stacked ? nil : 148)
                    .overlay { PlayMark() }
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(L("detail.playAria", ["title": title]))
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: number > 0 ? "\(number). \(title)" : title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.ink1).lineLimit(2)
                    if !detail.isEmpty {
                        HStack(spacing: 10) { ForEach(detail.filter { !$0.isEmpty }, id: \.self) { Text(verbatim: $0) } }.font(.caption).monospacedDigit().foregroundStyle(.ink3).lineLimit(1)
                    }
                    if !overview.isEmpty { Text(verbatim: overview).font(.footnote).foregroundStyle(.ink2).lineLimit(stacked ? 4 : 2).lineSpacing(1.5) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: stacked ? nil : 83, alignment: .topLeading)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle(scale: 0.99))
        }
        .contextMenu { menu() }
        .accessibilityElement(children: .contain)
    }
}

/// 播放 and the round buttons in one line; with large letters 播放 has its own.
struct ActionRow<P: View, C: View>: View {
    /// 播放 takes what the others leave.
    let fills: Bool
    @ViewBuilder let play: P
    @ViewBuilder let discs: C
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        Group {
            if type.isAccessibilitySize { VStack(spacing: 14) { play; HStack(spacing: 14) { discs } } } else { HStack(spacing: 10) { play; discs } }
        }
        .frame(maxWidth: fills ? 460 : nil)
        .padding(.top, 8)
    }
}

/// Favourite or not: the heart is an outline until it is one.
struct HeartButton: View {
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        RoundButton(.heart, L(isOn ? "detail.unfavorite" : "detail.favorite"), isOn: isOn, action: action)
            .environment(\.iconStyle, isOn ? .solid : .line)
            .accessibilityIdentifier("detail.favorite")
    }
}

struct DetailMenu<M: View>: View {
    @ViewBuilder let menu: () -> M
    var body: some View {
        Menu { menu() } label: {
            Icon(.moreHorizontal, size: 22).foregroundStyle(.ink1).dynamicTypeSize(...DynamicTypeSize.large).frame(width: 42, height: 42).background(.control, in: .circle).contentShape(.circle)
        }
        .buttonStyle(PressStyle(scale: 0.9))
        .accessibilityLabel(L("common.more"))
        .accessibilityIdentifier("detail.more")
    }
}
