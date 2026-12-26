import CoreGraphics

/// Semantic subject category detected by Sightline's multi-model Vision scan.
public enum SubjectKind: String, Equatable, Sendable {
    case portrait
    case person
    case animal
    case detail
    case landscape
}

/// Detected visual region in top-left normalized `[0, 1]` coordinates with semantic weight.
public struct DetectedRegion: Equatable, Sendable {
    public let rect: CGRect
    public let kind: SubjectKind
    public let weight: Double

    public init(rect: CGRect, kind: SubjectKind, weight: Double = 1.0) {
        self.rect = rect
        self.kind = kind
        self.weight = weight
    }
}

/// Lightweight normalized luminance grid sampled from a frame to score lighting, contrast, and dead zones.
public struct LumaGrid: Sendable {
    public let width: Int
    public let height: Int
    public let values: [Double]

    public init(width: Int, height: Int, values: [Double]) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.values = values
    }

    public static func sample(from cgImage: CGImage, gridSize: Int = 32) -> LumaGrid? {
        let size = max(8, gridSize)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2) ?? Optional(CGColorSpaceCreateDeviceGray()) else {
            return nil
        }
        var pixels = [UInt8](repeating: 128, count: size * size)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        return LumaGrid(width: size, height: size, values: pixels.map { Double($0) / 255.0 })
    }

    public func regionMetrics(in normalizedRect: CGRect) -> (mean: Double, contrast: Double, blowoutRatio: Double, crushRatio: Double) {
        guard width > 0, height > 0, values.count >= width * height else {
            return (0.5, 0.2, 0.0, 0.0)
        }
        let minX = max(0, min(width - 1, Int(floor(normalizedRect.minX * CGFloat(width)))))
        let maxX = max(minX, min(width - 1, Int(ceil(normalizedRect.maxX * CGFloat(width))) - 1))
        let minY = max(0, min(height - 1, Int(floor(normalizedRect.minY * CGFloat(height)))))
        let maxY = max(minY, min(height - 1, Int(ceil(normalizedRect.maxY * CGFloat(height))) - 1))

        var samples: [Double] = []
        samples.reserveCapacity((maxX - minX + 1) * (maxY - minY + 1))
        var blown = 0
        var crushed = 0

        for y in minY...maxY {
            for x in minX...maxX {
                let v = values[y * width + x]
                samples.append(v)
                if v > 0.94 { blown += 1 }
                if v < 0.08 { crushed += 1 }
            }
        }
        guard !samples.isEmpty else { return (0.5, 0.2, 0.0, 0.0) }
        let count = Double(samples.count)
        let mean = samples.reduce(0, +) / count
        let variance = samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / count
        return (mean, sqrt(variance), Double(blown) / count, Double(crushed) / count)
    }
}

/// Ranked composition crop candidate in top-left normalized `[0, 1]` coordinates with semantic reason metadata.
public struct CompositionCandidate: Equatable, Sendable {
    public let rect: CGRect
    public let score: Double
    public let kind: SubjectKind
    public let label: String
    public let detailTip: String
    public let confidencePercent: Int

    public init(
        rect: CGRect,
        score: Double,
        kind: SubjectKind = .detail,
        label: String = "Best Pick",
        detailTip: String = "Rule of 3rds",
        confidencePercent: Int = 90
    ) {
        self.rect = rect
        self.score = score
        self.kind = kind
        self.label = label
        self.detailTip = detailTip
        self.confidencePercent = confidencePercent
    }
}

/// Scores, places, and deduplicates framing candidates from faces, humans, animals, saliency, and lighting quality.
public struct CompositionScorer: Sendable {
    private static let thirdAnchors: [CGPoint] = [
        CGPoint(x: 1.0 / 3.0, y: 1.0 / 3.0),
        CGPoint(x: 2.0 / 3.0, y: 1.0 / 3.0),
        CGPoint(x: 1.0 / 3.0, y: 2.0 / 3.0),
        CGPoint(x: 2.0 / 3.0, y: 2.0 / 3.0),
        CGPoint(x: 0.5, y: 0.5)
    ]

    private static let portraitAnchors: [CGPoint] = [
        CGPoint(x: 1.0 / 3.0, y: 0.31),
        CGPoint(x: 2.0 / 3.0, y: 0.31),
        CGPoint(x: 0.5, y: 0.33),
        CGPoint(x: 1.0 / 3.0, y: 0.38),
        CGPoint(x: 2.0 / 3.0, y: 0.38)
    ]

