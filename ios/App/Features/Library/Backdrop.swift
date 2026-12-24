import SwiftUI

/// Artwork behind a page: fills its place, and cross-fades when a sharper or
/// another picture comes. Until it is there (a server may take its time, or
/// never answer) the colours of `poster` fill the place.
struct Backdrop: View {
    let address: String
    var pixels = 1600
    var poster = ""
    @State private var shown: (address: String, image: UIImage)?

    init(_ a: String, pixels: Int = 1600, poster: String = "") { address = a; self.pixels = pixels; self.poster = poster }

    private var image: UIImage? {
        if let shown, shown.address == address { return shown.image }
        return address.isEmpty ? nil : ImageStore.shared.cached(address)?.image ?? shown?.image
    }

    var body: some View {
        Color.clear
            .overlay {
                if image == nil, !poster.isEmpty { Backdrop(poster, pixels: 480).blur(radius: 60, opaque: true).opacity(0.75).transition(.opacity) }
            }
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill).id(ObjectIdentifier(image)).transition(.opacity)
                }
            }
            .clipped()
            .task(id: address) {
                guard !address.isEmpty else { return }
                let had = ImageStore.shared.cached(address) != nil
                guard let e = await ImageStore.shared.load(address, pixels: pixels), !Task.isCancelled else { return }
                if had { shown = (address, e.image) } else { withMotion(.fade) { shown = (address, e.image) } }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// The bar's soft edge belongs to text that runs under it, not to artwork
    /// that starts there: it comes once the picture is gone. Until then the
    /// time is white; on a page that is dark all the way it stays so.
    func edgeAfter(_ height: CGFloat, isDark: Bool = false) -> some View { modifier(EdgeAfter(height: height, isDark: isDark)) }

    /// The page's name in the bar, once its picture has gone. Not on an iPad:
    /// the tabs are in the bar's middle there and the name would lie on the page.
    func titleAfterArt(_ title: String, _ isPast: Bool, color: Color = .ink1) -> some View { modifier(TitleAfterArt(title: title, isPast: isPast, color: color)) }
}

private struct TitleAfterArt: ViewModifier {
    let title: String
    let isPast: Bool
    let color: Color
    @Environment(\.horizontalSizeClass) private var width
    func body(content: Content) -> some View {
        let shows = isPast && !(UIDevice.current.userInterfaceIdiom == .pad && width == .regular)
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: title).font(.headline).foregroundStyle(color).lineLimit(1).opacity(shows ? 1 : 0).accessibilityHidden(!shows)
                }
            }
    }
}

private struct EdgeAfter: ViewModifier {
    let height: CGFloat
    let isDark: Bool
    @State private var isPast = false
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > height - 110 } action: { _, p in withMotion(.quick) { isPast = p } }
            .scrollEdgeEffectHidden(!isPast, for: .top)
            .lightStatusBar(isDark || height > 0 && !isPast)
    }
}
