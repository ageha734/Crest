import AppKit
import SwiftUI

/// The top edge of the sidebar card that carries the window's own buttons,
/// which keep their place on it however it moves: docked, floating, coming
/// out, going away, docking and lifting.
///
/// The buttons are AppKit's, in the title bar, so they cannot ride in the
/// card's own view tree. A marker along the card's top edge tells the window's
/// chrome each time SwiftUI moves the card, in the same update that draws the
/// card there, and the chrome puts the buttons at the same place on it. They
/// never run on an animation of their own, which would draw them a frame
/// behind the card.
@MainActor
final class BrowserWindowControlsAnchor {
    // MARK: - Variables

    fileprivate weak var marker: BrowserWindowControlsAnchorView?
    /// The window's chrome, while the card carries the buttons.
    weak var host: BrowserNativeWindowControlsHostView?

    /// The card's top edge, from its left end to its right, in its window's
    /// coordinates. The buttons ride at whichever end AppKit puts them at
    /// the side of, so a right-to-left window keeps them on the card too.
    var topEdge: CGRect? {
        guard let marker, marker.window != nil else { return nil }
        return marker.convert(marker.bounds, to: nil)
    }

    // MARK: - Actions - Tracking

    fileprivate func markerMoved() {
        host?.anchorMoved()
    }
}

/// Marks the top edge of the sidebar card for ``BrowserWindowControlsAnchor``.
/// It takes no space, presses or focus.
struct BrowserWindowControlsAnchorMarker: NSViewRepresentable {
    let anchor: BrowserWindowControlsAnchor

    func makeNSView(context: Context) -> BrowserWindowControlsAnchorView {
        let view = BrowserWindowControlsAnchorView()
        view.anchor = anchor
        return view
    }

    func updateNSView(_ nsView: BrowserWindowControlsAnchorView, context: Context) {
        nsView.anchor = anchor
    }

    static func dismantleNSView(_ nsView: BrowserWindowControlsAnchorView, coordinator: Void) {
        nsView.anchor = nil
    }
}

/// Reports every move of the card it stands on. SwiftUI moves the card by
/// moving the views that hold it rather than the marker itself, so the marker
/// follows each of them up to the window.
final class BrowserWindowControlsAnchorView: NSView {
    // MARK: - Variables

    weak var anchor: BrowserWindowControlsAnchor? {
        didSet {
            guard anchor !== oldValue else { return }
            if oldValue?.marker === self { oldValue?.marker = nil }
            anchor?.marker = self
            anchor?.markerMoved()
        }
    }
    private var followedViews: [NSView] = []
    private var frameObservers: [NSObjectProtocol] = []

    // MARK: - Initializers

    isolated deinit {
        frameObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - Actions - Window

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        followHolders()
        anchor?.markerMoved()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        followHolders()
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        anchor?.markerMoved()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        anchor?.markerMoved()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func isAccessibilityElement() -> Bool {
        false
    }

    // MARK: - Actions - Tracking

    /// Follows the frame of every view between the marker and its window, so
    /// a move of any of them reaches the window's chrome as it happens. Out of
    /// a window it follows none.
    private func followHolders() {
        var holders: [NSView] = []
        if let frameView = window?.contentView?.superview {
            var holder = superview
            while let view = holder, view !== frameView {
                holders.append(view)
                holder = view.superview
            }
        }
        guard holders.map(ObjectIdentifier.init) != followedViews.map(ObjectIdentifier.init) else { return }
        frameObservers.forEach(NotificationCenter.default.removeObserver)
        followedViews = holders
        frameObservers = holders.map { view in
            view.postsFrameChangedNotifications = true
            return NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: view, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.anchor?.markerMoved()
                }
            }
        }
    }
}