    public static func intersectionOverUnion(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
            return 0
        }
        let interArea = intersection.width * intersection.height
        let unionArea = (a.width * a.height) + (b.width * b.height) - interArea
        guard unionArea > 0 else { return 0 }
        return interArea / unionArea
    }

    public static func rankCandidates(
        salientBoxes: [CGRect],
        targetAspect: AspectPreset,
        containerAspect: CGFloat,
        maxCount: Int = 5
    ) -> [CompositionCandidate] {
        let regions = salientBoxes.enumerated().map { idx, box in
            DetectedRegion(rect: box, kind: .detail, weight: max(0.6, 1.15 - Double(idx) * 0.08))
        }
        return rankCandidates(
            regions: regions,
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: targetAspect,
            containerAspect: containerAspect,
            maxCount: maxCount
        )
    }

    public static func rankCandidates(
        regions: [DetectedRegion],
        lumaGrid: LumaGrid?,
        horizonRadians: Double?,
        targetAspect: AspectPreset,
        containerAspect: CGFloat,
        maxCount: Int = 3
    ) -> [CompositionCandidate] {
        guard maxCount > 0 else { return [] }

        var rawPool: [CompositionCandidate] = []
        let detailScales: [CGFloat] = [0.30, 0.48, 0.70]

        for (index, region) in regions.enumerated() {
            let priorityBonus = max(0, 0.25 - Double(index) * 0.04) * region.weight
            let box = region.rect
            let subjectCenter = CGPoint(x: box.midX, y: box.midY)
            let anchors = (region.kind == .portrait || region.kind == .person) ? portraitAnchors : thirdAnchors
            let scales: [CGFloat] = region.kind == .portrait
                ? [0.34, 0.50, 0.68]
                : detailScales

            let paddingMultiplier: CGFloat = region.kind == .portrait ? 2.8 : 2.3
            var seenTargetWidths: [CGFloat] = []

            for scale in scales {
                let targetWidth = max(scale, min(0.76, max(box.width * paddingMultiplier, box.height * 1.8)))
                if seenTargetWidths.contains(where: { abs($0 - targetWidth) < 0.0001 }) {
                    continue
                }
                seenTargetWidths.append(targetWidth)

                let probe = CGRect(x: 0, y: 0, width: targetWidth, height: 0)
                let sized = CropGeometry.clampedNormalizedRect(
                    probe,
                    containerAspect: containerAspect,
                    targetAspect: targetAspect
                )
                for anchor in anchors {
                    let candidateOrigin = CGPoint(
                        x: subjectCenter.x - anchor.x * sized.width,
                        y: subjectCenter.y - anchor.y * sized.height
                    )
                    let rect = CropGeometry.clampedNormalizedRect(
                        CGRect(origin: candidateOrigin, size: sized.size),
                        containerAspect: containerAspect,
                        targetAspect: targetAspect
                    )
                    let evaluated = evaluateCandidate(
                        rect,
                        regions: regions,
                        primary: region,
                        lumaGrid: lumaGrid,
                        horizonRadians: horizonRadians,
                        priorityBonus: priorityBonus
                    )
                    rawPool.append(evaluated)
                }
            }
        }

        if rawPool.isEmpty {
            rawPool = fallbackCandidates(
                targetAspect: targetAspect,
                containerAspect: containerAspect,
                lumaGrid: lumaGrid,
                horizonRadians: horizonRadians
            )
        }

        rawPool.sort { $0.score > $1.score }
        var selected: [CompositionCandidate] = []

        for candidate in rawPool {
            let overlaps = selected.contains { intersectionOverUnion($0.rect, candidate.rect) >= 0.38 }
            if !overlaps {
                selected.append(candidate)
                if selected.count >= maxCount { break }
            }
        }

        return selected
    }

    private static func evaluateCandidate(
        _ rect: CGRect,
        regions: [DetectedRegion],
        primary: DetectedRegion,
        lumaGrid: LumaGrid?,
        horizonRadians: Double?,
        priorityBonus: Double
    ) -> CompositionCandidate {
        let box = primary.rect
        let subjectCenter = CGPoint(x: box.midX, y: box.midY)
        let containsPrimary = rect.contains(subjectCenter) ? 1.0 : 0.0

        let relX = (subjectCenter.x - rect.minX) / max(rect.width, 0.001)
        let relY = (subjectCenter.y - rect.minY) / max(rect.height, 0.001)

        let targetAnchors = (primary.kind == .portrait || primary.kind == .person) ? portraitAnchors.prefix(2) : thirdAnchors.prefix(4)
        let bestThirdDist = targetAnchors.map { anchor in
            hypot(relX - anchor.x, relY - anchor.y)
        }.min() ?? 0.5
        let thirdScore = max(0, 1.0 - Double(bestThirdDist) * 1.4)

        // Headroom & chin protection for human faces / animals
        var semanticBonus = 0.0
        if primary.kind == .portrait || primary.kind == .animal {
            let topMargin = (box.minY - rect.minY) / max(rect.height, 0.001)
            let bottomMargin = (rect.maxY - box.maxY) / max(rect.height, 0.001)
            if topMargin >= 0.07 && bottomMargin >= 0.10 {
                semanticBonus += 0.95
            } else if topMargin < 0.02 || bottomMargin < 0.02 {
                semanticBonus -= 1.8
            }
            if primary.kind == .portrait {
                semanticBonus += 0.65
            } else {
                semanticBonus += 0.45
            }
        } else if primary.kind == .person {
            let topMargin = (box.minY - rect.minY) / max(rect.height, 0.001)
            if topMargin >= 0.04 {
                semanticBonus += 0.45
            }
        }

        // Anti-clip guard & edge-clutter coaching
        var edgeClipPenalty = 0.0
        var edgeClutterTip: String?
        if primary.kind == .portrait || primary.kind == .person {
            let topMargin = (box.minY - rect.minY) / max(rect.height, 0.001)
            if topMargin < 0.05 {
                edgeClutterTip = "Tilt up · Add headroom"
            }
        }
        for other in regions where other.rect != primary.rect {
            let otherCenter = CGPoint(x: other.rect.midX, y: other.rect.midY)
            // Skip nested face/body pairs belonging to the same subject
            if (primary.kind == .portrait && other.kind == .person && other.rect.contains(subjectCenter)) ||
                (primary.kind == .person && other.kind == .portrait && primary.rect.contains(otherCenter)) {
                continue
            }
            if rect.intersects(other.rect) && !rect.contains(otherCenter) {
                if other.kind == .portrait || other.kind == .person || other.kind == .animal {
                    edgeClipPenalty += 1.25
                }
                if edgeClutterTip == nil {
                    if other.rect.minX < rect.minX && other.rect.maxX > rect.minX {
                        edgeClutterTip = "Step right · Clear left edge"
                    } else if other.rect.maxX > rect.maxX && other.rect.minX < rect.maxX {
                        edgeClutterTip = "Step left · Clear right edge"
                    }
                }
            }
        }

        // Visual density & isolation
        let totalIntersectionArea = regions.reduce(0.0) { partial, region in
            let inter = rect.intersection(region.rect)
            guard !inter.isNull else { return partial }
            return partial + Double(inter.width * inter.height) * region.weight
        }
        let densityScore = min(1.0, totalIntersectionArea / Double(max(rect.width * rect.height, 0.01)) * 2.8)

        // Lighting & contrast score from sampled luma grid
        var lightScore = 0.35
        var lightTip: String?
        if let lumaGrid {
            let metrics = lumaGrid.regionMetrics(in: rect)
            let exposureBalance = max(0, 1.0 - abs(metrics.mean - 0.48) * 1.9)
            let contrastQuality = min(1.0, metrics.contrast / 0.24)
            let deadZonePenalty = (metrics.blowoutRatio > 0.45 ? 0.65 : 0.0) + (metrics.crushRatio > 0.50 ? 0.65 : 0.0)
            lightScore = (exposureBalance * 0.45 + contrastQuality * 0.55) * 0.85 - deadZonePenalty
            if metrics.blowoutRatio > 0.35 && metrics.crushRatio > 0.25 {
                lightTip = "Backlit · Tap subject & lift sun"
            } else if metrics.blowoutRatio > 0.38 {
                lightTip = "Bright highlights · Pull sun down"
            } else if metrics.mean < 0.26 || metrics.crushRatio > 0.42 {
                lightTip = "Low light · Try Glow or +EV"
            } else if contrastQuality > 0.65 && deadZonePenalty == 0 {
                lightTip = "Balanced light & contrast"
            } else if contrastQuality < 0.32 {
                lightTip = "Soft light · Try Classic film"
            }
        }

        // Horizon alignment score & coaching when a horizon angle is detected
        var horizonBonus = 0.0
        var horizonTip: String?
        if let horizonRadians {
            let horizonDegrees = abs(horizonRadians * 180.0 / .pi)
            if primary.kind == .landscape || (primary.kind == .detail && rect.width >= 0.45) {
                if horizonDegrees <= HorizonMath.levelToleranceDegrees {
                    horizonBonus = 0.25
                } else if horizonDegrees > 2.5 {
                    horizonBonus = -0.15
                    horizonTip = "Level horizon · Tilt \(Int(horizonDegrees.rounded()))°"
                }
            }
        }

        // Adaptive framing fit: match crop width to subject size & scene type instead of forcing a fixed tight zoom
        let idealWidth: Double
        switch primary.kind {
        case .landscape:
            idealWidth = 0.70
        case .person:
            idealWidth = min(0.72, max(0.46, Double(primary.rect.width) * 2.4))
        case .portrait, .animal:
            idealWidth = min(0.70, max(0.36, max(Double(primary.rect.width) * 2.8, Double(primary.rect.height) * 2.0)))
        case .detail:
            idealWidth = min(0.68, max(0.34, Double(primary.rect.width) * 2.2))
        }
        let subjectFitBonus = max(0.0, 0.36 - abs(Double(rect.width) - idealWidth) * 1.1)

        let totalScore = containsPrimary * 2.0
            + thirdScore * 0.95
            + densityScore * 0.65
            + lightScore
            + semanticBonus
            + horizonBonus
            + subjectFitBonus
            + priorityBonus
            - edgeClipPenalty

        let confidence = min(99, max(72, Int((70.0 + totalScore * 6.0).rounded())))

        let label: String
        let detailTip: String
        switch primary.kind {
        case .portrait:
            label = "Portrait · 3rds"
            detailTip = edgeClutterTip ?? lightTip ?? "Headroom · Eyes on 1/3"
        case .person:
            label = "Subject · Framed"
            detailTip = edgeClutterTip ?? lightTip ?? "Clean full-body balance"
        case .animal:
            label = "Pet Focus"
            detailTip = edgeClutterTip ?? lightTip ?? "Subject framed on 1/3"
        case .landscape:
            label = "Wide Horizon"
            detailTip = horizonTip ?? edgeClutterTip ?? lightTip ?? "Scenic Rule of 3rds"
        case .detail:
            label = rect.width < 0.34 ? "Detail · Tight" : "Scene · 3rds"
            detailTip = edgeClutterTip ?? lightTip ?? horizonTip ?? (rect.width < 0.34 ? "Tight subject isolation" : "Rule of 3rds composition")
        }

        return CompositionCandidate(
            rect: rect,
            score: totalScore,
            kind: primary.kind,
            label: label,
            detailTip: detailTip,
            confidencePercent: confidence
        )
    }

    private static func fallbackCandidates(
        targetAspect: AspectPreset,
        containerAspect: CGFloat,
        lumaGrid: LumaGrid?,
        horizonRadians: Double?
    ) -> [CompositionCandidate] {
        let specs: [(CGFloat, CGFloat, CGFloat, Double, String)] = [
            (0.28, 0.28, 0.44, 0.85, "Center Balance"),
            (0.14, 0.20, 0.36, 0.75, "Upper-Left 3rd"),
            (0.50, 0.34, 0.36, 0.70, "Lower-Right 3rd"),
            (0.22, 0.42, 0.52, 0.65, "Wide Frame")
        ]
        let horizonBonus: Double
        let detailTip: String
        if let horizonRadians {
            let deg = abs(horizonRadians * 180.0 / .pi)
            if deg <= HorizonMath.levelToleranceDegrees {
                horizonBonus = 0.20
                detailTip = "Level horizon · Rule of 3rds"
            } else if deg > 2.5 {
                horizonBonus = -0.10
                detailTip = "Level horizon · Tilt \(Int(deg.rounded()))°"
            } else {
                horizonBonus = 0.0
                detailTip = "Rule of 3rds fallback"
            }
        } else {
            horizonBonus = 0.0
            detailTip = "Rule of 3rds fallback"
        }

        return specs.map { x, y, w, baseScore, label in
            let finalRect = CropGeometry.clampedNormalizedRect(
                CGRect(x: x, y: y, width: w, height: 0),
                containerAspect: containerAspect,
                targetAspect: targetAspect
            )
            let lightBonus = lumaGrid.map { $0.regionMetrics(in: finalRect).contrast * 0.6 } ?? 0
            return CompositionCandidate(
                rect: finalRect,
                score: baseScore + lightBonus + horizonBonus,
                kind: .landscape,
                label: label,
                detailTip: detailTip,
                confidencePercent: 0
            )
        }
    }
}
