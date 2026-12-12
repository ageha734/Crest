import AppKit
import SwiftUI

/// The selection in the native sidebar list: one highlight under the row the
/// window shows, which glides to the next row the selection takes, and the
/// pill the selection gathers into at the list's edge while its tab lies out
/// of view.
extension SidebarListView {
    // MARK: - Static Variables

    /// How long the list keeps still before the pill shows again.
    static let scrollRestDelay: Duration = .milliseconds(300)
    /// How far inside the edge a press on the pill brings its tab.
    private static let pillRevealMargin = CrestSpacing.small
    /// How far through the highlight's glide the row it takes reads as
    /// selected: once the highlight mostly covers it.
    private static let inkTurnProgress = 0.6

    // MARK: - Actions - Highlight

    /// Lays the selection highlight under the row the window shows, gliding
    /// it there from the row it lay under when the selection moves, or along
    /// with the row when the row moves.
    func updateHighlight(animated: Bool, along spring: Spring, step: TimeInterval) {
        let target = selectedID.flatMap { id -> SidebarListEntry.ID? in
            guard let index = entryIndex[id], entries[index].item?.id != drag?.liftOwnerID else { return nil }
            return id
        }
        guard let target, let index = entryIndex[target] else {
            highlightID = nil
            highlightCell.settle()
            highlightCell.isHidden = true
            turnInk(to: nil)
            return
        }
        let frame = frames[index]
        let shown = highlightCell.isHidden ? nil : highlightCell.frame
        let direction = layerDirection
        if highlightID == target {
            // The row moved: the highlight moves with it.
            if let shown, shown != frame {
                highlightCell.frame = frame
                if animated {
                    highlightCell.glide(
                        from: CGSize(width: shown.minX - frame.minX, height: shown.minY - frame.minY), along: spring,
                        step: step, direction: direction)
                } else {
                    highlightCell.settleGlide()
                }
            }
            turnInk(to: target)
            return
        }
        highlightID = target
        highlightCell.isHidden = false
        highlightCell.frame = frame
        let visible = scrollView.documentVisibleRect
        if animated, pill.edge != nil, frame.intersects(visible) {
            // The selection came back into view from the pill: the
            // highlight leaves the pill and spreads over the row.
            spreadHighlight(fromPillAt: pill.frame, origin: visible.minY, over: frame, step: step)
        } else {
            // Glide between rows both near the screen; a jump further shows
            // the highlight where the selection went.
            let near = visible.insetBy(dx: 0, dy: -Self.overscan)
            guard animated, let shown, shown.intersects(near), frame.intersects(near) else {
                highlightCell.settle()
                turnInk(to: target)
                return
            }
            highlightCell.glide(
                from: CGSize(width: shown.minX - frame.minX, height: shown.minY - frame.minY),
                along: CrestMotion.selectionGlideSpring, step: step, direction: direction)
        }
        // The row it left reads unselected at once; the row it takes reads
        // selected once the highlight mostly covers it.
        turnInk(to: nil)
        inkTurn = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(CrestMotion.selectionGlideTransition * Self.inkTurnProgress))
            guard let self, !Task.isCancelled, highlightID == target else { return }
            turnInk(to: target)
        }
    }

    /// Glides the highlight from the pill at `pillFrame`, in the list's
    /// coordinates while the list showed from `origin`, and spreads it from
    /// the pill's capsule over `row`.
    private func spreadHighlight(fromPillAt pillFrame: CGRect, origin: CGFloat, over row: CGRect, step: TimeInterval) {
        let spring = CrestMotion.selectionGlideSpring
        highlightCell.settle()
        highlightCell.glide(
            from: CGSize(width: 0, height: origin + pillFrame.midY - row.midY), along: spring, step: step,
            direction: layerDirection)
        highlightCell.spread(
            from: pillFrame.size, to: SidebarListHighlight.surface(in: highlightCell.bounds),
            cornerRadius: SidebarListHighlight.cornerRadius, along: spring, step: step)
    }

    /// Makes `id` the row that reads as selected.
    private func turnInk(to id: SidebarListEntry.ID?) {
        inkTurn?.cancel()
        inkTurn = nil
        guard inkID != id else { return }
        let left = inkID
        inkID = id
        redraw([left, id].compactMap { $0 })
    }

    // MARK: - Actions - Pill

    /// Stands the pill at the edge the shown tab lies beyond while the list
    /// keeps still, and sends it away otherwise.
    func updatePill(animated: Bool) {
        let step = BrowserStagePiece.frameStep(on: window?.screen)
        guard let configuration, !isScrolling, drag == nil, let shown, let index = entryIndex[shown.entryID] else {
            pill.hide(animated: animated, step: step)
            return
        }
        let clip = scrollView.contentView.bounds
        let frame = shownRowFrame(of: shown, in: frames[index], clip: clip, configuration)
        let edge: VerticalEdge? =
            if frame.maxY <= clip.minY + 1 {
                .top
            } else if frame.minY >= clip.maxY - 1 {
                .bottom
            } else {
                nil
            }
        guard let edge else {
            pill.hide(animated: animated, step: step)
            return
        }
        let press: () -> Void = { [weak self] in self?.revealShownTab() }
        pill.show(
            pillView(for: shown.tab, at: edge, press: press, configuration), for: shown.tab.id, at: edge, in: bounds,
            animated: animated, grows: !configuration.environment.accessibilityReduceMotion, step: step)
    }

    /// Where the row of the shown tab lies in the list's content: inside a
    /// folder or a split on screen, its own row, where the row registered it
    /// lies, and otherwise the entry it lies in.
    private func shownRowFrame(
        of shown: (tab: TabStateModel, entryID: SidebarListEntry.ID), in entryFrame: CGRect, clip: CGRect,
        _ configuration: Configuration
    ) -> CGRect {
        guard shown.entryID != .item(.tab(shown.tab.id)), entryFrame.intersects(clip), !viewportFrame.isEmpty,
            let row = configuration.interaction.sidebarReorderState.registeredFrame(
                of: .tab(shown.tab.id), in: BrowserSpaceRuntimeAssignment(space: configuration.context.space),
                scrollRegionID: regionID)
        else { return entryFrame }
        return CGRect(
            x: entryFrame.minX, y: clip.minY + row.minY - viewportFrame.minY, width: entryFrame.width,
            height: row.height)
    }

    /// Sends the pill away while the list moves, and brings it back once the
    /// list has kept still for a moment.
    func noteScroll() {
        if !isScrolling {
            isScrolling = true
            pill.hide(animated: window != nil, step: BrowserStagePiece.frameStep(on: window?.screen))
        }
        scrollRestDeadline = ContinuousClock.now + Self.scrollRestDelay
        guard scrollRest == nil else { return }
        scrollRest = Task { @MainActor [weak self] in
            while let deadline = self?.scrollRestDeadline {
                let remaining = ContinuousClock.now.duration(to: deadline)
                guard remaining > .zero else { break }
                do { try await Task.sleep(for: remaining) } catch { return }
            }
            guard let self else { return }
            scrollRest = nil
            scrollRestDeadline = nil
            isScrolling = false
            updatePill(animated: true)
        }
    }

    /// Brings the shown tab back into view, as a press on the pill asks: a
    /// top-level row the list scrolls to itself, spreading the highlight
    /// from the pill back over it, and a tab in a folder or a split the
    /// list's reveal finds.
    private func revealShownTab() {
        guard let configuration, let shown, let index = entryIndex[shown.entryID] else { return }
        let reduceMotion = configuration.environment.accessibilityReduceMotion
        let step = BrowserStagePiece.frameStep(on: window?.screen)
        let pillFrame = pill.frame
        pill.hide(animated: true, step: step)
        guard shown.entryID == highlightID else {
            configuration.interaction.revealRequest = BrowserSidebarRevealRequest(
                tabID: shown.tab.id, spaceID: configuration.context.space.id)
            return
        }
        let clip = scrollView.contentView.bounds
        let row = frames[index]
        let offset =
            row.minY < clip.minY
            ? row.minY - Self.pillRevealMargin : row.maxY - clip.height + Self.pillRevealMargin
        scroll(to: offset, animates: !reduceMotion)
        guard !reduceMotion else { return }
        spreadHighlight(fromPillAt: pillFrame, origin: clip.minY, over: row, step: step)
    }
}
