import SwiftUI

/// All channels of the list against the time, for an iPad and a phone held
/// sideways. The channels stay at the left and the hours on top.
struct GuideGrid: View {
    let page: LivePage
    /// A phone held sideways.
    let isSmall: Bool
    @State private var start = GuideGrid.origin()
    @State private var window = 0
    @State private var room = CGSize(width: 800, height: 600)
    @Environment(\.accent) private var accent

    static let hours = 25
    static let step: CGFloat = 400
    static func origin() -> Date {
        let t = Date.now.timeIntervalSince1970 - 600
        return Date(timeIntervalSince1970: (t / 1800).rounded(.down) * 1800)
    }

    struct Measures: Equatable {
        var head, row, minute: CGFloat
        var width: CGFloat { head + CGFloat(GuideGrid.hours * 60) * minute }
        func x(_ ms: Int, from start: Date) -> CGFloat { CGFloat(ms - start.ms) / 60000 * minute }
    }

    var body: some View {
        let m = isSmall ? Measures(head: 118, row: 54, minute: 4.6) : Measures(head: 218, row: 70, minute: 5.6)
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                Section {
                    ForEach(page.store.shown) { c in
                        GuideRow(channel: c, page: page, start: start, measures: m, window: window, wide: Int(room.width / Self.step) + 2, isSmall: isSmall)
                    }
                } header: { hours(m) }
            }
            .frame(width: m.width, alignment: .topLeading)
            .frame(minHeight: room.height, alignment: .top)
        }
        .defaultScrollAnchor(.topLeading)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Int.self) { Int(max(0, $0.contentOffset.x) / Self.step) } action: { _, w in window = w }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
        .id(page.store.list)
        .transition(.opacity)
        .onChange(of: page.store.now) { _, now in
            // The hours move on while the page stays open.
            if now.timeIntervalSince(start) > 5400 { withMotion(.fade) { start = Self.origin() } }
        }
        .accessibilityIdentifier("guide.grid")
    }

    private func hours(_ m: Measures) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.canvas)
            ForEach(0..<Self.hours * 2, id: \.self) { i in
                let t = start.addingTimeInterval(Double(i) * 1800)
                let isMidnight = i > 0 && Calendar.current.component(.hour, from: t) == 0 && Calendar.current.component(.minute, from: t) == 0
                // The mark of the present takes the place of an hour it would lie on.
                let past = m.x(page.store.now.ms, from: t)
                HStack(spacing: 6) {
                    Text(verbatim: LiveTime.clock(t.ms)).monospacedDigit()
                    if isMidnight { Text(verbatim: LiveTime.day(t)) }
                }
                .opacity(past > -24 && past < (isMidnight ? 150 : 72) ? 0 : 1)
                .font(.system(.footnote, weight: .medium)).foregroundStyle(.ink3).fixedSize()
                .offset(x: m.head + CGFloat(i) * 30 * m.minute + 4, y: 8)
            }
            // The time it is, where it is.
            Text(verbatim: LiveTime.clock(page.store.now.ms)).font(.system(.caption, weight: .semibold)).monospacedDigit().foregroundStyle(accent.onColor)
                .frame(width: 48, height: 22).background(accent.color, in: .capsule)
                .offset(x: m.head + m.x(page.store.now.ms, from: start) - 24, y: 6)
            Text(verbatim: LiveTime.day(page.store.now)).font(.system(.footnote, weight: .semibold)).foregroundStyle(.ink1)
                .padding(.leading, isSmall ? 12 : 20).frame(width: m.head, height: 34, alignment: .leading).coversLeft().sticksLeft()
        }
        .frame(width: m.width, height: 34)
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 0.5) }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

private extension View {
    /// Hides what scrolls by, also beside the camera of a phone held sideways.
    func coversLeft() -> some View { background { Rectangle().fill(.canvas).padding(.leading, -80) } }
    /// Stays at the left edge while the rest scrolls.
    func sticksLeft() -> some View { visualEffect { c, p in c.offset(x: max(0, -p.frame(in: .scrollView).minX)) } }
}

private struct GuideRow: View {
    let channel: API.ChannelView
    let page: LivePage
    let start: Date
    let measures: GuideGrid.Measures
    /// Which part is on the screen: only that is drawn.
    let window: Int
    let wide: Int
    let isSmall: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        let m = measures, guide = page.store.guide(of: channel.id), now = page.store.now
        let from = CGFloat(window - 1) * GuideGrid.step, to = CGFloat(window + wide) * GuideGrid.step
        ZStack(alignment: .topLeading) {
            if let all = guide.programmes {
                let shown = all.filter { p in p.stop > start.ms && m.x(p.stop, from: start) > from && m.x(p.start, from: start) < min(to, m.width - m.head) }
                ForEach(shown, id: \.start) { p in
                    let x = max(0, m.x(p.start, from: start)), end = min(m.width - m.head, m.x(p.stop, from: start))
                    ProgrammeBlock(programme: p, now: now, gone: m.x(now.ms, from: start) - x, width: end - x, height: m.row - 6, head: m.head, isSmall: isSmall) {
                        if p.isOn(at: now) { page.play(channel) } else { page.sheet = .programme(channel, p) }
                    } details: { page.sheet = .programme(channel, p) }
                    .offset(x: m.head + x, y: 3)
                }
                if all.isEmpty {
                    Text(L("iptv.noGuide")).font(.footnote).foregroundStyle(.ink4).frame(height: m.row).padding(.leading, m.head + 14).sticksLeft()
                }
            }
            head.sticksLeft()
        }
        .frame(width: m.width, height: m.row, alignment: .topLeading)
        .overlay(alignment: .bottom) { Rectangle().fill(.hairline).frame(height: 0.5) }
        .task { await guide.load() }
    }

    private var head: some View {
        let playing = page.session.channelId == channel.id
        return Button { page.play(channel) } label: {
            HStack(spacing: 12) {
                ChannelTile(channel: channel, isPlaying: playing, mark: 18).frame(width: isSmall ? 62 : 72, height: isSmall ? 38 : 44)
                if isSmall { Text(verbatim: "\(channel.number)").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.ink3) } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: channel.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(playing ? accent.ink : .ink1).lineLimit(2)
                        Text(verbatim: "\(channel.number)").font(.caption).monospacedDigit().foregroundStyle(.ink3)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, isSmall ? 12 : 20).padding(.trailing, 8)
            .frame(width: measures.head, height: measures.row)
            .coversLeft()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { ChannelMenu(channel: channel, page: page) }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityLabel("\(channel.number) \(channel.name)")
        .accessibilityIdentifier("grid.\(channel.name)")
    }
}

