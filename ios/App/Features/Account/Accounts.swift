import Observation
import SwiftUI
import UIKit

/// 账号: who uses the app, and the folder their records sync through. The
/// data is `AppModel`'s (`profiles`, `profile`); this is what one does with it.
@Observable
final class Accounts {
    static let shared = Accounts()

    var isSyncing: Bool { running > 0 }
    private var running = 0
    /// A sync nobody asked for failed, perhaps cut off by a change of network,
    /// and is tried again soon: until then its error isn't shown.
    private(set) var isRetrying = false
    /// The account being switched to.
    private(set) var switchingTo: String?

    @ObservationIgnored private var model: AppModel { .shared }
    @ObservationIgnored private var leftAt: Date?
    /// The syncs that nobody asked for: one runs, at most one waits.
    @ObservationIgnored private var trip: Task<Void, Never>?
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var waits: [Task<Void, Never>] = []
    @ObservationIgnored private var time = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var retry: Task<Void, Never>?

    init() {
        if let p = model.profile { synced(p) }
        Task { [weak self] in
            for await s in Backend.shared.events(API.Events.accountSynced) {
                guard let self, let p = s.profiles.first(where: { $0.id == self.model.activeProfileId }) else { continue }
                synced(p)
            }
        }
    }

    /// What the page says went wrong with the last sync.
    func error(of p: API.LocalProfile) -> String { isSyncing || isRetrying ? "" : p.syncError }

    private func synced(_ p: API.LocalProfile) {
        guard !p.syncError.isEmpty, asked == 0, syncsByItself, tries < 2 else {
            if p.syncError.isEmpty { tries = 0 }
            withMotion(.quick) { isRetrying = false }
            return
        }
        guard retry == nil else { return }
        tries += 1
        isRetrying = true
        retry = Task {
            try? await Task.sleep(for: .seconds(tries == 1 ? 4 : 30))
            retry = nil
            syncSoon(after: [])
        }
    }

    // MARK: Changing

    func create(_ p: API.LocalProfile, isFirst: Bool, copiesSettings: Bool) async throws {
        await model.saveNow()
        if isFirst { model.receive(try await Backend.shared.accountNameDefault(p)) } else {
            model.receive(try await Backend.shared.accountCreate(p, copyPrefs: copiesSettings))
            // The desktop's default is light; a phone follows the system.
            if !copiesSettings { model.settings.theme = "system"; await model.saveNow() }
        }
    }

    /// Name, avatar, signature and 自动同步 of the active account.
    func update(_ change: (inout API.LocalProfile) -> Void) async throws {
        var all = model.profiles
        guard let i = all.firstIndex(where: { $0.id == model.activeProfileId }) else { return }
        change(&all[i])
        try await Backend.shared.saveProfiles(all, activeID: model.activeProfileId)
        await model.refresh()
    }

    func use(_ id: String) async {
        guard id != model.activeProfileId, switchingTo == nil else { return }
        withMotion(.quick) { switchingTo = id }
        defer { withMotion(.quick) { switchingTo = nil } }
        await model.saveNow()
        do {
            let s = try await Backend.shared.accountSwitch(id)
            withMotion(.layout) { model.receive(s) }
            await model.refreshLive()
            Haptics.success()
        } catch { Toast.error(error.localizedDescription) }
    }

    func remove(_ id: String, withCloud: Bool) async throws {
        await model.saveNow()
        let s = try await Backend.shared.accountRemove(id, deleteCloud: withCloud)
        withMotion(.layout) { model.receive(s) }
        await model.refreshLive()
    }

    // MARK: Syncing

    /// 立即同步. The backend lets one sync run at a time; another one waits for it.
    func syncNow() async throws {
        asked += 1
        defer { asked -= 1 }
        try await sync()
    }

    private func sync() async throws {
        await model.saveNow()
        withMotion(.quick) { running += 1 }
        defer { withMotion(.quick) { running -= 1 } }
        do { try await Backend.shared.accountSyncNow() } catch { await model.refresh(); throw error }
        await model.refresh()
        await model.refreshLive()
    }

    private var syncsByItself: Bool { model.settings.accountEnabled && model.profile?.isCloud == true && model.profile?.autoSyncOff == false }

