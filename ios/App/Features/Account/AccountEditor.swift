import PhotosUI
import SwiftUI

/// Who the account is: picture, name, signature; a new one also its 用户名,
/// fixed afterwards, and what it starts from.
struct AccountEditor: View {
    enum Mode { case create, add, edit }
    let mode: Mode
    /// The empty sync folder it is made in.
    let cloudAt: API.LocalProfile?
    let done: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var draft = API.LocalProfile()
    /// The username follows the name until it is typed in.
    @State private var typedUsername = false
    @State private var copies = true
    @State private var photo: PhotosPickerItem?
    @State private var isBusy = false
    @State private var error: String?
    @Namespace private var space

    init(_ mode: Mode, cloudAt: API.LocalProfile? = nil, done: @escaping () -> Void = {}) { self.mode = mode; self.cloudAt = cloudAt; self.done = done }

    private var username: String { AccountText.username(draft.username.isEmpty ? draft.name : draft.username) }

    var body: some View {
        NavigationStack {
            Form {
                Section { picture.listRowBackground(Color.clear).listRowInsets(.init()) }
                Section {
                    LabeledContent(L("account.displayName")) {
                        HStack(spacing: 8) {
                            TextField(L("account.displayName"), text: $draft.name, prompt: Text(L("account.namePlaceholder")).foregroundStyle(.ink4)).multilineTextAlignment(.trailing).accessibilityIdentifier("account.name")
                            if mode != .edit {
                                Button { shuffle() } label: { Icon(.shuffle, style: .line, size: 19).foregroundStyle(.ink3).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(L("account.randomOne"))
                            }
                        }
                    }
                    if mode == .edit { SettingsValue(L("account.accountUsername"), draft.username) } else {
                        LabeledContent(L("account.accountUsername")) {
                            TextField(L("account.accountUsername"), text: Binding { draft.username } set: { draft.username = $0; typedUsername = true }).multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("account.username")
                        }
                    }
                    LabeledContent(L("account.signature")) {
                        TextField(L("account.signature"), text: $draft.signature, prompt: Text(L("common.optional")).foregroundStyle(.ink4)).multilineTextAlignment(.trailing)
                            .onChange(of: draft.signature) { _, s in if s.count > 30 { draft.signature = String(s.prefix(30)) } }
                    }
                } footer: { if mode != .edit { Text(L("account.usernameNote")) } }
                if mode == .add {
                    Section(L("account.startFrom")) {
                        Picker(L("account.startFrom"), selection: $copies) {
                            Text(L("account.copyPrefs")).tag(true)
                            Text(L("account.fresh")).tag(false)
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                if let error { Section { ErrorLine(error) } }
            }
            .kitForm()
            .disabled(isBusy)
            .navigationTitle(L(mode == .edit ? "account.editTitle" : mode == .add ? "account.addTitle" : "account.createTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isBusy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                SteadyItem(placement: .confirmationAction) {
                    if isBusy { Spinner(size: 20).foregroundStyle(.ink2) } else { Button(role: .confirm, action: save).disabled(username.isEmpty).accessibilityIdentifier("account.save") }
                }
            }
        }
        .onAppear(perform: begin)
        .onChange(of: draft.name) { _, n in
            if mode != .edit, !typedUsername { draft.username = AccountText.username(n) }
            draft.initials = String(n.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
        }
        .onChange(of: photo) { _, p in
            guard let p else { return }
            Task {
                guard let d = try? await p.loadTransferable(type: Data.self), let a = AccountText.avatar(d) else { Toast.error(L("account.readImageError")); return }
                withMotion(.quick) { draft.avatar = a }
                photo = nil
            }
        }
    }

    private var picture: some View {
        VStack(spacing: 18) {
            Avatar(profile: draft, size: 104).motion(.quick, value: draft.avatar).motion(.quick, value: draft.emoji)
            HStack(spacing: 10) {
                PhotosPicker(selection: $photo, matching: .images) { CapsuleLabel(title: L("account.pickImage"), icon: .image) }.buttonStyle(CapsuleStyle(look: .soft))
                Button { withMotion(.glide) { draft.avatar = ""; draft.emoji = "" } } label: { CapsuleLabel(title: L("account.useInitials"), icon: .type) }.buttonStyle(CapsuleStyle(look: .soft))
                    .disabled(draft.avatar.isEmpty && draft.emoji.isEmpty)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], spacing: 4) {
                ForEach(AccountText.emoji, id: \.self) { e in
                    let on = draft.avatar.isEmpty && draft.emoji == e
                    Button { Haptics.select(); withMotion(.glide) { draft.emoji = e; draft.avatar = "" } } label: {
                        Text(verbatim: e).font(.system(size: 25)).frame(width: 42, height: 42)
                            .background { if on { Circle().fill(accent.soft).overlay { Circle().strokeBorder(accent.color, lineWidth: 1.5) }.matchedGeometryEffect(id: "emoji", in: space) } }
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func begin() {
        guard draft == API.LocalProfile() else { return }
        let r = AccountText.random(), me = model.profile ?? API.LocalProfile()
        switch mode {
        case .edit: draft = me
        case .create:
            draft = me
            if me.isUnnamed { draft.name = r.name }
            if me.emoji.isEmpty, me.avatar.isEmpty { draft.emoji = r.emoji }
            draft.username = AccountText.username(draft.name)
        case .add: (draft.name, draft.emoji, draft.username) = (r.name, r.emoji, AccountText.username(r.name))
        }
        draft.initials = String(draft.name.prefix(1)).uppercased()
    }

    private func shuffle() {
        let r = AccountText.random()
        withMotion(.quick) {
            draft.name = r.name
            if draft.avatar.isEmpty { draft.emoji = r.emoji }
        }
    }

    private func save() {
        withMotion(.layout) { isBusy = true; error = nil }
        var p = draft
        p.name = p.name.trimmingCharacters(in: .whitespaces)
        if p.name.isEmpty { p.name = AccountText.random().name }
        p.username = username
        Task {
            do {
                if mode == .edit {
                    try await Accounts.shared.update { ($0.name, $0.emoji, $0.avatar, $0.signature) = (p.name, p.emoji, p.avatar, p.signature) }
                } else {
                    try await Accounts.shared.create(p, isFirst: mode == .create, copiesSettings: copies)
                    // Should syncing fail, the account stays, a local one for now.
                    if let at = cloudAt {
                        do { model.receive(try await Backend.shared.accountCloudEnable(at, mode: "new", username: "")) } catch { Toast.error(L("account.createdNoSync", ["reason": error.localizedDescription])) }
                    }
                }
                Haptics.success()
                dismiss()
                done()
            } catch { Haptics.error(); withMotion(.layout) { isBusy = false; self.error = error.localizedDescription } }
        }
    }
}
