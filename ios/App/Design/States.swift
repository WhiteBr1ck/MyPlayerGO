import SwiftUI

/// Nothing here: an icon, one line, one action.
struct EmptyState: View {
    let icon: IconName
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ icon: IconName, _ text: String, action title: String? = nil, perform: (() -> Void)? = nil) {
        self.icon = icon; self.text = text; self.actionTitle = title; self.action = perform
    }

    var body: some View {
        VStack(spacing: 18) {
            Icon(icon, size: 52).foregroundStyle(.ink3)
            Text(verbatim: text).font(.callout).foregroundStyle(.ink2).multilineTextAlignment(.center)
            if let actionTitle, let action { PrimaryButton(actionTitle, action: action).padding(.top, 4) }
        }
        .padding(Space.xl)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum Loadable<Value> {
    case loading, loaded(Value), failed(String)
    var value: Value? { if case .loaded(let v) = self { v } else { nil } }
    fileprivate var phase: Int { switch self { case .loading: 0; case .loaded: 1; case .failed: 2 } }
}

/// Content that has to be fetched: nothing for 250 ms, then `skeleton` in the
/// layout of the real content, then a fade. An error shows with a retry.
struct LoadingContent<Value, Content: View, Skeleton: View>: View {
    let state: Loadable<Value>
    var retry: (() -> Void)?
    @ViewBuilder let content: (Value) -> Content
    @ViewBuilder let skeleton: () -> Skeleton
    @State private var isSlow = false

    init(_ state: Loadable<Value>, retry: (() -> Void)? = nil, @ViewBuilder content: @escaping (Value) -> Content, @ViewBuilder skeleton: @escaping () -> Skeleton) {
        self.state = state; self.retry = retry; self.content = content; self.skeleton = skeleton
    }

    var body: some View {
        ZStack(alignment: .top) {
            switch state {
            case .loading:
                Color.clear.frame(height: 1)
                if isSlow { skeleton().modifier(Breathing()).transition(.opacity).accessibilityLabel(L("kit.loading")) }
            case .loaded(let v): content(v).transition(.opacity)
            case .failed(let message):
                EmptyState(.circleAlert, message, action: retry == nil ? nil : L("common.retry"), perform: retry).transition(.opacity)
            }
        }
        .motion(.fade, value: state.phase)
        .task(id: state.phase) {
            isSlow = false
            guard state.phase == 0 else { return }
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { withMotion(.fade) { isSlow = true } }
        }
    }
}

struct Breathing: ViewModifier {
    func body(content: Content) -> some View {
        if Motion.isReduced { content } else {
            content.phaseAnimator([1, 0.55]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
        }
    }
}

/// One grey piece of a skeleton.
struct Bone: View {
    var width: CGFloat?
    var height: CGFloat = 12
    var radius: CGFloat = 5
    var body: some View { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.control).frame(width: width, height: height) }
}

struct CardSkeleton: View {
    var shape: CardShape = .poster
    @Environment(\.cardWidth) private var width
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.control).aspectRatio(shape.aspect, contentMode: .fit)
            // As tall as the two lines of a card.
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: " ").font(.cardTitle).overlay(alignment: .leading) { Bone(width: 70, height: 10) }
                Text(verbatim: " ").font(.cardDetail).overlay(alignment: .leading) { Bone(width: 40, height: 9) }
            }
        }
        .frame(width: width)
    }
}

private struct BoneItem: Identifiable { let id: Int }

struct ShelfSkeleton: View {
    var shape: CardShape = .poster
    @Environment(\.horizontalSizeClass) private var width
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: " ").font(.section).overlay(alignment: .leading) { Bone(width: 120, height: 16) }.padding(.horizontal, Space.margin(width))
            Shelf(nil, shape, items: (0..<8).map(BoneItem.init)) { _ in CardSkeleton(shape: shape) }
        }
        .allowsHitTesting(false)
    }
}

struct GridSkeleton: View {
    var shape: CardShape = .poster
    var count = 18
    var body: some View {
        PosterGrid(shape, items: (0..<count).map(BoneItem.init)) { _ in CardSkeleton(shape: shape) }.allowsHitTesting(false)
    }
}

/// Text cut after `lines`, with 展开全文 only if something is really cut.
struct ExpandableText: View {
    let text: String
    var lines = 4
    @State private var isOpen = false
    @State private var full: CGFloat = 0
    @State private var cut: CGFloat = 0
    @Environment(\.accent) private var accent

    init(_ text: String, lines: Int = 4) { self.text = text; self.lines = lines }

    private var isCut: Bool { full > cut + 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: text)
                .lineLimit(isOpen ? nil : lines)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { measure(nil) { full = $0 } }
                .background { measure(lines) { cut = $0 } }
                .textSelection(.enabled)
            if isCut {
                Button { withMotion(.layout) { isOpen.toggle() } } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: L(isOpen ? "common.collapse" : "common.expandFull")).contentTransition(.opacity)
                        Icon(.chevronDown).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .font(.system(.subheadline, weight: .medium)).foregroundStyle(accent.ink)
                    .padding(.vertical, 4).contentShape(.rect)
                }
                .buttonStyle(PressStyle(scale: 0.98))
            }
        }
    }

    private func measure(_ limit: Int?, _ set: @escaping (CGFloat) -> Void) -> some View {
        Text(verbatim: text).lineLimit(limit).fixedSize(horizontal: false, vertical: true).hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { set($0) }
            .accessibilityHidden(true)
    }
}
