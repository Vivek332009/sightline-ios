import AVKit
import SwiftUI
import UIKit

/// Bridges iOS 18+ hardware camera triggers (Volume Up/Down & iPhone Camera Control) via `AVCaptureEventInteraction`
/// so physical button presses capture a photo on tap and record video while held.
public struct HardwareShutterInteractionView: UIViewRepresentable {
    public let isEnabled: Bool
    public let onTap: @MainActor () -> Void
    public let onHoldStart: @MainActor () -> Void
    public let onHoldEnd: @MainActor () -> Void

    public init(
        isEnabled: Bool,
        onTap: @escaping @MainActor () -> Void,
        onHoldStart: @escaping @MainActor () -> Void,
        onHoldEnd: @escaping @MainActor () -> Void
    ) {
        self.isEnabled = isEnabled
        self.onTap = onTap
        self.onHoldStart = onHoldStart
        self.onHoldEnd = onHoldEnd
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            onTap: onTap,
            onHoldStart: onHoldStart,
            onHoldEnd: onHoldEnd
        )
    }

    public func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        let coordinator = context.coordinator
        let interaction = AVCaptureEventInteraction { event in
            let phase = event.phase
            MainActor.assumeIsolated {
                coordinator.handle(phase: phase)
            }
        }
        interaction.isEnabled = isEnabled
        view.addInteraction(interaction)
        coordinator.interaction = interaction
        return view
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onTap = onTap
        coordinator.onHoldStart = onHoldStart
        coordinator.onHoldEnd = onHoldEnd
        coordinator.interaction?.isEnabled = isEnabled
        let transitionedToDisabled = coordinator.wasEnabled && !isEnabled
        coordinator.wasEnabled = isEnabled
        if transitionedToDisabled {
            coordinator.handleDisabled()
        }
    }

    public static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if let interaction = coordinator.interaction {
            uiView.removeInteraction(interaction)
            coordinator.interaction = nil
        }
        coordinator.handleDisabled()
    }

    @MainActor
    public final class Coordinator {
        var wasEnabled: Bool
        var onTap: @MainActor () -> Void
        var onHoldStart: @MainActor () -> Void
        var onHoldEnd: @MainActor () -> Void
        weak var interaction: AVCaptureEventInteraction?

        private var isPressed = false
        private var didStartHoldRecording = false
        private var holdTask: Task<Void, Never>?

        init(
            isEnabled: Bool,
            onTap: @escaping @MainActor () -> Void,
            onHoldStart: @escaping @MainActor () -> Void,
            onHoldEnd: @escaping @MainActor () -> Void
        ) {
            self.wasEnabled = isEnabled
            self.onTap = onTap
            self.onHoldStart = onHoldStart
            self.onHoldEnd = onHoldEnd
        }

        func handleDisabled() {
            let wasRecording = didStartHoldRecording
            resetPressState()
            if wasRecording {
                onHoldEnd()
            }
        }

        func handle(phase: AVCaptureEventPhase) {
            switch phase {
            case .began:
                guard !isPressed else { return }
                isPressed = true
                didStartHoldRecording = false
                holdTask?.cancel()
                holdTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(320))
                    guard let self, !Task.isCancelled, self.isPressed else { return }
                    self.didStartHoldRecording = true
                    self.onHoldStart()
                }
            case .ended:
                let wasPressed = isPressed
                let wasRecording = didStartHoldRecording
                resetPressState()
                if wasRecording {
                    onHoldEnd()
                } else if wasPressed {
                    onTap()
                }
            case .cancelled:
                let wasRecording = didStartHoldRecording
                resetPressState()
                if wasRecording {
                    onHoldEnd()
                }
            @unknown default:
                resetPressState()
            }
        }

        private func resetPressState() {
            isPressed = false
            didStartHoldRecording = false
            holdTask?.cancel()
            holdTask = nil
        }
    }
}
