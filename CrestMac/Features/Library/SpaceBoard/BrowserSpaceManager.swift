import AppKit
import SwiftUI

/// The Space manager: its own place, where every Space is managed, apart
/// from every Space and tab and from the sidebar. The window crossfades cleanly
/// into it without resizing or reflowing the live web page: the Space
/// manager's ground fades in over the window with its bar while every Space's
/// card slides in from the window's trailing edge at its own size.
/// Its bar holds
/// its options, a new Space and Done. Closing runs back, uncovering the
/// window as it stood. Escape closes a Space's settings beside its card, and
/// then the Space manager, as Done, Show Spaces and the Library's Spaces tile
/// do. Its cards slide in at the pace the person chose in its options, or lie
/// in place from the start where they chose none.
struct BrowserSpaceManager: View {
    // MARK: - Variables

    let model: BrowserRootModel

    /// What the board carries, kept from one opening to the next.
    @State private var drag = BrowserSpaceBoardDrag()
    /// Whether the board stays mounted through the dismiss animation before
    /// tearing down its offscreen Space cards once closed.
    @State private var keepsBoard = false
    /// Deferred opening animation task cancelled if dismissed mid-frame.
    @State private var openTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var browser: BrowserStore { model.browser }
    private var state: BrowserSpaceManagerState { model.spaceManager }

    var body: some View {
        let shows = browser.showsSpaceManager
        let isPresented = state.isPresented
        ZStack {
            if isPresented {
                BrowserSpaceManagerWindowGround(state: state)
            }
            if isPresented || keepsBoard {
                BrowserSpaceManagerBoardOverlay(model: model, drag: drag, state: state, isPresented: isPresented)
            }
            if isPresented {
                BrowserSpaceManagerChromeOverlay(
                    model: model, state: state,
                    addSpace: BrowserSpaceBoardActions(model: model).addSpace,
                    done: { browser.presentSpaceManager(false) },
                    close: close
                )
            }
        }
        .onChange(of: shows, initial: true) { _, shows in
            if shows { open() } else { dismiss() }
        }
        .onDisappear { openTask?.cancel() }
    }

    // MARK: - Actions - Presenting

    /// Crossfades the window into the Space manager, as its cards slide in.
    private func open() {
        guard !state.isPresented || !state.covers else { return }
        openTask?.cancel()
        keepsBoard = true
        state.beginPresenting()
        let pace = BrowserSpaceManagerPace.chosen(reducesMotion: reduceMotion)
        if pace.isInstant {
            state.cover(true)
            state.finishCovering()
            return
        }
        // Let the newly mounted Space cards complete their initial layout and
        // GPU texture commit on frame 0 before starting the spring animation,
        // avoiding dropped frames at the start of the slide-in.
        openTask = Task { @MainActor in
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled, browser.showsSpaceManager else { return }
            withAnimation(crossfade) {
                state.cover(true)
            } completion: {
                guard state.covers else { return }
                state.finishCovering()
            }
        }
    }

    /// Crossfades the Space manager back into the window.
    private func dismiss() {
        openTask?.cancel()
        openTask = nil
        guard state.isPresented else { return }
        state.revealWindow()
        withAnimation(crossfade) {
            state.cover(false)
        } completion: {
            guard !state.covers else { return }
            state.finishDismissing()
            keepsBoard = false
        }
    }

    /// Closes the Space settings beside a card, or else the Space manager in
    /// the window.
    private func close() {
        guard state.editedSpaceID == nil else {
            state.stopEditing()
            return
        }
        browser.presentSpaceManager(false)
    }

    /// The crossfade between the window and the Space manager, at the pace
    /// the person chose for it, as a fade alone where motion is reduced.
    private var crossfade: Animation? {
        BrowserSpaceManagerPace.chosen(reducesMotion: reduceMotion).crossfade
    }
}

/// The Space manager's ground wherever no card covers it: it moves the
/// window, as the window's ground does. It lies under the board, so every
/// card, row and button on the board takes the pointer before it, and it reads
/// `covers` alone, so the Space manager does not re-evaluate as the crossfade
/// progresses.
private struct BrowserSpaceManagerWindowGround: View {
    let state: BrowserSpaceManagerState

    var body: some View {
        BrowserWindowTitleBarSurface()
            .ignoresSafeArea()
            .allowsHitTesting(state.covers)
            .accessibilityHidden(true)
    }
}

/// Hosts the Space manager's canvas ground and Space board while reading
/// `covers`, `showsBoard`, and `hidesWindow` inside this layer alone so
/// `BrowserSpaceManager` and `BrowserSpaceBoard` do not re-evaluate as the
/// crossfade progresses.
private struct BrowserSpaceManagerBoardOverlay: View {
    private static let awayDistance: CGFloat = 100_000

    let model: BrowserRootModel
    let drag: BrowserSpaceBoardDrag
    let state: BrowserSpaceManagerState
    let isPresented: Bool

