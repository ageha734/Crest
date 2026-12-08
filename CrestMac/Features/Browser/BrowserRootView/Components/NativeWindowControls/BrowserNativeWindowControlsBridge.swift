import SwiftUI

struct BrowserNativeWindowControlsBridge: NSViewRepresentable {
    let isVisible: Bool
    /// The sidebar card that carries the window's buttons, which keep their
    /// place on it however it moves, or nil while they keep AppKit's place.
    var anchor: BrowserWindowControlsAnchor?

    func makeNSView(context: Context) -> BrowserNativeWindowControlsHostView {
        let view = BrowserNativeWindowControlsHostView()
        view.configure(isVisible: isVisible, anchor: anchor)
        return view
    }

    func updateNSView(
        _ nsView: BrowserNativeWindowControlsHostView,
        context: Context
    ) {
        nsView.configure(isVisible: isVisible, anchor: anchor)
        nsView.applyBrowserChrome()
    }

    static func dismantleNSView(
        _ nsView: BrowserNativeWindowControlsHostView,
        coordinator: Void
    ) {
        nsView.restoreWindowChrome()
    }
}
