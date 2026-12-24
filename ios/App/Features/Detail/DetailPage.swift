import SwiftUI

/// The frame of every detail page: artwork from edge to edge that lags
/// behind the page and melts into a colour taken from it, the title over it,
/// the rest below. Always dark: the page is its picture.
struct DetailPage<Head: View, Content: View>: View {
    let title: String
    /// The wide picture; without one the poster stands in.
    let backdrop: String
    let poster: String
    var logo = ""
    /// Whether `logo` is the last word.
    var isLogoSettled = true
    /// A picture is still looked for: the page is laid out as if it were there,
    /// and nothing moves under the finger when it comes.
    var awaitsArt = false
    var icon: IconName = .film
    /// The shape of `poster`, for a page without a wide picture.
    var cover = CardShape.poster
    /// The line above the title: a season, a show.
    var above: String?
    /// Another one: the page goes back to its top.
    var subject = ""
    var refresh: (() async -> Void)?
    @ViewBuilder let head: (DetailLayout) -> Head
    @ViewBuilder let content: (DetailLayout) -> Content

    @State private var size = CGSize.zero
    /// The safe area at each side: the artwork goes under it.
    @State private var sides = EdgeInsets()
    /// Where the words end while an iPhone Duo is held like a book.
    @State private var fold: CGFloat?
    @State private var tone: UIColor?
    @State private var place = ScrollPosition(edge: .top)
    @State private var isPast = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var widthClass

    private var picture: String { backdrop.isEmpty ? poster : backdrop }

    var body: some View {
        let waits = picture.isEmpty && awaitsArt
        let layout = DetailLayout(size: size == .zero ? CGSize(width: 402, height: 874) : size, isPoster: backdrop.isEmpty && !waits, cover: cover, hasPicture: !picture.isEmpty || waits, type: type, margin: Space.margin(widthClass))
        let base = Color(uiColor: Tone.page(tone))
        ScrollView {
            ZStack(alignment: .top) {
                DetailArt(image: picture, poster: poster, icon: icon, isPoster: backdrop.isEmpty, cover: cover, layout: layout, base: base).padding(.leading, -sides.leading).padding(.trailing, -sides.trailing)
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: max(0, layout.art - layout.overlap)).allowsHitTesting(false)
                    header(layout)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY < 150 } action: { past in withMotion(.quick) { isPast = past } }
                    // Lazy: rows of cards in a plain column keep a height measured too early.
                    LazyVStack(alignment: .leading, spacing: 32) { content(layout) }
                        .padding(.top, 26).padding(.bottom, 48)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($place)
        .onChange(of: subject) { withAnimation(Motion.isReduced ? .easeOut(duration: 0.18) : .smooth(duration: 0.5)) { place.scrollTo(edge: .top) } }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .edgeAfter(layout.art, isDark: true)
        .modifier(Refreshable(action: refresh))
        .background { base.ignoresSafeArea() }
        .onGeometryChange(for: CGSize.self) { $0.pageSize } action: { size = $0 }
        .onGeometryChange(for: EdgeInsets.self) { EdgeInsets(top: 0, leading: $0.safeAreaInsets.leading, bottom: 0, trailing: $0.safeAreaInsets.trailing) } action: { sides = $0 }
        .onGeometryChange(for: CGFloat?.self) { $0.bookFold } action: { x in withMotion(.layout) { fold = x } }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
        .titleAfterArt(title, isPast, color: .white)
        .task(id: picture) {
            guard !picture.isEmpty else { if tone != nil { withMotion(.fade) { tone = nil } }; return }
            // The poster's colour when the wide picture keeps one waiting.
            let late = Task {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled, tone == nil, !poster.isEmpty, let c = await ImageStore.shared.tone(poster), !Task.isCancelled { withMotion(.fade) { tone = c } }
            }
            let c = await ImageStore.shared.tone(picture)
            guard let c else { return }
            late.cancel()
            if tone == nil { tone = c } else { withMotion(.fade) { tone = c } }
        }
    }

