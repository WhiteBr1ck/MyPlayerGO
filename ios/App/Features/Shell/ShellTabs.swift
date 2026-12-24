import PlayerEngine
import SwiftUI
import UIKit

/// The tabs, the iPad's sidebar and the bar of the small player, by UIKit.
/// Each tab holds the pages of `TabStack`.
struct ShellTabs: UIViewControllerRepresentable {
    let model: AppModel
    let router: Router
    let session: PlayerSession
    /// The tabs in their order; servers and folders come after them, in the sidebar.
    let places: [AppTab]
    let servers: [API.MountServer]
    let folders: [Place]
    let selected: AppTab
    let minimizes: Bool
    let isPlaying: Bool
    let accent: Accent

    struct Place: Hashable { var id: String; var name: String }

    func makeUIViewController(context: Context) -> ShellController { ShellController() }
    func updateUIViewController(_ c: ShellController, context: Context) { c.show(self) }
}

final class ShellController: UITabBarController, UITabBarControllerDelegate, UITabBarController.Sidebar.Delegate {
    private var now: ShellTabs?
    private var all: [AppTab: UITab] = [:]
    private var groups: [String: UITabGroup] = [:]
    private var bar: MiniBar?
    /// It was sent away and goes; what it played ends a moment later.
    private var isLeaving = false
    /// While the app itself chooses, `didSelect` has nothing to say.
    private var isSetting = false

    /// A phone's bar has icons alone, outlined, the chosen one filled. The
    /// iPad's bar and sidebar are lists of names.
    private var names: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(.canvas)
        delegate = self
        sidebar.delegate = self
        if names { mode = .tabSidebar; customizationIdentifier = "shell" }
    }

    func show(_ s: ShellTabs) {
        let old = now
        now = s
        loadViewIfNeeded()
        isSetting = true
        defer { isSetting = false }
        if old?.places != s.places || old?.servers.map(\.id) != s.servers.map(\.id) || old?.servers.map(\.displayName) != s.servers.map(\.displayName) || old?.folders != s.folders {
            var list = s.places.map(tab)
            if let g = group("servers", L("shell.servers"), s.servers.map { x in tab(.server(x.id), x.displayName, x.mark ?? x.icon.asset()) }) { list.append(g) }
            if let g = group("folders", L("shell.folders"), s.folders.map { x in tab(.folder(x.id), x.name, IconName.folder.asset()) }) { list.append(g) }
            setTabs(list, animated: old != nil && view.window != nil)
            // What is gone lets its pages go too.
            let there = Set(s.places + s.servers.map { .server($0.id) } + s.folders.map { .folder($0.id) })
            all = all.filter { there.contains($0.key) }
            inside = inside.filter { there.contains($0.key) }
        }
        // One that was just removed is still chosen until the router settles.
        if let t = all[s.selected], selectedTab !== t { selectedTab = t }
        fillGroup()
        paint()
        if old?.selected != s.selected || old?.places != s.places { fill() }
        let way: UITabBarController.MinimizeBehavior = s.minimizes ? .onScrollDown : .never
        if tabBarMinimizeBehavior != way { tabBarMinimizeBehavior = way }
        if !s.isPlaying { isLeaving = false }
        if !isLeaving, s.isPlaying != (bar != nil) {
            bar = s.isPlaying ? MiniBar(s) : nil
            bar?.place.leave = { [weak self] in
                guard let self, bar != nil else { return }
                isLeaving = true
                bar = nil
                setBottomAccessory(nil, animated: true)
            }
            // Under the open player nobody sees it come.
            setBottomAccessory(bar.map(UITabAccessory.init), animated: view.window != nil && !s.session.isPresented)
        }
    }

    // MARK: The tabs

    private func tab(_ t: AppTab) -> UITab {
        switch t {
        case .home: tab(t, L("shell.home"), IconName.home.asset(.line), IconName.home.asset(.solid))
        case .library: tab(t, L("shell.mine"), IconName.heart.asset(.line), IconName.heart.asset(.solid))
        case .files: tab(t, L("common.library"), IconName.library.asset(.line), IconName.library.asset(.solid))
        case .live: tab(t, L("shell.live"), IconName.tv.asset(.line), IconName.tv.asset(.solid))
        default: tab(t, L("common.search"), IconName.search.asset(.line), IconName.search.asset(.solid))
        }
    }

    private func tab(_ t: AppTab, _ name: String, _ image: String, _ chosen: String? = nil) -> UITab {
        let isPlace = chosen != nil
        let x = all[t] ?? {
            let page: (UITab) -> UIViewController = { [weak self] _ in self?.page(t) ?? UIViewController() }
            if t == .search { return UISearchTab(viewControllerProvider: page) }
            // A server or folder is shown by its group.
            return UITab(title: name, image: nil, identifier: "\(t)", viewControllerProvider: isPlace ? page : nil)
        }()
        all[t] = x
        x.userInfo = t
        x.title = isPlace && !names ? "" : name
        x.accessibilityLabel = name
        x.image = isPlace ? UIImage(named: image) : UIImage(named: image).map(Self.small)
        x.image?.accessibilityLabel = name
        if #available(iOS 26.1, *), let chosen { x.selectedImage = UIImage(named: chosen); x.selectedImage?.accessibilityLabel = name }
        if !isPlace { x.preferredPlacement = .sidebarOnly }
        return x
    }

    /// The makers' marks are pictures, not symbols: the sidebar shows them as large as they are.
    private static func small(_ i: UIImage) -> UIImage {
        guard !i.isSymbolImage else { return i }
        let side = 28.0, k = 22 / max(i.size.width, i.size.height), size = CGSize(width: i.size.width * k, height: i.size.height * k)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            i.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
        }.withRenderingMode(.alwaysOriginal)
    }

    /// The sidebar knows no picture for the chosen one.
    private func fill() {
        guard names, let now else { return }
        for (t, icon) in [(AppTab.home, IconName.home), (.library, .heart), (.files, .library), (.live, .tv)] {
            guard let x = all[t] else { continue }
            x.image = UIImage(named: icon.asset(t == now.selected ? .solid : .line))
        }
    }

    private func group(_ id: String, _ name: String, _ children: [UITab]) -> UITabGroup? {
        guard !children.isEmpty else { return nil }
        let g = groups[id] ?? UITabGroup(title: name, image: nil, identifier: id, children: children) { _ in GroupHost() }
        groups[id] = g
        g.preferredPlacement = .sidebarOnly
        g.children = children
        return g
    }

    /// The pages of what is open in the sidebar's groups, kept as the tabs' own are.
    private var inside: [AppTab: TabHost] = [:]

    private func host(of t: UITab) -> TabHost? { t.viewController as? TabHost ?? (t.userInfo as? AppTab).flatMap { inside[$0] } }

    /// Puts the page of a server or folder into its group.
    private func fillGroup() {
        guard let now, let t = all[now.selected], let g = t.parent?.viewController as? GroupHost else { return }
        guard let h = inside[now.selected] ?? page(now.selected) else { return }
        inside[now.selected] = h
        g.show(h)
    }

    private func page(_ t: AppTab) -> TabHost? {
        guard let now else { return nil }
        return TabHost(rootView: AnyView(TabStack(tab: t).look(now.model).environment(now.model).environment(now.router).environment(now.session)))
    }

    /// The sidebar fills its selection with the tint and writes on it in white.
    private func paint() {
        guard let now else { return }
        let c = UIColor(names && !sidebar.isHidden ? now.accent.underWhite : now.accent.ink)
        if view.tintColor != c { view.tintColor = c }
    }

    func tabBarController(_ c: UITabBarController, sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar, animator: any UITabBarController.Sidebar.Animating) {
        animator.addAnimations { [weak self] in self?.paint() }
        animator.addCompletion { [weak self] in self?.paint() }
    }

    // MARK: Choosing

    func tabBarController(_ c: UITabBarController, shouldSelectTab t: UITab) -> Bool {
        // The one that is open again: to its start, and then to the top.
        if !isSetting, t === selectedTab, let id = t.userInfo as? AppTab, let router = now?.router {
            if router.paths[id]?.isEmpty == false { router.paths[id] = [] } else { host(of: t)?.toTop() }
        }
        return true
    }

    func tabBarController(_ c: UITabBarController, didSelectTab t: UITab, previousTab: UITab?) {
        guard !isSetting, let id = t.userInfo as? AppTab, let router = now?.router, router.tab != id else { return }
        router.tab = id
    }
}

