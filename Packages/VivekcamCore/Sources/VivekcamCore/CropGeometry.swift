import CoreGraphics

/// Supported aspect ratios for the interactive framing box and exported crop.
public enum AspectPreset: String, CaseIterable, Sendable {
    case threeFour
    case fourFive
    case oneOne
    case nineSixteen

    public var ratio: CGFloat {
        switch self {
        case .threeFour: return 3.0 / 4.0
        case .fourFive: return 4.0 / 5.0
        case .oneOne: return 1.0
        case .nineSixteen: return 9.0 / 16.0
        }
    }

    public var label: String {
        switch self {
        case .threeFour: return "3:4"
        case .fourFive: return "4:5"
        case .oneOne: return "1:1"
        case .nineSixteen: return "9:16"
        }
    }

    public var next: AspectPreset {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Interactive resize handles on the yellow framing box corners.
public enum FramingHandle: Sendable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
}

/// Normalized `[0, 1]` framing box math and full-resolution pixel crop mapping.
public struct CropGeometry: Sendable {
    public static let minNormalizedWidth: CGFloat = 0.14

    /// Builds an aspect-locked, clamped normalized rect from a user drag gesture.
    public static func rectFromDrag(
        start: CGPoint,
        current: CGPoint,
        containerSize: CGSize,
        aspect: AspectPreset
    ) -> CGRect {
        let safeW = max(containerSize.width, 1)
        let safeH = max(containerSize.height, 1)
        let containerAspect = safeW / safeH

        let sx = min(max(start.x / safeW, 0), 1)
        let sy = min(max(start.y / safeH, 0), 1)
        let cx = min(max(current.x / safeW, 0), 1)
        let cy = min(max(current.y / safeH, 0), 1)

        let rawW = abs(cx - sx)
        let rawH = abs(cy - sy)
        let equivalentW = max(rawW, (rawH * aspect.ratio) / containerAspect)
        let rawRect = CGRect(
            x: min(sx, cx),
            y: min(sy, cy),
            width: max(equivalentW, minNormalizedWidth),
            height: 0
        )
        return clampedNormalizedRect(rawRect, containerAspect: containerAspect, targetAspect: aspect)
    }

    /// Resizes a normalized rect from a corner handle while keeping the opposite corner anchored.
    public static func resizeRect(
        _ rect: CGRect,
        handle: FramingHandle,
        delta: CGSize,
        containerSize: CGSize,
        aspect: AspectPreset
    ) -> CGRect {
        let safeW = max(containerSize.width, 1)
        let safeH = max(containerSize.height, 1)
        let containerAspect = safeW / safeH
        let dx = delta.width / safeW
        let dy = delta.height / safeH

        let anchor: CGPoint
        let movedX: CGFloat
        let movedY: CGFloat

        switch handle {
        case .topLeft:
            anchor = CGPoint(x: rect.maxX, y: rect.maxY)
            movedX = rect.minX + dx
            movedY = rect.minY + dy
        case .topRight:
            anchor = CGPoint(x: rect.minX, y: rect.maxY)
            movedX = rect.maxX + dx
            movedY = rect.minY + dy
        case .bottomLeft:
            anchor = CGPoint(x: rect.maxX, y: rect.minY)
            movedX = rect.minX + dx
            movedY = rect.maxY + dy
        case .bottomRight:
            anchor = CGPoint(x: rect.minX, y: rect.minY)
            movedX = rect.maxX + dx
            movedY = rect.maxY + dy
        }

        let proposedW = max(abs(anchor.x - movedX), (abs(anchor.y - movedY) * aspect.ratio) / containerAspect)
        let maxAvailW: CGFloat = (handle == .topLeft || handle == .bottomLeft) ? anchor.x : (1.0 - anchor.x)
        let maxAvailH: CGFloat = (handle == .topLeft || handle == .topRight) ? anchor.y : (1.0 - anchor.y)
        let maxContainerW = min(1.0, aspect.ratio / containerAspect)
        let clampedMinW = min(minNormalizedWidth, maxContainerW)
        let safeAvailW = max(0, maxAvailW)
        let safeAvailH = max(0, maxAvailH)
        let maxWFromH = (safeAvailH * aspect.ratio) / containerAspect
        let maxBoundW = min(maxContainerW, max(clampedMinW, min(safeAvailW, maxWFromH)))

        let w = min(max(proposedW, clampedMinW), maxBoundW)
        let h = (w * containerAspect) / aspect.ratio

        let rawOriginX = (handle == .topLeft || handle == .bottomLeft) ? (anchor.x - w) : anchor.x
        let rawOriginY = (handle == .topLeft || handle == .topRight) ? (anchor.y - h) : anchor.y
        let originX = min(max(rawOriginX, 0), 1.0 - w)
        let originY = min(max(rawOriginY, 0), 1.0 - h)
        return CGRect(x: originX, y: originY, width: w, height: h)
    }

    /// Clamps a normalized rect inside `[0, 1] x [0, 1]` while preserving aspect ratio and minimum size.
    public static func clampedNormalizedRect(
        _ rect: CGRect,
        containerAspect: CGFloat,
        targetAspect: AspectPreset
    ) -> CGRect {
        let safeContainerAspect = max(containerAspect, 0.01)
        var w = min(max(rect.width, minNormalizedWidth), 1.0)
        var h = (w * safeContainerAspect) / targetAspect.ratio

        if h > 1.0 {
            h = 1.0
            w = (h * targetAspect.ratio) / safeContainerAspect
        }

        let x = min(max(rect.minX, 0), 1.0 - w)
        let y = min(max(rect.minY, 0), 1.0 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Returns the largest centered normalized rect for `aspect` inside a container of `containerAspect`.
    public static func centerCropRect(
        for aspect: AspectPreset,
        containerAspect: CGFloat
    ) -> CGRect {
        let sized = clampedNormalizedRect(
            CGRect(x: 0, y: 0, width: 1.0, height: 0),
            containerAspect: containerAspect,
            targetAspect: aspect
        )
        return CGRect(
            x: (1.0 - sized.width) * 0.5,
            y: (1.0 - sized.height) * 0.5,
            width: sized.width,
            height: sized.height
        )
    }

    /// Maps a top-left normalized viewfinder rect into pixel coordinates of an aspect-filled image.
    public static func pixelCropRect(
        normalizedRect: CGRect,
        imageSize: CGSize,
        viewfinderAspect: CGFloat
    ) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let safeViewAspect = max(viewfinderAspect, 0.01)
        let imageAspect = imageSize.width / imageSize.height

        let visibleWidth: CGFloat
        let visibleHeight: CGFloat
        let offsetX: CGFloat
        let offsetY: CGFloat

        if imageAspect > safeViewAspect {
            visibleHeight = imageSize.height
            visibleWidth = imageSize.height * safeViewAspect
            offsetX = (imageSize.width - visibleWidth) * 0.5
            offsetY = 0
        } else {
            visibleWidth = imageSize.width
            visibleHeight = imageSize.width / safeViewAspect
            offsetX = 0
            offsetY = (imageSize.height - visibleHeight) * 0.5
        }

        let clampedX = min(max(normalizedRect.minX, 0), 0.99)
        let clampedY = min(max(normalizedRect.minY, 0), 0.99)
        let clampedW = min(max(normalizedRect.width, 0.01), 1 - clampedX)
        let clampedH = min(max(normalizedRect.height, 0.01), 1 - clampedY)

        return CGRect(
            x: offsetX + clampedX * visibleWidth,
            y: offsetY + clampedY * visibleHeight,
            width: clampedW * visibleWidth,
            height: clampedH * visibleHeight
        )
    }
}
