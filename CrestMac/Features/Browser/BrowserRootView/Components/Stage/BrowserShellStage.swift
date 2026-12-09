import SwiftUI

/// The page and the sidebar beside or over it, each in a hosting view of its
/// own, moved by the display's frame clock rather than by SwiftUI.
///
/// A sidebar that docks, hides or comes out changes the window's view tree
/// once, to where it ends; the stage then moves the page's edge and slides the
/// sidebar to meet it, frame by frame, without SwiftUI laying the window out
/// again on every one. The page still fits its width on each frame, as it
/// always has, and the sidebar draws where it settles, carried there by its
/// layer.
struct BrowserShellStage<Page: View, Sidebar: View, PageBar: View>: NSViewRepresentable {
    // MARK: - Types

    typealias Stage = BrowserShellStageView<Page, Sidebar, PageBar>

    // MARK: - Variables

    let placement: BrowserShellStagePlacement
    let motion: BrowserShellStageMotion?
    let windowControls: BrowserWindowControlsAnchor
    /// Whether the page and the sidebar keep out of the pointer's and
    /// VoiceOver's way, as they do under the command palette and the Space
    /// manager: asked at each hit, so the shell isn't drawn again when it
    /// changes.
    let isInert: @MainActor () -> Bool
    /// The height of the bar along the page's top that takes clicks, or zero
    /// while the page has none.
    let pageBarHeight: CGFloat
    @ViewBuilder let page: Page
    @ViewBuilder let sidebar: Sidebar
    /// The window's bar along the top of the page, over the page and the
    /// sidebar, given the page's area in its own coordinates.
    let pageBar: (Anchor<CGRect>?) -> PageBar

    // MARK: - Actions - Hosting

    func makeNSView(context: Context) -> Stage {
        Stage(page: page, sidebar: sidebar, pageBar: pageBar, edge: placement.edge)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Stage, context: Context) -> CGSize? {
        // The shell gives the stage the window; nothing inside it is measured.
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    func updateNSView(_ view: Stage, context: Context) {
        let transaction = context.transaction
        let animates = transaction.animation != nil && !transaction.disablesAnimations
        view.windowControls = windowControls
        view.isInert = isInert
        view.pageBarHeight = pageBarHeight
        view.show(page: page, sidebar: sidebar, pageBar: pageBar)
        view.place(placement, direction: context.environment.layoutDirection, motion: animates ? motion : nil)
    }
}
