import CoreGraphics

/// Timeline interpolation math for the 3-second Before/After Reel Zoom Reveal video export.
public enum RevealAnimatorMath: Sendable {
    private static let wideHoldEnd: Double = 0.25
    private static let zoomEnd: Double = 0.78

    /// Normalized crop rect at normalized timeline progress `t in [0, 1]`.
    public static func cropRect(at progress: Double, targetRect: CGRect) -> CGRect {
        guard progress.isFinite else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let t = min(max(progress, 0.0), 1.0)
        if t <= wideHoldEnd {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        if t >= zoomEnd {
            return targetRect
        }

        let local = (t - wideHoldEnd) / (zoomEnd - wideHoldEnd)
        // Smooth cubic ease-in-out
        let eased = local < 0.5
            ? 4.0 * local * local * local
            : 1.0 - pow(-2.0 * local + 2.0, 3.0) / 2.0
        let k = CGFloat(eased)

        return CGRect(
            x: targetRect.minX * k,
            y: targetRect.minY * k,
            width: 1.0 + (targetRect.width - 1.0) * k,
            height: 1.0 + (targetRect.height - 1.0) * k
        )
    }

    /// Projects `targetRect` (wide normalized coords) into the visible `crop` coordinate space.
    public static func projectedBoxRect(targetRect: CGRect, inCrop crop: CGRect) -> CGRect {
        let safeW = max(crop.width, 0.001)
        let safeH = max(crop.height, 0.001)
        return CGRect(
            x: (targetRect.minX - crop.minX) / safeW,
            y: (targetRect.minY - crop.minY) / safeH,
            width: targetRect.width / safeW,
            height: targetRect.height / safeH
        )
    }

    /// Opacity of the yellow framing box overlay across the reveal animation.
    public static func boxAlpha(at progress: Double) -> Double {
        guard progress.isFinite else { return 0 }
        let t = min(max(progress, 0.0), 1.0)
        if t <= wideHoldEnd { return 1.0 }
        let fadeOutEnd = wideHoldEnd + 0.16
        if t >= fadeOutEnd { return 0.0 }
        return 1.0 - (t - wideHoldEnd) / (fadeOutEnd - wideHoldEnd)
    }
}
