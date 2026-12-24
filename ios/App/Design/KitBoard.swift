import SwiftUI
import UIKit

struct BoardSection {
    enum Shape: Equatable { case shelf(CardShape), tiles, full }
    var id: String
    var title: String
    var detail = ""
    var shape: Shape
    var items: [String]
    /// Stands in the row's place while there is nothing.
    var empty: (icon: IconName, text: String)?
    var more: (() -> Void)?
    /// Stands for a row that is on its way.
    var isWaiting = false
}

/// A section and what its items look like.
struct BoardRow {
    var section: BoardSection
    let card: (String) -> AnyView

    /// A shelf; one that comes twice in `items` shows once.
    init<T: Identifiable, V: View>(_ id: String, _ title: String, _ shape: CardShape = .poster, items: [T], more: (() -> Void)? = nil, @ViewBuilder card: @escaping (T) -> V) where T.ID == String {
        let all = Dictionary(items.map { ($0.id, $0) }) { a, _ in a }
        section = BoardSection(id: id, title: title, shape: .shelf(shape), items: items.map(\.id), more: more)
        self.card = { i in all[i].map { AnyView(card($0)) } ?? AnyView(EmptyView()) }
    }

    /// The place of a shelf that is on its way: laid out as one, so that
    /// nothing moves when it comes.
    init(waiting id: String, _ shape: CardShape) {
        section = BoardSection(id: "wait." + id, title: " ", shape: .shelf(shape), items: (0..<6).map { "\(id).\($0)" }, isWaiting: true)
        card = { _ in AnyView(CardSkeleton(shape: shape).modifier(Breathing()).allowsHitTesting(false).accessibilityHidden(true)) }
    }

    /// One view as wide as the page.
    init<V: View>(_ id: String, @ViewBuilder view: @escaping () -> V) {
        section = BoardSection(id: id, title: "", shape: .full, items: [id])
        card = { _ in AnyView(view()) }
    }
}

/// What the cards look up around them: a cell has a tree of its own.
struct Surroundings: DynamicProperty {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(PlayerSession.self) private var session
    @Environment(\.zoomSpace) private var zoom
    @Environment(\.accent) private var accent
    func callAsFunction(_ v: some View) -> AnyView {
        AnyView(v.environment(model).environment(router).environment(session).environment(\.zoomSpace, zoom).environment(\.accent, accent))
    }
}

/// Whether the picture at the page's top has gone under the bar. Apart from
/// the page: only the bar changes with it.
@Observable
final class BoardEdge { fileprivate(set) var isPast = false }

/// A page of shelves and tiles, by UIKit. The cards are the app's own.
struct KitBoard: UIViewControllerRepresentable {
    let sections: [BoardSection]
    let card: (_ section: String, _ item: String) -> AnyView
    var refresh: (() async -> Void)?
    /// Pictures that turn, from the top edge of the screen on.
    var hero: HeroStage?
    /// Set for a page that may have a hero: it knows when that has gone.
    var edge: BoardEdge?
    /// What a pull offers instead of refreshing alone.
    var film: FilmPull?
    var name = ""

    init(sections: [BoardSection], card: @escaping (_ section: String, _ item: String) -> AnyView, refresh: (() async -> Void)? = nil) {
        self.sections = sections; self.card = card; self.refresh = refresh
    }

    init(_ name: String, rows: [BoardRow], around: Surroundings, hero: HeroStage?, edge: BoardEdge, film: FilmPull? = nil, refresh: @escaping () async -> Void) {
        let cards = Dictionary(rows.map { ($0.section.id, $0.card) }) { a, _ in a }
        sections = rows.map(\.section)
        card = { s, i in around(cards[s]?(i) ?? AnyView(EmptyView())) }
        self.name = name; self.hero = hero; self.edge = edge; self.film = film; self.refresh = refresh
    }

    func makeUIViewController(context: Context) -> KitBoardController { KitBoardController() }
    func updateUIViewController(_ c: KitBoardController, context: Context) { c.show(self) }
}