/// The pages of one tab.
private final class TabHost: UIHostingController<AnyView> {
    private var pages: UINavigationController? {
        func find(_ c: UIViewController) -> UINavigationController? { c as? UINavigationController ?? c.children.lazy.compactMap(find).first }
        return children.lazy.compactMap(find).first
    }

    /// The bar makes itself small when this one is scrolled.
    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? {
        super.contentScrollView(for: edge) ?? pages?.topViewController?.contentScrollView(for: edge)
    }

    func toTop() {
        guard let v = contentScrollView(for: .top) else { return }
        v.setContentOffset(CGPoint(x: v.contentOffset.x, y: -v.adjustedContentInset.top), animated: true)
    }
}

/// What a group of the sidebar shows: the pages of the one chosen in it.
private final class GroupHost: UIViewController {
    private var shown: TabHost?

    func show(_ h: TabHost) {
        guard h !== shown || h.parent !== self else { return }
        if let old = shown, old.parent === self { old.willMove(toParent: nil); old.view.removeFromSuperview(); old.removeFromParent() }
        shown = h
        addChild(h)
        h.view.frame = view.bounds
        h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(h.view)
        h.didMove(toParent: self)
        setNeedsStatusBarAppearanceUpdate()
    }

    override func contentScrollView(for edge: NSDirectionalRectEdge) -> UIScrollView? { shown?.contentScrollView(for: edge) }
    override var childForStatusBarStyle: UIViewController? { shown }
    override var childForStatusBarHidden: UIViewController? { shown }
}

/// The small player above the tabs, or between them once they are small.
private final class MiniBar: UIView {
    let place = MiniPlace()

    init(_ s: ShellTabs) {
        super.init(frame: .zero)
        let v = UIHostingConfiguration { MiniPlayer().frame(maxHeight: .infinity).ignoresSafeArea().look(s.model).environment(place).environment(s.session) }.margins(.all, 0).makeContentView()
        v.frame = bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.backgroundColor = .clear
        addSubview(v)
        registerForTraitChanges([UITraitTabAccessoryEnvironment.self]) { (me: MiniBar, _) in me.read() }
        read()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func read() { let i = traitCollection.tabAccessoryEnvironment == .inline; if place.isInline != i { place.isInline = i } }
}

/// Whether the small player shares a line with the tabs.
@Observable final class MiniPlace {
    var isInline = false
    /// Takes the bar away, bed and all, while its content still moves.
    @ObservationIgnored var leave: (() -> Void)?
}
