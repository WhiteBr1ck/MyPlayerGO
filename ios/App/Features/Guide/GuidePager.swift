import SwiftUI
import UIKit

/// The steps side by side in a scroll view of UIKit: it follows the finger, and
/// when the screen turns or unfolds the same step stands in its place in the
/// same moment. SwiftUI's lands between two of them then (iOS 27.2).
struct GuidePager<Content: View>: UIViewControllerRepresentable {
    let flow: GuideFlow
    /// All steps beside each other, each as wide as the pager.
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> GuidePagerController<Content> { GuidePagerController(flow, content) }
    func updateUIViewController(_ c: GuidePagerController<Content>, context: Context) { c.host.rootView = content }
}

final class GuidePagerController<Content: View>: UIViewController, UIScrollViewDelegate {
    let host: UIHostingController<Content>
    private let flow: GuideFlow, scroll = UIScrollView()
    private var pages: Int { GuideFlow.Step.allCases.count }
    private var laidOut = CGSize.zero
    /// The offset is set here, not by a finger.
    private var isSetting = false
    private var slide: (link: CADisplayLink, from: CGFloat, to: CGFloat, start: CFTimeInterval)?
    private let spring = Spring(duration: 0.5, bounce: 0)

    init(_ flow: GuideFlow, _ content: Content) {
        self.flow = flow
        host = UIHostingController(rootView: content)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.backgroundColor = .clear
        scroll.delegate = self
        view.addSubview(scroll)
        // The steps keep clear of the edges by themselves: the ones beside the
        // screen would else be laid out as if it had none.
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        addChild(host)
        scroll.addSubview(host.view)
        host.didMove(toParent: self)
        flow.slide = { [weak self] in self?.go(to: $0) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size != laidOut, size.width > 0 else { return }
        laidOut = size
        stop()
        isSetting = true
        scroll.frame = view.bounds
        scroll.contentSize = CGSize(width: size.width * CGFloat(pages), height: size.height)
        host.view.frame = CGRect(origin: .zero, size: scroll.contentSize)
        scroll.contentOffset = CGPoint(x: size.width * CGFloat(flow.step.rawValue), y: 0)
        isSetting = false
        flow.progress = Double(flow.step.rawValue)
    }

    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); stop() }

    // MARK: A button

    private func go(to step: GuideFlow.Step) {
        stop()
        let width = view.bounds.width, x = width * CGFloat(step.rawValue)
        guard width > 0 else { return }
        if Motion.isReduced {
            UIView.animate(withDuration: 0.14, delay: 0, options: .curveEaseIn) { self.host.view.alpha = 0 } completion: { _ in
                self.set(self.view.bounds.width * CGFloat(self.flow.step.rawValue))
                UIView.animate(withDuration: 0.18, delay: 0, options: .curveEaseOut) { self.host.view.alpha = 1 } completion: { _ in self.flow.settled() }
            }
            return
        }
        // Stops a page that still runs out.
        set(scroll.contentOffset.x)
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        slide = (link, scroll.contentOffset.x, x, 0)
        link.add(to: .main, forMode: .common)
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard var s = slide else { return }
        if s.start == 0 { s.start = link.timestamp; slide = s }
        let way = s.to - s.from, x = spring.value(target: way, time: link.targetTimestamp - s.start)
        if abs(way - x) < 0.3 { stop(); set(s.to); flow.settled() } else { set(s.from + x) }
    }

    private func stop() { slide?.link.invalidate(); slide = nil }

    private func set(_ x: CGFloat) {
        isSetting = true
        scroll.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        isSetting = false
        tell()
    }

    // MARK: A finger, or VoiceOver's scrolling

    func scrollViewWillBeginDragging(_ s: UIScrollView) { stop(); flow.stay() }
    func scrollViewDidScroll(_ s: UIScrollView) {
        guard !isSetting, laidOut.width > 0 else { return }
        tell()
        flow.passed()
    }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { flow.settled() }
    func scrollViewDidEndScrollingAnimation(_ s: UIScrollView) { flow.settled() }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate: Bool) { if !willDecelerate { flow.settled() } }

    private func tell() { flow.progress = min(max(Double(scroll.contentOffset.x / max(1, laidOut.width)), 0), Double(pages - 1)) }
}
