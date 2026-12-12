import SwiftUI

/// What the native sidebar list hosts: each row's SwiftUI view, and the
/// views between and over the rows, each in the environment SwiftUI gave the
/// list.
extension SidebarListView {
    // MARK: - Actions - Rows

    /// What `entry` draws, its top at `y` in the list's content.
    func row(
        for entry: SidebarListEntry, at y: CGFloat, _ configuration: Configuration, isMeasuring: Bool = false
    ) -> SidebarListRow {
        let id = entry.id
        // The list draws the selection under the rows, but for a row a lift
        // carries, which draws its own.
        let isCarried = entry.item.map { $0.id == drag?.liftOwnerID } ?? false
        return SidebarListRow(
            entry: entry, y: y, configuration: configuration, regionID: regionID,
            drawsSelection: showsSeveralSelected || isCarried, showsSelectedInk: id == inkID,
            isMeasuring: isMeasuring,
            didResize: !isMeasuring && entry.tracksSize
                ? { [weak self] height in self?.rowDidResize(id, to: height) } : nil)
    }

    /// The selected row's surface, which glides under the rows.
    func highlightView(_ configuration: Configuration) -> SidebarListHostedView<SidebarListHighlight> {
        SidebarListHostedView(
            content: SidebarListHighlight(context: configuration.context), environment: configuration.environment)
    }

    /// The drop slot's fill, `height` tall, in a gap at the list's top level.
    func gapView(height: CGFloat, _ configuration: Configuration) -> SidebarListHostedView<BrowserSidebarReorderGap> {
        var environment = configuration.environment
        environment.sidebarLayerDepth = 0
        return SidebarListHostedView(content: BrowserSidebarReorderGap(height: height), environment: environment)
    }

    /// The pill for `tab`, at `edge`, which `press` answers.
    func pillView(
        for tab: TabStateModel, at edge: VerticalEdge, press: @escaping () -> Void, _ configuration: Configuration
    ) -> SidebarListHostedView<SidebarListPillLabel> {
        SidebarListHostedView(
            content: SidebarListPillLabel(tab: tab, context: configuration.context, edge: edge, press: press),
            environment: configuration.environment)
    }
}
