import SwiftUI
import VivekcamCore

/// Minimal center horizon indicator that snaps yellow at `0°` and hides when tilted far off-level.
public struct HorizonLevelView: View {
    public let state: HorizonLevelState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(state: HorizonLevelState) {
        self.state = state
    }

    private var isLevel: Bool {
        state == .level
    }

    public var body: some View {
        Group {
            switch state {
            case .hidden:
                EmptyView()
            case .level:
                HStack(spacing: 6) {
                    Rectangle()
                        .fill(EditorialPalette.frameYellow)
                        .frame(width: 24, height: 1.5)
                    Text("0°")
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(EditorialPalette.frameYellow)
                    Rectangle()
                        .fill(EditorialPalette.frameYellow)
                        .frame(width: 24, height: 1.5)
                }
            case .tilted(let degrees):
                Rectangle()
                    .fill(Color.white.opacity(0.65))
                    .frame(width: 68, height: 1.25)
                    .rotationEffect(.degrees(-degrees))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isLevel)
    }
}
