import SwiftUI

/// The Space manager's board: every Space of the window's workspace as a
/// card, side by side in the Spaces' order, with a card at the end that adds
/// one. Each card is the Space's page of the window's sidebar, as wide as the
/// sidebar. A tab or folder drags with the sidebar's own drag, to another
/// place on its card or onto another Space's, and a card drags to a new place
/// in the order, into a group or out of one. As the board appears, the cards
/// slide in from the window's trailing edge like a stack being dealt. A
/// Space's settings open beside its card: the card slides to the
/// board's first place, the others drop away below the board, and the
/// Space's page of Settings appears beside it until it closes. The board
/// drags with `drag`, which it lends the window while it shows.
struct BrowserSpaceBoard: View, Equatable {
    // MARK: - Variables

    let model: BrowserRootModel
    let drag: BrowserSpaceBoardDrag

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.drag === rhs.drag
    }

    var body: some View {
        BrowserSpaceBoardCards(model: model, drag: drag)
            .equatable()
            .onChange(of: model.spaceManager.isPresented, initial: true) { _, isPresented in
                if isPresented { model.spaceBoardDrag = drag } else { stopDragging() }
            }
            .onDisappear { stopDragging() }
    }

    /// Lets go of whatever the board carries, and takes its drag back from
    /// the window, as the Space manager goes. A board that carries nothing
    /// changes nothing its cards read.
    private func stopDragging() {
        if drag.isDragging { drag.cancel() }
        let rows = drag.rows.sidebarReorderState
        if rows.hasLiftInFlight { rows.cancel() }
        if model.spaceBoardDrag === drag { model.spaceBoardDrag = nil }
    }
}

/// The board's cards, side by side. They stand apart from the Space manager
/// around them, so its ground spreading or drawing back lays none of them out
/// again.
private struct BrowserSpaceBoardCards: View, Equatable {
    // MARK: - Variables

    let model: BrowserRootModel
    let drag: BrowserSpaceBoardDrag

