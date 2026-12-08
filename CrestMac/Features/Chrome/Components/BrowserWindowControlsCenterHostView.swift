import AppKit

/// Follows where AppKit centres its window's own buttons, measured down from
/// the top of the window, so the bars beside them can share their centre line
/// whatever height the system gives the title bar.
@MainActor
final class BrowserWindowControlsCenterHostView: NSView {
    // MARK: - Static Variables

    /// The smallest move that counts as the buttons moving. Anything less
    /// would only redraw the bars beside them.
    private static let tolerance: CGFloat = 0.25

    // MARK: - Variables

    var centerChanged: ((CGFloat) -> Void)?

    private weak var observedWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var lastReportedCenter: CGFloat?

    // MARK: - Actions - Window

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        if observedWindow !== window {
            stopObservingWindow()
            observedWindow = window
            observe(window)
        }
        measureSoon()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    // MARK: - Actions - Observing

    func stopObservingWindow() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        observedWindow = nil
        lastReportedCenter = nil
    }

    /// AppKit lays the buttons out again with the title bar: as the window's
    /// toolbar comes or goes, as the window resizes, and as it leaves full
    /// screen, where the buttons stood in the title bar's own window.
    private func observe(_ window: NSWindow) {
        let center = NotificationCenter.default
        var observers = [NSWindow.didResizeNotification, NSWindow.didExitFullScreenNotification].map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.measureSoon()
                }
            }
        }
        if let button = window.standardWindowButton(.closeButton) {
            for view in [button, button.superview].compactMap({ $0 }) {
                observers.append(
                    center.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main) {
                        [weak self] _ in
                        MainActor.assumeIsolated {
                            self?.measureSoon()
                        }
                    }
                )
            }
        }
        self.observers = observers
    }

    // MARK: - Actions - Measuring

    /// Measures once whatever moved the buttons has finished laying out the
    /// title bar, such as the chrome giving the window its toolbar.
    private func measureSoon() {
        DispatchQueue.main.async { [weak self] in
            self?.measure()
        }
    }

    private func measure() {
        // In full screen the buttons stand in the title bar's own window,
        // which slides down over the page with the menu bar.
        guard let window, let button = window.standardWindowButton(.closeButton), button.window === window else {
            return
        }
        // A floating sidebar carries the buttons down with it, and over a
        // split's cards they share the cards' bars' line. AppKit's own centre
        // line lies that far above.
        let frame = button.convert(button.bounds, to: nil)
        let drop = (window.toolbar as? BrowserChromeToolbar)?.windowControlsDrop ?? 0
        let center = window.frame.height - frame.midY - drop
        if let lastReportedCenter, abs(lastReportedCenter - center) < Self.tolerance { return }
        lastReportedCenter = center
        centerChanged?(center)
    }
}
