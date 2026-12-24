import SwiftUI
import UIKit

/// 票夹: the passes of each month in a stack, the newest in front.
struct TicketWalletScreen: View {
    @Environment(AppModel.self) private var model
    private let tickets = Tickets.shared
    var body: some View {
        Group {
            if tickets.all.isEmpty { if tickets.isLoaded { EmptyState(.ticket, L("ticket.wallet.emptyTitle")) } else { Color.clear } } else { Wallet(tickets: tickets.all, model: model).ignoresSafeArea() }
        }
        .navigationTitle(L("ticket.wallet.tab")).navigationBarTitleDisplayMode(.inline)
        .task { await tickets.load() }
        .accessibilityIdentifier("wallet")
    }
}

private struct Wallet: UIViewControllerRepresentable {
    let tickets: [API.Ticket]
    let model: AppModel
    func makeUIViewController(context: Context) -> WalletController { WalletController() }
    func updateUIViewController(_ c: WalletController, context: Context) { c.show(tickets, model) }
}

final class WalletController: UIViewController, UICollectionViewDelegate {
    fileprivate struct Month { var key: Int, title: String, year: String?, summary: String, tickets: [API.Ticket] }
    private var model: AppModel?
    private var months: [Month] = []
    private var pages: UICollectionView!
    private let layout = WalletLayout()
    private var source: UICollectionViewDiffableDataSource<Int, String>!

