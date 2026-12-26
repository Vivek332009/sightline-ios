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

    @Test func testPortraitDoesNotSelfClipAgainstEnclosingPerson() {
        let face = DetectedRegion(rect: CGRect(x: 0.42, y: 0.20, width: 0.16, height: 0.14), kind: .portrait, weight: 1.65)
        let enclosingPerson = DetectedRegion(rect: CGRect(x: 0.30, y: 0.16, width: 0.40, height: 0.72), kind: .person, weight: 1.25)

        let soloCandidates = CompositionScorer.rankCandidates(
            regions: [face],
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 1
        )
        let pairedCandidates = CompositionScorer.rankCandidates(
            regions: [face, enclosingPerson],
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 1
        )

        #expect(!soloCandidates.isEmpty && !pairedCandidates.isEmpty)
        #expect(pairedCandidates[0].kind == .portrait)
        // Must not suffer the -1.25 self-clip penalty from its own enclosing person box
        #expect(pairedCandidates[0].score >= soloCandidates[0].score - 0.01)
    }

    @Test func testOtherPersonEdgeClipStillPenalized() {
        let face = DetectedRegion(rect: CGRect(x: 0.42, y: 0.20, width: 0.12, height: 0.12), kind: .portrait, weight: 1.65)
        let clippedBystander = DetectedRegion(rect: CGRect(x: 0.62, y: 0.20, width: 0.30, height: 0.60), kind: .person, weight: 1.0)

        let solo = CompositionScorer.rankCandidates(
            regions: [face],
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 1
        )
        let withBystander = CompositionScorer.rankCandidates(
            regions: [face, clippedBystander],
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 1
        )
        #expect(!solo.isEmpty && !withBystander.isEmpty)
        // Verify candidate matching solo rect is lower-scored when clipping bystander
        let sameRect = withBystander.first { CompositionScorer.intersectionOverUnion($0.rect, solo[0].rect) > 0.85 }
        if let sameRect {
            #expect(sameRect.score < solo[0].score)
        }
    }

    @Test func testLumaGridGuardsShortValuesArray() {
        let malformed = LumaGrid(width: 8, height: 8, values: [0.1, 0.2, 0.3])
        let metrics = malformed.regionMetrics(in: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5))
        #expect(metrics.mean == 0.5)
        #expect(metrics.contrast == 0.2)
        #expect(metrics.blowoutRatio == 0.0)
        #expect(metrics.crushRatio == 0.0)
    }

    @Test func testHorizonAngleAffectsLandscapeScoreAndTip() {
        let level = CompositionScorer.rankCandidates(
            regions: [],
            lumaGrid: nil,
            horizonRadians: 0.0,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 1
        )
        let tilted = CompositionScorer.rankCandidates(
            regions: [],
            lumaGrid: nil,
            horizonRadians: 6.0 * .pi / 180.0,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 1
        )
        #expect(level[0].score > tilted[0].score)
        #expect(tilted[0].detailTip.contains("Level horizon"))
    }

    @Test func testMultiSceneCoachingAndEdgeClutterBenchmark() {
        // 1. Edge clutter on the left edge should suggest stepping right
        let leftClutterRegions = [
            DetectedRegion(rect: CGRect(x: 0.45, y: 0.30, width: 0.22, height: 0.30), kind: .portrait, weight: 1.0),
            DetectedRegion(rect: CGRect(x: 0.05, y: 0.30, width: 0.28, height: 0.30), kind: .person, weight: 0.8)
        ]
        let clutterCandidates = CompositionScorer.rankCandidates(
            regions: leftClutterRegions,
            lumaGrid: nil,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 3
        )
        #expect(!clutterCandidates.isEmpty)
        #expect(clutterCandidates[0].rect.contains(CGPoint(x: 0.56, y: 0.45)))

        // 2. Low-light luma grid should surface actionable low-light coaching
        let darkValues = [Double](repeating: 0.10, count: 64)
        let darkGrid = LumaGrid(width: 8, height: 8, values: darkValues)
        let lowLightCandidates = CompositionScorer.rankCandidates(
            regions: [DetectedRegion(rect: CGRect(x: 0.35, y: 0.35, width: 0.25, height: 0.25), kind: .detail, weight: 1.0)],
            lumaGrid: darkGrid,
            horizonRadians: nil,
            targetAspect: .threeFour,
            containerAspect: 0.75,
            maxCount: 2
        )
        #expect(lowLightCandidates.contains { $0.detailTip.contains("Low light") || $0.detailTip.contains("Glow") })

        // 3. Multi-aspect support (9:16, 1:1, 3:4) always produces bounded unit-square crops
        for aspect in AspectPreset.allCases {
            let crops = CompositionScorer.rankCandidates(
                regions: [DetectedRegion(rect: CGRect(x: 0.40, y: 0.25, width: 0.20, height: 0.30), kind: .animal, weight: 1.0)],
                lumaGrid: nil,
                horizonRadians: nil,
                targetAspect: aspect,
                containerAspect: 0.75,
                maxCount: 3
            )
            #expect(!crops.isEmpty)
            for c in crops {
                #expect(c.rect.minX >= 0 && c.rect.maxX <= 1.001)
                #expect(c.rect.minY >= 0 && c.rect.maxY <= 1.001)
            }
        }
    }
}