private struct ProgrammeBlock: View {
    let programme: API.Programme
    let now: Date
    /// How much of it is over, as a width.
    let gone: CGFloat
    let width, height, head: CGFloat
    let isSmall: Bool
    let action: () -> Void
    let details: () -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        let on = programme.isOn(at: now), head = head, width = width
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: programme.title).font(.system(isSmall ? .footnote : .subheadline, weight: on ? .semibold : .medium)).foregroundStyle(.ink1)
                if width > 70 { Text(verbatim: programme.times).font(.caption2).monospacedDigit().foregroundStyle(.ink3) }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            // The words of a long programme stay in sight.
            .visualEffect { c, p in
                let x = p.frame(in: .scrollView).minX
                return c.offset(x: max(0, min(width - min(width, max(p.size.width, 90)), head - x)))
            }
            .frame(width: max(0, width - 4), height: height, alignment: .leading)
            .background {
                Rectangle().fill(on ? AnyShapeStyle(accent.soft) : AnyShapeStyle(.raised)).overlay(alignment: .leading) {
                    if on { Rectangle().fill(accent.soft).frame(width: max(0, gone)).overlay(alignment: .trailing) { Rectangle().fill(accent.color.opacity(0.35)).frame(width: 1) } }
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.hairline, lineWidth: 0.5) }
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .padding(.horizontal, 2)
        .contextMenu { Button(action: details) { Label(L("sources.details"), icon: .info) } }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The guide on a phone held upright: channel by channel, what is on and what
/// follows side by side.
struct GuideList: View {
    let page: LivePage
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(page.store.shown) { c in GuideStrip(channel: c, page: page) }
            }
            .padding(.vertical, Space.m)
        }
        .id(page.store.list)
        .transition(.opacity)
        .refreshable { await page.store.refresh() }
    }
}

private struct GuideStrip: View {
    let channel: API.ChannelView
    let page: LivePage
    @Environment(\.accent) private var accent
    @ScaledMetric(relativeTo: .footnote) private var card: CGFloat = 78

    var body: some View {
        let guide = page.store.guide(of: channel.id), now = page.store.now, playing = page.session.channelId == channel.id
        VStack(alignment: .leading, spacing: 10) {
            Button { page.play(channel) } label: {
                HStack(spacing: 10) {
                    ChannelTile(channel: channel, isPlaying: playing, mark: 16).frame(width: 54, height: 33)
                    Text(verbatim: "\(channel.number)").font(.system(.caption, weight: .semibold)).monospacedDigit().foregroundStyle(.ink3)
                    Text(verbatim: channel.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(playing ? accent.ink : .ink1).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle(scale: 0.985))
            .padding(.horizontal, 16)
            .contextMenu { ChannelMenu(channel: channel, page: page) }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    if let all = guide.programmes?.filter({ $0.stop > now.ms }), !all.isEmpty {
                        ForEach(all, id: \.start) { p in programme(p, now) }
                    } else if guide.programmes != nil {
                        Text(L("iptv.noGuide")).font(.footnote).foregroundStyle(.ink3)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.hidden)
            .frame(height: guide.programmes?.isEmpty == true ? 20 : card)
        }
        .task { await guide.load() }
    }

    private func programme(_ p: API.Programme, _ now: Date) -> some View {
        let on = p.isOn(at: now)
        return Button { page.sheet = .programme(channel, p) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: LiveTime.clock(p.start)).monospacedDigit()
                    if !Calendar.current.isDate(Date(ms: p.start), inSameDayAs: now), p.start > now.ms { Text(verbatim: LiveTime.day(Date(ms: p.start))) }
                }
                .font(.system(.caption, weight: .medium)).foregroundStyle(on ? .ink1 : .ink3)
                Text(verbatim: p.title).font(.system(.footnote, weight: on ? .semibold : .medium)).foregroundStyle(.ink1).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                if on { NowTrack(part: p.part(at: now)) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(width: on ? 184 : 142, height: card, alignment: .topLeading)
            .background(on ? AnyShapeStyle(accent.soft) : AnyShapeStyle(.raised), in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.hairline, lineWidth: 0.5) }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
