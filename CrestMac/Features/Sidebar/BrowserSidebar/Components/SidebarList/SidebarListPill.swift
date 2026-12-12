import AppKit
import SwiftUI

/// The selection, gathered into a pill at the edge of the native sidebar list
/// while the tab it lies under is out of view: the tab's favicon and an arrow
/// toward it. A press brings the tab back into view.
///
/// The pill stands over the rows, out of the scrolling content, and fades
/// and grows in and out on the render server.
@MainActor
final class SidebarListPill: NSView {
    // MARK: - Static Variables

    /// The pill's height: a pointer's least target.
    static let height = CrestLayout.pointerHitTarget
    /// How far the pill stands in from the list's edge.
    private static let margin = CrestSpacing.small
    private static let fadeKey = "sidebar-list-pill-fade"
    private static let growKey = "sidebar-list-pill-grow"

    // MARK: - Variables

    /// The pill's label, made once it first shows.
    private var host: NSHostingView<SidebarListHostedView<SidebarListPillLabel>>?
    /// The edge the pill stands at, or nil while it is away.
    private(set) var edge: VerticalEdge?
    /// The tab the pill stands for, and the edge it drew its arrow for.
    private var drawn: (tabID: UUID, edge: VerticalEdge)?
    /// The size the drawn label takes, measured once for each label, as
    /// measuring a hosted view lays it out again.
    private var drawnSize: CGSize?
    /// The list under the pill, which scrolling over the pill moves.
    weak var list: NSScrollView?

    override var isFlipped: Bool { true }

    // MARK: - Initializers

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        layer?.opacity = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        edge == nil ? nil : super.hitTest(point)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let list else { return super.scrollWheel(with: event) }
        list.scrollWheel(with: event)
    }

    // MARK: - Actions - Showing

    /// Stands the pill for `tabID` at `edge` of `list`, drawing `label` when
    /// the tab or the edge changed, and fades it in if it was away, growing
    /// it as well when `grows`.
    func show(
        _ label: @autoclosure () -> SidebarListHostedView<SidebarListPillLabel>, for tabID: UUID,
        at edge: VerticalEdge, in list: CGRect, animated: Bool, grows: Bool, step: TimeInterval
    ) {
        let host: NSHostingView<SidebarListHostedView<SidebarListPillLabel>>
        if let drawnHost = self.host, drawn?.tabID == tabID, drawn?.edge == edge {
            host = drawnHost
        } else if let drawnHost = self.host {
            host = drawnHost
            host.rootView = label()
        } else {
            host = makeHost(drawing: label())
        }
        if drawn?.tabID != tabID || drawn?.edge != edge {
            drawn = (tabID, edge)
            drawnSize = nil
        }
        let size = drawnSize ?? host.fittingSize
        drawnSize = size
        let y = edge == .top ? list.minY + Self.margin : list.maxY - Self.margin - size.height
        frame = CGRect(x: ((list.width - size.width) / 2).rounded(), y: y, width: size.width, height: size.height)
        host.frame = bounds
        let wasShown = self.edge != nil
        self.edge = edge
        isHidden = false
        guard !wasShown else { return }
        move(toOpacity: 1, growing: grows, animated: animated, step: step)
    }

    /// The hosting view the pill draws `label` in.
    private func makeHost(
        drawing label: SidebarListHostedView<SidebarListPillLabel>
    ) -> NSHostingView<SidebarListHostedView<SidebarListPillLabel>> {
        let host = NSHostingView(rootView: label)
        host.safeAreaRegions = []
        addSubview(host)
        self.host = host
        return host
    }

    /// Fades the pill away.
    func hide(animated: Bool, step: TimeInterval) {
        guard edge != nil else { return }
        edge = nil
        move(toOpacity: 0, growing: false, animated: animated, step: step)
    }

    /// Fades the pill to `opacity`, from where it shows, growing it from the
    /// entrance scale as it comes when `growing`. It hides once it has gone.
    private func move(toOpacity opacity: Float, growing: Bool, animated: Bool, step: TimeInterval) {
        guard let layer else { return }
        let shown = layer.presentation()?.opacity ?? layer.opacity
        layer.removeAnimation(forKey: Self.fadeKey)
        layer.removeAnimation(forKey: Self.growKey)
        layer.opacity = opacity
        guard animated, abs(shown - opacity) > 0.01 else {
            if opacity == 0 { isHidden = true }
            return
        }
        let spring = CrestMotion.selectionGlideSpring
        let time = CACurrentMediaTime()
        let end = time + spring.settlingDuration
        CATransaction.begin()
        if opacity == 0 {
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, edge == nil else { return }
                isHidden = true
            }
        }
        let fade = BrowserStagePiece.keyframes(keyPath: "opacity", from: time, to: end, step: step, on: layer) {
            let progress = min(1, max(0, spring.value(target: Double(1), time: $0 - time)))
            return NSNumber(value: shown + (opacity - shown) * Float(progress))
        }
        layer.add(fade, forKey: Self.fadeKey)
        if growing {
            // A view's layer scales from its origin, so the growth is
            // centered by hand.
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let entrance = CrestMotion.entranceScale
            let grow = BrowserStagePiece.keyframes(keyPath: "transform", from: time, to: end, step: step, on: layer) {
                let scale = entrance + (1 - entrance) * spring.value(target: CGFloat(1), time: $0 - time)
                var transform = CATransform3DMakeTranslation(center.x, center.y, 0)
                transform = CATransform3DScale(transform, scale, scale, 1)
                return NSValue(caTransform3D: CATransform3DTranslate(transform, -center.x, -center.y, 0))
            }
            layer.add(grow, forKey: Self.growKey)
        }
        CATransaction.commit()
    }
}

/// What the pill shows: the tab's favicon and an arrow toward its row, on
/// the selection's own surface.
struct SidebarListPillLabel: View {
    // MARK: - Variables

    let tab: TabStateModel
    let context: BrowserSidebarListContext
    let edge: VerticalEdge
    let press: () -> Void

    @Environment(\.sidebarSpacePresentation) private var spacePresentation
    @State private var isHovering = false

    var body: some View {
        Button(action: press) {
            HStack(spacing: CrestSpacing.extraSmall) {
                TabFaviconView(
                    subject: BrowserTabFaviconSubject(tab: tab, image: context.favicons.icon(of: tab.id)),
                    profileID: context.profileID)
                Image(systemName: edge == .top ? "arrow.up" : "arrow.down")
                    .font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, CrestSpacing.small + CrestSpacing.extraExtraSmall)
            .frame(height: SidebarListPill.height)
            .contentShape(Capsule())
        }
        .buttonStyle(
            SidebarListPillStyle(
                accent: SidebarListHighlight.accent(of: context, presentation: spacePresentation),
                isHovering: isHovering)
        )
        .onHover { isHovering = $0 }
        .accessibilityLabel("Show selected tab")
        .accessibilityIdentifier("sidebar-selected-tab-pill")
    }
}

/// Wears the selection's surface, as a capsule, with its hover and press.
private struct SidebarListPillStyle: ButtonStyle {
    let accent: Color
    let isHovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(
                BrowserTabAppearanceSurface(
                    appearance: BrowserDeviceAppearanceStore.shared.tabs, accent: accent, isPinned: false,
                    isSelected: true, isHovering: isHovering, selectionEmphasis: configuration.isPressed,
                    cornerRadius: SidebarListPill.height / 2)
            )
            .modifier(BrowserSelectedTabRowAppearance(isSelected: true))
    }
}
