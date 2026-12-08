import SwiftUI

struct BrowserNativeWindowControlsBridge: NSViewRepresentable {
    let isVisible: Bool
    /// The sidebar card, which carries the window's buttons while
    /// `carriesControls` says so: they keep their place on it however it
    /// moves. Nil where no sidebar card stands in the window.
    var anchor: BrowserWindowControlsAnchor?
    var carriesControls = false
    /// Where the window's buttons are centred, down from its top, while no
    /// card carries them and a split's cards carry bars of their own; nil at
    /// the height AppKit gives them.
    var centerY: CGFloat?

    func makeNSView(context: Context) -> BrowserNativeWindowControlsHostView {
        let view = BrowserNativeWindowControlsHostView()
        view.centerY = centerY
        view.configure(isVisible: isVisible, anchor: anchor, carriesControls: carriesControls)
        return view
    }

    func updateNSView(
        _ nsView: BrowserNativeWindowControlsHostView,
        context: Context
    ) {
        nsView.configure(isVisible: isVisible, anchor: anchor, carriesControls: carriesControls)
        guard !carriesControls, nsView.centerY != centerY else {
            nsView.centerY = centerY
            nsView.applyBrowserChrome()
            return
        }
        // The cards' bars come or go in this update's animation, and the
        // buttons go with them on the same curve.
        context.animate {
            nsView.moveWindowControls(centerY: centerY)
        } completion: {
            nsView.finishMovingWindowControls()
        }
    }

    static func dismantleNSView(
        _ nsView: BrowserNativeWindowControlsHostView,
        coordinator: Void
    ) {
        nsView.restoreWindowChrome()
    }
}
