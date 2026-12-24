import SwiftUI

/// A sheet's page: the system's bar with the title and a close button.
struct SheetPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    /// Instead of the system's way out.
    private let close: (() -> Void)?
    init(_ title: String, close: (() -> Void)? = nil, @ViewBuilder content: () -> Content) { self.title = title; self.close = close; self.content = content() }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { if let close { close() } else { dismiss() } } }
                }
                .sheetBarOnTop()
        }
    }
}

extension View {
    /// A sheet as tall as its content (up to the whole screen).
    func fittedSheet<C: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
        sheet(isPresented: isPresented) { Fitted(content: content) }
    }
    func fittedSheet<I: Identifiable, C: View>(item: Binding<I?>, @ViewBuilder content: @escaping (I) -> C) -> some View {
        sheet(item: item) { i in Fitted { content(i) } }
    }
}

private struct Fitted<C: View>: View {
    @ViewBuilder let content: () -> C
    @State private var height: CGFloat = 320
    var body: some View {
        ScrollView {
            content().frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in withMotion(.layout) { height = h } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }
}

/// A choice in a menu, the chosen one ticked: `MenuChoice(L("sort"), $order, [(.name, L("name"))])`.
struct MenuChoice<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(Value, String)]
    init(_ title: String, _ selection: Binding<Value>, _ options: [(Value, String)]) { self.title = title; _selection = selection; self.options = options }
    var body: some View {
        Picker(selection: $selection.animation(Motion.quick.animation)) {
            ForEach(options, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
        } label: { Text(verbatim: title) }
        .pickerStyle(.inline)
    }
}
