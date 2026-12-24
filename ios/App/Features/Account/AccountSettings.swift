import SwiftUI

/// 设置, 账号.
struct AccountSettings: View {
    enum Sheet: String, Identifiable { case create, add, edit, signIn, enable, move, setPassword, changePassword, enterPassword; var id: String { rawValue } }
    @Environment(AppModel.self) private var model
    @Environment(PlayerSession.self) private var session
    @State private var sheet: Sheet?
    @State private var removing: API.LocalProfile?
    private let accounts = Accounts.shared

    var body: some View {
        SettingsForm(.account) {
            if let me = model.account {
                Section { head(me).listRowBackground(Color.clear).listRowInsets(.init()) }
                cloud(me)
                everybody
            } else {
                Section {
                    Button { sheet = .create } label: { choice("settings.account.create", "settings.account.createDesc", .userPlus) }.accessibilityIdentifier("account.create")
                    Button { sheet = .signIn } label: { choice("account.signIn", "settings.account.signInDesc", .cloud) }.accessibilityIdentifier("account.signIn")
                }
            }
        }
        .task { await model.refresh() }
        .sheet(item: $sheet) { s in
            switch s {
            case .create: AccountEditor(.create)
            case .add: AccountEditor(.add)
            case .edit: AccountEditor(.edit)
            case .signIn: CloudSheet(.signIn)
            case .enable: CloudSheet(.enable)
            case .move: CloudSheet(.move)
            case .setPassword: AccountPasswordSheet(.set)
            case .changePassword: AccountPasswordSheet(.change)
            case .enterPassword: AccountPasswordSheet(.enter)
            }
        }
        .confirmationDialog(L("settings.account.removeTitle", ["name": removing?.shownName ?? ""]), isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible, presenting: removing) { p in
            Button(L("settings.account.removeConfirm"), role: .destructive) { remove(p, withCloud: false) }
            if p.isCloud, !p.syncId.isEmpty { Button(L("account.removeAlsoCloud"), role: .destructive) { remove(p, withCloud: true) } }
        } message: { _ in Text(L("settings.account.removeDesc")) }
    }

