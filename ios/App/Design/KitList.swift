import SwiftUI
import UIKit

struct KitRow: Hashable {
    var id: String
    var title: String
    var icon: IconName
    /// A picture of the catalogue in the icon's place (a server's own mark).
    var mark: String?
    var detail = ""
    var isBad = false
    var opens = true
    var moves = true
}

struct KitSection {
    var id: String
    var title = ""
    var rows: [KitRow]
}

struct KitAction {
    var title: String
    var icon: IconName
    var isDestructive = false
    var run: () -> Void
}

/// Rows in rounded groups, by UIKit: a row that is dragged is a whole rounded
/// one, and swipe buttons have colours of their own.
struct KitList: UIViewControllerRepresentable {
    let sections: [KitSection]
    var open: (String) -> Void = { _ in }
    var actions: (String) -> [KitAction] = { _ in [] }
    /// A section's rows in their new order.
    var move: ((String, [String]) -> Void)?
    var refresh: (() async -> Void)?
    /// Room at the top for what the page has over the list.
    var covered: CGFloat = 0
    /// Draws a row itself; only those on the screen are asked for.
    var content: ((String) -> AnyView?)?

    func makeUIViewController(context: Context) -> KitListController { KitListController() }
    func updateUIViewController(_ c: KitListController, context: Context) { c.show(self) }
}

final class KitListController: UIViewController, UICollectionViewDelegate, UIGestureRecognizerDelegate {
    private var list: KitList?
    private var rows: [String: KitRow] = [:]
    private var titles: [String: String] = [:]
    private var view_: UICollectionView!
    private let cover = UIView()
    private var source: UICollectionViewDiffableDataSource<String, String>!

