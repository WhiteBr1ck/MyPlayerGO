import SwiftUI

/// The download button of a page: a ring while it comes, a tick once it is here.
struct DownloadDisc: View {
    let item: API.MediaItem
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var asksDelete = false

    var body: some View {
        let d = Downloads.shared.item(for: item)
        Group {
            switch d?.state {
            case nil: RoundButton(.download, L("common.download")) { model.download([item]) }
            case "done": RoundButton(.cloudCheck, L("downloads.downloaded"), isOn: true) { asksDelete = true }
            default:
                RoundButton(d!.isGoing ? .pause : d!.hasFailed ? .rotateCw : .play, L(d!.isGoing ? "downloads.pause" : d!.hasFailed ? "downloads.retry" : "downloads.resume")) { toggle(d!) }
                    .overlay {
                        Circle().trim(from: 0, to: max(0.02, d!.progress)).stroke(.ink1, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)).padding(1).allowsHitTesting(false)
                            .motion(.layout, value: d!.progress)
                    }
                    .accessibilityValue("\(Int(d!.progress * 100)) %")
                    .contextMenu { Button { router.push(.downloads) } label: { Label(L("nav.downloads"), icon: .download) } }
            }
        }
        .motion(.quick, value: d?.state)
        .accessibilityIdentifier("detail.download")
        .confirmationDialog(L("downloads.downloaded"), isPresented: $asksDelete) {
            if let d { Button(L("downloads.delete"), role: .destructive) { run { try await Backend.shared.downloadDelete(d.id) } } }
        }
        .task { if !Downloads.shared.isLoaded { await Downloads.shared.load() } }
    }

    private func toggle(_ d: API.DownloadItem) {
        Haptics.tap()
        run {
            if d.isGoing { try await Backend.shared.downloadPause(d.id) } else { try await Backend.shared.downloadResume(d.id); Downloads.shared.keepGoing() }
        }
    }
    private func run(_ work: @escaping () async throws -> Void) { Task { do { try await work() } catch { Toast.error(error.localizedDescription) } } }
}

extension API.DownloadItem {
    /// It gave up; the backend's word is "failed".
    var hasFailed: Bool { state == "failed" }
}

/// What keeps a download from going on, in the words of the backend: it tries
/// again by itself, or it gave up.
struct DownloadNote: View {
    let item: API.MediaItem
    var body: some View {
        let d = Downloads.shared.item(for: item), text = d?.state == "done" ? "" : d?.error ?? ""
        ZStack {
            if !text.isEmpty {
                if d?.hasFailed == true { ErrorLine(text) } else { Text(verbatim: text).font(.footnote).foregroundStyle(.ink2) }
            }
        }
        .motion(.layout, value: text)
        .accessibilityIdentifier("detail.download.note")
    }
}
