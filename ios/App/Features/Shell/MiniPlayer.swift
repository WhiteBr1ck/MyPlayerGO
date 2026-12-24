import PlayerEngine
import SwiftUI

/// The bar above the tabs while something plays (`ShellTabs` holds it).
struct MiniPlayer: View {
    @Environment(PlayerSession.self) private var session
    @Environment(MiniPlace.self) private var place
    @Environment(\.accent) private var accent

    /// How far a finger has pushed it aside.
    @State private var pull: CGFloat = 0
    @State private var length: CGFloat = 320
    /// On its way out: nothing of it comes back while the bar goes.
    @State private var isGone = false

    private func close() {
        Haptics.tap()
        place.leave?()
        withAnimation(.easeOut(duration: 0.12)) { isGone = true } completion: { withMotion(.layout) { session.close() } }
    }

    private var subtitle: String {
        if session.problem != nil { return L("shell.playbackFailed") }
        guard let i = session.item else { return "" }
        return [i.originalTitle, i.episodeLabel].filter { !$0.isEmpty && $0 != session.title }.joined(separator: "  ")
    }

    var body: some View {
        let inline = place.isInline
        HStack(spacing: 12) {
            Button { session.isPresented = true } label: {
                HStack(spacing: 10) {
                    RemoteImage(session.item?.posterUrl, icon: session.kind == .audio ? .music : session.kind == .live ? .live : .film)
                        .frame(width: inline ? 26 : 34, height: inline ? 26 : 34)
                        .clipShape(.rect(cornerRadius: 7))
                        .playerMiniArtwork()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: session.title).font(.system(.footnote, weight: .semibold)).foregroundStyle(.primary)
                        if !inline, !subtitle.isEmpty { Text(verbatim: subtitle).font(.caption2).foregroundStyle(.secondary) }
                        if !inline, session.kind != .live { MiniProgress(session: session).padding(.top, 4) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.title).accessibilityIdentifier("mini.open")
            Button { session.engine.togglePlayPause() } label: {
                ZStack {
                    if session.isOpening { Spinner(size: 20).blurFade() }
                    else { Icon(session.engine.wantsToPlay ? .pause : .play, style: .solid, size: 26).blurFade() }
                }
                .frame(width: 36, height: 36).contentShape(.rect)
            }
            .buttonStyle(PressStyle(scale: 0.88))
            .accessibilityLabel(L(session.engine.wantsToPlay ? "common.pause" : "common.play"))
            if !inline, session.queue.next != nil {
                    Button { session.playNext() } label: { Icon(.skipForward, style: .solid, size: 24).frame(width: 36, height: 36).contentShape(.rect) }
                        .buttonStyle(PressStyle(scale: 0.88)).accessibilityLabel(L("common.next"))
            }
            // Also in the narrow bar: there is always a way to be rid of it.
            Button { close() } label: { Icon(.x, size: inline ? 19 : 22).frame(width: inline ? 30 : 36, height: 36).contentShape(.rect) }
                .buttonStyle(PressStyle(scale: 0.88)).accessibilityLabel(L("common.close")).accessibilityIdentifier("mini.close")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(.primary)
        .padding(.leading, inline ? 8 : 10).padding(.trailing, 8)
        .contentShape(.rect)
        .offset(x: pull).opacity(isGone ? 0 : 1 - min(1, abs(pull) / 260))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { length = $0 }
        // To either side, and it is gone.
        .highPriorityGesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { g in
                let x = g.translation.width
                // Once it moves aside it follows the finger, wherever that goes.
                if pull != 0 || abs(x) > abs(g.translation.height) { pull = x }
            }
            .onEnded { g in
                let far = g.predictedEndTranslation.width
                guard pull != 0, abs(pull) > length * 0.3 || abs(far) > length * 0.6 && far * pull > 0 else { withMotion(.quick) { pull = 0 }; return }
                Haptics.tap()
                place.leave?()
                withAnimation(.easeOut(duration: 0.16)) { pull = pull > 0 ? length : -length; isGone = true } completion: { withMotion(.layout) { session.close() } }
            })
        .accessibilityAction(named: L("common.close")) { close() }
        // Another one; without any it stays where it went.
        .onChange(of: session.item?.id) { _, new in if new != nil { pull = 0; isGone = false } }
    }
}

/// Alone, so that only this line is drawn as time goes by.
private struct MiniProgress: View {
    let session: PlayerSession
    var body: some View {
        let t = session.engine.timeline
        GeometryReader { g in
            Capsule().fill(.primary.opacity(0.16))
                .overlay(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.75)).frame(width: t.duration > 0 ? g.size.width * min(1, max(0, t.position / t.duration)) : 0)
                }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}
