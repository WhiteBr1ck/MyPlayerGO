import SwiftUI
import UIKit

// What a folding iPhone keeps for itself: the fold, the outer camera, the side
// with the system's bars. On every other device, and before iOS 27.1, there is
// none of it.

/// Where the inner screen folds. The place is known while it lies flat too.
nonisolated struct Fold: Equatable {
    /// In the coordinates of the whole screen or view.
    var frame: CGRect
    /// It is bent now: nothing to touch or to read belongs there.
    var isBent: Bool
    /// Down the middle, as in a book; else across, as in a laptop.
    var isUpright: Bool { frame.height > frame.width }
}

extension GeometryProxy {
    /// The fold in this view.
    nonisolated var fold: Fold? {
        guard #available(iOS 27.1, *) else { return nil }
        return reservedRegions(kind: .division, options: .includeInactive).first.map { Fold(frame: $0.frame, isBent: $0.isActive) }
    }

    /// Where the first half ends while the phone is held like a book.
    nonisolated var bookFold: CGFloat? { fold.flatMap { $0.isBent && $0.isUpright ? $0.frame.minX.rounded() : nil } }

    /// The camera as a hole in the screen. Only a view that goes under the bars
    /// has it in it. The regions of the bars themselves touch the edge.
    nonisolated var camera: CGRect? {
        guard #available(iOS 27.1, *) else { return nil }
        let inside = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
        return reservedRegions(kind: .occlusion).map(\.frame).first { inside.contains($0) }
    }
}

/// The columns of a grid: as many as fit. Where the screen folds in its middle
/// (`folding` is the grid's width there, `foldingWidth` measures it) an even
/// number, so that they divide with it.
func gridColumns(_ minimum: CGFloat, spacing: CGFloat, folding: CGFloat?) -> [GridItem] {
    guard let folding else { return [GridItem(.adaptive(minimum: minimum), spacing: spacing, alignment: .top)] }
    let fit = max(2, Int((folding + spacing) / (minimum + spacing))), more = fit + fit % 2
    // One more if the cards stay nearly as wide as wanted, else one less.
    let n = (folding + spacing) / CGFloat(more) - spacing > minimum * 0.85 ? more : fit - fit % 2
    return Array(repeating: GridItem(.flexible(minimum: 40), spacing: spacing, alignment: .top), count: n)
}

extension UIView {
    /// It lies on a screen that folds, bent now or not.
    var folds: Bool {
        guard #available(iOS 27.1, *) else { return false }
        return !reservedRegions(kind: .division, options: .includeInactive).isEmpty
    }
}

extension View {
    func foldingWidth(_ width: Binding<CGFloat?>) -> some View {
        onGeometryChange(for: CGFloat?.self) { $0.fold == nil ? nil : $0.size.width.rounded() } action: { width.wrappedValue = $0 }
    }
}

/// An item whose button turns into a ring while it works: it keeps its place in
/// the side bar, where a view of one's own would leave for the top.
struct SteadyItem<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    @ViewBuilder let content: () -> Content
    var body: some ToolbarContent {
        if #available(iOS 27.1, *) { ToolbarItem(placement: placement) { content() }.axisBehavior(.verticalPreferred) } else { ToolbarItem(placement: placement) { content() } }
    }
}

/// An action menu "more" of a page. Beside the system's side bar its actions go
/// into the system's own overflow menu, so that there is one "…" and not two.
struct MoreItem<Content: View>: ToolbarContent {
    let edge: HorizontalEdge?
    @ViewBuilder let content: () -> Content
    var body: some ToolbarContent {
        if #available(iOS 27.1, *), edge != nil {
            ToolbarOverflowMenu { content() }
        } else {
            ToolbarItem(placement: .primaryAction) { Menu { content() } label: { Label(L("common.more"), icon: .moreHorizontal, style: .line) } }
        }
    }
}

extension View {
    /// For a sheet whose bar holds nothing but its close button: a column of its
    /// own at the side would only take the width from the page.
    @ViewBuilder func sheetBarOnTop() -> some View {
        if #available(iOS 27.1, *) { toolbarVerticalBehavior(.disabled) } else { self }
    }
}

extension EnvironmentValues {
    /// The side on which the system has its bars now; nil: at the top and bottom.
    var sideBarEdge: HorizontalEdge? { if #available(iOS 27.1, *) { toolbarVerticalEdge } else { nil } }
}
