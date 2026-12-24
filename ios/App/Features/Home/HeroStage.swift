import CoreImage
import SwiftUI
import UIKit

/// The hero's pages, by UIKit: they go round without an end. The picture
/// stays behind while the page moves over it, the words come in from the side
/// of the finger, and the page that rests breathes slowly.
struct HeroStage {
    let items: [HeroItem]
    let height: CGFloat
    /// What the words are laid out by: another one, and they are laid out anew.
    let look: Look
    let words: (HeroItem) -> AnyView
    let open: (HeroItem) -> Void
    /// Nothing to show yet, but something is expected.
    var isWaiting: Bool { items.isEmpty }

    struct Look: Equatable {
        var height: CGFloat, isWide: Bool, side: EdgeInsets
        /// Where the half before the fold ends, from the safe area on, while an
        /// iPhone Duo is held like a book.
        var fold: CGFloat?
        var type: DynamicTypeSize
    }
}

/// Which page shows; only the dots look at it.
@Observable
final class HeroTurn { var index = 0; var count = 0 }

final class HeroStageController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private static let rounds = 400
    private var stage: HeroStage?
    private var items: [HeroItem] { stage?.items ?? [] }
    private var pages: UICollectionView!
    private let layout = UICollectionViewFlowLayout()
    private var size = CGSize.zero
    private var shown = -1
    /// Until a finger turned the pages the first one shows, also when more come.
    private var isTouched = false
    private let turned = HeroTurn()
    private var dots: UIView!
    private var bones: UIView?

    /// How far the page around is pulled down (above 0) or scrolled away.
    var pull: CGFloat = 0 { didSet { if pull != oldValue { arrange() } } }

    override func viewDidLoad() {
        super.viewDidLoad()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        pages = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        pages.isPagingEnabled = true
        pages.showsHorizontalScrollIndicator = false
        pages.contentInsetAdjustmentBehavior = .never
        pages.backgroundColor = .clear
        // The picture grows above its page as that is pulled down.
        pages.clipsToBounds = false
        view.clipsToBounds = false
        view.backgroundColor = .clear
        pages.register(HeroCell.self, forCellWithReuseIdentifier: "hero")
        (pages.dataSource, pages.delegate) = (self, self)
        view.addSubview(pages)
        let c = UIHostingConfiguration { HeroDots(turn: turned) { [weak self] in self?.turn(by: $0) }.ignoresSafeArea() }.margins(.all, 0).makeContentView()
        c.backgroundColor = .clear
        dots = c
        view.addSubview(c)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let d = CGSize(width: 220, height: 34), wide = view.bounds.inset(by: UIEdgeInsets(top: 0, left: view.safeAreaInsets.left, bottom: 0, right: view.safeAreaInsets.right))
        // Not in the fold.
        let middle = stage?.look.fold.map { wide.minX + $0 / 2 } ?? wide.midX
        dots.frame = CGRect(x: middle - d.width / 2, y: view.bounds.height - d.height, width: d.width, height: d.height)
        guard view.bounds.size != size, view.bounds.width > 0 else { return }
        let at = current
        size = view.bounds.size
        layout.itemSize = size
        pages.frame = view.bounds
        layout.invalidateLayout()
        pages.layoutIfNeeded()
        go(to: at ?? start)
    }

    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); breathe(); sharpen() }

    private var count: Int { items.count > 1 ? items.count * Self.rounds : items.count }
    private var start: Int { items.count > 1 ? items.count * Self.rounds / 2 : 0 }
    private var current: Int? { size.width > 0 && count > 0 ? Int((pages.contentOffset.x / size.width).rounded()) : nil }

    private func go(to n: Int) {
        guard size.width > 0, count > 0 else { return }
        pages.contentOffset = CGPoint(x: CGFloat(min(max(0, n), count - 1)) * size.width, y: 0)
        // The cell that is there now may have been far away before.
        pages.layoutIfNeeded()
        settle()
    }

    func take(_ new: HeroStage) {
        let old = items, at = current, look = stage?.look
        stage = new
        wait(new)
        if turned.count != new.items.count { turned.count = new.items.count }
        guard isViewLoaded else { return }
        if old.map(\.id) != new.items.map(\.id) {
            // The page that is open stays open, wherever it stands now.
            let id = at.flatMap { old.isEmpty || !isTouched ? nil : old[$0 % old.count].id }
            shown = -1
            pages.reloadData()
            pages.layoutIfNeeded()
            go(to: start + (new.items.firstIndex { $0.id == id } ?? 0))
        } else if old != new.items || look != new.look {
            func again() { for c in pages.visibleCells { if let c = c as? HeroCell, let at = pages.indexPath(for: c) { fill(c, at.item) } } }
            if look != new.look { view.setNeedsLayout() }
            if look?.fold != new.look.fold, view.window != nil {
                UIView.animate(withDuration: Motion.isReduced ? 0.18 : 0.4, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { again(); self.view.layoutIfNeeded() }
            } else { again() }
        }
    }

    private func wait(_ s: HeroStage) {
        loadViewIfNeeded()
        guard s.isWaiting else {
            guard let b = bones else { return }
            bones = nil
            UIView.animate(withDuration: 0.3) { b.alpha = 0 } completion: { _ in b.removeFromSuperview() }
            return
        }
        guard bones == nil else { return }
        let b = UIHostingConfiguration { HeroBones(look: s.look).ignoresSafeArea() }.margins(.all, 0).makeContentView()
        b.backgroundColor = .clear
        b.isUserInteractionEnabled = false
        b.frame = view.bounds
        b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(b)
        bones = b
    }

    func turn(by n: Int) {
        guard let c = current, count > 1 else { return }
        pages.setContentOffset(CGPoint(x: CGFloat(c + n) * size.width, y: 0), animated: !Motion.isReduced)
    }

    // MARK: Pages

    func collectionView(_ v: UICollectionView, numberOfItemsInSection s: Int) -> Int { count }
    func collectionView(_ v: UICollectionView, cellForItemAt at: IndexPath) -> UICollectionViewCell {
        let c = v.dequeueReusableCell(withReuseIdentifier: "hero", for: at) as! HeroCell
        fill(c, at.item)
        return c
    }
    private func fill(_ c: HeroCell, _ n: Int) {
        let i = items[n % items.count]
        c.show(i, words: stage?.words(i) ?? AnyView(EmptyView()))
    }
    func collectionView(_ v: UICollectionView, didSelectItemAt at: IndexPath) { stage?.open(items[at.item % items.count]) }

    // MARK: Movement

    func scrollViewDidScroll(_ s: UIScrollView) { arrange() }
    func scrollViewWillBeginDragging(_ s: UIScrollView) { isTouched = true }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { settle() }
    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { settle() }

    func collectionView(_ v: UICollectionView, willDisplay c: UICollectionViewCell, forItemAt at: IndexPath) { (c as? HeroCell).map(place) }
    private func place(_ c: HeroCell) {
        guard size.width > 0 else { return }
        c.place((c.frame.minX - pages.contentOffset.x) / size.width, pull: pull, still: Motion.isReduced)
    }

    private func arrange() {
        guard size.width > 0 else { return }
        for case let c as HeroCell in pages.visibleCells { place(c) }
        if let n = current, count > 0, n % items.count != shown { shown = n % items.count; let k = shown; Task { self.turned.index = k } }
    }

    private func settle() {
        guard let n = current, count > 0 else { return }
        // Far from both ends again, where the same page stands.
        if items.count > 1, abs(n - start) > items.count * 20 {
            pages.contentOffset.x = CGFloat(start + n % items.count) * size.width
            pages.layoutIfNeeded()
        }
        arrange()
        breathe()
        sharpen()
    }

    /// Our own matching keeps small pictures. The large one is some megabytes:
    /// it is fetched for the page that rests alone, once, and never while films
    /// are being matched, which it held up to twice as long.
    private var sharpening: Task<Void, Never>?
    private var large: [String: String] = [:]
    private func sharpen() {
        sharpening?.cancel()
        guard let n = current, count > 0, case let i = items[n % items.count], !i.sharp.isEmpty else { return }
        sharpening = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            while MetaStore.shared.status.running, !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
            guard !Task.isCancelled, let self, view.window != nil else { return }
            if large[i.sharp] == nil { large[i.sharp] = (try? await Backend.shared.metaBackdrop(i.sharp)) ?? "" }
            guard !Task.isCancelled, let big = large[i.sharp], !big.isEmpty, big != i.image else { return }
            for case let c as HeroCell in pages.visibleCells where pages.indexPath(for: c).map({ $0.item % self.items.count }) == n % max(1, items.count) { await c.sharpen(i, big) }
        }
    }

    private func breathe() {
        for case let c as HeroCell in pages?.visibleCells ?? [] { c.breathes(!Motion.isReduced && abs(c.frame.minX - pages.contentOffset.x) < 1) }
    }
}

