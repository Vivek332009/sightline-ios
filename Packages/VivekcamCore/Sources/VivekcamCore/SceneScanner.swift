import CoreGraphics
import Vision

/// Caches ranked `✨` scan candidates and invalidates them on reset or significant device rotation.
public struct ScanCache: Sendable {
    public static let invalidationAngleDegrees: Double = 6.0

    public private(set) var candidates: [CompositionCandidate] = []
    public private(set) var activeIndex: Int = -1

    public init() {}

    public var isEmpty: Bool { candidates.isEmpty }

    public var activeCandidate: CompositionCandidate? {
        guard activeIndex >= 0, activeIndex < candidates.count else { return nil }
        return candidates[activeIndex]
    }

    public mutating func store(_ newCandidates: [CompositionCandidate]) {
        candidates = newCandidates
        activeIndex = -1
    }

    @discardableResult
    public mutating func nextCandidate() -> CGRect? {
        nextCandidateInfo()?.rect
    }

    public mutating func nextCandidateInfo() -> CompositionCandidate? {
        guard !candidates.isEmpty else { return nil }
        activeIndex = (activeIndex + 1) % candidates.count
        return candidates[activeIndex]
    }

    public mutating func invalidate() {
        candidates = []
        activeIndex = -1
    }

    public static func shouldInvalidate(angularDeltaDegrees: Double) -> Bool {
        angularDeltaDegrees > invalidationAngleDegrees
    }
}

/// On-demand multi-model Apple Vision scanner combining faces, humans, animals, horizon, saliency, and lighting analysis.
public final class SceneScanner: Sendable {
    public init() {}

    public func scan(
        cgImage: CGImage,
        aspect: AspectPreset,
        containerAspect: CGFloat = 3.0 / 4.0,
        maxCount: Int = 3
    ) async throws -> [CompositionCandidate] {
        try await Task.detached(priority: .userInitiated) {
            let attentionRequest = VNGenerateAttentionBasedSaliencyImageRequest()
            let objectnessRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
            let faceRequest = VNDetectFaceRectanglesRequest()
            let humanRequest = VNDetectHumanRectanglesRequest()
            let animalRequest = VNRecognizeAnimalsRequest()
            let horizonRequest = VNDetectHorizonRequest()

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([
                    faceRequest,
                    humanRequest,
                    animalRequest,
                    horizonRequest,
                    attentionRequest,
                    objectnessRequest
                ])
            } catch {
                // Fallback to core saliency requests if an optional detector is unsupported on synthetic/simulator images
                try handler.perform([attentionRequest, objectnessRequest])
            }

            var regions: [DetectedRegion] = []

            if let faces = faceRequest.results {
                for face in faces {
                    let rect = Self.convertVisionRectToTopLeft(face.boundingBox)
                    regions.append(DetectedRegion(rect: rect, kind: .portrait, weight: 1.65))
                }
            }

            if let animals = animalRequest.results {
                for animal in animals {
                    let rect = Self.convertVisionRectToTopLeft(animal.boundingBox)
                    regions.append(DetectedRegion(rect: rect, kind: .animal, weight: 1.40))
                }
            }

            if let humans = humanRequest.results {
                for human in humans {
                    let rect = Self.convertVisionRectToTopLeft(human.boundingBox)
                    regions.append(DetectedRegion(rect: rect, kind: .person, weight: 1.25))
                }
            }

            if let attentionObs = attentionRequest.results?.first {
                if let salientObjects = attentionObs.salientObjects {
                    for obj in salientObjects {
                        let rect = Self.convertVisionRectToTopLeft(obj.boundingBox)
                        regions.append(DetectedRegion(rect: rect, kind: .detail, weight: 1.1))
                    }
                }
                for peak in Self.extractHeatmapPeaks(from: attentionObs.pixelBuffer) {
                    regions.append(DetectedRegion(rect: peak, kind: .detail, weight: 0.95))
                }
            }

            if let objectObs = objectnessRequest.results?.first {
                if let salientObjects = objectObs.salientObjects {
                    for obj in salientObjects {
                        let rect = Self.convertVisionRectToTopLeft(obj.boundingBox)
                        regions.append(DetectedRegion(rect: rect, kind: .detail, weight: 1.0))
                    }
                }
                for peak in Self.extractHeatmapPeaks(from: objectObs.pixelBuffer) {
                    regions.append(DetectedRegion(rect: peak, kind: .detail, weight: 0.85))
                }
            }

            let horizonRadians = horizonRequest.results?.first.map { Double($0.angle) }
            let lumaGrid = LumaGrid.sample(from: cgImage, gridSize: 32)

            return CompositionScorer.rankCandidates(
                regions: regions,
                lumaGrid: lumaGrid,
                horizonRadians: horizonRadians,
                targetAspect: aspect,
                containerAspect: containerAspect,
                maxCount: maxCount
            )
        }.value
    }

    /// Finds distinct local maxima in Apple Vision's 68x68 saliency heatmap so distant/small subjects surface as candidates.
    static func extractHeatmapPeaks(from pixelBuffer: CVPixelBuffer) -> [CGRect] {
        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_OneComponent32Float,
              !CVPixelBufferIsPlanar(pixelBuffer) else {
            return []
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let floatSize = MemoryLayout<Float32>.stride
        guard width > 4, height > 4,
              bytesPerRow >= width * floatSize,
              bytesPerRow % floatSize == 0 else {
            return []
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return []
        }

        let floatStride = bytesPerRow / floatSize
        let ptr = base.assumingMemoryBound(to: Float32.self)

        struct Peak { let x: Int; let y: Int; let val: Float }
        var peaks: [Peak] = []

        for y in 2..<(height - 2) {
            for x in 2..<(width - 2) {
                let val = ptr[y * floatStride + x]
                guard val.isFinite, val > 0.35 else { continue }
                var isLocalMax = true
                for dy in -2...2 where isLocalMax {
                    for dx in -2...2 where !(dx == 0 && dy == 0) {
                        if ptr[(y + dy) * floatStride + (x + dx)] > val {
                            isLocalMax = false
                            break
                        }
                    }
                }
                if isLocalMax {
                    peaks.append(Peak(x: x, y: y, val: val))
                }
            }
        }

        peaks.sort { $0.val > $1.val }
        var suppressed: [Peak] = []
        suppressed.reserveCapacity(5)
        for candidate in peaks {
            let tooClose = suppressed.contains { existing in
                let dx = candidate.x - existing.x
                let dy = candidate.y - existing.y
                return (dx * dx + dy * dy) < 25
            }
            if !tooClose {
                suppressed.append(candidate)
                if suppressed.count >= 5 { break }
            }
        }

        return suppressed.map { peak in
            let nx = CGFloat(peak.x) / CGFloat(width)
            let ny = CGFloat(peak.y) / CGFloat(height)
            let boxSize: CGFloat = 0.14
            return CGRect(
                x: min(max(nx - boxSize * 0.5, 0), 1 - boxSize),
                y: min(max(ny - boxSize * 0.5, 0), 1 - boxSize),
                width: boxSize,
                height: boxSize
            )
        }
    }

    private static func convertVisionRectToTopLeft(_ visionRect: CGRect) -> CGRect {
        CGRect(
            x: visionRect.origin.x,
            y: 1.0 - visionRect.origin.y - visionRect.size.height,
            width: visionRect.size.width,
            height: visionRect.size.height
        )
    }
}