final class KitBoardController: UIViewController, UICollectionViewDelegate {
    private nonisolated struct Item: Hashable, Sendable { var section: String, id: String }
    private var board: KitBoard?
    private var pages: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<String, Item>!
    private static let nothing = "_empty", top = "_hero", shelf = "_shelf", head = "_head"
    /// These live as long as the page, however often their rows come and go:
    /// making them anew while the page moves is what made it halt.
    private var hero: HeroStageController?
    private var shelves: [String: ShelfView] = [:]

    private func section(_ id: String) -> BoardSection? { board?.sections.first { $0.id == id } }

    override func viewDidLoad() {
        super.viewDidLoad()
        let layout = UICollectionViewCompositionalLayout { [weak self] n, e in self?.layout(n, e) }
        pages = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        pages.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pages.backgroundColor = .clear
        pages.alwaysBounceVertical = true
        pages.selfSizingInvalidation = .disabled
        pages.contentInset = .init(top: 8, left: 0, bottom: 24, right: 0)
        pages.delegate = self
        pages.softEdges()
        view.addSubview(pages)
        setContentScrollView(pages)

        let holder = UICollectionView.CellRegistration<Holder, Item> { [weak self] cell, _, item in
            guard let self else { return }
            // The hero itself lies in the page, below its empty row.
            cell.isUserInteractionEnabled = item.section != Self.top
            if item.section == Self.top { cell.hold(nil) } else if let s = section(item.section) { cell.hold(shelfView(s)) }
        }
        // `ignoresSafeArea`: a row near the screen's edge isn't to be pushed away
        // from the bar there by its own content.
        let cell = UICollectionView.CellRegistration<UICollectionViewCell, Item> { [weak self] cell, _, item in
            guard let self, let board else { return }
            if item.id == Self.head, let s = section(item.section) {
                cell.contentConfiguration = UIHostingConfiguration { BoardHead(section: s).frame(maxHeight: .infinity).ignoresSafeArea() }.margins(.all, 0)
            } else if item.id == Self.nothing, let e = section(item.section)?.empty {
                cell.contentConfiguration = UIHostingConfiguration { BoardNothing(icon: e.icon, text: e.text).ignoresSafeArea() }.margins(.all, 0)
            } else { cell.contentConfiguration = UIHostingConfiguration { board.card(item.section, item.id).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).ignoresSafeArea() }.margins(.all, 0) }
        }
        source = .init(collectionView: pages) { v, at, i in
            i.section == Self.top || i.id == Self.shelf ? v.dequeueConfiguredReusableCell(using: holder, for: at, item: i) : v.dequeueConfiguredReusableCell(using: cell, for: at, item: i)
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitHorizontalSizeClass.self]) { (c: KitBoardController, _) in c.measureAgain() }
        if let board { show(board) }
    }

    /// The cards are as wide as the page allows.
    private var laidFor = CGSize.zero
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let now = CGSize(width: view.bounds.width, height: view.safeAreaInsets.left * 1000 + view.safeAreaInsets.right)
        guard now != laidFor, now.width > 0 else { return }
        let first = laidFor == .zero
        laidFor = now
        if !first || !shelves.isEmpty { measureAgain() }
    }
    private func measureAgain() {
        guard let board else { return }
        pages.collectionViewLayout.invalidateLayout()
        show(board, all: true)
    }

    // MARK: Sizes

    private var isRegular: Bool { traitCollection.horizontalSizeClass == .regular }
    private var isLarge: Bool { traitCollection.preferredContentSizeCategory.isAccessibilityCategory }
    private var margin: CGFloat { Space.margin(isRegular ? .regular : .compact) }
    private func width(of c: CardShape) -> CGFloat {
        c.width(in: max(200, view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right) - margin, regular: isRegular, spacing: 12, large: isLarge)
    }

    /// How tall a card of this width is with both its lines. Known before:
    /// cards that tell their height while the page moves change what shows,
    /// which asks for more of them, until UIKit gives up and the app is gone.
    private var heights: [String: CGFloat] = [:]
    private func measured(_ key: String, _ w: CGFloat, _ view: some View) -> CGFloat {
        let key = "\(key) \(w) \(traitCollection.preferredContentSizeCategory.rawValue)"
        if let h = heights[key] { return h }
        let h = measure(w, view)
        heights[key] = h
        return h
    }
    private func measure(_ w: CGFloat, _ view: some View) -> CGFloat {
        let type = traitCollection.preferredContentSizeCategory
        let v = UIHostingConfiguration { view.environment(\.dynamicTypeSize, DynamicTypeSize(type) ?? .large) }.margins(.all, 0).makeContentView()
        let h = v.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height.rounded(.up)
        return h
    }

    /// The rows that aren't shelves, measured when something new is shown.
    private var rows: [String: CGFloat] = [:]
    private var columns: Int {
        let w = view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right
        // An even number where the screen folds in its middle.
        if w > 600, view.folds { return w > 760 && !isLarge ? 4 : 2 }
        return w > 1000 ? 4 : w > 600 ? 3 : isLarge ? 1 : 2
    }
    private func rowHeight(_ s: BoardSection, _ b: KitBoard) -> CGFloat {
        let w = max(200, view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right - 2 * margin)
        if s.items.isEmpty { return measured("nothing", w, BoardNothing(icon: .film, text: "A").fixedSize(horizontal: false, vertical: true)) }
        if s.shape == .full { return max(1, s.items.map { measure(w, b.card(s.id, $0)) }.max() ?? 1) }
        // Tiles of a row are as tall as the tallest of all.
        let one = (w - CGFloat(columns - 1) * 10) / CGFloat(columns)
        return s.items.map { measured("tile" + s.id + $0, one, b.card(s.id, $0)) }.max() ?? 62
    }
    private func size(of c: CardShape) -> CGSize {
        let w = width(of: c)
        return CGSize(width: w, height: measured("\(c)", w, MediaCard(c, "A", subtitle: "A", artwork: Artwork(image: nil)) {} menu: { EmptyView() }.environment(\.cardWidth, w)))
    }
    private var headHeight: CGFloat { measured("head", 300, SectionTitle("A") {}) }

    private func shelfView(_ s: BoardSection, all: Bool = false) -> ShelfView {
        let v = shelves[s.id] ?? ShelfView()
        shelves[s.id] = v
        guard let board, case .shelf(let c) = s.shape else { return v }
        v.show(s, size: size(of: c), head: s.title.isEmpty ? 0 : headHeight, left: margin + view.safeAreaInsets.left, right: margin + view.safeAreaInsets.right, all: all) { board.card(s.id, $0) }
        return v
    }

    private func layout(_ n: Int, _ e: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        guard let key = source?.sectionIdentifier(for: n) else { return nil }
        func one(_ h: NSCollectionLayoutDimension) -> NSCollectionLayoutSection {
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: h)
            return NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [.init(layoutSize: size)]))
        }
        // Under the bars and round the corners.
        if key == Self.top { let out = one(.absolute(board?.hero?.height ?? 1)); out.contentInsetsReference = .none; return out }
        let gap: CGFloat = n == 0 ? 0 : 28
        if key.hasSuffix(Self.head) {
            let out = one(.absolute(headHeight))
            out.contentInsets = .init(top: gap, leading: margin, bottom: 12, trailing: margin)
            return out
        }
        guard let s = section(key) else { return nil }
        if case .shelf(let c) = s.shape, !s.items.isEmpty {
            let out = one(.absolute(size(of: c).height + (s.title.isEmpty ? 0 : headHeight + 12)))
            out.contentInsetsReference = .none
            out.contentInsets = .init(top: gap, leading: 0, bottom: 0, trailing: 0)
            return out
        }
        let out: NSCollectionLayoutSection, h = NSCollectionLayoutDimension.absolute(rows[key] ?? 62)
        if s.items.isEmpty || s.shape == .full { out = one(h) } else {
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .fractionalHeight(1)))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: h), repeatingSubitem: item, count: columns)
            group.interItemSpacing = .fixed(10)
            out = NSCollectionLayoutSection(group: group)
            out.interGroupSpacing = 10
        }
        out.contentInsets = .init(top: s.title.isEmpty ? gap : 0, leading: margin, bottom: 0, trailing: margin)
        return out
    }

    // MARK: What shows

    func show(_ new: KitBoard, all: Bool = false) {
        let old = board
        board = new
        guard isViewLoaded, source != nil else { return }
        if new.refresh != nil, new.film == nil, pages.refreshControl == nil {
            let c = UIRefreshControl()
            c.addAction(UIAction { [weak self, weak c] _ in Task { await self?.board?.refresh?(); c?.endRefreshing() } }, for: .valueChanged)
            pages.refreshControl = c
            place(c)
        }
        if !new.name.isEmpty { pages.accessibilityIdentifier = new.name }
        takeHero(new, old)
        var s = NSDiffableDataSourceSnapshot<String, Item>()
        if new.hero != nil { s.appendSections([Self.top]); s.appendItems([Item(section: Self.top, id: Self.top)]) }
        for x in new.sections where s.indexOfSection(x.id) == nil {
            if case .shelf = x.shape, !x.items.isEmpty {
                s.appendSections([x.id]); s.appendItems([Item(section: x.id, id: Self.shelf)])
                // One in no cell is brought up to date when it comes into one. Not
                // asked by the window: under another page these are out of it, and
                // nobody asks them again when that page goes.
                if let v = shelves[x.id], v.superview != nil { _ = shelfView(x, all: all) }
                continue
            }
            if !x.title.isEmpty { s.appendSections([x.id + Self.head]); s.appendItems([Item(section: x.id, id: Self.head)]) }
            var seen = Set<String>()
            s.appendSections([x.id]); s.appendItems((x.items.isEmpty ? [Self.nothing] : x.items.filter { seen.insert($0).inserted }).map { Item(section: x.id, id: $0) })
        }
        var now: [String: CGFloat] = [:]
        for x in new.sections { if case .shelf = x.shape, !x.items.isEmpty { continue }; now[x.id] = rowHeight(x, new) }
        if now != rows { let known = !rows.isEmpty; rows = now; if known { pages.collectionViewLayout.invalidateLayout() } }
        for id in shelves.keys where s.indexOfSection(id) == nil { shelves[id] = nil }
        let had = Set(source.snapshot().itemIdentifiers)
        // The cards look at what is new in them, also those UIKit keeps ready
        // beside the screen; for one without a cell this does nothing.
        s.reconfigureItems(s.itemIdentifiers.filter { $0.id != Self.shelf && $0.id != Self.top && had.contains($0) })
        let waited = old.map { o in o.hero?.isWaiting == true || o.sections.contains(where: \.isWaiting) } ?? false
        let waits = new.hero?.isWaiting == true || new.sections.contains(where: \.isWaiting)
        if waited != waits, !had.isEmpty, view.window != nil {
            // What was waited for comes in where it belongs: only the light
            // changes, or every card and the hero's picture grow from a corner.
            UIView.transition(with: pages, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                UIView.performWithoutAnimation { self.source.apply(s, animatingDifferences: false); self.pages.layoutIfNeeded(); self.hero?.view.layoutIfNeeded() }
            }
        } else { source.apply(s, animatingDifferences: !had.isEmpty && view.window != nil && !all) }
        warmUp()
    }

    /// The rows further down are made while nothing moves, so that they are
    /// there when the finger comes.
    private var warming: Task<Void, Never>?
    private func warmUp() {
        guard warming == nil, view.window != nil else { return }
        warming = Task { [weak self] in
            defer { self?.warming = nil }
            try? await Task.sleep(for: .milliseconds(400))
            while let self, let s = board?.sections.first(where: { if case .shelf = $0.shape { !$0.items.isEmpty && self.shelves[$0.id] == nil } else { false } }) {
                if view.window == nil { return }
                if pages.isTracking || pages.isDecelerating { try? await Task.sleep(for: .milliseconds(150)); continue }
                guard case .shelf(let c) = s.shape else { return }
                let v = shelfView(s)
                v.frame = CGRect(x: 0, y: view.bounds.height + 40, width: view.bounds.width, height: size(of: c).height + (s.title.isEmpty ? 0 : headHeight + 12))
                v.accessibilityElementsHidden = true
                view.addSubview(v)
                v.layoutIfNeeded()
                await Task.yield()
                // It may have come onto the page meanwhile.
                v.accessibilityElementsHidden = false
                if v.superview === view { v.removeFromSuperview() }
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); warmUp() }

    // MARK: The hero

    private func takeHero(_ new: KitBoard, _ old: KitBoard?) {
        guard new.edge != nil else { return }
        if let h = new.hero {
            let c = hero ?? HeroStageController()
            if hero == nil {
                hero = c
                addChild(c)
                pages.insertSubview(c.view, at: 0)
                c.didMove(toParent: self)
            }
            c.take(h)
            c.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: h.height)
        } else if let c = hero { c.willMove(toParent: nil); c.view.removeFromSuperview(); c.removeFromParent(); hero = nil }
        if let was = old?.hero?.height, let now = new.hero?.height, was != now { pages.collectionViewLayout.invalidateLayout() }
        settleInsets()
    }

    /// The hero begins at the screen's edge, everything else below the bar.
    private func settleInsets() {
        guard let board, board.edge != nil else { return }
        // The page's own insets stay the system's: with them the rows aren't
        // told of the bars, which they would keep away from by themselves.
        let new = UIEdgeInsets(top: board.hero == nil ? 8 : -view.safeAreaInsets.top, left: 0, bottom: 24, right: 0)
        guard pages.contentInset != new else { return }
        let atTop = pages.contentOffset.y <= -pages.adjustedContentInset.top + 1
        pages.contentInset = new
        if atTop, !pages.isTracking { pages.contentOffset.y = -pages.adjustedContentInset.top }
        pages.refreshControl.map(place)
        look()
    }

    /// Below the clock, and on the picture.
    private func place(_ c: UIRefreshControl) {
        guard board?.edge != nil else { return }
        c.tintColor = board?.hero == nil ? nil : .white
        c.bounds.origin.y = board?.hero == nil ? 0 : -view.safeAreaInsets.top
        c.layer.zPosition = 1
    }

    override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); settleInsets() }

    func scrollViewDidScroll(_ s: UIScrollView) { look() }
    func scrollViewWillEndDragging(_ s: UIScrollView, withVelocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) { board?.film?.released() }

    private func look() {
        guard let board, let edge = board.edge else { return }
        let y = pages.contentOffset.y, height = board.hero?.height ?? 0
        board.film?.pulled(-(y + pages.adjustedContentInset.top), x: pages.panGestureRecognizer.translation(in: view).x, isHeld: pages.isTracking)
        if height > 0, y < height { hero?.pull = -y }
        // From here on the picture has faded under the clock.
        let past = height == 0 || y > height * 0.52
        pages.verticalScrollIndicatorInsets.top = height == 0 ? 0 : view.safeAreaInsets.top
        if pages.topEdgeEffect.isHidden == past { pages.topEdgeEffect.isHidden = !past }
        // Not in the middle of an update of the page.
        if edge.isPast != past { Task { if edge.isPast != past { withMotion(.quick) { edge.isPast = past } } } }
    }
}

