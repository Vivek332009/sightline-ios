import SwiftUI
import VivekcamCore

/// Subtle dimmed bars showing the exact centered crop area when `aspect` is `1:1` or `9:16` while unlocked.
public struct AspectGuideOverlay: View {
    public let aspect: AspectPreset

    public init(aspect: AspectPreset) {
        self.aspect = aspect
    }

    public var body: some View {
        if aspect == .threeFour {
            EmptyView()
        } else {
            GeometryReader { geo in
                let containerAspect = max(geo.size.width, 1) / max(geo.size.height, 1)
                let norm = CropGeometry.centerCropRect(for: aspect, containerAspect: containerAspect)
                let box = CGRect(
                    x: norm.minX * geo.size.width,
                    y: norm.minY * geo.size.height,
                    width: norm.width * geo.size.width,
                    height: norm.height * geo.size.height
                )
                Rectangle()
                    .fill(Color.black.opacity(0.45))
                    .mask {
                        Rectangle()
                            .overlay {
                                Rectangle()
                                    .frame(width: box.width, height: box.height)
                                    .position(x: box.midX, y: box.midY)
                                    .blendMode(.destinationOut)
                            }
                    }
                    .compositingGroup()
                    .overlay {
                        Rectangle()
                            .stroke(Color.white.opacity(0.35), lineWidth: 1)
                            .frame(width: box.width, height: box.height)
                            .position(x: box.midX, y: box.midY)
                    }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
