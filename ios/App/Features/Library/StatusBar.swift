import ObjectiveC
import SwiftUI
import UIKit

extension View {
    /// White time and battery while this page shows: for artwork that runs under
    /// them. Without a word from the app iOS writes in black over a bright
    /// picture as long as the app is light, and `toolbarColorScheme` doesn't get
    /// as far as the status bar when the bar has no background.
    func lightStatusBar(_ on: Bool = true) -> some View {
        background { StatusBarPage(isLight: on).frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

private struct StatusBarPage: UIViewControllerRepresentable {
    let isLight: Bool
    func makeUIViewController(context: Context) -> Page { Page() }
    func updateUIViewController(_ page: Page, context: Context) { page.isLight = isLight }

    /// Knows when the page comes and goes, a half-way swipe back included.
    final class Page: UIViewController {
        var isLight = false { didSet { if isLight != oldValue { tell() } } }
        private var isShown = false

        override func viewDidLoad() { super.viewDidLoad(); view.isUserInteractionEnabled = false }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); isShown = true; tell() }
        // The page that comes has its say after the one that goes.
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); if isLight { style(.default) }; isShown = false }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); tell() }

        private func tell() { if isShown { style(isLight ? .black : .default) } }
        private func style(_ s: UIBarStyle) {
            guard let n = navigationController, n.navigationBar.barStyle != s else { return }
            Self.teach(type(of: n))
            n.navigationBar.barStyle = s
            UIView.animate(withDuration: 0.25) { n.setNeedsStatusBarAppearanceUpdate() }
        }

        private static var taught = Set<ObjectIdentifier>()

        /// The navigation controller answers for its pages. UIKit's goes by the
        /// style of its bar (black: white letters), SwiftUI's forgot to: it says
        /// `default` whatever the bar is (seen on iOS 27.2). It learns it here.
        private static func teach(_ c: UINavigationController.Type) {
            let name = #selector(getter: UIViewController.preferredStatusBarStyle)
            guard taught.insert(ObjectIdentifier(c)).inserted, let method = class_getInstanceMethod(c, name) else { return }
            typealias Getter = @convention(c) (UIViewController, Selector) -> UIStatusBarStyle
            let old = unsafeBitCast(method_getImplementation(method), to: Getter.self)
            let new: @convention(block) (UIViewController) -> UIStatusBarStyle = { me in
                (me as? UINavigationController)?.navigationBar.barStyle == .black ? .lightContent : old(me, name)
            }
            class_replaceMethod(c, name, imp_implementationWithBlock(new), method_getTypeEncoding(method))
        }
    }
}
