import CoreGraphics

/// Standard focal-length style zoom presets displayed in the viewfinder pill.
public enum ZoomPreset: CGFloat, CaseIterable, Identifiable, Sendable {
    case zeroPointFive = 0.5
    case one = 1.0
    case two = 2.0
    case four = 4.0
    case eight = 8.0

    public var id: CGFloat { rawValue }

    public var label: String {
        switch self {
        case .zeroPointFive: return ".5x"
        case .one: return "1x"
        case .two: return "2x"
        case .four: return "4x"
        case .eight: return "8x"
        }
    }
}

/// Physical and virtual zoom bounds discovered from the active back camera device.
public struct ZoomDeviceCapabilities: Sendable {
    public let hasUltraWide: Bool
    public let switchOverFactors: [CGFloat]
    public let minFactor: CGFloat
    public let maxFactor: CGFloat

    public init(
        hasUltraWide: Bool,
        switchOverFactors: [CGFloat],
        minFactor: CGFloat,
        maxFactor: CGFloat
    ) {
        self.hasUltraWide = hasUltraWide
        self.switchOverFactors = switchOverFactors
        self.minFactor = minFactor
        self.maxFactor = max(minFactor, maxFactor)
    }

    /// Raw `AVCaptureDevice.videoZoomFactor` corresponding to `1x` wide lens.
    public var oneXBaseFactor: CGFloat {
        guard hasUltraWide else { return 1.0 }
        return max(switchOverFactors.first ?? 2.0, 1.0)
    }
}

/// Maps UI zoom multipliers (`.5x`–`8x`) safely onto `AVCaptureDevice` raw zoom factors.
public struct ZoomMath: Sendable {
    public static func rawVideoZoomFactor(
        for displayZoom: CGFloat,
        capabilities: ZoomDeviceCapabilities
    ) -> CGFloat {
        let raw = max(displayZoom, 0.5) * capabilities.oneXBaseFactor
        return min(max(raw, capabilities.minFactor), capabilities.maxFactor)
    }

    public static func displayZoom(
        for rawFactor: CGFloat,
        capabilities: ZoomDeviceCapabilities
    ) -> CGFloat {
        rawFactor / capabilities.oneXBaseFactor
    }

    public static func availablePresets(for capabilities: ZoomDeviceCapabilities) -> [ZoomPreset] {
        let minDisplayZoom = capabilities.minFactor / capabilities.oneXBaseFactor
        let maxDisplayZoom = capabilities.maxFactor / capabilities.oneXBaseFactor
        return ZoomPreset.allCases.filter { preset in
            if preset == .zeroPointFive && !capabilities.hasUltraWide {
                return false
            }
            return preset.rawValue >= minDisplayZoom - 0.001 && preset.rawValue <= maxDisplayZoom + 0.001
        }
    }

    /// Computes the target display zoom (clamped to `0.5x...maxDisplayZoom`, and further bounded by `capabilities` when provided) required to fill the viewfinder with a framed box.
    public static func targetDisplayZoom(
        forNormalizedBoxWidth boxWidth: CGFloat,
        baseDisplayZoom: CGFloat,
        capabilities: ZoomDeviceCapabilities? = nil,
        maxDisplayZoom: CGFloat = 8.0
    ) -> CGFloat {
        let safeWidth = max(boxWidth, 0.06)
        let rawTarget = baseDisplayZoom / safeWidth
        let minZoom: CGFloat
        let maxZoom: CGFloat
        if let capabilities {
            minZoom = max(0.5, capabilities.minFactor / capabilities.oneXBaseFactor)
            maxZoom = max(minZoom, min(maxDisplayZoom, capabilities.maxFactor / capabilities.oneXBaseFactor))
        } else {
            minZoom = 0.5
            maxZoom = max(minZoom, maxDisplayZoom)
        }
        return min(max(rawTarget, minZoom), maxZoom)
    }
}
