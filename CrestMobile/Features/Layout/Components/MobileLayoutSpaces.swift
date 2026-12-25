import SwiftUI

/// The way between Spaces side by side, where the row has room for every one
/// of them, or one button that lists them.
struct MobileLayoutSpaces: View {
    // MARK: - Static Variables

    /// The most Spaces a row shows side by side. More make one button, since
    /// a switcher this narrow would scroll.
    private static let mostSideBySide = 3
    /// What the switcher gives up of its own insets in a well it shares a line
    /// in.
    private static let wellTrim =
        MobileLayoutSideLines.sharedWellInset - BrowserSpaceSwitcherLayout.scrollingTrackHorizontalInset

    // MARK: - Variables

    /// Whether the piece has a line of a side to itself, which the Spaces
    /// start at its leading edge, as in a row, and scroll along once they
    /// don't fit.
    let isLine: Bool
    let name: MobileLayoutPieceSummary
    let context: MobileLayoutPieceContext

    @Environment(\.spacePagerPresentation) private var pager
    @Environment(\.sharesLayoutLine) private var sharesLine

    /// The width that shows every Space, each as wide as a finger.
    private var fullWidth: CGFloat {
        let count = context.browser.availableSpaces.count
        guard count <= Self.mostSideBySide else { return MobileLayoutButtonLook.size.width }
        return CGFloat(max(1, count)) * MobileLayoutButtonLook.size.width
            + 2 * CrestSpaceIconPickerMetrics.trackPadding
    }

    /// The width of a line's Spaces side by side, rather than spread over it.
    private var lineWidth: CGFloat {
        let appearance = BrowserDeviceAppearanceStore.shared
        let style: CrestSpaceIconPickerStyle = appearance.shownSpaceIcons.showsDots ? .touch.dotted() : .touch
        let scale = appearance.spaceIconSizing.largestScale(chosen: appearance.spaceIconScale)
        return style.scaled(by: scale).contentWidth(spaceCount: context.browser.availableSpaces.count)
            + 2 * BrowserSpaceSwitcherLayout.scrollingTrackHorizontalInset
    }

    var body: some View {
        if isLine {
            switcher
                .padding(.horizontal, sharesLine && context.isArranging ? Self.wellTrim : 0)
                .frame(maxWidth: lineWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if fullWidth > MobileLayoutButtonLook.size.width {
            MobileLayoutFoldingPiece(fullWidth: fullWidth) {
                switcher
                    // The switcher's own insets hold it off a side's edges.
                    .padding(.horizontal, -BrowserSpaceSwitcherLayout.scrollingTrackHorizontalInset)
                    .padding(.top, -BrowserSpaceSwitcherLayout.scrollingTrackTopInset)
            } folded: {
                button
            }
        } else {
            button
        }
    }

    // MARK: - Actions - Drawing

    private var switcher: some View {
        BrowserSpaceSwitcher(browser: context.browser, capabilities: context.capabilities) {
            context.go(to: $0, through: pager)
        }
    }

    private var button: some View {
        MobileLayoutSpacesMenu(name: name, context: context)
            .modifier(MobileLayoutButtonLook(form: .bar))
            .modifier(MobileLayoutRunGlass())
    }
}