    private func choice(_ title: String, _ detail: String, _ icon: IconName) -> some View {
        HStack(spacing: 14) {
            Icon(icon, size: 24).foregroundStyle(.ink1).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(L(title)).foregroundStyle(.ink1)
                Text(L(detail)).font(.footnote).foregroundStyle(.ink3)
            }
            Spacer(minLength: 8)
            Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
        }
        .contentShape(.rect)
    }

    private func head(_ me: API.LocalProfile) -> some View {
        Button { sheet = .edit } label: {
            VStack(spacing: 10) {
                Avatar(profile: me, size: 92)
                Text(verbatim: me.shownName).font(.pageTitle).foregroundStyle(.ink1).multilineTextAlignment(.center)
                if !me.signature.isEmpty { Text(verbatim: me.signature).font(.subheadline).foregroundStyle(.ink2).multilineTextAlignment(.center) }
                Text(L("settings.account.editAccount")).font(.system(.subheadline, weight: .medium)).foregroundStyle(.ink1)
                    .padding(.horizontal, 16).frame(minHeight: 34).background(.control, in: .capsule)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityIdentifier("account.edit")
    }

    @ViewBuilder private func cloud(_ me: API.LocalProfile) -> some View {
        Section(L("account.cloudSection")) {
            if me.isCloud {
                Button { sheet = .move } label: {
                    HStack(spacing: 12) {
                        RowLabel(L("account.location"), icon: .folder).layoutPriority(1)
                        Spacer(minLength: 0)
                        Text(verbatim: AccountText.location(me, model.servers)).foregroundStyle(.ink2).lineLimit(1).truncationMode(.middle)
                        Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
                    }
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("account.location")
                Button { Task { try? await accounts.syncNow(); if model.profile?.syncError.isEmpty == false { Haptics.error() } else { Haptics.success() } } } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 14) {
                            RowLabel(L("settings.account.syncNow"), icon: .sync)
                            Spacer(minLength: 8)
                            if accounts.isSyncing { Spinner(size: 20).foregroundStyle(.ink3).blurFade() }
                            else { Text(verbatim: me.syncedAt ?? L("account.neverSynced")).foregroundStyle(.ink2).monospacedDigit().contentTransition(.opacity).blurFade() }
                        }
                        if !accounts.error(of: me).isEmpty { ErrorLine(accounts.error(of: me)).blurFade() }
                    }
                    .contentShape(.rect)
                }
                .disabled(accounts.isSyncing)
                .accessibilityIdentifier("account.sync")
                SettingsToggle(L("settings.account.autoSync"), icon: .clock, isOn: Binding { !me.autoSyncOff } set: { on in Task { do { try await accounts.update { $0.autoSyncOff = !on } } catch { Toast.error(error.localizedDescription) } } })
                Button { sheet = !me.loginRemote ? .setPassword : me.loginSync ? .changePassword : .enterPassword } label: {
                    HStack(spacing: 14) {
                        Icon(.lock, size: 24).foregroundStyle(.ink1).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("settings.account.password")).foregroundStyle(.ink1)
                            Text(L(!me.loginRemote ? "settings.account.passwordNone" : me.loginSync ? "settings.account.passwordOn" : "settings.account.passwordNeed")).font(.footnote).foregroundStyle(me.loginRemote && !me.loginSync ? .warn : .ink3)
                        }
                        Spacer(minLength: 8)
                        Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4)
                    }
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("account.password")
                StopRow()
            } else {
                Button { sheet = .enable } label: {
                    HStack { RowLabel(L("account.cloudEnable"), icon: .cloudUpload); Spacer(minLength: 8); Icon(.chevronRight, style: .line, size: 14).foregroundStyle(.ink4) }.contentShape(.rect)
                }
                .accessibilityIdentifier("account.enable")
            }
        }
    }

    private var everybody: some View {
        Section(L("settings.account.accounts")) {
            ForEach(model.profiles) { p in
                let on = p.id == model.activeProfileId
                Button { session.close(); Task { await accounts.use(p.id) } } label: {
                    HStack(spacing: 14) {
                        Avatar(profile: p, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: p.shownName).foregroundStyle(.ink1).lineLimit(1)
                            Text(L(p.isCloud ? "account.kindCloud" : "account.kindLocal")).font(.footnote).foregroundStyle(.ink3)
                        }
                        Spacer(minLength: 8)
                        if accounts.switchingTo == p.id { Spinner(size: 20).foregroundStyle(.ink3).blurFade() } else if on { Icon(.check, style: .line, size: 20).foregroundStyle(.ink1).blurFade() }
                    }
                    .contentShape(.rect)
                }
                .disabled(on || accounts.switchingTo != nil)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("account.row.\(p.shownName)")
                .swipeActions { if model.profiles.count > 1 { Button(role: .destructive) { removing = p } label: { Label(L("settings.account.remove"), icon: .trash) }.tint(.red) } }
                .contextMenu { if model.profiles.count > 1 { Button(role: .destructive) { removing = p } label: { Label(L("settings.account.remove"), icon: .trash) } } }
            }
            Button { sheet = .add } label: { RowLabel(L("settings.account.add"), icon: .userPlus).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.accessibilityIdentifier("account.add")
            Button { sheet = .signIn } label: { RowLabel(L("account.addFromCloud"), icon: .cloudDownload).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.accessibilityIdentifier("account.addFromCloud")
        }
    }

    private func remove(_ p: API.LocalProfile, withCloud: Bool) {
        if p.id == model.activeProfileId { session.close() }
        Task { do { try await accounts.remove(p.id, withCloud: withCloud) } catch { Toast.error(error.localizedDescription); await model.refresh() } }
    }
}