    @ViewBuilder private func header(_ l: DetailLayout) -> some View {
        let words = VStack(alignment: l.centered ? .center : .leading, spacing: 12) {
            if let above, !above.isEmpty { Text(verbatim: above).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white.opacity(0.75)) }
            TitleLogo(title: title, logo: logo, height: l.isLow ? 84 : l.isWide ? 130 : 100, width: l.isWide ? 440 : min(300, l.width - 80), leading: !l.centered, isSettled: isLogoSettled)
                // As high as any lettering: what is below doesn't move when it comes.
                .frame(minHeight: l.isLow ? 84 : l.isWide ? 130 : 100, alignment: l.centered ? .bottom : .bottomLeading)
            head(l)
        }
        if l.isWide {
            HStack(alignment: .bottom, spacing: 32) {
                // Its place is kept without one: nothing moves when it is found.
                if l.showsPoster {
                    RemoteImage(poster, icon: icon).frame(width: l.posterWidth, height: l.posterWidth / cover.aspect)
                        .clipShape(.rect(cornerRadius: Radius.card))
                        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.white.opacity(0.12), lineWidth: 0.5) }
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                }
                words.frame(maxWidth: fold.map { max(220, $0 - l.margin - (l.showsPoster ? l.posterWidth + 32 : 0)) } ?? 640, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, l.margin)
        } else {
            words.frame(maxWidth: .infinity, alignment: l.centered ? .center : .leading).padding(.horizontal, l.margin)
        }
    }
}

/// What changes when another episode comes into the page: the old words go to
/// one side, the new ones come from the other. The picture stays.
struct Exchange<Content: View>: View {
    let id: String
    /// 1: the next, -1: one before.
    let way: Int
    var alignment = Alignment.top
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: alignment) {
            VStack(alignment: alignment.horizontal, spacing: spacing) { content }
                .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment.horizontal, vertical: .top))
                .id(id)
                .transition(Motion.isReduced ? .opacity : .asymmetric(insertion: .modifier(active: Slide(x: 46 * CGFloat(way), shown: false), identity: Slide(x: 0, shown: true)),
                                                                      removal: .modifier(active: Slide(x: -46 * CGFloat(way), shown: false), identity: Slide(x: 0, shown: true))))
        }
    }
}

private struct Slide: ViewModifier {
    let x: CGFloat, shown: Bool
    func body(content: Content) -> some View { content.offset(x: x).opacity(shown ? 1 : 0).blur(radius: shown ? 0 : 6) }
}

/// How a detail page is laid out at its size.
struct DetailLayout: Equatable {
    var width: CGFloat, isWide: Bool, margin: CGFloat
    /// A phone on its side.
    var isLow: Bool
    /// Everything begins at the leading edge; only an album stands in the middle
    /// of a phone, under its cover.
    var centered: Bool
    /// The artwork's height, and how much of it the title covers.
    var art: CGFloat, overlap: CGFloat
    var posterWidth: CGFloat, showsPoster: Bool
    /// How wide a cover stands in the artwork's place on a phone.
    var coverWidth: CGFloat = 0
    /// For what isn't on a page.
    static let none = DetailLayout(size: .zero, isPoster: false, cover: .poster, hasPicture: false, type: .large, margin: 0)

    init(size: CGSize, isPoster: Bool, cover: CardShape, hasPicture: Bool, type: DynamicTypeSize, margin: CGFloat) {
        width = size.width
        isWide = size.width > 660
        centered = size.width <= 660 && cover == .square
        // The shelves' own, so that everything starts at one line.
        self.margin = margin
        let low = size.height < 500
        isLow = low && size.height > 0
        posterWidth = low ? 130 : size.width > 1000 ? 220 : 180
        showsPoster = isWide && !low && !type.isAccessibilitySize
        if !hasPicture { art = isWide ? size.height * 0.4 : size.width * 0.72 }
        else if isWide { art = low ? size.height * 0.96 : size.height * 0.66 }
        else if isPoster {
            // A cover is shown whole: its own lettering isn't written over.
            coverWidth = min(size.width * (cover == .square ? 0.62 : 0.5), 300)
            art = Self.coverTop + coverWidth / cover.aspect + 22
        } else { art = min(size.width * 1.2, size.height * 0.64) }
        overlap = isWide ? (low ? (hasPicture ? 284 : 84) : posterWidth / (isPoster ? cover.aspect : 2 / 3) * 0.86) : !hasPicture ? 84 : isPoster ? 0 : 132
    }
    static let coverTop: CGFloat = 104
}

