import SwiftUI

/// The sidebar as its own hosting view draws it: at its edge of the window,
/// in the place it shows in, without SwiftUI moving it there.
struct BrowserShellStageSidebar<Content: View>: View {
    // MARK: - Variables

    let edge: HorizontalEdge
    /// Where the sidebar shows, or last showed while it is put away.
    let presentation: BrowserSidebarPresentation
    /// How the sidebar takes the look of a new place: along the move for one
    /// in view, or at once, nil, for one out of view.
    let look: Animation?
    let content: Content

    // MARK: - Actions - Presentation

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .leading ? .leading : .trailing)
            // The stage carries the sidebar away past its edge and hides it;
            // inside, the sidebar keeps the place it shows in.
            .environment(\.browserSidebarStagedPresentation, presentation)
            .animation(look, value: presentation)
    }
}