    override func viewDidLoad() {
        super.viewDidLoad()
        pages = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        pages.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pages.backgroundColor = .clear
        pages.alwaysBounceVertical = true
        pages.contentInset.bottom = 24
        pages.delegate = self
        view.addSubview(pages)
        pages.softEdges()
        setContentScrollView(pages)
        let cell = UICollectionView.CellRegistration<PassCell, String> { [weak self] c, at, _ in
            guard let self else { return }
            let m = months[at.section], isFront = at.item == m.tickets.count - 1
            c.show(m.tickets[at.item], isFront ? at.section == 0 ? .body : .top(PassPainter.primary) : .top(PassPainter.peek + WalletLayout.under), isFront: isFront && at.section > 0)
        }
        source = .init(collectionView: pages) { v, at, id in v.dequeueConfiguredReusableCell(using: cell, for: at, item: id) }
        let head = UICollectionView.SupplementaryRegistration<UICollectionViewCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] c, _, at in
            self?.head(c, at.section)
        }
        source.supplementaryViewProvider = { v, _, at in v.dequeueConfiguredReusableSupplementary(using: head, for: at) }
        if let model { show(model: model) }
    }

    private func head(_ c: UICollectionViewCell, _ n: Int) {
        guard months.indices.contains(n) else { return }
        let m = months[n]
        c.contentConfiguration = UIHostingConfiguration {
                VStack(alignment: .leading, spacing: 10) {
                    if let y = m.year {
                        HStack(alignment: .firstTextBaseline, spacing: 12) { Text(verbatim: y).font(.display).foregroundStyle(.ink1); Text(verbatim: m.summary).font(.subheadline).foregroundStyle(.ink3) }.monospacedDigit()
                    }
                    Text(verbatim: m.title).font(.system(.footnote, weight: .semibold)).foregroundStyle(.ink3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }.margins(.all, 0)
    }

    func show(_ all: [API.Ticket], _ m: AppModel) {
        model = m
        let cal = Calendar.current, locale = Language.shared.code.locale
        var out: [Month] = [], seen = Set<Int>()
        for t in all.sorted(by: { $0.endedAt > $1.endedAt }) {
            let d = cal.dateComponents([.year, .month], from: t.ended), year = d.year ?? 0, key = year * 100 + (d.month ?? 0)
            if out.last?.key == key { out[out.count - 1].tickets.append(t); continue }
            let mine = all.filter { cal.component(.year, from: $0.ended) == year }, hours = mine.reduce(0) { $0 + $1.durationSec } / 3600
            out.append(Month(key: key, title: t.ended.formatted(.dateTime.month(Language.shared.code == .chinese ? .abbreviated : .wide).locale(locale)), year: seen.insert(year).inserted ? String(year) : nil,
                             summary: hours >= 1 ? L("ticket.wallet.yearSummary", ["count": mine.count, "hours": Int(hours.rounded())]) : L("ticket.wallet.yearSummaryMin", ["count": mine.count, "min": max(1, Int((hours * 60).rounded()))]), tickets: [t]))
        }
        // The oldest lies at the back.
        months = out.map { var m = $0; m.tickets.reverse(); return m }
        if isViewLoaded, source != nil { show(model: m) }
    }

    private func show(model: AppModel) {
        layout.stacks = months.enumerated().map { n, m in .init(head: m.year == nil ? 34 : 88, count: m.tickets.count, front: n == 0 ? m.tickets.last.map { PassPainter.height(PassView($0)) } ?? PassPainter.primary : PassPainter.primary) }
        var s = NSDiffableDataSourceSnapshot<Int, String>()
        for m in months { s.appendSections([m.key]); s.appendItems(m.tickets.map(\.id), toSection: m.key) }
        let had = Set(source.snapshot().itemIdentifiers)
        s.reconfigureItems(s.itemIdentifiers.filter(had.contains))
        source.apply(s, animatingDifferences: !had.isEmpty && view.window != nil)
        // How many there are stands above them.
        for at in pages.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            if let c = pages.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: at) as? UICollectionViewCell { head(c, at.section) }
        }
    }

    func collectionView(_ v: UICollectionView, didHighlightItemAt at: IndexPath) { lift(at, true) }
    func collectionView(_ v: UICollectionView, didUnhighlightItemAt at: IndexPath) { lift(at, false) }
    private func lift(_ at: IndexPath, _ up: Bool) {
        guard let c = pages.cellForItem(at: at) else { return }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0) { c.contentView.transform = up && !Motion.isReduced ? CGAffineTransform(translationX: 0, y: -14) : .identity }
    }

    /// The pass comes out of the stack and grows into its page.
    func collectionView(_ v: UICollectionView, didSelectItemAt at: IndexPath) {
        v.deselectItem(at: at, animated: false)
        guard let model, let id = source.itemIdentifier(for: at), let t = Tickets.shared.all.first(where: { $0.id == id }) else { return }
        Haptics.tap()
        let page = UIHostingController(rootView: TicketSheet(.init(ticket: t)) { [weak self] in self?.dismiss(animated: true) }.look(model).environment(model))
        page.modalPresentationStyle = .fullScreen
        page.overrideUserInterfaceStyle = view.window?.overrideUserInterfaceStyle ?? .unspecified
        if !Motion.isReduced {
            page.preferredTransition = .zoom { [weak self] _ in
                guard let self, let at = source.indexPath(for: id) else { return nil }
                return (pages.cellForItem(at: at) as? PassCell)?.picture
            }
        }
        present(page, animated: true)
    }
}

/// Passes that lie over each other, each showing its head; pulled down they
/// come apart a little.
private final class WalletLayout: UICollectionViewLayout {
    static let under: CGFloat = 30
    struct Stack { var head: CGFloat, count: Int, front: CGFloat }
    var stacks: [Stack] = [] { didSet { invalidateLayout() } }
    private var items: [[UICollectionViewLayoutAttributes]] = [], heads: [UICollectionViewLayoutAttributes] = []
    private var height: CGFloat = 0

