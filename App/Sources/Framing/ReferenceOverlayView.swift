import SwiftUI
import UIKit

/// See-through reference overlay image layer rendered inside the viewfinder.
/// Pair with `ReferenceControlsPill` placed above interactive framing overlays so sliders never steal drags.
public struct ReferenceOverlayView: View {
    public let referenceImage: UIImage?
    public let cutoutImage: UIImage?
    public let useCutoutOnly: Bool
    public let opacity: Double
    public let isGuideVisible: Bool

    public init(
        referenceImage: UIImage?,
        cutoutImage: UIImage?,
        useCutoutOnly: Bool,
        opacity: Double,
        isGuideVisible: Bool
    ) {
        self.referenceImage = referenceImage
        self.cutoutImage = cutoutImage
        self.useCutoutOnly = useCutoutOnly
        self.opacity = opacity
        self.isGuideVisible = isGuideVisible
    }

    public var body: some View {
        if isGuideVisible,
           let ref = (useCutoutOnly ? (cutoutImage ?? referenceImage) : referenceImage) {
            Color.clear
                .overlay {
                    Image(uiImage: ref)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
                .opacity(opacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Interactive floating opacity/cutout/dismiss pill for an active reference guide photo.
public struct ReferenceControlsPill: View {
    @Binding public var useCutoutOnly: Bool
    @Binding public var opacity: Double
    @Binding public var isGuideVisible: Bool
    public let isProcessingCutout: Bool
    public let hasCutout: Bool
    public let onClear: () -> Void

    private let maroon = EditorialPalette.maroon

    public init(
        useCutoutOnly: Binding<Bool>,
        opacity: Binding<Double>,
        isGuideVisible: Binding<Bool>,
        isProcessingCutout: Bool = false,
        hasCutout: Bool = false,
        onClear: @escaping () -> Void
    ) {
        self._useCutoutOnly = useCutoutOnly
        self._opacity = opacity
        self._isGuideVisible = isGuideVisible
        self.isProcessingCutout = isProcessingCutout
        self.hasCutout = hasCutout
        self.onClear = onClear
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button {
                useCutoutOnly = false
            } label: {
                Image(systemName: "photo")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(!useCutoutOnly ? .white : Color(white: 0.25))
                    .frame(width: 28, height: 28)
                    .background(!useCutoutOnly ? maroon : Color.clear, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Full reference photo")
            .accessibilityAddTraits(!useCutoutOnly ? .isSelected : [])

            Button {
                useCutoutOnly = true
            } label: {
                Group {
                    if isProcessingCutout {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(useCutoutOnly ? .white : maroon)
                    } else {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(useCutoutOnly ? .white : Color(white: hasCutout ? 0.25 : 0.45))
                    }
                }
                .frame(width: 28, height: 28)
                .background(useCutoutOnly ? maroon : Color.clear, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Subject cutout")
            .accessibilityValue(isProcessingCutout ? "Extracting subject" : (hasCutout ? "Ready" : "Unavailable, showing full photo"))
            .accessibilityAddTraits(useCutoutOnly ? .isSelected : [])

            Button {
                isGuideVisible.toggle()
            } label: {
                Image(systemName: isGuideVisible ? "eye" : "eye.slash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(white: 0.25))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isGuideVisible ? "Hide reference overlay" : "Show reference overlay")

            Slider(value: $opacity, in: 0.1...0.85)
                .tint(maroon)
                .accessibilityLabel("Reference overlay opacity")
                .accessibilityValue("\(Int((opacity * 100).rounded())) percent")

            Text("\(Int((opacity * 100).rounded()))%")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.20))
                .frame(width: 34, alignment: .trailing)
                .accessibilityHidden(true)

            Button(action: onClear) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(white: 0.25))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove reference photo")
        }
        .padding(.horizontal, 4)
        .frame(height: 44)
        .background(Color.white.opacity(0.94), in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}