private final class HeroCell: UICollectionViewCell {
    private let window_ = UIView(), mover = UIView(), picture = UIImageView(), shade = CAGradientLayer()
    /// The same picture out of focus, more of it the further down; and all of
    /// it goes over into the page's own ground.
    private let haze = UIImageView(), hazeEdge = CAGradientLayer(), melt = CAGradientLayer()
    private var words: (UIView & UIContentView)?
    private var loading: Task<Void, Never>?
    private var image = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        window_.clipsToBounds = true
        picture.contentMode = .scaleAspectFill
        contentView.addSubview(window_)
        window_.addSubview(mover)
        mover.addSubview(picture)
        haze.contentMode = .scaleAspectFill
        haze.clipsToBounds = true
        hazeEdge.colors = [UIColor.clear, .clear, .black, .black].map(\.cgColor)
        hazeEdge.locations = [0, 0.4, 0.68, 1]
        haze.layer.mask = hazeEdge
        picture.addSubview(haze)
        shade.colors = [UIColor.black.withAlphaComponent(0.34), .clear].map(\.cgColor)
        shade.locations = [0, 0.2]
        window_.layer.addSublayer(shade)
        window_.layer.mask = melt
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (c: HeroCell, _) in c.blend() }
        blend()
        isAccessibilityElement = false
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Dark words on a light page need its ground sooner than white ones on a dark one.
    private func blend() {
        let light = traitCollection.userInterfaceStyle != .dark
        let stops: [(CGFloat, CGFloat)] = light ? [(0, 1), (0.36, 1), (0.48, 0.84), (0.58, 0.56), (0.68, 0.26), (0.78, 0.1), (0.9, 0.02), (1, 0)]
            : [(0, 1), (0.36, 1), (0.5, 0.78), (0.62, 0.45), (0.74, 0.22), (0.86, 0.08), (1, 0)]
        CATransaction.begin(); CATransaction.setDisableActions(true)
        melt.colors = stops.map { UIColor.black.withAlphaComponent($0.1).cgColor }
        melt.locations = stops.map { NSNumber(value: Double($0.0)) }
        CATransaction.commit()
    }

    /// The picture and what it looks like out of focus.
    private func put(_ i: UIImage?) {
        picture.image = i
        haze.image = i.flatMap { Haze.shared.of($0) }
    }

    func show(_ i: HeroItem, words view: AnyView) {
        let c = UIHostingConfiguration { view.ignoresSafeArea() }.margins(.all, 0)
        if let words { words.configuration = c } else {
            let w = c.makeContentView()
            w.backgroundColor = .clear
            contentView.addSubview(w)
            words = w
        }
        setNeedsLayout()
        guard i.image != image else { return }
        image = i.image
        loading?.cancel()
        put(ImageStore.shared.cached(i.image)?.image)
        guard picture.image == nil else { return }
        loading = Task { [weak self] in
            let e = await ImageStore.shared.load(i.image, pixels: 1800)
            guard !Task.isCancelled, let self else { return }
            // Not to be had just now: asked for again when the page is shown again.
            guard let e else { image = ""; return }
            UIView.transition(with: picture, duration: 0.35, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.put(e.image) }
        }
    }

    /// The large picture in the small one's place.
    func sharpen(_ i: HeroItem, _ big: String) async {
        guard let e = await ImageStore.shared.load(big, pixels: 2640), image == i.image else { return }
        UIView.transition(with: picture, duration: 0.35, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.put(e.image) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Size and middle, not the frame: they hold while a page is moved aside
        // or pulled, too, when the screen gets another size just then.
        let all = CGRect(origin: .zero, size: contentView.bounds.size), middle = CGPoint(x: all.midX, y: all.midY)
        for v in [words as UIView?, window_, mover, picture].compactMap({ $0 }) { v.bounds = all; v.center = middle }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        haze.frame = picture.bounds
        for l in [shade, melt, hazeEdge] { l.frame = all }
        CATransaction.commit()
    }

    /// `d`: pages away from the middle, -1 left to 1 right.
    func place(_ d: CGFloat, pull: CGFloat, still: Bool) {
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        let far = min(1, abs(d))
        // The one that goes stays behind, the one that comes slides over it.
        mover.transform = still ? .identity : CGAffineTransform(translationX: -d * w * 0.42, y: 0).scaledBy(x: 1 + far * 0.12, y: 1 + far * 0.12)
        if pull > 0 {
            let k = 1 + pull / h
            window_.transform = CGAffineTransform(translationX: 0, y: -pull / 2).scaledBy(x: k, y: k)
        } else { window_.transform = CGAffineTransform(translationX: 0, y: -pull * 0.35) }
        words?.alpha = max(0, 1 - far * 1.7) * (pull < 0 ? max(0, 1 + pull / (h * 0.62)) : 1)
        words?.transform = still ? .identity : CGAffineTransform(translationX: d * w * 0.22, y: 0)
    }

    func breathes(_ on: Bool) {
        let running = picture.layer.animation(forKey: "breath") != nil
        guard on != running else { return }
        if on {
            let a = CABasicAnimation(keyPath: "transform.scale")
            (a.fromValue, a.toValue, a.duration, a.autoreverses, a.repeatCount) = (1, 1.075, 16, true, .infinity)
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.layer.add(a, forKey: "breath")
        } else {
            // From where it is, not in a jump.
            let now = picture.layer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat ?? 1
            picture.layer.removeAnimation(forKey: "breath")
            let a = CABasicAnimation(keyPath: "transform.scale")
            (a.fromValue, a.toValue, a.duration) = (now, 1, 0.6)
            picture.layer.add(a, forKey: "rest")
        }
    }

    override func prepareForReuse() { super.prepareForReuse(); picture.layer.removeAllAnimations() }
}

