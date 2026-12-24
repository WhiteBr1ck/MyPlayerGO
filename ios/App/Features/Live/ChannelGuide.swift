import SwiftUI

/// A channel's programmes, from the one on now to tomorrow.
struct ChannelGuideSheet: View {
    let channel: API.ChannelView
    let page: LivePage
    @Environment(\.dismiss) private var dismiss
    @State private var opened: Set<Int> = []

    private struct Day: Identifiable { let id: Int; let title: String; var programmes: [API.Programme] }

    private func days(_ all: [API.Programme]) -> [Day] {
        var out: [Day] = []
        for p in all {
            // What is on now belongs to today, also when it began before midnight.
            let d = Date(ms: max(p.start, page.store.now.ms)), title = LiveTime.day(d)
            if out.last?.title == title { out[out.count - 1].programmes.append(p) } else { out.append(Day(id: out.count, title: title, programmes: [p])) }
        }
        return out
    }

    var body: some View {
        let store = page.store, guide = store.guide(of: channel.id)
        SheetPage(L("live.guide")) {
            List {
                Section { header.listRowBackground(Color.clear).listRowInsets(.init(top: 4, leading: 4, bottom: 4, trailing: 4)) }
                if let all = guide.programmes {
                    let left = all.filter { $0.stop > store.now.ms }
                    if left.isEmpty { Text(L("iptv.noGuide")).foregroundStyle(.ink3).frame(maxWidth: .infinity).listRowBackground(Color.clear) }
                    ForEach(days(left)) { d in
                        Section(d.title) { ForEach(d.programmes, id: \.start) { row($0) } }
                    }
                }
            }
            .kitForm()
        }
        .presentationDetents([.medium, .large])
        .task { await guide.load() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ChannelTile(channel: channel, isPlaying: page.session.channelId == channel.id).frame(width: 92, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: channel.name).font(.section).foregroundStyle(.ink1).lineLimit(2)
                Text(verbatim: "\(channel.number)  " + LiveIndex.split(channel.group).map(LiveIndex.groupName).joined(separator: ", ")).font(.footnote).monospacedDigit().foregroundStyle(.ink3).lineLimit(1)
            }
            Spacer(minLength: 4)
            RoundButton(.heart, L(page.store.isFavorite(channel.id) ? "iptv.menu.unfavorite" : "iptv.menu.favorite"), isOn: page.store.isFavorite(channel.id)) { page.store.toggleFavorite(channel) }
            RoundButton(.play, L("live.watch"), look: .filled) { dismiss(); page.play(channel) }.accessibilityIdentifier("guide.play")
        }
    }

    private func row(_ p: API.Programme) -> some View {
        let on = p.isOn(at: page.store.now), open = opened.contains(p.start)
        return Button {
            guard !p.desc.isEmpty else { return }
            withMotion(.layout) { if open { opened.remove(p.start) } else { opened.insert(p.start) } }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(verbatim: LiveTime.clock(p.start)).font(.system(.callout, weight: on ? .semibold : .regular)).monospacedDigit().foregroundStyle(on ? .ink1 : .ink3)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: p.title).font(.system(.body, weight: on ? .semibold : .regular)).foregroundStyle(.ink1)
                    if on {
                        HStack(spacing: 10) {
                            Text(L("live.onNow"))
                            Spacer(minLength: 0)
                            Text(L("iptv.minutesLeft", ["min": p.minutesLeft(at: page.store.now)])).monospacedDigit()
                        }
                        .font(.footnote).foregroundStyle(.ink2)
                        NowTrack(part: p.part(at: page.store.now)).padding(.vertical, 2)
                    }
                    if !p.desc.isEmpty { Text(verbatim: p.desc).font(.footnote).foregroundStyle(.ink3).lineLimit(open ? nil : 1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(on ? "programme.now" : "programme")
    }
}

/// One programme: when it is and what it is about.
struct ProgrammeSheet: View {
    let channel: API.ChannelView
    let programme: API.Programme
    let page: LivePage
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 260

    var body: some View {
        let p = programme, on = p.isOn(at: page.store.now)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    LogoTile(address: channel.logo).frame(width: 62, height: 38)
                    Text(verbatim: channel.name).font(.label).foregroundStyle(.ink2).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: p.title).font(.pageTitle).foregroundStyle(.ink1)
                    HStack(spacing: 12) {
                        Text(verbatim: LiveTime.day(Date(ms: p.start)) + " " + p.times)
                        Text(L("live.minutes", ["min": (p.stop - p.start) / 60000]))
                    }
                    .font(.subheadline).monospacedDigit().foregroundStyle(.ink2)
                }
                if on { NowTrack(part: p.part(at: page.store.now)) }
                if !p.desc.isEmpty { Text(verbatim: p.desc).font(.callout).foregroundStyle(.ink2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                PrimaryButton(L("live.watch"), icon: .play, wide: true) { dismiss(); page.play(channel) }.padding(.top, 6)
            }
            .padding(Space.xl)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }
}