    /// A shade above the group it is over.
    private static let lifted = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.18, green: 0.18, blue: 0.2, alpha: 1) : .white }
    private static let background: UICollectionViewCell.ConfigurationUpdateHandler = { cell, state in
        var b = state.isReordering ? UIBackgroundConfiguration.clear() : UIBackgroundConfiguration.listCell().updated(for: state)
        b.backgroundColor = UIColor(state.isHighlighted || state.isSelected ? .controlPressed : .raised)
        if state.isReordering {
            // UIKit rounds the background, and a view given for it, only where
            // the group ends. What lies inside that view it leaves alone.
            let holder = UIView(), bed = UIView()
            bed.backgroundColor = KitListController.lifted
            bed.layer.cornerRadius = 22; bed.layer.cornerCurve = .continuous
            bed.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            holder.addSubview(bed)
            b.customView = holder
        }
        cell.backgroundConfiguration = b
        // Lifted: a little larger, with a shadow under it.
        let up = state.isReordering
        cell.layer.shadowColor = UIColor.black.cgColor; cell.layer.shadowRadius = 14; cell.layer.shadowOffset = CGSize(width: 0, height: 6)
        guard (cell.layer.shadowOpacity > 0) != up else { return }
        UIView.animate(withDuration: 0.2) { cell.layer.shadowOpacity = up ? 0.28 : 0 }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let layout = UICollectionViewCompositionalLayout { [weak self] n, environment in
            var c = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            c.backgroundColor = .clear
            let id = self?.source?.sectionIdentifier(for: n) ?? ""
            c.headerMode = self?.titles[id]?.isEmpty == false ? .supplementary : .none
            c.trailingSwipeActionsConfigurationProvider = { [weak self] at in self?.swipes(at) }
            let section = NSCollectionLayoutSection.list(using: c, layoutEnvironment: environment)
            if c.headerMode == .none { section.contentInsets.top = 6; section.contentInsets.bottom = 10 }
            return section
        }
        view_ = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        view_.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view_.backgroundColor = .clear
        view_.keyboardDismissMode = .onDrag
        view_.delegate = self
        view_.softEdges()
        view.addSubview(view_)
        // The soft edge goes on under what covers the list.
        let i = UIScrollEdgeElementContainerInteraction()
        i.scrollView = view_
        i.edge = .top
        cover.addInteraction(i)
        cover.isUserInteractionEnabled = false
        view.addSubview(cover)
        setContentScrollView(view_)

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let r = self?.rows[id] else { return }
            cell.configurationUpdateHandler = Self.background
            cell.accessibilityIdentifier = "row." + r.title
            if let v = self?.list?.content?(id) {
                cell.accessories = []
                cell.contentConfiguration = UIHostingConfiguration { v }.margins(.vertical, 11).margins(.horizontal, 18)
                return
            }
            var c = cell.defaultContentConfiguration()
            c.text = r.title
            c.textProperties.color = UIColor(.ink1)
            c.image = r.mark.flatMap { UIImage(named: $0) } ?? UIImage(named: r.icon.asset())
            c.imageProperties.tintColor = UIColor(.ink1)
            c.imageProperties.preferredSymbolConfiguration = .init(pointSize: 20).applying(UIImage.SymbolConfiguration(hierarchicalColor: UIColor(.ink1)))
            c.imageProperties.maximumSize = CGSize(width: 26, height: 26)
            c.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
            c.imageToTextPadding = 14
            c.directionalLayoutMargins.top = 15; c.directionalLayoutMargins.bottom = 15
            cell.contentConfiguration = c
            cell.accessories = (r.detail.isEmpty ? [] : [.label(text: r.detail, options: .init(tintColor: UIColor(r.isBad ? .bad : .ink3)))])
                + (r.opens ? [.disclosureIndicator(options: .init(tintColor: UIColor(.ink4)))] : [])
        }
        source = .init(collectionView: view_) { v, at, id in v.dequeueConfiguredReusableCell(using: cell, for: at, item: id) }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] cell, _, at in
            var c = UIListContentConfiguration.header()
            c.text = self?.source.sectionIdentifier(for: at.section).flatMap { self?.titles[$0] }
            c.textProperties.color = UIColor(.ink3)
            cell.contentConfiguration = c
        }
        source.supplementaryViewProvider = { v, _, at in v.dequeueConfiguredReusableSupplementary(using: header, for: at) }
        source.reorderingHandlers.canReorderItem = { [weak self] id in self?.list?.move != nil && self?.rows[id]?.moves == true }
        source.reorderingHandlers.didReorder = { [weak self] t in
            for s in t.sectionTransactions where !s.difference.isEmpty { self?.list?.move?(s.sectionIdentifier, s.finalSnapshot.items) }
        }
        // Only UICollectionViewController brings this along.
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(carry))
        hold.minimumPressDuration = 0.35
        hold.delegate = self
        view_.addGestureRecognizer(hold)
        if let list { show(list) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let h = list?.covered ?? 0
        cover.isHidden = h == 0
        cover.frame = CGRect(x: 0, y: view.safeAreaInsets.top - h, width: view.bounds.width, height: h)
    }

    // MARK: Moving a row

    /// From the finger to the middle of the row it holds.
    private var grip: CGFloat = 0
    /// How far it goes: it stays in its group.
    private var reach: ClosedRange<CGFloat> = 0...0

    private func target(_ y: CGFloat) -> CGPoint { CGPoint(x: view_.bounds.midX, y: min(max(y + grip, reach.lowerBound), reach.upperBound)) }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard list?.move != nil, let at = view_.indexPathForItem(at: g.location(in: view_)), let id = source.itemIdentifier(for: at) else { return false }
        return rows[id]?.moves == true && view_.numberOfItems(inSection: at.section) > 1
    }

    @objc private func carry(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: view_)
        switch g.state {
        case .began:
            guard let at = view_.indexPathForItem(at: p), let cell = view_.cellForItem(at: at), view_.beginInteractiveMovementForItem(at: at) else { return }
            grip = cell.center.y - p.y
            func middle(_ n: Int) -> CGFloat { view_.layoutAttributesForItem(at: IndexPath(item: n, section: at.section))?.center.y ?? cell.center.y }
            let (a, b) = (middle(0), middle(view_.numberOfItems(inSection: at.section) - 1))
            reach = min(a, b)...max(a, b)
            Haptics.select()
            view_.updateInteractiveMovementTargetPosition(target(p.y))
        case .changed: view_.updateInteractiveMovementTargetPosition(target(p.y))
        case .ended: view_.endInteractiveMovement(); Haptics.select()
        default: view_.cancelInteractiveMovement()
        }
    }

    func show(_ new: KitList) {
        list = new
        if additionalSafeAreaInsets.top != new.covered { additionalSafeAreaInsets.top = new.covered }
        guard isViewLoaded, source != nil else { return }
        if new.refresh != nil, view_.refreshControl == nil {
            let c = UIRefreshControl()
            c.addAction(UIAction { [weak self, weak c] _ in Task { await self?.list?.refresh?(); c?.endRefreshing() } }, for: .valueChanged)
            view_.refreshControl = c
        }
        let old = rows
        rows = Dictionary(new.sections.flatMap(\.rows).map { ($0.id, $0) }) { a, _ in a }
        titles = Dictionary(new.sections.map { ($0.id, $0.title) }) { a, _ in a }
        var s = NSDiffableDataSourceSnapshot<String, String>()
        for x in new.sections where !x.rows.isEmpty { s.appendSections([x.id]); s.appendItems(x.rows.map(\.id), toSection: x.id) }
        s.reconfigureItems(s.itemIdentifiers.filter { old[$0] != nil && old[$0] != rows[$0] })
        source.apply(s, animatingDifferences: !old.isEmpty && view.window != nil)
        // The first rows fade in where they stand.
        if old.isEmpty, !rows.isEmpty, view.window != nil {
            view_.alpha = 0
            UIView.animate(withDuration: 0.2, delay: 0, options: .allowUserInteraction) { self.view_.alpha = 1 }
        }
    }

    private func swipes(_ at: IndexPath) -> UISwipeActionsConfiguration? {
        guard let id = source.itemIdentifier(for: at), let all = list?.actions(id), !all.isEmpty else { return nil }
        let c = UISwipeActionsConfiguration(actions: all.reversed().map { a in
            let x = UIContextualAction(style: .normal, title: a.title) { _, _, done in a.run(); done(true) }
            x.image = UIImage(named: a.icon.asset(.line))
            x.backgroundColor = a.isDestructive ? .systemRed : .systemBlue
            return x
        })
        c.performsFirstActionWithFullSwipe = false
        return c
    }

    // MARK: Delegate

    func collectionView(_ v: UICollectionView, didSelectItemAt at: IndexPath) {
        v.deselectItem(at: at, animated: true)
        if let id = source.itemIdentifier(for: at) { list?.open(id) }
    }

    func collectionView(_ v: UICollectionView, targetIndexPathForMoveOfItemFromOriginalIndexPath from: IndexPath, atCurrentIndexPath: IndexPath, toProposedIndexPath to: IndexPath) -> IndexPath {
        if from.section == to.section { return to }
        return IndexPath(item: to.section < from.section ? 0 : v.numberOfItems(inSection: from.section) - 1, section: from.section)
    }

    func collectionView(_ v: UICollectionView, contextMenuConfigurationForItemsAt all: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        // Holding a row that can be moved lifts it; its actions are behind the swipe.
        guard let at = all.first, let id = source.itemIdentifier(for: at), !(list?.move != nil && rows[id]?.moves == true), let a = list?.actions(id), !a.isEmpty else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in
            UIMenu(children: a.map { x in UIAction(title: x.title, image: UIImage(named: x.icon.asset(.line)), attributes: x.isDestructive ? .destructive : []) { _ in x.run() } })
        })
    }
}

extension UIScrollView {
    /// What goes under the bars blurs away by and by, as in SwiftUI's pages.
    func softEdges() { for e in [topEdgeEffect, bottomEdgeEffect] { e.style = .soft } }
}
