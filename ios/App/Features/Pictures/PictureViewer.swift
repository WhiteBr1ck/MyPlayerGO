import ImageIO
import SwiftUI
import UIKit

/// Pictures one after the other, over everything: it grows out of the small
/// one that was touched, and goes back when it is pulled down.
final class PictureViewer: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    @Observable final class Shown {
        var title = ""
        var place = ""
        var facts = ""
        var showsBar = true
    }

    private let all: [Picture]
    private let shown = Shown()
    private let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 24])
    private var page: PicturePage? { pages.viewControllers?.first as? PicturePage }
    private var bar: UIView?

    static func open(_ all: [Picture], at p: Picture) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let i = all.firstIndex(of: p), var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        guard !(top is PictureViewer) else { return }
        top.present(PictureViewer(all, at: i), animated: true)
        Task.detached(priority: .background) { PictureFiles.trim() }
    }

    private init(_ all: [Picture], at i: Int) {
        self.all = all
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        overrideUserInterfaceStyle = .dark
        if Motion.isReduced { modalTransitionStyle = .crossDissolve } else {
            let o = UIViewController.Transition.ZoomOptions()
            o.interactiveDismissShouldBegin = { [weak self] c in
                // Zoomed in, the finger moves the picture; to the side it turns the pages.
                c.willBegin && self?.page?.isWhole != false && c.velocity.dy > abs(c.velocity.dx)
            }
            preferredTransition = .zoom(options: o) { [weak self] _ in self?.page.flatMap { PictureSpot.view($0.picture.id) } }
        }
        pages.dataSource = self
        pages.delegate = self
        pages.setViewControllers([make(i)], direction: .forward, animated: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.accessibilityIdentifier = "picture.viewer"
        addChild(pages)
        pages.view.frame = view.bounds
        pages.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pages.view)
        pages.didMove(toParent: self)
        let host = UIHostingController(rootView: PictureBar(shown: shown, close: { [weak self] in self?.leave() }, turn: { [weak self] in self?.page?.turn() }, share: { [weak self] in self?.share() }))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        NSLayoutConstraint.activate([host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                     host.view.topAnchor.constraint(equalTo: view.topAnchor)])
        bar = host.view
        tell()
    }

    private func make(_ i: Int) -> PicturePage {
        let p = PicturePage(all[i], index: i)
        p.onTap = { [weak self] in self?.toggleBar() }
        p.onChange = { [weak self] in self?.tell() }
        return p
    }

    private func tell() {
        guard let page else { return }
        withMotion(.quick) {
            shown.title = page.picture.title
            shown.place = all.count > 1 ? L("library.position", ["done": page.index + 1, "total": all.count]) : ""
            shown.facts = page.facts.map { f in ["\(Int(f.size.width)) × \(Int(f.size.height))", f.format, Bytes.text(f.bytes)].joined(separator: "  ") } ?? ""
        }
    }

    private func toggleBar() {
        withMotion(.quick) { shown.showsBar.toggle() }
        bar?.isUserInteractionEnabled = shown.showsBar
        bar?.accessibilityElementsHidden = !shown.showsBar
        UIView.animate(withDuration: 0.22) { self.setNeedsStatusBarAppearanceUpdate() }
        setNeedsUpdateOfHomeIndicatorAutoHidden()
    }

    /// Itself, whatever is still open on it.
    @objc private func leave() { (presentingViewController ?? self).dismiss(animated: true) }

    private func share() {
        guard let page, let file = page.file else { return }
        Haptics.tap()
        let s = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        s.popoverPresentationController?.sourceView = view
        s.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.maxX - view.safeAreaInsets.right - 40, y: view.safeAreaInsets.top + 40, width: 1, height: 1)
        present(s, animated: true)
    }

    override var prefersStatusBarHidden: Bool { !shown.showsBar }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersHomeIndicatorAutoHidden: Bool { !shown.showsBar }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown }

    // MARK: Turning the pages

    func pageViewController(_ c: UIPageViewController, viewControllerBefore v: UIViewController) -> UIViewController? { beside(v, -1) }
    func pageViewController(_ c: UIPageViewController, viewControllerAfter v: UIViewController) -> UIViewController? { beside(v, 1) }
    func pageViewController(_ c: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted: Bool) {
        if transitionCompleted { tell() }
    }

    private func beside(_ v: UIViewController, _ way: Int) -> PicturePage? {
        guard let p = v as? PicturePage, all.indices.contains(p.index + way) else { return nil }
        let next = make(p.index + way)
        next.prepare()
        return next
    }

    private func go(_ way: Int) {
        guard let page, let next = beside(page, way) else { return }
        pages.setViewControllers([next], direction: way > 0 ? .forward : .reverse, animated: !Motion.isReduced) { [weak self] _ in self?.tell() }
    }

    override var canBecomeFirstResponder: Bool { true }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); becomeFirstResponder() }
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(title: L("player.picture.prev"), action: #selector(before), input: UIKeyCommand.inputLeftArrow),
         UIKeyCommand(title: L("player.picture.next"), action: #selector(after), input: UIKeyCommand.inputRightArrow),
         UIKeyCommand(title: L("common.close"), action: #selector(leave), input: UIKeyCommand.inputEscape)]
    }
    @objc private func before() { go(-1) }
    @objc private func after() { go(1) }
    override func accessibilityPerformEscape() -> Bool { leave(); return true }
}

/// Over the picture: away with it, what it is, turning it, handing it on.
private struct PictureBar: View {
    let shown: PictureViewer.Shown
    let close: () -> Void
    let turn: () -> Void
    let share: () -> Void

    var body: some View {
        PlayerGroup {
            HStack(spacing: 10) {
                PlayerDisc(.x, L("common.close"), action: close).accessibilityIdentifier("picture.close")
                VStack(spacing: 2) {
                    Text(verbatim: shown.title).font(.system(.subheadline, weight: .semibold)).lineLimit(1).truncationMode(.middle).accessibilityIdentifier("picture.title")
                    HStack(spacing: 10) {
                        if !shown.place.isEmpty { Text(verbatim: shown.place).accessibilityIdentifier("picture.place") }
                        if !shown.facts.isEmpty { Text(verbatim: shown.facts).lineLimit(1).minimumScaleFactor(0.8).transition(.opacity) }
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                }
                .contentTransition(.opacity)
                .padding(.horizontal, 14).frame(minHeight: 42).playerBed(Capsule())
                .frame(maxWidth: .infinity)
                PlayerDisc(.rotateCw, L("player.picture.turn"), action: turn).accessibilityIdentifier("picture.turn")
                PlayerDisc(.share, L("ticket.share"), action: share).accessibilityIdentifier("picture.share")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .playerHidden(!shown.showsBar)
    }
}

/// One picture: whole at first, then as near as one likes.
final class PicturePage: UIViewController, UIScrollViewDelegate {
    let picture: Picture
    let index: Int
    var onTap: () -> Void = {}
    var onChange: () -> Void = {}
    private(set) var file: URL?
    private(set) var facts: PictureFiles.Facts?

    private let scroll = UIScrollView()
    /// What is zoomed; the picture lies in it, turned.
    private let holder = UIView()
    private let picture_ = UIImageView()
    private let ring = UIActivityIndicatorView(style: .medium)
    private let note = UILabel()
    /// Of the longer side; 0 for the small copy.
    private var decoded: CGFloat = 0
    private var quarter = 0
    private var laid = CGSize.zero
    private var loading: Task<Void, Never>?
    private var sharper: Task<Void, Never>?
    private var run = 0

    init(_ p: Picture, index: Int) { picture = p; self.index = index; super.init(nibName: nil, bundle: nil) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    isolated deinit { loading?.cancel(); sharper?.cancel(); run += 1 }

    var isWhole: Bool { scroll.zoomScale <= scroll.minimumZoomScale + 0.01 }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.decelerationRate = .fast
        view.addSubview(scroll)
        scroll.addSubview(holder)
        holder.addSubview(picture_)
        picture_.contentMode = .scaleAspectFit
        picture_.preferredImageDynamicRange = .high
        picture_.isAccessibilityElement = true
        picture_.accessibilityLabel = picture.title
        picture_.accessibilityTraits = .image
        picture_.accessibilityIdentifier = "picture.shown"
        ring.color = .white
        ring.hidesWhenStopped = true
        note.textColor = .white.withAlphaComponent(0.7)
        note.font = .preferredFont(forTextStyle: .body)
        note.adjustsFontForContentSizeCategory = true
        note.numberOfLines = 0
        note.textAlignment = .center
        for v in [ring, note] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
            NSLayoutConstraint.activate([v.centerXAnchor.constraint(equalTo: view.centerXAnchor), v.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        }
        note.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -64).isActive = true
        let two = UITapGestureRecognizer(target: self, action: #selector(twice)), one = UITapGestureRecognizer(target: self, action: #selector(once))
        two.numberOfTapsRequired = 2
        one.require(toFail: two)
        view.addGestureRecognizer(two)
        view.addGestureRecognizer(one)
        // The small copy is there already: the picture starts with it.
        if !picture.thumb.isEmpty, let i = ImageStore.shared.cached(picture.thumb)?.image { picture_.image = i }
        prepare()
    }

    /// The screen's longer side in its own points; a page read ahead has no window yet.
    private var sharp: CGFloat {
        let b = (view.window ?? UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first)?.screen.nativeBounds.size ?? CGSize(width: 1320, height: 2868)
        return max(b.width, b.height)
    }

    /// Begins to read it, also before it is seen.
    func prepare() {
        guard loading == nil else { return }
        loading = Task { [weak self, picture] in
            // Only a slow one says that it is coming.
            let slow = Task { [weak self] in try await Task.sleep(for: .milliseconds(450)); self?.ring.startAnimating() }
            defer { slow.cancel(); self?.ring.stopAnimating() }
            do {
                let file = try await PictureFiles.file(of: picture)
                let facts = await Task.detached { PictureFiles.facts(file) }.value
                guard let facts else { throw PictureFiles.Unreadable() }
                let side = self?.sharp ?? 2868
                let whole = max(facts.size.width, facts.size.height)
                let image = await PictureFiles.image(file, pixels: whole > side ? side : nil)
                guard let self, !Task.isCancelled else { return }
                guard let image else { throw PictureFiles.Unreadable() }
                (self.file, self.facts, decoded) = (file, facts, min(whole, side))
                show(image, first: true)
                if facts.moves { play(file) }
                onChange()
            } catch is CancellationError {} catch {
                guard let self, !Task.isCancelled else { return }
                note.text = (error as? PictureFiles.Unreadable)?.errorDescription ?? error.localizedDescription
                picture_.alpha = 0.25
            }
        }
    }

    private func show(_ image: UIImage, first: Bool) {
        let had = picture_.image != nil
        if first, !had, !Motion.isReduced, view.window != nil {
            picture_.alpha = 0
            UIView.animate(withDuration: 0.2) { self.picture_.alpha = 1 }
        }
        picture_.image = image
        if first { laid = .zero; view.setNeedsLayout() }
    }

    /// A moving one goes on for as long as its page is there.
    private func play(_ file: URL) {
        run += 1
        let mine = run
        CGAnimateImageAtURLWithBlock(file as CFURL, nil) { [weak self] _, frame, stop in
            MainActor.assumeIsolated {
                guard let self, self.run == mine else { stop.pointee = true; return }
                self.picture_.image = UIImage(cgImage: frame)
            }
        }
    }

    // MARK: Its place

    /// Upright, before it is turned here.
    private var own: CGSize { facts?.size ?? picture_.image?.size ?? .zero }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard laid != view.bounds.size, own.width > 0, view.bounds.width > 0 else { return }
        laid = view.bounds.size
        place()
    }

    private func place() {
        let lies = quarter % 2 != 0, size = lies ? CGSize(width: own.height, height: own.width) : own
        let k = min(laid.width / size.width, laid.height / size.height)
        let fit = CGSize(width: size.width * k, height: size.height * k)
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 1
        scroll.zoomScale = 1
        holder.transform = .identity
        holder.frame = CGRect(origin: .zero, size: fit)
        scroll.contentSize = fit
        picture_.bounds.size = CGSize(width: own.width * k, height: own.height * k)
        picture_.center = CGPoint(x: fit.width / 2, y: fit.height / 2)
        picture_.transform = CGAffineTransform(rotationAngle: CGFloat(quarter) * .pi / 2)
        // Up to eight points of the screen for one of its own.
        scroll.maximumZoomScale = max(3, 8 / (k * traitCollection.displayScale))
        middle()
    }

    private func middle() {
        let s = scroll.contentSize, b = scroll.bounds.size
        scroll.contentInset = UIEdgeInsets(top: max(0, (b.height - s.height) / 2), left: max(0, (b.width - s.width) / 2), bottom: max(0, (b.height - s.height) / 2), right: max(0, (b.width - s.width) / 2))
    }

    func turn() {
        guard facts != nil else { return }
        Haptics.tap()
        quarter += 1
        UIView.animate(withDuration: Motion.isReduced ? 0 : 0.34, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0) { self.place() }
    }

    func viewForZooming(in s: UIScrollView) -> UIView? { holder }
    func scrollViewDidZoom(_ s: UIScrollView) { middle(); sharpen() }

    /// Nearer than what was decoded: the whole picture is.
    private func sharpen() {
        guard let facts, let file, sharper == nil, !facts.moves else { return }
        let whole = max(facts.size.width, facts.size.height)
        let needed = max(holder.bounds.width, holder.bounds.height) * scroll.zoomScale * traitCollection.displayScale
        guard decoded < whole, needed > decoded * 1.05 else { return }
        // A very large one is decoded as far as there is memory for it.
        let most: CGFloat = facts.size.width * facts.size.height > 80_000_000 ? 9000 : whole
        guard decoded < most else { return }
        sharper = Task { [weak self] in
            let i = await PictureFiles.image(file, pixels: most < whole ? most : nil)
            guard let self, !Task.isCancelled else { return }
            if let i { decoded = most; show(i, first: false) }
            sharper = nil
        }
    }

    @objc private func once() { onTap() }

    /// Between all of it and its own size, or nearer for one that is small.
    @objc private func twice(_ g: UITapGestureRecognizer) {
        guard facts != nil else { return }
        if !isWhole { scroll.setZoomScale(1, animated: true); return }
        let at = g.location(in: holder)
        let real = own.width / picture_.bounds.width / traitCollection.displayScale
        let k = min(scroll.maximumZoomScale, real > 2 ? real : 2.5)
        let size = CGSize(width: scroll.bounds.width / k, height: scroll.bounds.height / k)
        scroll.zoom(to: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