private struct DetailArt: View {
    let image: String
    let poster: String
    let icon: IconName
    let isPoster: Bool
    let cover: CardShape
    let layout: DetailLayout
    let base: Color
    /// The wide picture didn't come in time: the cover stands in for it.
    @State private var isLate = false

    var body: some View {
        Color.clear
            .frame(height: layout.art)
            .overlay(alignment: .top) {
                if image.isEmpty {
                    if !layout.showsPoster { Icon(icon, size: 76).foregroundStyle(.white.opacity(0.22)).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 40) }
                } else if isPoster {
                    // Its colours fill the page, itself it stands whole.
                    Backdrop(image, pixels: 480).blur(radius: 60, opaque: true).opacity(0.75)
                } else {
                    Backdrop(image, poster: poster)
                }
            }
            .clipped()
            .task(id: image) {
                isLate = false
                guard !isPoster, !image.isEmpty else { return }
                let clock = Task {
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { withMotion(.fade) { isLate = true } }
                }
                if await ImageStore.shared.load(image, pixels: 240) != nil { clock.cancel(); if isLate { withMotion(.fade) { isLate = false } } }
            }
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.26), location: 0), .init(color: .clear, location: 0.2)], startPoint: .top, endPoint: .bottom)
            }
            .overlay {
                // An even melt: eased, so that no edge shows.
                LinearGradient(stops: [.init(color: base.opacity(0), location: 0.36), .init(color: base.opacity(0.14), location: 0.5), .init(color: base.opacity(0.5), location: 0.68),
                                       .init(color: base.opacity(0.86), location: 0.86), .init(color: base, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: layout.centered ? .top : .topLeading) {
                if isPoster, !image.isEmpty, !layout.isWide {
                    RemoteImage(image, icon: icon).frame(width: layout.coverWidth, height: layout.coverWidth / cover.aspect)
                        .clipShape(.rect(cornerRadius: 14, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                        .padding(.top, DetailLayout.coverTop).padding(.leading, layout.centered ? 0 : layout.margin)
                } else if isLate, !layout.isWide {
                    // Between the bar and the title, whose place stays.
                    let high = min(300, layout.art - layout.overlap - DetailLayout.coverTop - 16)
                    ZStack {
                        if poster.isEmpty { Icon(icon, size: 76).foregroundStyle(.white.opacity(0.22)) } else {
                            RemoteImage(poster, icon: icon).frame(width: high * 2 / 3, height: high).clipShape(.rect(cornerRadius: 14, style: .continuous)).shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                        }
                    }
                    .frame(height: high).padding(.top, DetailLayout.coverTop).padding(.leading, layout.centered ? 0 : layout.margin).transition(.opacity)
                }
            }
            .visualEffect { c, g in
                let y = g.frame(in: .scrollView(axis: .vertical)).minY
                return c.scaleEffect(y > 0 ? 1 + y / max(1, g.size.height) : 1, anchor: .bottom).offset(y: y < 0 ? -y * 0.4 : 0)
            }
            .accessibilityHidden(true)
    }
}

enum Tone {
    /// The page's colour: the picture's, dark enough for white text.
    static func page(_ c: UIColor?) -> UIColor {
        guard let c else { return UIColor(hex: "141519") }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: min(0.58, s * 0.95), brightness: 0.13 + min(1, b) * 0.09, alpha: 1)
    }
}

private struct Refreshable: ViewModifier {
    let action: (() async -> Void)?
    func body(content: Content) -> some View { if let action { content.refreshable { await action() } } else { content } }
}

// MARK: Buttons

/// 播放, or 继续播放 with the time left; the seen part of the film fills it.
struct PlayButton: View {
    let title: String
    var detail = ""
    var progress = 0.0
    var wide = true
    let action: () -> Void
    @State private var isShown = false
    @Environment(\.accent) private var accent

    private func words(_ detail: String) -> some View {
        HStack(spacing: 9) {
            Icon(.play, style: .solid, size: 21)
            Text(verbatim: title).contentTransition(.opacity)
            if !detail.isEmpty { Text(verbatim: detail).fontWeight(.medium).opacity(0.62).monospacedDigit().contentTransition(.opacity) }
        }
    }

    var body: some View {
        Button(action: action) {
            // Large letters leave no room for the time: the filled part still says it.
            ViewThatFits(in: .horizontal) { words(detail); words("") }
            .font(.system(.callout, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(accent.onColor)
            .padding(.horizontal, wide ? 14 : 22).padding(.vertical, 7)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .frame(minWidth: wide ? nil : 150)
            .background {
                GeometryReader { g in
                    accent.color.opacity(progress > 0 ? 0.7 : 1)
                    if progress > 0 { accent.color.frame(width: g.size.width * min(1, max(0.03, progress))) }
                }
            }
            .clipShape(.capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .motion(.quick, value: title + detail)
        .motion(.layout, value: progress)
        .accessibilityLabel(detail.isEmpty ? title : title + ", " + detail)
        .accessibilityIdentifier("detail.play")
        // 播放 in the iPad's menu bar, ⌘P, while nothing plays.
        .onAppear { isShown = true; Router.shared.pagesToPlay += 1 }
        .onDisappear { isShown = false; Router.shared.pagesToPlay -= 1 }
        .onChange(of: Router.shared.playAsked) { if isShown { action() } }
    }
}

/// What the film is made of, and beside it in the same line what can be chosen
/// of it: version, sound, subtitles.
struct SpecRow<B: View, C: View>: View {
    var hasBadges = true
    let hasChoices: Bool
    let isWide: Bool
    @ViewBuilder let badges: B
    @ViewBuilder let choices: C
    var body: some View {
        HStack(spacing: 14) {
            badges
            if hasChoices {
                if !isWide, hasBadges { Spacer(minLength: 0) }
                HStack(spacing: 0) { choices }.padding(.horizontal, 3).background(.control, in: .capsule).transition(.opacity)
            }
        }
        .frame(minHeight: 38)
    }
}

/// A choice before playing, a menu behind an icon; filled once something was chosen.
struct ChoiceIcon<M: View>: View {
    let icon: IconName
    let label: String
    let value: String
    var isSet = false
    @ViewBuilder let menu: () -> M
    var body: some View {
        Menu { menu() } label: {
            Icon(icon, style: isSet ? .solid : nil, size: 20).foregroundStyle(.ink1)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(width: 42, height: 38).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .motion(.quick, value: isSet)
        .accessibilityLabel(label).accessibilityValue(value)
    }
}

/// Views in lines like words, in the middle or leading.
struct Lines: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 8
    var centered = false

    nonisolated func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: r.map(\.width).max() ?? 0, height: r.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, r.count - 1)))
    }
    nonisolated func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for r in rows(bounds.width, subviews) {
            var x = bounds.minX + (centered ? (bounds.width - r.width) / 2 : 0)
            for i in r.items {
                let s = subviews[i].sizeThatFits(.unspecified), w = min(s.width, bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: y + (r.height - s.height) / 2), proposal: ProposedViewSize(width: w, height: nil))
                x += w + spacing
            }
            y += r.height + lineSpacing
        }
    }
    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }
    private nonisolated func rows(_ width: CGFloat, _ views: Subviews) -> [Row] {
        var out: [Row] = [], row = Row()
        for i in views.indices {
            let s = views[i].sizeThatFits(.unspecified), w = min(s.width, width)
            if !row.items.isEmpty, row.width + spacing + w > width + 0.5 { out.append(row); row = Row() }
            row.width += (row.items.isEmpty ? 0 : spacing) + w
            row.height = max(row.height, s.height)
            row.items.append(i)
        }
        if !row.items.isEmpty { out.append(row) }
        return out
    }
}