private struct BoardNothing: View {
    let icon: IconName, text: String
    var body: some View {
        HStack(spacing: 12) { Icon(icon, size: 22); Text(verbatim: text).font(.subheadline); Spacer(minLength: 0) }
            .foregroundStyle(.ink3).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 62, maxHeight: .infinity).background(.raised, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

private struct BoardHead: View {
    let section: BoardSection
    var body: some View {
        if section.isWaiting {
            HStack { Bone(width: 120, height: 16).modifier(Breathing()); Spacer(minLength: 0) }.accessibilityHidden(true)
        } else { head }
    }
    private var head: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionTitle(section.title, action: section.more).accessibilityIdentifier("board." + section.id)
            Spacer(minLength: 12)
            if !section.detail.isEmpty { Text(verbatim: section.detail).font(.footnote).monospacedDigit().foregroundStyle(.ink3).contentTransition(.numericText()) }
        }
    }
}

/// Shows a view that lives longer than the cell.
private final class Holder: UICollectionViewCell {
    override init(frame: CGRect) { super.init(frame: frame); clipsToBounds = false; contentView.clipsToBounds = false }
    required init?(coder: NSCoder) { fatalError() }
    func hold(_ v: UIView?) {
        for old in contentView.subviews where old !== v { old.removeFromSuperview() }
        guard let v, v.superview !== contentView else { return }
        v.frame = contentView.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(v)
    }
}

