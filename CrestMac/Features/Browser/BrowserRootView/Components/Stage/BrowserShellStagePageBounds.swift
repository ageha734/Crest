import SwiftUI

/// The page's area as the window's other layers read it: where the page
/// settles, given at once rather than frame by frame.
struct BrowserShellStagePageBounds: View {
    // MARK: - Variables

    let placement: BrowserShellStagePlacement

    // MARK: - Actions - Presentation

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: placement.edge == .leading ? placement.reserve : 0)
            Color.clear.anchorPreference(key: BrowserRootPageBoundsKey.self, value: .bounds) { $0 }
            Color.clear.frame(width: placement.edge == .trailing ? placement.reserve : 0)
        }
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
