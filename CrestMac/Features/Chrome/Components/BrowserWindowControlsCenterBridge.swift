import SwiftUI

/// Reports how far below its top the window hosting a scene centres its own
/// buttons.
struct BrowserWindowControlsCenterBridge: NSViewRepresentable {
    @Binding var centerY: CGFloat?

    func makeNSView(context: Context) -> BrowserWindowControlsCenterHostView {
        let view = BrowserWindowControlsCenterHostView()
        view.centerChanged = { centerY = $0 }
        return view
    }

    func updateNSView(
        _ nsView: BrowserWindowControlsCenterHostView,
        context: Context
    ) {
        nsView.centerChanged = { centerY = $0 }
    }

    static func dismantleNSView(
        _ nsView: BrowserWindowControlsCenterHostView,
        coordinator: ()
    ) {
        nsView.stopObservingWindow()
    }
}
