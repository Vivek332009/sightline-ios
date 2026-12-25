import CoreGraphics
import Testing
@testable import VivekcamCore

struct CompositionScorerTests {
    @Test func testZeroSalientBoxesReturnsFallbackRuleOfThirdsCandidates() {
        let candidates = CompositionScorer.rankCandidates(
            salientBoxes: [],
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 5
        )
        #expect(!candidates.isEmpty)
        for c in candidates {
            #expect(c.rect.minX >= 0 && c.rect.maxX <= 1.0001)
            #expect(c.rect.minY >= 0 && c.rect.maxY <= 1.0001)
            #expect(c.rect.width >= CropGeometry.minNormalizedWidth)
        }
    }

    @Test func testCandidatesAreDeduplicatedByIoUBelowPointFour() {
        let salient = [
            CGRect(x: 0.18, y: 0.44, width: 0.08, height: 0.08),
            CGRect(x: 0.62, y: 0.25, width: 0.14, height: 0.14)
        ]
        let candidates = CompositionScorer.rankCandidates(
            salientBoxes: salient,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 5
        )
        #expect(candidates.count >= 2)
        for i in 0..<candidates.count {
            for j in (i + 1)..<candidates.count {
                let iou = CompositionScorer.intersectionOverUnion(candidates[i].rect, candidates[j].rect)
                #expect(iou < 0.40)
            }
        }
    }

    @Test func testOffCenterSubjectProducesTightDetailAndMediumCrops() {
        let smallCar = CGRect(x: 0.15, y: 0.55, width: 0.08, height: 0.08)
        let candidates = CompositionScorer.rankCandidates(
            salientBoxes: [smallCar],
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 5
        )
        #expect(!candidates.isEmpty)
        let top = candidates[0].rect
        // Top candidate should contain the small subject center and stay off-center left
        let carCenter = CGPoint(x: smallCar.midX, y: smallCar.midY)
        #expect(top.contains(carCenter))
        #expect(top.midX < 0.45)
        #expect(top.width <= 0.45)
    }

    @Test func testPortraitPrefersHeadroomAndUpperThirdOverFaceCut() {
        let face = DetectedRegion(rect: CGRect(x: 0.40, y: 0.25, width: 0.14, height: 0.14), kind: .portrait, weight: 1.65)
        let candidates = CompositionScorer.rankCandidates(
            regions: [face],
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 3
        )
        #expect(!candidates.isEmpty)
        let best = candidates[0]
        #expect(best.kind == .portrait)
        #expect(best.label == "Portrait · 3rds")
        // Top of face must retain headroom inside crop
        #expect(face.rect.minY >= best.rect.minY + 0.04 * best.rect.height)
        #expect(best.rect.contains(CGPoint(x: face.rect.midX, y: face.rect.midY)))
    }

    @Test func testLightingScoreAvoidsDeadDarkZone() {
        let gridSize = 16
        var values = [Double](repeating: 0.02, count: gridSize * gridSize)
        // Left half pitch dark (0.02), right half bright well-lit high-contrast checkerboard (~0.25 / ~0.75)
        for y in 0..<gridSize {
            for x in (gridSize / 2)..<gridSize {
                values[y * gridSize + x] = ((x + y) % 2 == 0) ? 0.75 : 0.25
            }
        }
        let luma = LumaGrid(width: gridSize, height: gridSize, values: values)
        let darkSubject = DetectedRegion(rect: CGRect(x: 0.20, y: 0.45, width: 0.10, height: 0.10), kind: .detail, weight: 1.0)
        let litSubject = DetectedRegion(rect: CGRect(x: 0.70, y: 0.45, width: 0.10, height: 0.10), kind: .detail, weight: 1.0)

        let candidates = CompositionScorer.rankCandidates(
            regions: [darkSubject, litSubject],
            lumaGrid: luma,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 2
        )
        #expect(!candidates.isEmpty)
        #expect(candidates[0].rect.midX > 0.5)
    }
}