    var body: some View {
        ZStack {
            CrestBrandTheme.canvas
                .modifier(BrowserSpaceBoardWindowScheme())
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .opacity(state.covers ? 1 : 0)
            BrowserSpaceBoard(model: model, drag: drag)
                .equatable()
                .padding(.top, BrowserChromeLayout.sidebarTitlebarHeight)
                .opacity(state.showsBoard ? 1 : 0)
        }
        // Closed, it lies far past the window's edge as well as out of
        // sight, so nothing of a card, the platform views of its
        // rows included, takes the pointer, a scroll or a hover.
        .offset(y: isPresented ? 0 : Self.awayDistance)
        .opacity(isPresented ? 1 : 0)
        // It takes the pointer once it covers the window, so nothing
        // under the pointer is hit-tested again on every frame of
        // the crossfade.
        .allowsHitTesting(state.hidesWindow)
        .accessibilityHidden(!isPresented)
    }
}

/// Hosts the Space manager's bar and Escape handler over the board while
/// isolating `state.covers` observation from the board below. Only the bar
/// takes the pointer here; the rest of the window is the board's.
private struct BrowserSpaceManagerChromeOverlay: View {
    let model: BrowserRootModel
    let state: BrowserSpaceManagerState
    let addSpace: () -> Void
    let done: () -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            BrowserSpaceManagerBar(model: model, addSpace: addSpace, done: done)
                .opacity(state.covers ? 1 : 0)
                .frame(maxHeight: .infinity, alignment: .top)
            BrowserSpaceManagerKeys(close: close)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

/// The window's own view while the Space manager comes and goes: it stays at
/// its exact 1:1 size and geometry so the live Chromium or WebKit page never
/// resizes, reflows, or reparents during the crossfade, goes out of reach while
/// the Space manager stands over it, and hides once the opaque canvas covers it.
struct BrowserSpaceManagerRecede: ViewModifier {
    let state: BrowserSpaceManagerState
    var guardsContent = true

    func body(content: Content) -> some View {
        let guards = guardsContent && state.isPresented
        content
            .opacity(state.hidesWindow ? 0 : 1)
            .allowsHitTesting(!guards)
            .accessibilityHidden(guards)
    }
}

/// Settings' ground behind the window's own view once the Space manager hides
/// the window underneath, ensuring the window keeps an opaque canvas backing.
struct BrowserSpaceManagerBackdrop: View {
    let state: BrowserSpaceManagerState

    var body: some View {
        if state.hidesWindow {
            CrestBrandTheme.canvas
                .modifier(BrowserSpaceBoardWindowScheme())
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The Space manager's bar along the window's top, beside the window's
/// buttons, which stand at its leading end while it shows: its name, and its
/// options, a new Space and Done at its far end. Its empty parts move the
/// window, as a title bar does.
private struct BrowserSpaceManagerBar: View {
    let model: BrowserRootModel
    let addSpace: () -> Void
    let done: () -> Void

    var body: some View {
        let metrics = BrowserInteractionCapabilities().navigationControlMetrics
        HStack(spacing: CrestSpacing.small) {
            Text("Spaces")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: CrestSpacing.small)
            BrowserSpaceManagerOptionsButton()
            Button("New Space", systemImage: "plus", action: addSpace)
                .buttonStyle(CrestButtonStyle(role: .secondary))
                .disabled(model.browser.isTemporaryWorkspace)
                .accessibilityIdentifier("space-manager-new-space")
            Button("Done", action: done)
                .buttonStyle(CrestButtonStyle(role: .primary))
                .accessibilityIdentifier("space-manager-done")
        }
        .padding(.leading, metrics.leadingAccessoryStart(besideWindowControls: true))
        .padding(.trailing, BrowserSpaceBoardMetrics.margin)
        .frame(height: BrowserChromeLayout.sidebarTitlebarHeight)
        .modifier(BrowserWindowControlsCenterLine(bandCenterY: BrowserChromeLayout.sidebarTitlebarHeight / 2))
        .background { BrowserWindowTitleBarSurface() }
        .modifier(BrowserSpaceBoardWindowScheme())
    }
}

/// Takes the keys from the page while the Space manager shows, so typing
/// never reaches the page it covers, and on Escape closes what the Space
/// manager opened last.
/// A field that has the keys, such as a Space's name in its settings, keeps
/// its own Escape. The page takes the keys back as the Space manager goes.
private struct BrowserSpaceManagerKeys: NSViewRepresentable {
    let close: () -> Void

    func makeNSView(context: Context) -> KeysView { KeysView() }

    func updateNSView(_ view: KeysView, context: Context) {
        view.close = close
    }

    static func dismantleNSView(_ view: KeysView, coordinator: ()) { view.stop() }

    final class KeysView: NSView {
        var close: () -> Void = {}
        private var monitor: Any?
        /// What had the keys as the Space manager opened.
        private weak var previousResponder: NSResponder?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            previousResponder = window.firstResponder
            window.makeFirstResponder(nil)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard BrowserShortcutHardwareKeyCode(rawValue: event.keyCode) == .escape else { return event }
                let closes = MainActor.assumeIsolated {
                    guard let self, let window = self.window, event.window === window,
                        !(window.firstResponder is NSText)
                    else { return false }
                    self.close()
                    return true
                }
                return closes ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let window, let previousResponder, window.firstResponder === window {
                window.makeFirstResponder(previousResponder)
            }
        }
    }
}
