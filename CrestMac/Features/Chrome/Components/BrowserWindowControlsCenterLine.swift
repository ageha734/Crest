import SwiftUI

/// Moves a bar's controls onto the centre line of the window's own buttons
/// beside them, wherever AppKit lays the buttons out.
///
/// The bar keeps its band, so nothing below it moves; only its controls do,
/// and where they take presses with them. Where the window shows no buttons,
/// as in full screen, the controls stay centred in their band.
struct BrowserWindowControlsCenterLine: ViewModifier {
    /// How far below the top of the window the controls are centred in their
    /// band.
    let bandCenterY: CGFloat

    @Environment(\.browserWindowControlsCenterY) private var windowControlsCenterY

    func body(content: Content) -> some View {
        content.offset(y: windowControlsCenterY.map { $0 - bandCenterY } ?? 0)
    }
}
