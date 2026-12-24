import SwiftUI
import UIKit

/// The film's picture and nothing else. It is transparent until there is one, so what
/// lies behind it (a poster, black) stays until then.
public struct PlayerSurface: UIViewRepresentable {
    private let engine: any PlaybackEngine

    public init(engine: any PlaybackEngine) { self.engine = engine }

    public func makeUIView(context: Context) -> PlayerSurfaceView {
        let view = PlayerSurfaceView()
        view.connect(to: engine)
        return view
    }

    public func updateUIView(_ view: PlayerSurfaceView, context: Context) {
        view.connect(to: engine)
    }

    public static func dismantleUIView(_ view: PlayerSurfaceView, coordinator: ()) {
        view.connect(to: nil)
    }
}

/// The view behind `PlayerSurface`, for UIKit.
@MainActor
public final class PlayerSurfaceView: UIView {
    private weak var engine: (any PlaybackEngine)?
    /// Put here by the engine.
    private(set) var content: UIView?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func connect(to engine: (any PlaybackEngine)?) {
        guard engine !== self.engine else { return }
        self.engine?.detach(self)
        self.engine = engine
        engine?.attach(self)
    }

    func setContent(_ view: UIView?, visible: Bool) {
        guard view !== content else { return }
        content?.removeFromSuperview()
        content = view
        guard let view else { return }
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.alpha = visible ? 1 : 0
        addSubview(view)
    }

    func setPictureVisible(_ visible: Bool) {
        guard let content, content.alpha != (visible ? 1 : 0) else { return }
        if visible {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { content.alpha = 1 }
        } else {
            content.layer.removeAllAnimations()
            content.alpha = 0
        }
    }
}
