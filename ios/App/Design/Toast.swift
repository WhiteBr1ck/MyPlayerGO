import SwiftUI
import UIKit

/// A short word at the top of the screen, above sheets and the player:
/// `Toast.show(L("common.copied"), icon: .check)`.
@Observable
final class Toast {
    static let shared = Toast()

    struct Message: Equatable { let id = UUID(); var text: String; var icon: IconName?; var isError = false }

    private(set) var message: Message?
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var window: UIWindow?

    static func show(_ text: String, icon: IconName? = nil) { shared.present(.init(text: text, icon: icon)) }
    static func error(_ text: String) { Haptics.error(); shared.present(.init(text: text, icon: .circleAlert, isError: true)) }

    private func present(_ m: Message) {
        openWindow()
        hiding?.cancel()
        withMotion(.layout) { message = m }
        UIAccessibility.post(notification: .announcement, argument: m.text)
        hiding = Task {
            try? await Task.sleep(for: .seconds(m.isError ? 4 : 2.2))
            guard !Task.isCancelled else { return }
            withMotion(.layout) { message = nil }
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            window?.isHidden = true
            window = nil
        }
    }

    private func openWindow() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard window == nil, let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .statusBar
        w.isUserInteractionEnabled = false
        w.overrideUserInterfaceStyle = scene.keyWindow?.overrideUserInterfaceStyle ?? .unspecified
        let host = UIHostingController(rootView: ToastView())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        window = w
    }
}

private struct ToastView: View {
    private let toast = Toast.shared
    var body: some View {
        VStack {
            if let m = toast.message { ToastCapsule(message: m).id(m.id).blurFade() }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.top, 6)
        .frame(maxWidth: .infinity)
    }
}

struct ToastCapsule: View {
    let message: Toast.Message
    var body: some View {
        HStack(spacing: 8) {
            if let i = message.icon { Icon(i, size: 20).foregroundStyle(message.isError ? .bad : .ink1) }
            Text(verbatim: message.text).font(.system(.subheadline, weight: .medium)).foregroundStyle(.ink1).lineLimit(3)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .frame(maxWidth: 480)
    }
}