    /// The cards show their Spaces' tabs: the Library stays in the window's
    /// sidebar, so theirs never opens.
    @State private var utilityPresentation = BrowserUtilityPresentationState()
    @Namespace private var commandSurfaceNamespace
    @Namespace private var tabPromotionNamespace
    /// The part of the board the cards show through, which the sidebar's
    /// drag clips their rows and columns to, as a sidebar's pager does its
    /// pages: a card scrolled out of view takes no drop.
    @State private var dropViewportID = UUID()
    /// Where the board is scrolled to, which an item carried to its edge
    /// moves.
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.drag === rhs.drag
    }

    var body: some View {
        let drag = drag
        let spaces = model.browser.availableSpaces
        let order = drag.spaceOrder ?? spaces.map(\.id)
        let ordered = order.compactMap { id in spaces.first { $0.id == id } }
        let actions = BrowserSpaceBoardActions(model: model)
        let sidebarWidth = model.sidebarWidth
        let sidebar = sidebarContext(spaces: spaces, actions: actions)
        let available = Set(spaces.map(\.id))
        let groups = model.browser.spaceGroups.map { $0.map(\.id).filter(available.contains) }.filter { !$0.isEmpty }
        let edited = model.spaceManager.editedSpaceID.flatMap { id in ordered.first { $0.id == id } }
        let editedIndex = edited.flatMap { space in ordered.firstIndex { $0.id == space.id } }
        let trays = BrowserSpaceBoardTrays(
            groups: groups, carry: drag.carry, joining: drag.joiningGroup, order: ordered.map(\.id))
        let pace = BrowserSpaceManagerPace.chosen(reducesMotion: reduceMotion)
        let spaceManager = model.spaceManager
        return GeometryReader { proxy in
            let cardSize = CGSize(
                width: sidebarWidth, height: max(0, proxy.size.height - 2 * BrowserSpaceBoardMetrics.margin))
            let context = BrowserSpaceBoardContext(
                browser: model.browser, pages: model.pages, spaceAccess: model.spaceAccess, drag: drag,
                actions: actions, groups: groups, cardSize: cardSize, isEditing: edited != nil, sidebar: sidebar,
                commandSurfaceNamespace: commandSurfaceNamespace, tabPromotionNamespace: tabPromotionNamespace)
            let deal = BrowserSpaceBoardDealPath(boardWidth: proxy.size.width, cardWidth: sidebarWidth)
            let focus = BrowserSpaceBoardFocusPath(
                editedIndex: editedIndex, stride: context.stride, scroll: drag.scroll, fall: proxy.size.height)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: BrowserSpaceBoardMetrics.gap) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, space in
                        BrowserSpaceBoardCard(space: space, context: context)
                            .background(alignment: .topLeading) {
                                if let members = trays.members(underPrimary: space.id) {
                                    BrowserSpaceBoardGroupTray(
                                        space: space, members: members,
                                        strain: trays.strain(underPrimary: space.id, drag: drag),
                                        stride: context.stride, cardSize: cardSize
                                    )
                                    .opacity(edited == nil ? 1 : 0)
                                    .animation(CrestMotion.spaceManagerFocus, value: edited == nil)
                                }
                            }
                            .modifier(
                                BrowserSpaceBoardDeal(
                                    index: index, distance: deal.distance(forCardAt: index), pace: pace,
                                    state: spaceManager)
                            )
                            .modifier(focus.focus(forCardAt: index))
                            .modifier(
                                BrowserSpaceBoardCarried(
                                    spaceID: space.id, drag: drag,
                                    restingZIndex: index == editedIndex ? 1 : trays.restingZIndex(of: space.id)))
                    }
                    BrowserSpaceBoardNewSpaceCard(size: cardSize, addSpace: actions.addSpace)
                        .modifier(
                            BrowserSpaceBoardDeal(
                                index: ordered.count, distance: deal.distance(forCardAt: ordered.count), pace: pace,
                                state: spaceManager)
                        )
                        .modifier(focus.focus(forCardAt: ordered.count))
                        .zIndex(-Double(ordered.count))
                }
                .padding(BrowserSpaceBoardMetrics.margin)
                .environment(\.browserSidebarDropViewportID, dropViewportID)
            }
            .scrollPosition($scrollPosition)
            .scrollDisabled(edited != nil)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x
            } action: { _, offset in
                drag.scrolled(to: offset)
            }
            .background {
                // Every card, the one that adds a Space too, takes one place.
                let end = max(
                    0,
                    CGFloat(ordered.count + 1) * context.stride - BrowserSpaceBoardMetrics.gap
                        + 2 * BrowserSpaceBoardMetrics.margin - proxy.size.width)
                BrowserSpaceBoardWheelLayer(state: spaceManager, isEditing: edited != nil) { distance in
                    scrollPosition.scrollTo(x: min(end, max(0, drag.scroll + distance)))
                }
            }
            .scrollIndicators(edited == nil ? .automatic : .hidden)
            .animation(CrestMotion.collection, value: order)
            .overlay(alignment: .topLeading) {
                ZStack {
                    if let edited {
                        BrowserSpaceManagerSettings(model: model, space: edited)
                            .padding(.leading, context.stride)
                            .padding(BrowserSpaceBoardMetrics.margin)
                            .transition(Self.settingsTransition)
                    }
                }
            }
            .animation(CrestMotion.spaceManagerFocus, value: edited?.id)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: BrowserSidebarReorderSpace.globalSpace)
            } action: { [reorder = drag.rows.sidebarReorderState, id = dropViewportID] frame in
                reorder.register(sidebarViewport: frame, for: id)
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                drag.viewport = frame
            }
            .task(id: drag.isDragging) { await scrollAtEdges() }
        }
        .browserSpaceGroupChangeConfirmation(
            Bindable(drag).pendingGroupChange, browser: model.browser, spaceAccess: model.spaceAccess
        )
        .browserSpaceDeletionConfirmation(
            Bindable(model.spaceManager).pendingDeletion, browser: model.browser, spaceAccess: model.spaceAccess,
            dataDeleter: model.browser.family.spaceDataDeleter ?? model.pages
        )
        .onDisappear { drag.rows.sidebarReorderState.removeSidebarViewport(for: dropViewportID) }
    }

    /// How a Space's settings come in beside its card, once the card is on
    /// its way, and go as it returns.
    private static var settingsTransition: AnyTransition {
        .asymmetric(
            insertion: .scale(scale: CrestMotion.entranceScale, anchor: .leading).combined(with: .opacity)
                .animation(CrestMotion.spaceManagerFocus.delay(CrestMotion.spaceManagerSettingsDelay)),
            removal: .opacity.animation(CrestMotion.spaceManagerGather))
    }

    /// Scrolls the board while something carried across it stays near one of
    /// its edges, faster the nearer it is, until it is let go.
    private func scrollAtEdges() async {
        let zone = BrowserSpaceBoardMetrics.edgeScrollZone
        while drag.isDragging, !Task.isCancelled {
            let frame = drag.viewport
            let x = drag.location.x
            let depth =
                x < frame.minX + zone
                ? -min(1, (frame.minX + zone - x) / zone)
                : x > frame.maxX - zone ? min(1, (x - frame.maxX + zone) / zone) : 0
            if depth != 0 {
                scrollPosition.scrollTo(x: max(0, drag.scroll + depth * BrowserSpaceBoardMetrics.edgeScrollStep))
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    // MARK: - Actions - Sidebar

    /// What the cards' sidebar pages read, as the window's sidebar pages read
    /// the window's: rows that open their tab in its Space and drag with the
    /// Space manager's own sidebar drag, and Edit Space, history and a new
    /// Space through the board.
    private func sidebarContext(spaces: [SpaceModel], actions: BrowserSpaceBoardActions) -> BrowserSidebarContext {
        let browser = model.browser
        var capabilities = BrowserInteractionCapabilities()
        capabilities.pairsRowWithPromotedSurface = false
        // A card's empty space picks the card up rather than moving the window.
        capabilities.movesWindowFromEmptySpace = false
        // A new tab would take the person out of the Space manager.
        capabilities.opensNewTabs = false
        let createSpace: (() -> Void)? = browser.isTemporaryWorkspace ? nil : { actions.addSpace() }
        let chromeActions = BrowserSidebarChromeActions(
            presentSpaceSettings: { actions.openSettings(for: $0.spaceID) }, presentHistory: { actions.showHistory() },
            createSpace: createSpace)
        let utilityActions = BrowserSidebarUtilityCoordinator(
            browser: browser, pages: model.pages, spaceAccess: model.spaceAccess
        ).actions
        return BrowserSidebarContext(
            sidebarInteraction: drag.rows, browser: browser,
            pageAccess: BrowserSidebarPageAccess(pages: model.pages, browser: browser, spaceAccess: model.spaceAccess),
            spaceAccess: model.spaceAccess, capabilities: capabilities, availableSpaces: spaces,
            utilityPresentation: utilityPresentation,
            utilityActions: utilityActions, utilitySearchText: .constant(""),
            utilityFilter: .constant(UtilityFilter.everything), chromeActions: chromeActions,
            selectSpace: { actions.showSpace($0) }, confirmClearHistory: { _ in }, dismissUtilityOnBlankSpace: {},
            toggleUtilitySwitcher: {})
    }
}

/// Carries a card along the board while the person drags it: it stays as it
/// was and follows the pointer above every other card, which make room for
/// it, and keeps out of their reflow, so it never lags the pointer. Let go,
/// it settles into its place, still above the others until it lies there.
private struct BrowserSpaceBoardCarried: ViewModifier {
    // MARK: - Static Variables

    /// Where a carried card stacks: above every card lying in its place.
    private static let carriedZIndex: Double = 1000

    // MARK: - Variables

    let spaceID: UUID
    let drag: BrowserSpaceBoardDrag
    /// Where the card stacks while it lies in its place.
    let restingZIndex: Double

    func body(content: Content) -> some View {
        let offset = drag.carriedOffset(of: spaceID)
        content
            .offset(x: offset ?? 0)
            .zIndex(offset != nil || drag.isSettling(spaceID) ? Self.carriedZIndex : restingZIndex)
            .transaction { transaction in
                if offset != nil { transaction.animation = nil }
            }
    }
}

/// The card under a group of Spaces, behind its primary's card and every
/// Sub-Space's after it: drawn in the primary's own colours, as its card is,
/// standing out past the group's cards by the same padding on every side,
/// its corners following theirs. It shows why the group moves as one when
/// its primary is carried, carried along with the primary's card. A rim in
/// the primary's colour shows as a carried Sub-Space is pulled past it, and
/// it draws in to the rest once the Sub-Space comes out.
private struct BrowserSpaceBoardGroupTray: View {
    /// The group's primary.
    let space: SpaceModel
    /// How many cards it lies under.
    let members: Int
    /// How far a carried Sub-Space is pulled past the group, from 0 to 1.
    let strain: CGFloat
    let stride: CGFloat
    let cardSize: CGSize

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let padding = BrowserSpaceBoardMetrics.groupTrayPadding
        let shape = RoundedRectangle(
            cornerRadius: BrowserSidebarPresentation.floatingCardCornerRadius + padding, style: .continuous)
        BrowserFloatingSidebarCardBackground(space: space)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(space.settings.look.primaryColor.color.opacity(strain), lineWidth: 2)
            }
            .background {
                if !reduceTransparency {
                    shape.fill(CrestColor.windowBackground).padding(1).crestElevation(.floatingSidebar, scale: 1)
                }
            }
            .frame(
                width: CGFloat(members) * stride - BrowserSpaceBoardMetrics.gap + 2 * padding,
                height: cardSize.height + 2 * padding
            )
            .offset(x: -padding, y: -padding)
            .animation(CrestMotion.collection, value: members)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Which cards lie on a group's card, as the board lays them out now: every
/// group of more than one Space, less a carried Sub-Space that came out of
/// it, and with a carried Space that stands among its cards to join it. A
/// group's card lies behind its primary's card, so each Sub-Space's card
/// stacks just above its primary's and lies on it.
private struct BrowserSpaceBoardTrays {
    /// The groups as they stand, each primary first.
    private let groups: [[UUID]]
    /// Where each Space stands in the order the board lays out.
    private let places: [UUID: Int]
    private let carry: BrowserSpaceBoardDrag.Carry?
    /// The primary of the group the carried Space would join, or nil.
    private let joining: UUID?

    init(groups: [[UUID]], carry: BrowserSpaceBoardDrag.Carry?, joining: UUID?, order: [UUID]) {
        self.groups = groups.map { group in
            guard let carry else { return group }
            if let joining, group.first == joining { return group + [carry.liftedID] }
            guard carry.isOut || joining != nil, carry.group?.first == group.first else { return group }
            return group.filter { $0 != carry.liftedID }
        }
        places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        self.carry = carry
        self.joining = joining
    }

    /// How many cards lie on the group's card behind `spaceID`, its own
    /// included, or nil when `spaceID` is no primary of a group of more.
    func members(underPrimary spaceID: UUID) -> Int? {
        guard let group = groups.first(where: { $0.first == spaceID }), group.count > 1 else { return nil }
        return group.count
    }

    /// How far a carried Sub-Space is pulled past the group of `spaceID`, or
    /// all the way where a carried Space would join it.
    @MainActor
    func strain(underPrimary spaceID: UUID, drag: BrowserSpaceBoardDrag) -> CGFloat {
        if joining == spaceID { return 1 }
        return carry?.group?.first == spaceID && carry?.isOut == false ? drag.groupStrain : 0
    }

    /// Where the card of `spaceID` stacks while it lies in its place: each
    /// card below the one before it, so the first lies on top as the cards
    /// are dealt, and a Sub-Space just above its primary, on its group's
    /// card.
    func restingZIndex(of spaceID: UUID) -> Double {
        let own = Double(places[spaceID] ?? 0)
        guard let group = groups.first(where: { $0.contains(spaceID) }), let primary = group.first,
            primary != spaceID, let place = places[primary]
        else { return -own }
        return -Double(place) + 0.5
    }
}

/// Where each card stands while a Space's settings show beside its card:
/// that card in the board's first place, wherever the board was scrolled, and
/// every other dropped below the board, out of sight. With no settings
/// showing, every card stands in its place.
private struct BrowserSpaceBoardFocusPath {
    /// The place of the card whose settings show, or nil.
    let editedIndex: Int?
    let stride: CGFloat
    /// How far the board was scrolled as the settings opened.
    let scroll: CGFloat
    /// How far below its place a card drops away.
    let fall: CGFloat

    /// How the card at `index` stands, nearer cards dropping away first.
    func focus(forCardAt index: Int) -> BrowserSpaceBoardFocus {
        guard let editedIndex else { return BrowserSpaceBoardFocus(offset: .zero, isAway: false, delay: 0) }
        guard index != editedIndex else {
            return BrowserSpaceBoardFocus(
                offset: CGSize(width: scroll - CGFloat(index) * stride, height: 0), isAway: false, delay: 0)
        }
        return BrowserSpaceBoardFocus(
            offset: CGSize(width: 0, height: fall), isAway: true,
            delay: Double(abs(index - editedIndex) - 1) * CrestMotion.spaceBoardDealStagger)
    }
}

/// Moves a card for a Space's settings: to the board's first place, or away
/// below the board, where it takes no presses, as the focus path says.
private struct BrowserSpaceBoardFocus: ViewModifier {
    let offset: CGSize
    /// Whether the card dropped away below the board.
    let isAway: Bool
    /// How long the card waits before it drops away.
    let delay: TimeInterval

    func body(content: Content) -> some View {
        content
            .offset(offset)
            .opacity(isAway ? 0 : 1)
            .animation(CrestMotion.spaceManagerFocus.delay(delay), value: isAway)
            .allowsHitTesting(!isAway)
            .accessibilityHidden(isAway)
    }
}

/// Where each of the Space manager's cards starts as the cards are dealt:
/// stacked just past the board's trailing edge, so each slides in from there
/// to its own place, the nearer places travelling farther. Every card, the
/// one that adds a Space too, is as wide as the window's sidebar.
private struct BrowserSpaceBoardDealPath {
    let boardWidth: CGFloat
    let cardWidth: CGFloat

    /// How far the card at `index` starts from its place: wholly past the
    /// edge, its shadow too.
    func distance(forCardAt index: Int) -> CGFloat {
        let slot = BrowserSpaceBoardMetrics.margin + CGFloat(index) * (cardWidth + BrowserSpaceBoardMetrics.gap)
        return max(boardWidth - slot, 0) + BrowserSpaceBoardMetrics.dealClearance
    }
}

/// Slides a card in from the stack past the board's edge to its place as the
/// Space manager comes in, a moment after the card before it, and back out
/// as it goes, all at once. The first card lies on top of the stack. Where
/// the cards lie in place from the start, it stays in its place.
///
/// Observes `state.covers` directly inside the modifier so toggling the deal
/// animation never re-evaluates `BrowserSpaceBoardCards` or any card's sidebar
/// contents, and groups the card's geometry so CoreAnimation transforms it as
/// one layer.
private struct BrowserSpaceBoardDeal: ViewModifier {
    let index: Int
    let distance: CGFloat
    let pace: BrowserSpaceManagerPace
    let state: BrowserSpaceManagerState

    func body(content: Content) -> some View {
        let isDealt = state.covers
        let offset = isDealt || pace.isInstant || pace.reducesMotion ? 0 : distance
        content
            .geometryGroup()
            // Drawn alone, so no row of the card measures itself again as
            // the card slides.
            .visualEffect { effect, _ in effect.offset(x: offset) }
            .opacity(isDealt || !pace.reducesMotion ? 1 : 0)
            .animation(animation(isDealt: isDealt), value: isDealt)
    }

    /// The card's slide in, after the card before it's, at the person's pace,
    /// or its slide out with the crossfade.
    private func animation(isDealt: Bool) -> Animation? {
        guard isDealt else { return pace.crossfade }
        let staggerIndex = min(index, 8)
        return pace.animation(
            CrestMotion.spaceBoardDeal.delay(Double(staggerIndex) * CrestMotion.spaceBoardDealStagger))
    }
}

/// Isolates `state.isPresented` observation for the wheel scroll handler so
/// opening and closing the Space manager never re-evaluates the board's cards.
private struct BrowserSpaceBoardWheelLayer: View {
    let state: BrowserSpaceManagerState
    let isEditing: Bool
    let scroll: @MainActor @Sendable (CGFloat) -> Void

    var body: some View {
        BrowserSpaceBoardWheel(isEnabled: !isEditing && state.isPresented, scroll: scroll)
    }
}
