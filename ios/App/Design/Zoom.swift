import SwiftUI

extension EnvironmentValues {
    /// The namespace of the navigation stack around (set by the shell).
    @Entry var zoomSpace: Namespace.ID?
}

extension View {
    /// The picture a detail page grows out of. `id` is unique on the page
    /// ("shelf/film"), and goes to the router along with the route.
    func zoomSource(_ id: String?) -> some View { modifier(ZoomSource(id: id)) }
    /// The page that grows out of it.
    func zoomDestination(_ id: String?) -> some View { modifier(ZoomDestination(id: id)) }
}

private struct ZoomSource: ViewModifier {
    let id: String?
    @Environment(\.zoomSpace) private var space
    func body(content: Content) -> some View {
        if let id, let space {
            content.matchedTransitionSource(id: id, in: space) { $0.clipShape(.rect(cornerRadius: Radius.card)) }
        } else { content }
    }
}

private struct ZoomDestination: ViewModifier {
    let id: String?
    @Environment(\.zoomSpace) private var space
    func body(content: Content) -> some View {
        if let id, let space, !Motion.isReduced { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}