    override func prepare() {
        guard let v = collectionView else { return }
        let i = v.adjustedContentInset, room = v.bounds.width - v.safeAreaInsets.left - v.safeAreaInsets.right
        let width = min(room - 32, 420), k = width / PassPainter.width, x = (room - width) / 2
        let pull = Motion.isReduced ? 0 : max(0, -(v.contentOffset.y + i.top)), apart = min(Self.under * k - 8, pull * 0.12)
        var y: CGFloat = 0
        (items, heads) = ([], [])
        for (s, stack) in stacks.enumerated() {
            let h = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, with: IndexPath(item: 0, section: s))
            h.frame = CGRect(x: x, y: y, width: width, height: stack.head)
            heads.append(h)
            y += stack.head + 12
            items.append((0..<stack.count).map { n in
                let a = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: n, section: s)), isFront = n == stack.count - 1
                a.frame = CGRect(x: x, y: y + CGFloat(n) * (PassPainter.peek * k + apart), width: width, height: (isFront ? stack.front : PassPainter.peek + Self.under) * k)
                a.zIndex = n + 1
                return a
            })
            y += CGFloat(max(0, stack.count - 1)) * PassPainter.peek * k + stack.front * k + 30
        }
        height = y
    }

    override var collectionViewContentSize: CGSize { CGSize(width: (collectionView?.bounds.width ?? 0) - (collectionView?.safeAreaInsets.left ?? 0) - (collectionView?.safeAreaInsets.right ?? 0), height: height) }
    override func layoutAttributesForElements(in r: CGRect) -> [UICollectionViewLayoutAttributes]? { (heads + items.joined()).filter { $0.frame.intersects(r) } }
    override func layoutAttributesForItem(at i: IndexPath) -> UICollectionViewLayoutAttributes? { items.indices.contains(i.section) && items[i.section].indices.contains(i.item) ? items[i.section][i.item] : nil }
    override func layoutAttributesForSupplementaryView(ofKind k: String, at i: IndexPath) -> UICollectionViewLayoutAttributes? { heads.indices.contains(i.section) ? heads[i.section] : nil }
    override func shouldInvalidateLayout(forBoundsChange b: CGRect) -> Bool {
        guard let v = collectionView else { return false }
        return b.width != v.bounds.width || min(b.minY, v.bounds.minY) < -v.adjustedContentInset.top
    }
}

private final class PassCell: UICollectionViewCell {
    let picture = UIImageView()
    private var loading: Task<Void, Never>?
    private var mark = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFill
        contentView.addSubview(picture)
        layer.shadowColor = UIColor.black.cgColor
        (layer.shadowOpacity, layer.shadowRadius, layer.shadowOffset) = (0.2, 9, CGSize(width: 0, height: -2))
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `isFront`: cut off below, so its lower corners are round too.
    func show(_ t: API.Ticket, _ part: PassPainter.Part, isFront: Bool) {
        accessibilityIdentifier = "pass." + t.title
        accessibilityLabel = L("ticket.wallet.open", ["title": t.title])
        picture.layer.cornerRadius = isFront ? 18 : 0
        picture.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        picture.clipsToBounds = isFront
        let m = "\(PassView(t).hashValue)\(part)"
        guard m != mark else { return }
        mark = m
        loading?.cancel()
        let known = PassStore.cached(t, part, scale: 3)
        picture.image = known
        // Its colour stands in for it.
        picture.backgroundColor = nil
        guard known == nil else { return }
        loading = Task { [weak self] in
            let i = await PassStore.image(t, part, scale: 3)
            guard !Task.isCancelled, let self else { return }
            UIView.transition(with: picture, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.picture.image = i }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.bounds = contentView.bounds; picture.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 16).cgPath
    }
}

/// A pass in small, for a shelf.
struct TicketCard: View {
    let id: String
    @Environment(\.cardWidth) private var width
    @State private var image: UIImage?
    var body: some View {
        if let t = Tickets.shared.all.first(where: { $0.id == id }) {
            let part = PassPainter.Part.top(PassPainter.width * 1.5), v = PassView(t)
            Button { Haptics.tap(); Tickets.shared.open(t) } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                        .overlay { if let i = image ?? PassStore.cached(t, part, scale: 1.5) { Image(uiImage: i).resizable().transition(.opacity) } else { Color(hex: v.color) } }
                        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: t.title).font(.cardTitle).foregroundStyle(.ink1)
                        Text(verbatim: v.startSub).font(.cardDetail).foregroundStyle(.ink3)
                    }
                    .lineLimit(1).padding(.horizontal, 2)
                }
                .frame(width: width).contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .combine).accessibilityIdentifier("ticket." + t.title)
            .task(id: v) { let i = await PassStore.image(t, part, scale: 1.5); withMotion(.fade) { image = i } }
        }
    }
}
