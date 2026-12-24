import SwiftUI

// Rows for the system's `Form` and `List`: `Form { Section { … } }.kitForm()`.

extension View {
    /// The page's colours under the system's list.
    func kitForm() -> some View {
        scrollContentBackground(.hidden).background(.canvas).scrollEdgeEffectStyle(.soft, for: .all)
    }
}

/// An icon, the name of a setting.
struct RowLabel: View {
    let title: String
    var icon: IconName?
    var mark: String?
    init(_ title: String, icon: IconName? = nil, mark: String? = nil) { self.title = title; self.icon = icon; self.mark = mark }
    var body: some View {
        if let icon {
            HStack(spacing: 14) {
                Group { if let mark { Image(mark).resizable().scaledToFit().frame(height: 24) } else { Icon(icon, size: 24).foregroundStyle(.ink1) } }.frame(width: 26)
                Text(verbatim: title).foregroundStyle(.ink1)
            }
        } else { Text(verbatim: title).foregroundStyle(.ink1) }
    }
}

/// The system's switch in the accent that a white knob can be seen on.
struct KitToggle: ToggleStyle {
    @Environment(\.accent) private var accent
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch).tint(accent.control)
    }
}

struct SettingsToggle: View {
    let title: String
    var icon: IconName?
    @Binding var isOn: Bool
    @Environment(\.accent) private var accent
    init(_ title: String, icon: IconName? = nil, isOn: Binding<Bool>) { self.title = title; self.icon = icon; _isOn = isOn }
    var body: some View {
        Toggle(isOn: $isOn.animation(Motion.layout.animation)) { RowLabel(title, icon: icon) }.tint(accent.control)
    }
}

/// A choice in the system's menu.
struct SettingsPicker<Value: Hashable>: View {
    let title: String
    var icon: IconName?
    @Binding var selection: Value
    let options: [(Value, String)]
    init(_ title: String, icon: IconName? = nil, selection: Binding<Value>, _ options: [(Value, String)]) {
        self.title = title; self.icon = icon; _selection = selection; self.options = options
    }
    var body: some View {
        Picker(selection: $selection.animation(Motion.layout.animation)) {
            ForEach(options, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
        } label: { RowLabel(title, icon: icon) }
        .pickerStyle(.menu)
        .tint(.ink2)
    }
}

/// A name and a value; nothing to tap.
struct SettingsValue: View {
    let title: String
    var icon: IconName?
    let value: String
    init(_ title: String, icon: IconName? = nil, _ value: String) { self.title = title; self.icon = icon; self.value = value }
    var body: some View {
        LabeledContent { Text(verbatim: value).foregroundStyle(.ink2).monospacedDigit().contentTransition(.opacity).textSelection(.enabled) } label: { RowLabel(title, icon: icon) }
            .motion(.quick, value: value)
    }
}

/// Leads to a page of its own, the value now at the right.
struct SettingsLink<Page: View>: View {
    let title: String
    var icon: IconName?
    var value: String?
    @ViewBuilder let page: () -> Page
    @Environment(\.dynamicTypeSize) private var type
    init(_ title: String, icon: IconName? = nil, value: String? = nil, @ViewBuilder page: @escaping () -> Page) {
        self.title = title; self.icon = icon; self.value = value; self.page = page
    }
    var body: some View {
        NavigationLink(destination: page) {
            if type.isAccessibilitySize {
                LabeledContent { if let value { Text(verbatim: value).foregroundStyle(.ink2).lineLimit(1) } } label: { RowLabel(title, icon: icon) }
            } else {
                // A long value is cut, it doesn't drop under the name.
                HStack(spacing: 12) {
                    RowLabel(title, icon: icon).layoutPriority(1)
                    Spacer(minLength: 0)
                    if let value { Text(verbatim: value).foregroundStyle(.ink2).lineLimit(1) }
                }
            }
        }
    }
}

/// A slider with its value. `format` writes it.
struct SettingsSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let format: (Double) -> String
    @Environment(\.accent) private var accent
    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double = 1, format: @escaping (Double) -> String) {
        self.title = title; _value = value; self.range = range; self.step = step; self.format = format
    }
    init(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1, format: @escaping (Int) -> String) {
        self.init(title, value: Binding { Double(value.wrappedValue) } set: { value.wrappedValue = Int($0.rounded()) },
                  in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step)) { format(Int($0.rounded())) }
    }
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(verbatim: title).foregroundStyle(.ink1)
                Spacer()
                Text(verbatim: format(value)).foregroundStyle(.ink2).rolling(value)
            }
            Slider(value: $value, in: range) { Text(verbatim: title) }.tint(accent.control)
                .onChange(of: value) { old, new in
                    // Whole steps without the tick marks the system draws.
                    let s = (new / step).rounded() * step
                    if s != new { value = min(range.upperBound, max(range.lowerBound, s)) }
                    if (old / step).rounded() != (new / step).rounded() { Haptics.select() }
                }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// A key or password: hidden until the eye is tapped.
