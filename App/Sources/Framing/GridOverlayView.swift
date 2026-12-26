import SwiftUI

/// Subtle rule-of-thirds overlay drawn over the 3:4 viewfinder when unlocked.
public struct GridOverlayView: View {
    public init() {}

    public var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height

                for fraction in [1.0 / 3.0, 2.0 / 3.0] {
                    let x = w * fraction
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: h))

                    let y = h * fraction
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: w, y: y))
                }
            }
            .stroke(Color.white.opacity(0.24), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }
}