/// Pictures out of focus: made once, very small, and drawn large.
final class Haze {
    static let shared = Haze()
    private let made = NSCache<UIImage, UIImage>()
    private let context = CIContext(options: [.cacheIntermediates: false])

    init() { made.countLimit = 24 }

    func of(_ i: UIImage) -> UIImage? {
        if let h = made.object(forKey: i) { return h }
        guard let cg = i.cgImage else { return nil }
        let k = 120 / CGFloat(max(cg.width, cg.height)), small = CIImage(cgImage: cg).transformed(by: .init(scaleX: k, y: k)), all = small.extent.integral
        guard let out = context.createCGImage(small.clampedToExtent().applyingGaussianBlur(sigma: 3.2).cropped(to: all), from: all) else { return nil }
        let h = UIImage(cgImage: out)
        made.setObject(h, forKey: i)
        return h
    }
}

/// Where the hero's picture and words will be.
private struct HeroBones: View {
    let look: HeroStage.Look
    var body: some View {
        let side: HorizontalAlignment = look.isWide ? .leading : .center
        ZStack(alignment: look.isWide ? .bottomLeading : .bottom) {
            LinearGradient(stops: [.init(color: .control, location: 0), .init(color: .control, location: 0.36), .init(color: .control.opacity(0.4), location: 0.66), .init(color: .control.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: side, spacing: 10) {
                Bone(width: 210, height: 58, radius: 12).padding(.bottom, 4)
                Bone(width: 190, height: 12)
                Bone(width: 290, height: 11)
                Bone(width: 220, height: 11)
                Bone(width: 118, height: 46, radius: 23).padding(.top, 6)
            }
            .padding(.leading, (look.isWide ? 40 : 0) + look.side.leading).padding(.trailing, look.side.trailing).padding(.bottom, 44)
        }
        .modifier(Breathing())
        .accessibilityHidden(true)
    }
}
