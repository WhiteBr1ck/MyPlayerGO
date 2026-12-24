import PlayerEngine
import SwiftUI

/// The menu bar of an iPad, and the keys of a keyboard. The player has plain
/// keys of its own while it covers the screen (PlayerCover).
struct AppCommands: Commands {
    let model: AppModel
    let router: Router
    /// nil until the backend has started.
    let session: PlayerSession?

    private var isReady: Bool { session != nil }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button(L("common.settings")) { leave(); router.openSettings() }.keyboardShortcut(",").disabled(!isReady)
        }
        CommandGroup(replacing: .newItem) {
            Button(L("sources.add")) { leave(); router.showsSettings = false; router.sheet = .addServer }.keyboardShortcut("n").disabled(!isReady)
        }
        CommandGroup(replacing: .printItem) {}
        CommandMenu(L("menu.go")) {
            // The numbers follow the tabs that are there.
            ForEach(Array(tabs.enumerated()), id: \.element.0) { i, t in
                Button(t.1) { leave(); if router.tab == t.0 { router.go(t.0) } else { router.show(t.0) } }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            .disabled(!isReady)
            Divider()
            // Here, not in the group of text editing: that one brings the
            // system's Find along, which takes the key.
            Button(L("common.search")) { leave(); router.go(.search) }.keyboardShortcut("f").disabled(!isReady || !shows(.search))
            Button(L("nav.history")) { leave(); router.go(.library, .history) }.keyboardShortcut("y").disabled(!isReady)
            Button(L("nav.favorites")) { leave(); router.go(.library, .favorites) }.disabled(!isReady)
            Button(L("nav.downloads")) { leave(); router.go(.library, .downloads) }.keyboardShortcut("j", modifiers: [.command, .shift]).disabled(!isReady)
        }
        CommandMenu(L("menu.playback")) { PlaybackCommands(session: session, model: model) }
    }

    private var tabs: [(AppTab, String)] {
        [(.home, L("shell.home")), (.library, L("shell.mine")), (.files, L("common.library")), (.live, L("shell.live")), (.search, L("common.search"))].filter { shows($0.0) }
    }

    private func shows(_ t: AppTab) -> Bool { Screens.shown.contains(t) && (t != .live || model.hasLiveSources) }

    /// Out of the way: what plays goes on in the small player.
    private func leave() { if session?.isPresented == true { session?.isPresented = false } }
}

private struct PlaybackCommands: View {
    let session: PlayerSession?
    let model: AppModel
    private let router = Router.shared

    var body: some View {
        let s = session, plays = s?.isActive == true, live = s?.kind == .live
        Button(L(s?.engine.wantsToPlay == true && plays ? "common.pause" : "common.play")) { if plays { s?.engine.togglePlayPause() } else { router.playAsked += 1 } }.keyboardShortcut("p").disabled(!plays && router.pagesToPlay == 0)
        Button(L("player.seekForward", ["sec": forward])) { skip(Double(forward)) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(!plays || live)
        Button(L("player.seekBack", ["sec": back])) { skip(-Double(back)) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(!plays || live)
        Divider()
        Button(L(live ? "iptv.player.nextChannel" : "common.next")) { live ? s?.stepChannel(1) : s?.playNext() }.keyboardShortcut(.rightArrow).disabled(!plays || (!live && s?.queue.next == nil))
        Button(L(live ? "iptv.player.prevChannel" : "common.previous")) { live ? s?.stepChannel(-1) : s?.playPrevious() }.keyboardShortcut(.leftArrow).disabled(!plays || (!live && s?.queue.previous == nil))
        Divider()
        Button(L("menu.showPlayer")) { s?.isPresented = true }.keyboardShortcut("l").disabled(!plays || s?.isPresented == true)
        Button(L("menu.stop")) { s?.close() }.keyboardShortcut(".").disabled(!plays)
    }

    private var forward: Int { max(5, model.settings.seekForwardSec) }
    private var back: Int { max(5, model.settings.seekBackSec) }
    private func skip(_ seconds: Double) { if let e = session?.engine { Task { await e.skip(by: seconds) } } }
}

private extension Router {
    /// A tab as it was left.
    func show(_ t: AppTab) { showsSettings = false; sheet = nil; if isShown(t) { tab = t } }
}
