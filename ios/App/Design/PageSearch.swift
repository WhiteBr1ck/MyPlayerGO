import SwiftUI
import UIKit

/// The system's search field on glass, as the bar of the settings has it, but a
/// part of the page: in the bar it slides in bare from one folder to the next
/// and gets its bed only once the page stands.
struct PageSearch: View {
    @Binding var text: String
    let prompt: String
    @State private var isTyping = false
    /// How much of the page's top it takes.
    static let height: CGFloat = 56

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Field(text: $text, isTyping: $isTyping, prompt: prompt)
                    .padding(.horizontal, 14).frame(height: 44)
                    .glassEffect(.regular.interactive(), in: .capsule)
                if isTyping || !text.isEmpty {
                    Button { text = ""; isTyping = false } label: {
                        Icon(.x, style: .line, size: 20).foregroundStyle(.ink1).frame(width: 44, height: 44).contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel(L("common.close"))
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
                }
            }
        }
        .motion(.quick, value: isTyping || !text.isEmpty)
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 8)
    }

    private struct Field: UIViewRepresentable {
        @Binding var text: String
        @Binding var isTyping: Bool
        let prompt: String

        func makeCoordinator() -> Coordinator { Coordinator() }
        func makeUIView(context: Context) -> UISearchTextField {
            let f = UISearchTextField()
            f.borderStyle = .none
            f.backgroundColor = .clear
            f.font = .preferredFont(forTextStyle: .body)
            f.adjustsFontForContentSizeCategory = true
            f.maximumContentSizeCategory = .accessibilityMedium
            f.leftView?.tintColor = UIColor(.ink1)
            f.returnKeyType = .search
            f.accessibilityIdentifier = "folder.search"
            f.autocorrectionType = .no
            f.autocapitalizationType = .none
            f.delegate = context.coordinator
            f.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
            f.setContentHuggingPriority(.defaultLow, for: .horizontal)
            f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return f
        }
        func updateUIView(_ f: UISearchTextField, context: Context) {
            context.coordinator.field = self
            if f.text != text { f.text = text }
            f.attributedPlaceholder = NSAttributedString(string: prompt, attributes: [.foregroundColor: UIColor(.ink3)])
            if !isTyping, f.isFirstResponder { f.resignFirstResponder() }
        }

        final class Coordinator: NSObject, UITextFieldDelegate {
            var field: Field?
            @objc func changed(_ f: UITextField) { field?.text = f.text ?? "" }
            func textFieldDidBeginEditing(_ f: UITextField) { field?.isTyping = true }
            func textFieldDidEndEditing(_ f: UITextField) { field?.isTyping = false }
            func textFieldShouldReturn(_ f: UITextField) -> Bool { f.resignFirstResponder(); return true }
        }
    }
}
