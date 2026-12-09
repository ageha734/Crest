import AppKit
import SwiftUI

/// A hosting view on the stage that takes hits only over the part of it its
/// content stands in: the sidebar's, which fills the stage so the sidebar's
/// frames read as the window's, and the page bar's, which fills the page.
final class BrowserShellStageRegionHostingView<Content: View>: NSHostingView<Content> {
    // MARK: - Variables

    /// Where the content stands, in this view's coordinates.
    var hitRegion = NSRect.zero

    // MARK: - Actions - Hits

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard hitRegion.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point)
    }
}