struct SettingsSecret: View {
    let title: String
    @Binding var text: String
    @State private var isShown = false
    init(_ title: String, text: Binding<String>) { self.title = title; _text = text }
    var body: some View {
        HStack {
            ZStack {
                if isShown { TextField(title, text: $text) } else { SecureField(title, text: $text) }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.oneTimeCode)
            if !text.isEmpty {
                Button { withMotion(.quick) { isShown.toggle() } } label: { Icon(isShown ? .eyeOff : .eye, size: 22).foregroundStyle(.ink3).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L(isShown ? "common.hidePassword" : "common.showPassword"))
                    .blurFade()
            }
        }
        .motion(.quick, value: text.isEmpty)
    }
}

/// A row that does something, after a question when `confirm` has one:
/// `SettingsAction("清除", icon: .trash, role: .destructive, confirm: "清除全部？") { try await … }`.
struct SettingsAction: View {
    let title: String
    var icon: IconName?
    var role: ButtonRole?
    var value: String?
    var confirm: String?
    let work: () async throws -> Void
    @State private var asks = false
    @State private var isBusy = false
    @State private var error: String?
    @Environment(\.isEnabled) private var isEnabled
    init(_ title: String, icon: IconName? = nil, role: ButtonRole? = nil, value: String? = nil, confirm: String? = nil, work: @escaping () async throws -> Void) {
        self.title = title; self.icon = icon; self.role = role; self.value = value; self.confirm = confirm; self.work = work
    }
    var body: some View {
        Button { if confirm == nil { run() } else { asks = true } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    Group {
                        if let icon { Icon(icon, size: 24).frame(width: 26) }
                        Text(verbatim: title)
                    }
                    .foregroundStyle(role == .destructive ? .bad : .ink1)
                    .opacity(isEnabled || isBusy ? 1 : 0.4)
                    Spacer()
                    if isBusy { Spinner(size: 20).foregroundStyle(.ink3).blurFade() }
                    else if let value { Text(verbatim: value).foregroundStyle(.ink2).monospacedDigit().contentTransition(.numericText()).blurFade() }
                }
                if let error { ErrorLine(error).blurFade() }
            }
            .contentShape(.rect)
        }
        .disabled(isBusy)
        .motion(.quick, value: isEnabled)
        .confirmationDialog(confirm ?? "", isPresented: $asks, titleVisibility: .visible) { Button(title, role: .destructive, action: run) }
    }

    private func run() {
        withMotion(.layout) { isBusy = true; error = nil }
        Task {
            do { try await work(); withMotion(.layout) { isBusy = false } } catch {
                withMotion(.layout) { isBusy = false; if !(error is CancellationError) { self.error = error.localizedDescription } }
            }
        }
    }
}

extension UIKeyboardType {
    /// The iPad's number pad floats over the page, and the first tap on another
    /// field only sends it away.
    static var digits: UIKeyboardType { UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad }
}
