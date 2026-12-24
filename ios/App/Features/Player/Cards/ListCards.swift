import PlayerEngine
import SwiftUI

/// The other episodes, films or songs of the queue: a list, or a shelf when
/// the phone lies on its side.
struct EpisodesCard: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session

    var body: some View {
        let q = session.queue
        VStack(spacing: 0) {
            CardTitle(title: L(session.kind == .audio ? "pl.queue" : "pl.episodes"))
            CardShelf(wide: ui.isWideCard && !q.isPlain, items: Array(q.items.enumerated()).map { .init(index: $0.offset, value: $0.element) }, current: q.index) { i, on in
                Button { guard !on else { return }; Haptics.select(); ui.closeCard(); session.play(fromQueue: i) } label: {
                    if q.isPlain { PlainRow(item: i, isCurrent: on) } else { StillRow(wide: ui.isWideCard, title: i.episodeLabel.isEmpty ? i.title : i.title == i.originalTitle || i.title.isEmpty ? i.episodeLabel : i.title,
                             detail: i.episodeLabel.isEmpty || i.title == i.originalTitle ? (i.durationSec > 0 ? PlayerText.time(Double(i.durationSec)) : "") : i.episodeLabel,
                             isCurrent: on, progress: on ? 0 : i.progress) {
                        RemoteImage(i.posterUrl, icon: .film)
                    } }
                }
                .buttonStyle(CardPress()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

extension PlayQueue {
    /// Songs, and files nothing is known of: no column of empty frames.
    var isPlain: Bool { current?.isAudio == true || items.allSatisfy { $0.posterUrl.isEmpty } }
}

/// A song or a file: a cover only where it has one.
private struct PlainRow: View {
    let item: API.MediaItem
    let isCurrent: Bool
    var body: some View {
        HStack(spacing: 12) {
            if !item.posterUrl.isEmpty { RemoteImage(item.posterUrl, icon: .music).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 7, style: .continuous)) }
            Text(verbatim: item.episodeLabel.isEmpty ? item.title : item.playerTitle).font(.system(.callout, weight: isCurrent ? .semibold : .regular)).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 8)
            if isCurrent { Icon(.audioLines, size: 18).foregroundStyle(.white) }
            else if item.durationSec > 0 { Text(verbatim: PlayerText.time(Double(item.durationSec))).font(.system(.footnote)).monospacedDigit().foregroundStyle(.white.opacity(0.62)) }
        }
        .padding(.horizontal, 20).frame(minHeight: 48).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct ChaptersCard: View {
    let ui: PlayerUI
    @State private var stills: [Int: CGImage] = [:]
    @Namespace private var space

    var body: some View {
        let e = ui.engine, now = e.chapter(at: e.timeline.position)?.id
        VStack(spacing: 0) {
            if e.discTitles.count > 1 {
                Menu {
                    MenuChoice(L("player.chapters.discTitle"), Binding { e.selectedDiscTitle } set: { if let id = $0 { e.selectDiscTitle(id) } },
                               e.discTitles.map { (Optional($0.id), "\($0.name)  \(PlayerText.time($0.duration))") })
                } label: {
                    CardLinkLabel(title: L("pl.discTitle"), value: e.discTitles.first { $0.id == e.selectedDiscTitle }.map { $0.name }, mark: .chevronsUpDown)
                }
                .padding(.top, 8)
            }
            if !e.chapters.isEmpty {
                CardTitle(title: L("player.cards.chapters"))
                CardShelf(wide: ui.isWideCard, items: Array(e.chapters.enumerated()).map { .init(index: $0.offset, value: $0.element) }, current: e.chapters.firstIndex { $0.id == now } ?? 0) { c, _ in
                    let on = c.id == now
                    Button { Haptics.select(); ui.closeCard(); ui.go(to: c) } label: {
                        StillRow(wide: ui.isWideCard, title: c.title.isEmpty ? L("player.chapterN", ["n": c.id + 1]) : c.title, detail: PlayerText.time(c.start), isCurrent: on, progress: 0) {
                            ZStack {
                                Rectangle().fill(.white.opacity(0.08))
                                if let s = stills[c.id] { Color.clear.overlay { Image(decorative: s, scale: 1).resizable().scaledToFill() }.clipped().transition(.opacity) }
                            }
                        }
                    }
                    .buttonStyle(CardPress()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .task(id: e.chapters.count) {
            guard e.thumbnails.isAvailable else { return }
            // From where the film is outwards: those are seen first.
            let at = e.chapters.firstIndex { $0.id == now } ?? 0
            for c in e.chapters.enumerated().sorted(by: { abs($0.offset - at) < abs($1.offset - at) }).map(\.element) where stills[c.id] == nil {
                // A chapter often starts black.
                if let s = await e.thumbnails.still(at: min(c.start + 4, (c.start + max(c.end, c.start)) / 2)) { withMotion(.fade) { stills[c.id] = s.image } }
                if Task.isCancelled { return }
            }
        }
    }
}

/// Lays things out as a list or a shelf and opens at the current one.
private struct CardShelf<Value, Row: View>: View {
    struct Item: Identifiable { let index: Int; let value: Value; var id: Int { index } }
    let wide: Bool
    let items: [Item]
    let current: Int
    @ViewBuilder let row: (Value, Bool) -> Row

    var body: some View {
        ScrollViewReader { r in
            Group {
                if wide {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 2) { ForEach(items) { i in row(i.value, i.index == current).id(i.index) } }.padding(.horizontal, 12)
                    }
                    .scrollIndicators(.hidden).frame(height: 158)
                } else {
                    LazyVStack(spacing: 0) { ForEach(items) { i in row(i.value, i.index == current).id(i.index) } }
                }
            }
            .padding(.bottom, 12)
            .task { r.scrollTo(current, anchor: .center) }
        }
    }
}

private struct StillRow<Picture: View>: View {
    let wide: Bool
    let title: String
    let detail: String
    let isCurrent: Bool
    let progress: Double
    @ViewBuilder let picture: Picture

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let image = picture.frame(width: wide ? 160 : 108, height: wide ? 90 : 61).clipShape(shape)
            .overlay { if isCurrent { shape.strokeBorder(.white, lineWidth: 2) } }
            .overlay(alignment: .bottom) { if progress > 0 { ProgressTrack(value: progress).padding(6) } }
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.system(.footnote, weight: isCurrent ? .semibold : .medium)).foregroundStyle(.white).lineLimit(wide ? 1 : 2).multilineTextAlignment(.leading)
            if !detail.isEmpty { Text(verbatim: detail).font(.system(.caption)).monospacedDigit().foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
        }
        Group {
            if wide {
                VStack(alignment: .leading, spacing: 7) { image; words }.frame(width: 160).padding(8)
            } else {
                HStack(spacing: 12) { image; words; Spacer(minLength: 0) }.padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// How the picture fills the screen, and what is done with a second layer.
struct PictureCard: View {
    let ui: PlayerUI
    @Namespace private var space
    @State private var refused: String?

    private var hasFullLayer: Bool {
        guard let d = ui.engine.details?.video?.dolbyVision, d.profile == 7 else { return false }
        return d.enhancementLayer != .mel
    }

    var body: some View {
        let e = ui.engine
        VStack(spacing: 0) {
            CardTitle(title: L("player.cards.aspect"))
            CardChoice(options: [(PictureAspect.fit, L("pl.fit")), (.fill, L("pl.fill"))], value: e.aspect) { ui.setAspect($0) }.padding(.bottom, 14)
            if hasFullLayer {
                CardTitle(title: L("pl.fel.title"))
                VStack(spacing: 2) {
                    ForEach(FELHandling.available, id: \.self) { h in
                        CardRow(title: L("pl.fel.\(h.rawValue)"), details: h == .dualLayer ? [L("pl.fel.noPiP"), L("pl.fel.noAtmos"), L("pl.fel.power")] : [], isOn: e.felHandling == h, space: space) {
                            refused = nil
                            Task { do { try await e.setFELHandling(h) } catch is CancellationError {} catch { refused = L("common.operationFailed") } }
                        }
                    }
                }
                .padding(.horizontal, 8)
                if let refused { CardNote(text: refused, isError: true) }
                Color.clear.frame(height: 12)
            }
        }
    }
}

/// The channels of the list being watched.
struct ChannelsCard: View {
    let ui: PlayerUI
    @Environment(PlayerSession.self) private var session
    @State private var list: [API.ChannelView]?

    var body: some View {
        let now = session.request?.channelId ?? ""
        VStack(spacing: 0) {
            CardTitle(title: L("iptv.player.channels"))
            if let list {
                ScrollViewReader { r in
                    LazyVStack(spacing: 0) {
                        ForEach(list) { c in
                            Button { guard c.id != now else { return }; Haptics.select(); ui.closeCard(); session.playChannel(c.asChannel, group: "\u{0}keep") } label: { ChannelRow(channel: c, isOn: c.id == now) }
                                .buttonStyle(CardPress()).id(c.id).accessibilityAddTraits(c.id == now ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 10)
                    .task { r.scrollTo(now, anchor: .center) }
                }
            } else { Spinner(size: 24).foregroundStyle(.white).padding(24) }
        }
        .task { let l = (try? await Backend.shared.iptvContextChannels()) ?? []; withMotion(.layout) { list = l } }
    }
}

private struct ChannelRow: View {
    let channel: API.ChannelView
    let isOn: Bool
    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: "\(channel.number)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.5)).frame(width: 28, alignment: .trailing)
            RemoteImage(channel.logo, icon: .tv, mode: .fit).padding(4).frame(width: 52, height: 32).background(.white.opacity(0.08), in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: channel.name).font(.system(.footnote, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 8) {
                    Text(verbatim: channel.now?.title ?? L("iptv.noGuide")).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if let p = channel.now { ProgrammeLine(programme: p).frame(width: 44) }
                }
            }
            Icon(.audioLines, size: 18).foregroundStyle(.white).opacity(isOn ? 1 : 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 7).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension API.ChannelView {
    var asChannel: API.Channel {
        var c = API.Channel()
        c.id = id; c.sourceId = sourceId; c.number = number; c.name = name; c.logo = logo; c.group = group; c.url = url
        c.tvgId = tvgId; c.tvgName = tvgName; c.userAgent = userAgent; c.referrer = referrer
        return c
    }
}

/// How far a programme is.
struct ProgrammeLine: View {
    let programme: API.Programme
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { t in
            let ms = t.date.timeIntervalSince1970 * 1000, part = Double(programme.stop - programme.start) > 0 ? (ms - Double(programme.start)) / Double(programme.stop - programme.start) : 0
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.22)).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: g.size.width * min(1, max(0, part))) }
            }
            .frame(height: 3)
        }
        .accessibilityHidden(true)
    }
}
