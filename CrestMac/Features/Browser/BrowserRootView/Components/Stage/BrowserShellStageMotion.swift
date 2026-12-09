import SwiftUI

/// The springs the shell's stage moves the sidebar and the page on, at the
/// slide length the person chose: the same curves the sidebar's SwiftUI
/// motions take, so a move keeps its feel wherever it is drawn. Crossing the
/// window keeps its own length, as the other changes of side the window
/// animates do.
struct BrowserShellStageMotion: Equatable {
    // MARK: - Variables

    /// Docking, and hiding a docked sidebar.
    let docking: Spring
    /// A put-away sidebar coming out over the page, or going back.
    let floating: Spring
    /// A dragged card nearing the dock, and leaving it.
    let approach: Spring
    /// The sidebar crossing the window to its other side.
    let crossing: Spring

    // MARK: - Initializers

    /// The springs for a window whose sidebar is or is not `approachingDock`
    /// and `morphing` between docked and floating; nil where the sidebar
    /// goes into place at once.
    init?(slide: BrowserSidebarSlide, reduceMotion: Bool, approachingDock: Bool, morphing: Bool) {
        guard !slide.snaps, !reduceMotion else { return nil }
        func spring(_ length: TimeInterval) -> Spring {
            // `CrestMotion`'s sidebar motions are `.smooth(duration:)`,
            // which is this spring.
            Spring(duration: length * slide.scale, bounce: 0)
        }
        let attachment = spring(CrestMotion.sidebarDockAttachmentTransition)
        docking = approachingDock ? attachment : spring(CrestMotion.sidebarMorphTransition)
        floating =
            approachingDock
            ? attachment
            : spring(morphing ? CrestMotion.sidebarMorphTransition : CrestMotion.floatingPaneTransition)
        approach = spring(CrestMotion.sidebarDockApproachTransition)
        crossing = .snappy(duration: CrestMotion.collectionTransition)
    }

    // MARK: - Actions - Choosing

    /// The spring for a move from `old` to `new`.
    func spring(from old: BrowserShellStagePlacement, to new: BrowserShellStagePlacement) -> Spring {
        if old.edge != new.edge { return crossing }
        if old.presentation != new.presentation {
            let docks = old.presentation == .docked || new.presentation == .docked
            return docks ? docking : floating
        }
        return old.isApproachingDock != new.isApproachingDock ? approach : docking
    }
}
