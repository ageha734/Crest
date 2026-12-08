import SwiftUI

/// The card a floating sidebar stands on: `backdrop` behind it, a rounded
/// edge with a hairline border where it `showsBorder`, and the floating
/// shadow when it `showsShadow`.
/// A docked sidebar wears none of it but keeps the same clip at no radius, so
/// the native Space pager under it is never rebuilt as the sidebar changes
/// between docked and floating.
///
/// Everything the card wears is part of it for as long as it is a card, so
/// it moves with the card in every slide: the shadow comes and goes by its
/// strength, `lift`, rather than by being added and taken away. A view added
/// or taken away while the card slides would stand at the card's resting
/// place, fading, while the card moved past it.
struct BrowserSidebarCardSurface<Backdrop: View>: ViewModifier {
    // MARK: - Variables

    let isFloating: Bool
    let showsShadow: Bool
    /// Whether a hairline in the window's ink rims the card. Cards laid side
    /// by side on a Space's colour, as the Space manager lays them, stand
    /// without it, where a light rim would ring a dark card.
    let showsBorder: Bool
    /// How much of its shadow the card casts, from none to all of it.
    let lift: Double
    /// Whether a card that has just docked still wears its backdrop while
    /// the docked sidebar settles: the page slides out from under it then,
    /// and the backdrop keeps the page from showing through the sidebar. Its
    /// rim and shadow fade as it settles.
    let isSettling: Bool
    let cornerRadius: CGFloat
    let backdrop: Backdrop

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: isFloating ? cornerRadius : 0, style: .continuous)
    }

    /// Whether the card's backdrop, rim and shadow are on it: while it floats
    /// or hides, and while it settles into the docked sidebar.
    private var wearsCard: Bool {
        isFloating || isSettling
    }

    /// How far inside the card's edge the shape casting its shadow stops, so
    /// the window's colour behind the card never shows through the softened
    /// pixels along its rounded corners.
    private static var shadowBackingInset: CGFloat { 1 }

    private static var shadowBackingColor: Color {
        #if os(macOS)
            CrestColor.windowBackground
        #else
            Color(uiColor: .secondarySystemBackground)
        #endif
    }

    // MARK: - Initializers

    init(
        isFloating: Bool = true, showsShadow: Bool, showsBorder: Bool = true, lift: Double = 1,
        isSettling: Bool = false, cornerRadius: CGFloat = BrowserSidebarPresentation.floatingCardCornerRadius,
        @ViewBuilder backdrop: () -> Backdrop
    ) {
        self.isFloating = isFloating
        self.showsShadow = showsShadow
        self.showsBorder = showsBorder
        self.lift = lift
        self.isSettling = isSettling
        self.cornerRadius = cornerRadius
        self.backdrop = backdrop()
    }

    // MARK: - Actions - Presentation

    func body(content: Content) -> some View {
        content
            .background {
                if wearsCard {
                    // On at once when a docked sidebar lifts into a card, so
                    // the page sliding in under it never shows through; once
                    // docked, it fades into the window's own backdrop. It
                    // fades as one layer: faded layer by layer, the window's
                    // colour at its base would show through the Space's
                    // colours over it halfway through the fade.
                    backdrop
                        .compositingGroup()
                        .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(settleAnimation)))
                }
            }
            // A docked sidebar's list runs on under the bottom safe area, into
            // the display's corner, as the page beside it does; a floating
            // card clips directly to its rounded shape without an offscreen
            // compositingGroup pass. Keeping one structural clip identity avoids
            // tearing down the native Space pager when toggling docked/floating.
            #if os(macOS)
                .clipShape(shape)
            #else
                .mask {
                    shape.ignoresSafeArea(.container, edges: isFloating ? [] : .bottom)
                }
            #endif
            .background {
                if wearsCard, showsShadow {
                    // The shape casting the shadow fades with it as the card
                    // docks, so it is gone before the backdrop over it is.
                    shape
                        .inset(by: Self.shadowBackingInset)
                        .fill(Self.shadowBackingColor)
                        .opacity(isFloating ? 1 : 0)
                        .crestElevation(.floatingSidebar, scale: isFloating ? lift : 0)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if wearsCard, showsBorder {
                    shape
                        .strokeBorder(
                            .primary.opacity(BrowserRootMetrics.floatingSidebarBorderOpacity),
                            lineWidth: BrowserRootMetrics.floatingSidebarBorderWidth
                        )
                        .opacity(isFloating ? 1 : 0)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.interaction, shape)
    }

    /// How the backdrop gives way to the window's own once the card has
    /// docked: the window's backdrop wears the same colours, so a short fade
    /// is all that changes.
    private var settleAnimation: Animation {
        CrestMotion.sidebarDockAttachment
    }
}
