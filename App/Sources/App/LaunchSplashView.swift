import SwiftUI

/// Branded editorial launch reveal shown while the camera session warms up.
public struct LaunchSplashView: View {
    public let themeMode: StudioThemeMode
    public let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appear = false
    @State private var fadeOut = false

    public init(themeMode: StudioThemeMode = .cream, onFinish: @escaping () -> Void) {
        self.themeMode = themeMode
        self.onFinish = onFinish
    }

    public var body: some View {
        let palette = EditorialPalette(mode: themeMode)
        ZStack {
            palette.background.ignoresSafeArea()

            VStack(spacing: 20) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(palette.accent, lineWidth: 2.5)
                        .frame(width: 72, height: 72)

                    Circle()
                        .fill(palette.accent.opacity(0.12))
                        .frame(width: 36, height: 36)

                    Circle()
                        .fill(palette.accent)
                        .frame(width: 12, height: 12)
                }
                .scaleEffect((appear || reduceMotion) ? 1.0 : 0.86)
                .opacity((appear || reduceMotion) ? 1.0 : 0.0)

                VStack(spacing: 6) {
                    Text("sightline")
                        .font(.system(size: 36, weight: .bold, design: .serif))
                        .italic()
                        .foregroundStyle(palette.primaryText)

                    Text("COMPOSE · ALIGN · CAPTURE")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(2.8)
                        .foregroundStyle(palette.secondaryText)
                }
                .opacity((appear || reduceMotion) ? 1.0 : 0.0)
                .offset(y: (appear || reduceMotion) ? 0 : 8)
            }
        }
        .opacity(fadeOut ? 0.0 : 1.0)
        .allowsHitTesting(!fadeOut)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sightline")
        .task {
            if reduceMotion {
                appear = true
            } else {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    appear = true
                }
            }
            do {
                try await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled else { return }
                if reduceMotion {
                    fadeOut = true
                } else {
                    withAnimation(.easeOut(duration: 0.20)) {
                        fadeOut = true
                    }
                }
                try await Task.sleep(for: .milliseconds(210))
                guard !Task.isCancelled else { return }
                onFinish()
            } catch {
                return
            }
        }
    }
}
