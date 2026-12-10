import QuartzCore
import SwiftUI

extension CALayer {
    /// Shows the layer's sublayers `offset` below where they lie, past any
    /// glide still under way, and glides them back along `spring`, sampled
    /// each `step`, which the render server plays at the display's full
    /// rate.
    @MainActor
    func glideSublayers(from offset: CGFloat, along spring: Spring, step: TimeInterval) {
        let start = offset + (presentation()?.sublayerTransform.m42 ?? 0)
        let time = CACurrentMediaTime()
        let glide = BrowserStagePiece.keyframes(
            keyPath: "sublayerTransform", from: time, to: time + spring.settlingDuration, step: step, on: self
        ) {
            let shown = start - spring.value(target: start, time: $0 - time)
            return NSValue(caTransform3D: CATransform3DMakeTranslation(0, shown, 0))
        }
        sublayerTransform = CATransform3DIdentity
        add(glide, forKey: "sublayer-glide")
    }
}
