import SwiftUI

struct BrowserUtilitySearchToolbar: View {
    // MARK: - Static Variables

    private static let crestSize: CGFloat = 16
    private static let crestLockSize: CGFloat = 4
    /// A Space's search is the address field it stands in for, to the point.
    private static let fieldMetrics = BrowserSidebarAddressFieldMetrics.pointer
    private static let controlSize = BrowserTabTrailingControlMetrics.pointer.controlSize

    // MARK: - Variables

    let surface: BrowserUtilitySurface
    @Binding var searchText: String
    @Binding var filter: UtilityFilter
    let morphNamespace: Namespace.ID
    /// The identity the toolbar shares with the address field it stands in
    /// for.
    let morph: BrowserCommandSurfaceMorph
    var clearHistory: (() -> Void)?
    /// The Space the search names and leads with the crest of, or nil for a
    /// search that leads with the magnifier.
    var space: BrowserSpaceIdentity? = nil
    /// The layout the list is in, for a search that ends with the switch
    /// between them, or nil for a list that has only rows.
    var layout: Binding<LibraryLayout>? = nil
    var focusRequest = 0
    var consumeFocusRequest: @MainActor (Int, BrowserUtilitySurface) -> Bool = { _, _ in false }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isSearchFocused: Bool
    @State private var isMounted = false
    @State private var hasGrownCrest = false
    /// How wide a Space's search is for its prompt, once measured.
    @State private var promptWidth: CGFloat?

    var body: some View {
        HStack(spacing: 6) {
            // As tall as the address field it stands in for.
            let field =
                searchField
                .onChange(of: focusRequest) { focusSearchIfRequested() }
                .onAppear {
                    isMounted = true
                    focusSearchIfRequested()
                }
                .onDisappear { isMounted = false }

            #if os(macOS)
                field
            #else
                field
                    .matchedGeometryEffect(
                        id: morph,
                        in: morphNamespace,
                        properties: .frame,
                        anchor: .center,
                        isSource: true
                    )
            #endif

            // A Space's search holds its layout switch and filter menu, as
            // the address field holds its site's controls; any other search
            // has them beside it.
            if space == nil {
                if let layout {
                    BrowserUtilityListLayoutSwitch(layout: layout)
                        .foregroundStyle(.secondary)
                }
                BrowserUtilityFilterMenu(
                    surface: surface,
                    filter: $filter,
                    clearHistory: clearHistory
                )
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The search: in a Space's Library, the address field it takes the
    /// place of, in that field's band, gutters and type, led by the Space's
    /// crest where the field shows its lock and ending with the list's own
    /// controls where it shows the site's; elsewhere, the design system's
    /// search field.
    @ViewBuilder
    private var searchField: some View {
        if let space {
            let metrics = Self.fieldMetrics
            HStack(spacing: metrics.contentSpacing) {
                // The crest grows in as the search takes the address field's
                // place.
                BrowserSpaceSymbolArtwork(identity: space, size: Self.crestSize, lockSize: Self.crestLockSize)
                    .scaleEffect(hasGrownCrest ? 1 : CrestMotion.entranceScale)
                    .frame(width: metrics.leadingGlyphSlot, height: metrics.leadingGlyphSlot)
                    .onAppear {
                        withAnimation(CrestMotion.spaceSwipe.unlessReducingMotion(reduceMotion)) {
                            hasGrownCrest = true
                        }
                    }
                    .accessibilityHidden(true)
                TextField(prompt, text: $searchText, prompt: Text(verbatim: fittedPrompt))
                    .textFieldStyle(.plain)
                    .font(.callout)
                    // Centred as the address is, on the field rather than
                    // between its controls.
                    .multilineTextAlignment(.center)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        promptWidth = $0
                    }
                    .padding(.leading, trailingWidth - (metrics.leadingGlyphSlot ?? 0))
                    .labelsHidden()
                    .accessibilityLabel(prompt)
                    .focused($isSearchFocused)
                if !searchText.isEmpty {
                    BrowserSidebarAddressClearButton(text: $searchText, font: metrics.clearControlFont)
                }
                HStack(spacing: metrics.accessorySpacing) {
                    if let layout {
                        BrowserUtilityListLayoutSwitch(layout: layout, controlSize: Self.controlSize)
                    }
                    BrowserUtilityFilterMenu(
                        surface: surface,
                        filter: $filter,
                        clearHistory: clearHistory,
                        controlSize: Self.controlSize
                    )
                }
            }
            .browserAddressFieldSurface(
                metrics: metrics, progress: 0, isLoading: false, isEditing: isSearchFocused,
                branding: space.branding)
        } else {
            CrestSearchField(
                text: $searchText, isFocused: $isSearchFocused, height: BrowserChromeLayout.addressHeight
            ) {
                TextField(prompt, text: $searchText)
            }
        }
    }

    /// The width of the controls that end a Space's search, which the text
    /// gives back on its leading side to stand centred in the field.
    private var trailingWidth: CGFloat {
        let count: CGFloat = layout == nil ? 1 : 2
        return count * Self.controlSize.width + (count - 1) * Self.fieldMetrics.accessorySpacing
    }

    private var prompt: String {
        guard let space else { return String(localized: surface.searchPrompt) }
        return surface.searchPrompt(in: space.name)
    }

    /// The prompt as the field has room for it, ending with an ellipsis when
    /// the Space's name makes it too long. A Mac field cuts its prompt partway
    /// through a letter, and a truncation mode would also keep the text typed
    /// into it from scrolling.
    private var fittedPrompt: String {
        #if os(macOS)
            guard let promptWidth else { return prompt }
            let font = NSFont.preferredFont(forTextStyle: .callout)
            func fits(_ line: String) -> Bool {
                (line as NSString).size(withAttributes: [.font: font]).width <= promptWidth
            }
            guard !fits(prompt) else { return prompt }
            var kept = prompt
            while !kept.isEmpty {
                kept.removeLast()
                let line = kept.trimmingCharacters(in: .whitespaces) + "…"
                if fits(line) { return line }
            }
        #endif
        return prompt
    }

    /// Only a mounted field may consume pending input; acknowledgement prevents replay on a later mount.
    private func focusSearchIfRequested() {
        guard isMounted, consumeFocusRequest(focusRequest, surface) else { return }
        isSearchFocused = true
    }
}

#if DEBUG
    #Preview("Search and filter") {
        @Previewable @State var query = ""
        @Previewable @State var filter = UtilityFilter.everything
        @Previewable @Namespace var namespace
        BrowserUtilitySearchToolbar(
            surface: .history, searchText: $query, filter: $filter, morphNamespace: namespace,
            morph: .utilitySearch(spaceID: SessionState.Seed.preview.spaces[0].id),
            clearHistory: {}
        )
        .padding().frame(width: 360)
    }
#endif
