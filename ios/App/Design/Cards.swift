import SwiftUI

extension EnvironmentValues {
    /// The width of the cards in a `Shelf`; nil: as wide as the column.
    @Entry var cardWidth: CGFloat?
}

/// The three shapes of artwork.
enum CardShape {
    case poster, thumb, square
    var aspect: CGFloat { self == .poster ? 2 / 3 : self == .thumb ? 16 / 9 : 1 }
    /// How many show side by side on a phone, the last one cut off; the width on an iPad.
    fileprivate var visible: CGFloat { self == .poster ? 3.25 : self == .thumb ? 1.7 : 2.6 }
    fileprivate var padWidth: CGFloat { self == .poster ? 150 : self == .thumb ? 260 : 160 }

    func width(in available: CGFloat, regular: Bool, spacing: CGFloat, large: Bool = false) -> CGFloat {
        if regular { return large ? padWidth * 1.4 : padWidth }
        // Room for the words at accessibility sizes.
        let visible = large ? max(1.2, self.visible * 0.65) : self.visible
        return max(90, ((available - spacing * visible.rounded(.down)) / visible).rounded(.down))
    }
}

/// Artwork with what lies on it: progress, the watched mark, badges.
struct Artwork: View {
    let image: String?
    var shape: CardShape = .poster
    var icon: IconName?
    /// 0 to 1; nothing at 0.
    var progress: Double = 0
    var watched = false
    /// How many episodes are left.
    var count = 0
    var badges: [Feature] = []
    var radius: CGFloat = Radius.card
    /// The film's lettering, for a wide picture that has none in it.
    var logo = ""
    @Environment(\.accent) private var accent

    var body: some View {
        let clip = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Color.clear
            .aspectRatio(shape.aspect, contentMode: .fit)
            .overlay { RemoteImage(image, icon: icon ?? (shape == .square ? .music : .film), adapts: true) }
            .overlay { if shape == .thumb, !logo.isEmpty, image?.isEmpty == false { CardLogo(address: logo).padding(.bottom, progress > 0 ? 10 : 0) } }
            .overlay(alignment: .bottom) {
                if progress > 0 {
                    ProgressTrack(value: progress).padding(.horizontal, 8).padding(.bottom, 8).transition(.opacity)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !badges.isEmpty {
                    HStack(spacing: 4) { ForEach(badges) { Badge($0, size: .small) } }
                        .foregroundStyle(.white)
                        .padding(3).background(.black.opacity(0.45), in: .rect(cornerRadius: 7))
                        .padding(5).padding(.bottom, progress > 0 ? 12 : 0)
                }
            }
            .overlay(alignment: .topTrailing) {
                Group {
                    if watched { WatchedMark() } else if count > 0 { CountMark(count: count) }
                }
                .padding(6)
            }
            // Marks on a picture keep their size: the picture does too.
            .dynamicTypeSize(...DynamicTypeSize.large)
            .clipShape(clip)
            .overlay { clip.strokeBorder(.hairline, lineWidth: 0.5) }
            .motion(.quick, value: watched)
            .motion(.quick, value: progress)
    }
}

/// How far a film was watched, on its picture.
struct ProgressTrack: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(.black.opacity(0.5))
                .overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: max(g.size.height, g.size.width * min(1, max(0, value))))
                }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityValue(Text(verbatim: "\(Int(value * 100)) %"))
    }
}

private struct WatchedMark: View {
    @Environment(\.accent) private var accent
    var body: some View {
        Icon(.check, size: 13).fontWeight(.bold)
            .foregroundStyle(.black)
            .frame(width: 20, height: 20)
            .background(.white, in: .circle)
            .blurFade()
            .accessibilityElement()
            .accessibilityLabel(L("kit.watched"))
    }
}

private struct CountMark: View {
    let count: Int
    var body: some View {
        Text(verbatim: count > 999 ? "999+" : "\(count)")
            .font(.system(size: 12, weight: .semibold)).rolling(Double(count))
            .foregroundStyle(.white)
            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
            .background(.black.opacity(0.55), in: .capsule)
            .blurFade()
    }
}

/// Artwork, a title, a second line. `PosterCard`, `ThumbCard` and
/// `SquareCard` are this with a shape.
struct MediaCard<Menu: View>: View {
    let shape: CardShape
    let title: String
    var subtitle: String?
    var artwork: Artwork
    /// Marks the picture as the start of the zoom to a detail page.
    var zoom: String?
    let action: () -> Void
    /// Plays at once, by a mark on the picture; the rest of the card is `action`.
    var play: (() -> Void)?
    let menu: Menu
    @Environment(\.cardWidth) private var width
    @Environment(\.dynamicTypeSize) private var type