    /// The app has left the screen (not only Control Center or a call): once
    /// `work` is done, the position of the film among it, the account syncs, as
    /// when the desktop app quits. iOS gives it some seconds. Out of time the
    /// account's file is as it was: it is written aside and then renamed.
    func leaving(after work: [Task<Void, Never>]) {
        leftAt = .now
        guard syncsByItself else { return }
        if time == .invalid { time = UIApplication.shared.beginBackgroundTask(withName: "account-sync") { [weak self] in self?.endTime() } }
        syncSoon(after: work)
    }

    /// Back after a while: what other devices did meanwhile. `ready` drops the
    /// connections from before; a sync beside it would be cut off.
    func cameBack(after ready: Task<Void, Never>) {
        guard let left = leftAt else { return }
        leftAt = nil
        guard syncsByItself, -left.timeIntervalSinceNow > 60 else { return }
        syncSoon(after: [ready])
    }

    private func syncSoon(after work: [Task<Void, Never>]) {
        isWanted = true
        waits += work
        guard trip == nil else { return }
        trip = Task {
            while isWanted {
                isWanted = false
                let before = waits
                waits = []
                for t in before { await t.value }
                // How it went is on the account.
                try? await sync()
            }
            trip = nil
            endTime()
        }
    }

    private func endTime() {
        guard time != .invalid else { return }
        UIApplication.shared.endBackgroundTask(time)
        time = .invalid
    }
}

extension API.LocalProfile {
    var hasSyncLocation: Bool { !syncServerId.isEmpty || !syncHost.isEmpty }
    /// Synced through a folder.
    var isCloud: Bool { syncEnabled && hasSyncLocation }
    /// The desktop's name for the account nobody named.
    var isUnnamed: Bool { name.isEmpty || name == "本地档案" }
    var shownName: String { isUnnamed ? (username.isEmpty ? L("account.defaultProfileName") : username) : name }

    /// When it last synced; nil: never.
    var syncedAt: String? {
        if lastSynced.isEmpty || lastSynced == "未启用" { return nil }
        let f = DateFormatter()
        (f.locale, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd HH:mm")
        guard let d = f.date(from: lastSynced) else { return lastSynced }
        if Calendar.current.isDateInToday(d) { return LiveTime.day(d) + " " + LiveTime.clock(d.ms) }
        return lastSynced
    }

    /// Only the folder, for asking the backend about it.
    init(server: String, folder: String) {
        self.init()
        syncServerId = server
        syncFolder = folder
    }

    init(_ r: API.RemoteAccount) {
        self.init()
        (id, username, name, emoji, avatar, signature) = (r.id, r.username, r.name, r.emoji, r.avatar, r.signature)
        initials = String(r.name.prefix(1)).uppercased()
    }
}

enum AccountText {
    /// "NAS › /MyPlayerGO", or the address of an older WebDAV location.
    static func location(_ p: API.LocalProfile, _ servers: [API.MountServer]) -> String {
        if !p.syncServerId.isEmpty {
            let name = servers.first { $0.id == p.syncServerId }?.displayName ?? p.syncServerId
            return name + " › /" + p.syncFolder.trimmingCharacters(in: ["/"])
        }
        return p.syncTarget
    }

    /// Letters, digits, - and _, as the backend keeps a 用户名.
    static func username(_ s: String) -> String {
        let runs = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"[^\p{L}\p{N}_-]+"#, with: "_", options: .regularExpression)
        return String(runs.prefix(40)).trimmingCharacters(in: ["_", "-"])
    }

    static let emoji = ["🦦", "🐋", "🎞️", "🍿", "🐈", "🧳", "🍊", "🦊", "🐧", "🦉", "🌙", "🌿", "🎧", "🪐", "🐳", "🌻"]

    /// A friendly name and its picture, as on the desktop.
    static func random() -> (name: String, emoji: String) {
        let i = Int.random(in: 0..<10)
        return (L("account.randomAdj.\(Int.random(in: 0..<10))") + L("account.randomNoun.\(i)"), emoji[i])
    }

    /// The desktop's avatars: a small square JPEG in the data itself.
    static func avatar(_ data: Data) -> String? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let side: CGFloat = 192, scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        return small.jpegData(compressionQuality: 0.86).map { "data:image/jpeg;base64," + $0.base64EncodedString() }
    }
}
