import SwiftUI

/// The selected tab's surface, which the native sidebar list draws under the
/// row it lies on and glides to the next row the selection takes. Each row
/// draws only what lies on it, so the highlight looks as a selected row's
/// own surface does.
struct SidebarListHighlight: View {
    // MARK: - Static Variables

    /// The corners of the highlight's surface.
    static var cornerRadius: CGFloat { BrowserSidebarMetrics.layerCornerRadius(depth: 0) }

    /// How far the surface stands in from the top and foot of its row: half
    /// the separation between rows.
    private static var verticalInset: CGFloat {
        BrowserSidebarDensity.current.rowSeparation(
            hasBorders: BrowserDeviceAppearanceStore.shared.tabs.borders == .all) / 2
    }

    // MARK: - Variables

    let context: BrowserSidebarListContext

    @Environment(\.sidebarSpacePresentation) private var spacePresentation

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(
                BrowserTabAppearanceSurface(
                    appearance: BrowserDeviceAppearanceStore.shared.tabs,
                    accent: Self.accent(of: context, presentation: spacePresentation), isPinned: false,
                    isSelected: true, isHovering: false)
            )
            .padding(.vertical, Self.verticalInset)
            .padding(.horizontal, BrowserSidebarMetrics.layerInset)
            .environment(\.sidebarLayerDepth, 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - Actions - Drawing

    /// Where the surface lies in a row of `bounds`.
    static func surface(in bounds: CGRect) -> CGRect {
        bounds.insetBy(dx: BrowserSidebarMetrics.layerInset, dy: verticalInset)
    }

    /// The accent a row in `context`'s Space draws its selection with.
    static func accent(of context: BrowserSidebarListContext, presentation: SidebarSpacePresentation?) -> Color {
        let branding = presentation?.branding ?? context.space.settings.look
        return (BrowserDeviceAppearanceStore.shared.tabs.color ?? branding.primaryColor ?? SpaceBranding.fallbackColor)
            .color
    }
}
