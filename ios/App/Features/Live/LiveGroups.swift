import SwiftUI

/// The lists of the page side by side; the bed glides to the chosen one.
struct GroupBar: View {
    let page: LivePage
    @Environment(\.accent) private var accent
    @Environment(\.horizontalSizeClass) private var width
    @Namespace private var space

    private struct Item: Identifiable { let id: String; let title: String; var icon: IconName?; var of: String? }

    private var items: [Item] {
        let s = page.store, all = s.sources.flatMap { s.index.groups[$0.id] ?? [] }
        // Two playlists may have a group of the same name.
        let names = Dictionary(grouping: all, by: \.name).mapValues(\.count)
        return [Item(id: "", title: L("iptv.allChannels")), Item(id: "fav:", title: L("iptv.favorites"), icon: .heart), Item(id: "recent:", title: L("iptv.recent"), icon: .history)]
            + all.map { g in Item(id: g.key, title: g.title, of: names[g.name]! > 1 ? s.sources.first { $0.id == g.source }?.name : nil) }
    }

    var body: some View {
        let store = page.store, items = items
        ScrollViewReader { reader in
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(items) { i in
                            let on = i.id == store.list
                            Button {
                                guard !on else { return }
                                Haptics.select()
                                withMotion(.glide) { store.list = i.id }
                            } label: {
                                HStack(spacing: 6) {
                                    if let icon = i.icon { Icon(icon, style: .solid, size: 17) }
                                    Text(verbatim: i.title)
                                    if let of = i.of { Text(verbatim: of).fontWeight(.regular).opacity(0.6) }
                                }
                                .font(.system(.subheadline, weight: .medium)).lineLimit(1)
                                .foregroundStyle(on ? accent.onColor : .ink1)
                                .padding(.horizontal, 14).frame(minHeight: 34)
                                .background {
                                    ZStack {
                                        // Solid: rows pass under it.
                                        Capsule().fill(.canvas).overlay { Capsule().fill(.control) }
                                        if on { Capsule().fill(accent.color).matchedGeometryEffect(id: "bed", in: space) }
                                    }
                                }
                                .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("group.\(i.title)")
                            .id(i.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .contentMargins(.leading, Space.margin(width), for: .scrollContent)
                .contentMargins(.trailing, items.count > 8 ? 8 : Space.margin(width), for: .scrollContent)
                if items.count > 8 {
                    RoundButton(.layoutGrid, L("live.groups"), size: .small) { page.sheet = .groups }
                        .background(.canvas, in: .circle)
                        .padding(.leading, 6).padding(.trailing, Space.margin(width)).accessibilityIdentifier("live.groups")
                }
            }
            .padding(.vertical, 8)
            .onChange(of: store.list, initial: true) { old, now in
                if old == now { reader.scrollTo(now, anchor: .center) } else { withMotion(.glide) { reader.scrollTo(now, anchor: .center) } }
            }
        }
    }
}

/// Every group with how many channels it has, by playlist.
struct GroupSheet: View {
    let page: LivePage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var query = ""

    var body: some View {
        let store = page.store, q = LiveIndex.fold(query.trimmingCharacters(in: .whitespaces))
        SheetPage(L("live.groups")) {
            List {
                if q.isEmpty {
                    Section {
                        row("", .tv, store.index.channels.count)
                        row("fav:", .heart, store.favorites.count)
                        row("recent:", .history, store.recent.count)
                    }
                }
                ForEach(store.sources) { s in
                    let groups = (store.index.groups[s.id] ?? []).filter { q.isEmpty || LiveIndex.fold($0.title).contains(q) }
                    if !groups.isEmpty { Section(s.name) { ForEach(groups) { row($0.key, nil, $0.count) } } }
                }
            }
            .kitForm()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("common.search"))
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ key: String, _ icon: IconName?, _ count: Int) -> some View {
        let on = page.store.list == key
        return Button {
            Haptics.select()
            dismiss()
            withMotion(.glide) { page.store.list = key }
        } label: {
            HStack(spacing: 12) {
                RowLabel(page.store.title(of: key), icon: icon)
                Spacer(minLength: 8)
                Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(.ink3)
                if on { Icon(.check, style: .line, size: 18).foregroundStyle(accent.ink) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