    init(_ shape: CardShape, _ title: String, subtitle: String? = nil, artwork: Artwork, zoom: String? = nil, play: (() -> Void)? = nil,
         action: @escaping () -> Void, @ViewBuilder menu: () -> Menu) {
        self.play = play
        self.shape = shape; self.title = title; self.subtitle = subtitle; self.zoom = zoom; self.action = action
        self.artwork = artwork; self.artwork.shape = shape; self.menu = menu()
    }

    var body: some View {
        if Menu.self == EmptyView.self { whole } else { whole.contextMenu { menu } }
    }

    @ViewBuilder private var whole: some View {
        if let play {
            button.overlay(alignment: .top) {
                Color.clear.aspectRatio(shape.aspect, contentMode: .fit).allowsHitTesting(false)
                    .overlay(alignment: .bottomTrailing) {
                        Button { play() } label: {
                            PlayMark().padding(EdgeInsets(top: 10, leading: 14, bottom: artwork.progress > 0 ? 20 : 8, trailing: 8)).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle(scale: 0.88))
                        .accessibilityLabel(L("detail.playAria", ["title": title])).accessibilityIdentifier("card.play")
                    }
            }
            .accessibilityElement(children: .contain)
        } else { button }
    }

    private func words(_ title: String, _ subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: title).font(.cardTitle).foregroundStyle(.ink1).lineLimit(type.isAccessibilitySize ? 2 : 1)
            // The line keeps its height when it is empty: rows stay level.
            if let subtitle { Text(verbatim: subtitle.isEmpty ? " " : subtitle).font(.cardDetail).foregroundStyle(.ink3).lineLimit(1) }
        }
    }

    private var button: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                artwork.zoomSource(zoom)
                ZStack(alignment: .topLeading) {
                    // In a shelf every card is as tall as the tallest can be.
                    if width != nil, type.isAccessibilitySize { words("A\nA", subtitle.map { _ in "A" }).hidden() }
                    words(title, subtitle)
                }
                .padding(.horizontal, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Lettering at the foot of a wide picture, as media servers have it in theirs.
private struct CardLogo: View {
    let address: String
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { g in
            if let image = image ?? ImageStore.shared.cached(address)?.image {
                let s = TitleLogo.fit(image.size, g.size.width * 0.5, g.size.height * 0.34)
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                    Image(uiImage: Lettering.shared.light(image) ?? image).resizable().interpolation(.high).frame(width: s.width, height: s.height).padding(12)
                        .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .task(id: address) { let e = await ImageStore.shared.load(address, pixels: 480); if !Task.isCancelled { withMotion(.fade) { image = e?.image } } }
    }
}

/// On a picture that plays when it is pressed.
struct PlayMark: View {
    var body: some View {
        Icon(.play, style: .solid, size: 18).foregroundStyle(.white).frame(width: 34, height: 34).background(.black.opacity(0.5), in: .circle)
    }
}

/// 2:3, for films and series.
func PosterCard<M: View>(_ title: String, subtitle: String? = nil, image: String?, icon: IconName = .film, progress: Double = 0,
                         watched: Bool = false, count: Int = 0, badges: [Feature] = [], zoom: String? = nil,
                         action: @escaping () -> Void, @ViewBuilder menu: () -> M = { EmptyView() }) -> MediaCard<M> {
    MediaCard(.poster, title, subtitle: subtitle, artwork: Artwork(image: image, icon: icon, progress: progress, watched: watched, count: count, badges: badges),
              zoom: zoom, action: action, menu: menu)
}

/// 16:9, for episodes, files and 继续观看.
func ThumbCard<M: View>(_ title: String, subtitle: String? = nil, image: String?, icon: IconName = .film, progress: Double = 0,
                        watched: Bool = false, count: Int = 0, badges: [Feature] = [], zoom: String? = nil,
                        action: @escaping () -> Void, @ViewBuilder menu: () -> M = { EmptyView() }) -> MediaCard<M> {
    MediaCard(.thumb, title, subtitle: subtitle, artwork: Artwork(image: image, icon: icon, progress: progress, watched: watched, count: count, badges: badges),
              zoom: zoom, action: action, menu: menu)
}

/// 1:1, for albums and artists.
func SquareCard<M: View>(_ title: String, subtitle: String? = nil, image: String?, icon: IconName = .music, zoom: String? = nil,
                         action: @escaping () -> Void, @ViewBuilder menu: () -> M = { EmptyView() }) -> MediaCard<M> {
    MediaCard(.square, title, subtitle: subtitle, artwork: Artwork(image: image, icon: icon), zoom: zoom, action: action, menu: menu)
}

// MARK: Shelf and grid

/// The title of a shelf or section; with an action it leads somewhere.
struct SectionTitle: View {
    let title: String
    var action: (() -> Void)?
    init(_ title: String, action: (() -> Void)? = nil) { self.title = title; self.action = action }

    var body: some View {
        if let action {
            Button(action: action) {
                HStack(spacing: 4) {
                    text
                    Icon(.chevronRight, size: 18).foregroundStyle(.ink3)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle(scale: 0.98))
        } else { text }
    }
    private var text: some View {
        Text(verbatim: title).font(.section).foregroundStyle(.ink1).lineLimit(1).accessibilityAddTraits(.isHeader)
    }
}

/// A row of cards that scrolls sideways and stops at a card.
struct Shelf<Items: RandomAccessCollection, Card: View>: View where Items.Element: Identifiable {
    let title: String?
    let shape: CardShape
    let items: Items
    var more: (() -> Void)?
    let card: (Items.Element) -> Card
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var type
    @State private var available: CGFloat = 0
    private let spacing: CGFloat = 12

    init(_ title: String?, _ shape: CardShape = .poster, items: Items, more: (() -> Void)? = nil, @ViewBuilder card: @escaping (Items.Element) -> Card) {
        self.title = title; self.shape = shape; self.items = items; self.more = more; self.card = card
    }

    var body: some View {
        let margin = Space.margin(width)
        VStack(alignment: .leading, spacing: 12) {
            if let title { SectionTitle(title, action: more).padding(.horizontal, margin) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(items) { card($0) }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .environment(\.cardWidth, shape.width(in: (available > 0 ? available : 390) - margin, regular: width == .regular, spacing: spacing, large: type.isAccessibilitySize))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
    }
}

/// A wall of cards. Put it into a `ScrollView`; thousands are fine.
struct PosterGrid<Items: RandomAccessCollection, Card: View>: View where Items.Element: Identifiable {
    let shape: CardShape
    let items: Items
    /// The picture of an item, to load those of the next rows ahead.
    var image: ((Items.Element) -> String?)?
    /// Called when the last rows come near.
    var onEnd: (() -> Void)?
    let card: (Items.Element) -> Card
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.displayScale) private var scale
    @Environment(\.dynamicTypeSize) private var type
    @State private var ahead = Ahead()
    @State private var folding: CGFloat?

    /// How far pictures were asked for; not a reason to draw again.
    private final class Ahead { var upTo = 0; var ended = -1 }

    init(_ shape: CardShape = .poster, items: Items, image: ((Items.Element) -> String?)? = nil, onEnd: (() -> Void)? = nil,
         @ViewBuilder card: @escaping (Items.Element) -> Card) {
        self.shape = shape; self.items = items; self.image = image; self.onEnd = onEnd; self.card = card
    }

    private var minimum: CGFloat {
        let regular = width == .regular
        let m: CGFloat = switch shape {
        case .poster: regular ? 140 : 100
        case .thumb: regular ? 230 : 156
        case .square: regular ? 150 : 104
        }
        return type.isAccessibilitySize ? m * 1.5 : m
    }

    var body: some View {
        LazyVGrid(columns: gridColumns(minimum, spacing: 12, folding: folding), alignment: .leading, spacing: 18) {
            ForEach(items) { item in
                card(item).onAppear { appeared(item) }
            }
        }
        .foldingWidth($folding)
        .padding(.horizontal, Space.margin(width))
        .environment(\.cardWidth, nil)
    }

    private func appeared(_ item: Items.Element) {
        guard image != nil || onEnd != nil, let at = items.firstIndex(where: { $0.id == item.id }) else { return }
        let i = items.distance(from: items.startIndex, to: at)
        if let image, i + 12 > ahead.upTo || i < ahead.upTo - 60 {
            let from = items.index(at, offsetBy: 1, limitedBy: items.endIndex) ?? items.endIndex
            ImageStore.shared.prefetch(items[from...].prefix(30).compactMap(image), pixels: Int(minimum * 1.5 * scale))
            ahead.upTo = i + 30
        }
        if i >= items.count - 24, ahead.ended != items.count { ahead.ended = items.count; onEnd?() }
    }
}