/// A row of cards under its name; it scrolls sideways and stops at a card.
private final class ShelfView: UIView, UICollectionViewDelegate {
    private let layout = UICollectionViewFlowLayout()
    private var strip: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var head: (UIView & UIContentView)?
    private var card: (String) -> AnyView = { _ in AnyView(EmptyView()) }
    private var headHeight: CGFloat = 0, left: CGFloat = 0, right: CGFloat = 0

    init() {
        super.init(frame: .zero)
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 12
        strip = UICollectionView(frame: .zero, collectionViewLayout: layout)
        strip.backgroundColor = .clear
        strip.clipsToBounds = false
        strip.showsHorizontalScrollIndicator = false
        strip.alwaysBounceHorizontal = true
        strip.scrollsToTop = false
        strip.contentInsetAdjustmentBehavior = .never
        strip.decelerationRate = .fast
        strip.delegate = self
        addSubview(strip)
        let cell = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] cell, _, id in
            guard let self else { return }
            let size = layout.itemSize, c = card(id)
            // At the cell's own corner. A card that reaches under a bar at the
            // side stood in the middle of what the bar left of its cell, over
            // the card before it, `ignoresSafeArea` or not.
            cell.contentConfiguration = UIHostingConfiguration {
                GeometryReader { g in
                    c.environment(\.cardWidth, size.width).frame(width: size.width, height: size.height, alignment: .top).offset(x: -g.safeAreaInsets.leading, y: -g.safeAreaInsets.top)
                }
            }.margins(.all, 0)
        }
        source = .init(collectionView: strip) { v, at, id in v.dequeueConfiguredReusableCell(using: cell, for: at, item: id) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ s: BoardSection, size: CGSize, head h: CGFloat, left: CGFloat, right: CGFloat, all: Bool, card: @escaping (String) -> AnyView) {
        self.card = card
        let resized = layout.itemSize != size || self.left != left || self.right != right
        (headHeight, self.left, self.right) = (h, left, right)
        if resized {
            layout.itemSize = size
            layout.sectionInset = .init(top: 0, left: left, bottom: 0, right: right)
            layout.invalidateLayout()
        }
        if h > 0 {
            let c = UIHostingConfiguration { BoardHead(section: s).frame(maxHeight: .infinity).ignoresSafeArea() }.margins(.all, 0)
            if let head { head.configuration = c } else { let v = c.makeContentView(); v.backgroundColor = .clear; addSubview(v); head = v }
        }
        setNeedsLayout()
        var seen = Set<String>(), new = NSDiffableDataSourceSnapshot<Int, String>()
        new.appendSections([0])
        new.appendItems(s.items.filter { seen.insert($0).inserted })
        let had = Set(source.snapshot().itemIdentifiers)
        new.reconfigureItems(new.itemIdentifiers.filter { had.contains($0) })
        source.apply(new, animatingDifferences: !had.isEmpty && window != nil && !resized && !all)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        head?.frame = CGRect(x: left, y: 0, width: max(0, bounds.width - left - right), height: headHeight)
        let y = headHeight > 0 ? headHeight + 12 : 0
        strip.frame = CGRect(x: 0, y: y, width: bounds.width, height: max(0, bounds.height - y))
    }

    func scrollViewWillEndDragging(_ v: UIScrollView, withVelocity: CGPoint, targetContentOffset to: UnsafeMutablePointer<CGPoint>) {
        let step = layout.itemSize.width + layout.minimumLineSpacing, end = v.contentSize.width - v.bounds.width
        guard step > 0, end > 0, to.pointee.x > 0, to.pointee.x < end - 1 else { return }
        to.pointee.x = min(end, (to.pointee.x / step).rounded() * step)
    }
}

extension View {
    /// White time over the picture, until that has gone.
    func lightStatusBar(until edge: BoardEdge, _ hasPicture: Bool) -> some View { modifier(LightUntil(edge: edge, hasPicture: hasPicture)) }
}
private struct LightUntil: ViewModifier {
    let edge: BoardEdge, hasPicture: Bool
    func body(content: Content) -> some View { content.lightStatusBar(hasPicture && !edge.isPast) }
}
