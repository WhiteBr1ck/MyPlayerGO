import PlayerEngine
import SwiftUI

struct AudioCard: View {
    let ui: PlayerUI
    @Namespace private var space
    var body: some View {
        let e = ui.engine
        VStack(spacing: 0) {
            CardTitle(title: L("player.cards.audio"))
            VStack(spacing: 2) {
                ForEach(e.audioTracks) { t in
                    CardRow(title: PlayerText.name(t), details: PlayerText.details(t), isOn: t.id == e.selectedAudioTrack, space: space) {
                        e.selectAudioTrack(t.id)
                        ui.session.rememberTracks()
                    }
                }
            }
            .padding(.horizontal, 8)
            CardLine()
            DelayStepper(title: L("player.delay.label"), value: e.audioDelay, step: 0.05, range: -2...2) { e.audioDelay = $0; ui.session.rememberTracks() }
                .padding(.bottom, 10)
        }
    }
}
