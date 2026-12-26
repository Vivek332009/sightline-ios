import SwiftUI

/// Subtle golden horizontal scan beam animated across the viewfinder during `✨` AI scanning.
public struct ScanSweepOverlayView: View {
    public let isScanning: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweepProgress: CGFloat = 0

    public init(isScanning: Bool) {
        self.isScanning = isScanning
    }

    public var body: some View {
        GeometryReader { geo in
            if isScanning {
                if reduceMotion {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(EditorialPalette.frameYellow.opacity(0.75), lineWidth: 2.5)
                } else {
                    ZStack(alignment: .top) {
                        LinearGradient(
                            colors: [
                                EditorialPalette.frameYellow.opacity(0.0),
                                EditorialPalette.frameYellow.opacity(0.28),
                                EditorialPalette.frameYellow.opacity(0.85),
                                EditorialPalette.frameYellow.opacity(0.28),
                                EditorialPalette.frameYellow.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 54)
                        .offset(y: max(0, (geo.size.height - 54) * sweepProgress))

                        Rectangle()
                            .fill(EditorialPalette.frameYellow)
                            .frame(height: 2)
                            .shadow(color: EditorialPalette.frameYellow.opacity(0.9), radius: 8, y: 0)
                            .offset(y: 26 + max(0, (geo.size.height - 54) * sweepProgress))
                    }
                    .onAppear {
                        sweepProgress = 0
                        withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                            sweepProgress = 1
                        }
                    }
                    .onDisappear {
                        sweepProgress = 0
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
