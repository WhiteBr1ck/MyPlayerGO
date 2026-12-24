import SwiftUI

/// 欢迎引导: whether it shows. The backend marks an empty data folder "pending"
/// (`settings.onboarding`), finishing or skipping writes "done"; 设置 › 关于
/// opens it again.
@Observable
final class Guide {
    static let shared = Guide()

    /// The first start: it lies over the app from its first frame on.
    private(set) var isFirst = false
    /// The app's own pages exist. On a first start they are made behind the last
    /// step, so that they stand there finished when the guide goes.
    private(set) var showsApp = true
    /// Opened again from 关于.
    var isReopened = false
    @ObservationIgnored private var isLeaving = false

    private static let begun = "guideBegan"

    /// Once, with the data loaded and before the first page.
    func begin(_ model: AppModel) {
        guard model.settings.onboarding == "pending" else { return }
        #if DEBUG
        if DebugSetup.keepsGuideAway { settle(model); return }
        #endif
        // Versions without a guide left "pending" behind too: who already has
        // something here and never saw the guide doesn't need it. One that was
        // broken off comes again, whatever was added in it.
        if !UserDefaults.standard.bool(forKey: Self.begun), model.hasSomething { settle(model); return }
        UserDefaults.standard.set(true, forKey: Self.begun)
        isFirst = true
        showsApp = false
    }

    /// The last step is there: the app behind it may begin to load.
    func prepareApp() { if !showsApp { showsApp = true } }

    func finish(_ model: AppModel) {
        if isReopened { isReopened = false }
        guard isFirst, !isLeaving else { return }
        isLeaving = true
        settle(model)
        let wasReady = showsApp
        showsApp = true
        Task {
            // The home is laid out, and has asked its servers, before it is seen.
            if !wasReady { try? await Task.sleep(for: .milliseconds(120)) }
            let end = ContinuousClock.now + .milliseconds(900)
            while Self.homeWaits(model), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
            withAnimation(Motion.isReduced ? Motion.fade.animation : .smooth(duration: 0.5)) { isFirst = false }
            isLeaving = false
        }
    }

    private func settle(_ model: AppModel) {
        UserDefaults.standard.removeObject(forKey: Self.begun)
        model.settings.onboarding = "done"
        Task { await model.saveNow() }
    }

    private static func homeWaits(_ model: AppModel) -> Bool {
        guard !model.servers.isEmpty || !model.shortcuts.isEmpty else { return false }
        return !LibraryStore.shared.hasLoaded || model.mediaServers.contains { let h = MediaServers.shared.home($0.id); return h.value == nil && h.error == nil }
    }
}

private extension AppModel {
    /// Anything of the user's own.
    var hasSomething: Bool {
        !servers.isEmpty || !shortcuts.isEmpty || !history.isEmpty || !favoriteIds.isEmpty || !pins.isEmpty || hasLiveSources || settings.accountEnabled || profiles.count > 1
    }
}

/// Where the guide is, and what its steps show.
@Observable
final class GuideFlow {
    enum Step: Int, CaseIterable, Identifiable { case welcome, appearance, account, servers, done; var id: Int { rawValue } }
    enum Sheet: Identifiable, Hashable { case signIn, create, addServer, server(String); var id: Self { self } }

    private(set) var step = Step.welcome
    /// Where the pages stand between the steps, for the dots.
    var progress: Double = 0
    var sheet: Sheet?
    /// From the sheet's coming until it is wholly gone.
    @ObservationIgnored private var isCovered = false
    /// What is there already. It changes when no sheet covers it, so that one sees it come.
    private(set) var account: API.LocalProfile?
    private(set) var servers: [API.MountServer] = []

    @ObservationIgnored private var advancing: Task<Void, Never>?

    func start(_ model: AppModel) { (account, servers) = (model.account, model.servers) }

    // MARK: Going

    /// Moves the pages; the pager's.
    @ObservationIgnored var slide: ((Step) -> Void)?

    func go(_ to: Step) {
        stay()
        guard to != step else { return }
        withMotion(.quick) { step = to }
        slide?(to)
    }
    func next() { if let s = Step(rawValue: step.rawValue + 1) { go(s) } }
    func back() { if let s = Step(rawValue: step.rawValue - 1) { go(s) } }
    /// Nothing goes on by itself any more.
    func stay() { advancing?.cancel(); advancing = nil }

    /// A finger moves the pages: more than half of the next one is there.
    func passed() { if let s = Step(rawValue: Int(progress.rounded())), s != step { withMotion(.quick) { step = s } } }
    /// Making the app takes a moment: not while the pages move.
    func settled() { if step == .done { Guide.shared.prepareApp() } }

    // MARK: What was done

    func show(_ s: Sheet) { stay(); isCovered = true; sheet = s }

    func update(_ model: AppModel) {
        guard !isCovered else { return }
        let account = model.account, servers = model.servers
        if account != self.account || servers != self.servers { withMotion(.layout) { (self.account, self.servers) = (account, servers) } }
    }

    /// The screen stands still for some tenths of a second as a sheet is taken
    /// away (seen on film, simulator, iOS 27.2): a movement begun at once is lost.
    func sheetClosed(_ model: AppModel) {
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if sheet == nil { uncovered(model) }
        }
    }

    private func uncovered(_ model: AppModel) {
        guard isCovered else { return }
        let hadAccount = account != nil
        isCovered = false
        update(model)
        guard !hadAccount, let account, step == .account else { return }
        UIAccessibility.post(notification: .announcement, argument: account.shownName)
        // Seen for a moment, then on; who listens goes on by themselves.
        guard !UIAccessibility.isVoiceOverRunning else { return }
        advancing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self, step == .account, sheet == nil else { return }
            next()
        }
    }
}
