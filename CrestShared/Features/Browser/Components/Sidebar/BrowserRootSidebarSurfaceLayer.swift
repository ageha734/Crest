import SwiftUI

struct BrowserRootSidebarSurfaceLayer<Content: View>: View {
    // MARK: - Variables

    private let givenPresentation: BrowserSidebarPresentation
    let width: CGFloat
    let edge: HorizontalEdge
    let space: SpaceModel?
    let reduceTransparency: Bool
    let spaces: [SpaceModel]
    /// Whether the pointer brought a floating sidebar out by reaching the
    /// window edge.
    let isRevealedByPointer: Bool
    /// Whether the sidebar's edge is being dragged to resize it, which keeps
    /// a floating sidebar out until the drag lets go.
    let isResizing: Bool
    /// Whether the sidebar is on its way between docked and floating, while
    /// a card that has just docked settles into the docked sidebar.
    let isMorphing: Bool
    let hoverChanged: @MainActor @Sendable (Bool) -> Void
    let content: Content

    @Environment(\.browserWindowCornerRadius) private var windowCornerRadius
    @Environment(\.browserSidebarStagedPresentation) private var stagedPresentation

    // MARK: - Initializers

    init(
        presentation: BrowserSidebarPresentation,
        width: CGFloat,
        edge: HorizontalEdge = .leading,
        space: SpaceModel?,
        reduceTransparency: Bool,
        spaces: [SpaceModel] = [],
        isRevealedByPointer: Bool = false,
        isResizing: Bool = false,
        isMorphing: Bool = false,
        hoverChanged: @escaping @MainActor @Sendable (Bool) -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.givenPresentation = presentation
        self.width = width
        self.edge = edge
        self.space = space
        self.reduceTransparency = reduceTransparency
        self.spaces = spaces
        self.isRevealedByPointer = isRevealedByPointer
        self.isResizing = isResizing
        self.isMorphing = isMorphing
        self.hoverChanged = hoverChanged
        self.content = content()
    }

    // MARK: - Actions - Presentation

    /// The place the sidebar draws itself in: the shell's, or, where the
    /// window's stage carries the sidebar away and back, the place it last
    /// showed in.
    private var presentation: BrowserSidebarPresentation {
        stagedPresentation ?? givenPresentation
    }

    var body: some View {
        cardSurface
            .padding(.horizontal, surfaceInset)
            .padding(.bottom, surfaceInset)
            .padding(.top, surfaceTopInset)
            .frame(width: surfaceRegionWidth)
            .frame(maxHeight: .infinity)
            #if os(macOS)
                .background {
                    // The gap around a floating card stands over the window's
                    // frame, and moves the window as the frame does.
                    if usesFloatingCardAppearance, presentation.showsSidebar {
                        BrowserWindowTitleBarSurface().accessibilityHidden(true)
                    }
                }
            #endif
            .contentShape(.interaction, .rect)
            #if os(macOS)
                .overlay {
                    // A hidden sidebar tracks nothing, and its tracker would
                    // stay over the page it slid away from, where it would
                    // take the page's cursor updates.
                    if presentation.showsSidebar {
                        // A floating card keeps its hover over a margin of the
                        // page beside it. The tracker never takes hits, so the
                        // page still gets every click and scroll there.
                        BrowserSidebarHoverTracker(
                            isRevealedByPointer: isRevealedByPointer,
                            isResizing: isResizing,
                            exitMargin: presentation.exitMargin,
                            exitEdge: pageEdge,
                            onHoverChange: hoverChanged
                        )
                        .padding(pageEdge == .leading ? .leading : .trailing, -presentation.exitMargin)
                        .accessibilityHidden(true)
                    }
                }
            #else
                .onHover(perform: hoverChanged)
            #endif
            .offset(x: hiddenOffset)
            .allowsHitTesting(presentation.showsSidebar)
            .accessibilityHidden(!presentation.showsSidebar)
            .zIndex(
                presentation == .floating
                    ? BrowserRootMetrics.floatingSidebarZIndex
                    : 0
            )
    }

    private var cardSurface: some View {
        content
            // The column's own layout settles at once when the sidebar
            // changes place, and the column moves as one piece with the
            // surface around it: its rows, header and native Space pages
            // take the surface's transition rather than standing still
            // while the card slides in around them.
            .animation(nil, value: presentation)
            .geometryGroup()
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .modifier(
                // The card's inset, corners and shadow change with the card
                // as it docks and lifts, on the motion that moves it, so it
                // settles as one piece rather than jumping into place.
                BrowserSidebarCardSurface(
                    isFloating: usesFloatingCardAppearance,
                    showsShadow: !reduceTransparency,
                    lift: presentation == .floating ? 1 : 0,
                    isSettling: isMorphing,
                    cornerRadius: BrowserSidebarPresentation.floatingCardCornerRadius(
                        inWindowCornerRadius: windowCornerRadius)
                ) {
                    SpaceBackdropBlend(spaces: spaces, selectedSpace: space) {
                        BrowserFloatingSidebarCardBackground(space: $0)
                    }
                }
            )
    }

    private var usesFloatingCardAppearance: Bool {
        presentation != .docked
    }

    private var surfaceInset: CGFloat {
        usesFloatingCardAppearance
            ? BrowserSidebarPresentation.floatingCardInset
            : 0
    }

    /// How far a floating card hangs from the window's top: below the
    /// window's top section while the address bar is on top, so back, forward
    /// and the field stay in reach.
    private var surfaceTopInset: CGFloat {
        guard usesFloatingCardAppearance,
            BrowserDeviceAppearanceStore.shared.addressBarPlacement.showsBarInPageCards
        else { return surfaceInset }
        return BrowserPageBarMetrics.topSectionHeight
    }

    private var surfaceRegionWidth: CGFloat {
        usesFloatingCardAppearance
            ? BrowserSidebarPresentation.floatingHoverRegionWidth(
                sidebarWidth: width
            )
            : width
    }

    /// The side of the sidebar the page lies on.
    private var pageEdge: HorizontalEdge {
        edge == .leading ? .trailing : .leading
    }

    /// How far a hidden sidebar slides out past its edge. SwiftUI already
    /// mirrors an offset in a right-to-left layout, so it is given towards
    /// the trailing edge.
    private var hiddenOffset: CGFloat {
        guard presentation == .collapsed else { return 0 }
        return edge == .leading ? -surfaceRegionWidth : surfaceRegionWidth
    }
}

extension EnvironmentValues {
    /// The place a sidebar the window's stage carries draws itself in: where
    /// it last showed, while the stage slides it away and hides it.
    @Entry var browserSidebarStagedPresentation: BrowserSidebarPresentation?
}