/// 停止云同步, after a question.
private struct StopRow: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false
    var body: some View {
        Button { asks = true } label: { RowLabel(L("account.cloudStop"), icon: .unlink).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
            .accessibilityIdentifier("account.stop")
            .confirmationDialog(L("account.cloudStopTitle"), isPresented: $asks, titleVisibility: .visible) {
                Button(L("account.cloudStop"), role: .destructive) {
                    Task { do { let s = try await Backend.shared.accountCloudDisable(model.activeProfileId); withMotion(.layout) { model.receive(s) } } catch { Toast.error(error.localizedDescription) } }
                }
            } message: { Text(L("account.cloudStopDesc")) }
    }
}

/// 账户密码: set, changed or removed, or given to this device.
struct AccountPasswordSheet: View {
    enum Mode { case set, change, enter }
    let mode: Mode
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var pass = ""
    @State private var again = ""
    @State private var isBusy = false
    @State private var error: String?
    @FocusState private var isTyping: Bool

    init(_ mode: Mode) { self.mode = mode }

    private var isReady: Bool { mode == .enter ? !pass.isEmpty : (mode == .set || !current.isEmpty) && !pass.isEmpty && again == pass }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if mode == .change { SettingsSecret(L("settings.account.passwordCurrent"), text: $current).focused($isTyping) }
                    if mode == .change { SettingsSecret(L("settings.account.passwordNew"), text: $pass) } else { SettingsSecret(L("settings.account.password"), text: $pass).focused($isTyping) }
                    if mode != .enter { SettingsSecret(L("settings.account.passwordAgain"), text: $again) }
                } footer: {
                    if let error { ErrorLine(error) } else if mode != .enter, !again.isEmpty, again != pass { ErrorLine(L("settings.account.passwordMismatch")) } else if mode == .set { Text(L("settings.account.passwordHint")) }
                }
                if mode == .change {
                    Section { Button(L("settings.account.passwordRemove"), role: .destructive) { run(removes: true) }.foregroundStyle(.bad).disabled(current.isEmpty) }
                }
            }
            .kitForm()
            .disabled(isBusy)
            .navigationTitle(L(mode == .set ? "settings.account.passwordSetTitle" : mode == .change ? "settings.account.passwordChangeTitle" : "settings.account.passwordEnterTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isBusy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                SteadyItem(placement: .confirmationAction) {
                    if isBusy { Spinner(size: 20).foregroundStyle(.ink2) } else { Button(role: .confirm) { run(removes: false) }.disabled(!isReady).accessibilityIdentifier("password.save") }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isTyping = true }
    }

    private func run(removes: Bool) {
        isTyping = false
        withMotion(.layout) { isBusy = true; error = nil }
        Task {
            do {
                if mode == .enter { try await Backend.shared.accountPasswordEnter(pass) } else { try await Backend.shared.accountPasswordSet(current, next: removes ? "" : pass) }
                await model.refresh()
                (current, pass, again) = ("", "", "")
                Haptics.success()
                dismiss()
            } catch { Haptics.error(); withMotion(.layout) { isBusy = false; self.error = error.localizedDescription } }
        }
    }
}

/// The account in the list of the settings.
struct AccountRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let p = model.account {
            HStack(spacing: 14) {
                Avatar(profile: p, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p.shownName).font(.label).foregroundStyle(.ink1).lineLimit(1)
                    if p.isCloud, !Accounts.shared.error(of: p).isEmpty { Text(L("account.syncFailed")).font(.footnote).foregroundStyle(.bad) }
                    else if p.isCloud, let at = p.syncedAt { Text(L("account.lastSyncedAt", ["time": at])).font(.footnote).monospacedDigit().foregroundStyle(.ink3) }
                    else { Text(L(p.isCloud ? "account.kindCloud" : "account.kindLocal")).font(.footnote).foregroundStyle(.ink3) }
                }
            }
            .padding(.vertical, 4)
        } else { RowLabel(L("account.accountAndSync"), icon: .userRound) }
    }
}
