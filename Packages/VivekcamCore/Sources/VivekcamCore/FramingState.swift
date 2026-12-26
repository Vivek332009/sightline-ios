import CoreGraphics

/// Lifecycle phase of the interactive yellow framing box.
public enum FramingPhase: Equatable, Sendable {
    case idle
    case sizing(CGRect)
    case locked(CGRect)
    case zoomed(targetZoom: CGFloat)

    public var activeRect: CGRect? {
        switch self {
        case .idle, .zoomed: return nil
        case .sizing(let rect), .locked(let rect): return rect
        }
    }

    public var lockedRect: CGRect? {
        if case .locked(let rect) = self { return rect }
        return nil
    }

    public var zoomedTarget: CGFloat? {
        if case .zoomed(let zoom) = self { return zoom }
        return nil
    }
}

/// Manages framing box transitions and user guidance copy.
public struct FramingState: Sendable {
    public private(set) var phase: FramingPhase = .idle
    public var aspect: AspectPreset = .threeFour

    public init(phase: FramingPhase = .idle, aspect: AspectPreset = .threeFour) {
        self.phase = phase
        self.aspect = aspect
    }

    public var guidanceText: String? {
        switch phase {
        case .idle:
            return "Tap ✨ to scan a new scene"
        case .sizing:
            return "Size the frame. It locks when you let go."
        case .locked, .zoomed:
            return nil
        }
    }

    /// Starts or updates manual box sizing; ignored once locked or zoomed until reset.
    public mutating func beginOrUpdateDrag(rect: CGRect) {
        switch phase {
        case .locked, .zoomed:
            return
        case .idle, .sizing:
            phase = .sizing(rect)
        }
    }

    /// Locks the current sizing rect upon finger release.
    public mutating func lock() {
        if case .sizing(let rect) = phase {
            phase = .locked(rect)
        }
    }

    /// Transitions from a locked target box to the hardware-zoomed shot state.
    public mutating func enterZoomed(targetZoom: CGFloat) {
        phase = .zoomed(targetZoom: targetZoom)
    }

    /// Stages an AI scan candidate into `.sizing` so it animates open and lets the user adjust/resize before locking.
    public mutating func stageScanCandidate(_ rect: CGRect) {
        phase = .sizing(rect)
    }

    /// Applies an AI scan candidate and immediately locks onto it.
    public mutating func applyScanCandidate(_ rect: CGRect) {
        phase = .locked(rect)
    }

    /// Clears any locked or zoomed frame back to the wide viewfinder state.
    public mutating func reset() {
        phase = .idle
    }

    /// Updates target aspect ratio, re-clamping any active `.sizing` rect to the new aspect
    /// and resetting `.locked`/`.zoomed` phases back to `.idle` so preview stays consistent.
    public mutating func setAspect(_ newAspect: AspectPreset, containerAspect: CGFloat = 3.0 / 4.0) {
        aspect = newAspect
        switch phase {
        case .sizing(let rect):
            phase = .sizing(
                CropGeometry.clampedNormalizedRect(
                    rect,
                    containerAspect: containerAspect,
                    targetAspect: newAspect
                )
            )
        case .locked, .zoomed:
            phase = .idle
        case .idle:
            break
        }
    }
}
