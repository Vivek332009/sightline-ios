import CoreGraphics
import Testing
@testable import VivekcamCore

struct ZoomMathTests {
    @Test func testTripleCameraMapsZeroPointFiveToOneAndOneToFirstSwitchOver() {
        let caps = ZoomDeviceCapabilities(
            hasUltraWide: true,
            switchOverFactors: [2.0, 6.0],
            minFactor: 1.0,
            maxFactor: 30.0
        )

        #expect(ZoomMath.rawVideoZoomFactor(for: 0.5, capabilities: caps) == 1.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 1.0, capabilities: caps) == 2.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 2.0, capabilities: caps) == 4.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 4.0, capabilities: caps) == 8.0)
        #expect(ZoomMath.displayZoom(for: 2.0, capabilities: caps) == 1.0)
        #expect(ZoomMath.displayZoom(for: 1.0, capabilities: caps) == 0.5)
        #expect(ZoomMath.availablePresets(for: caps) == [.zeroPointFive, .one, .two, .four, .eight])
    }

    @Test func testDualWideNonProClampsEightXToMaxFactorAndFiltersUnreachablePreset() {
        let caps = ZoomDeviceCapabilities(
            hasUltraWide: true,
            switchOverFactors: [2.0],
            minFactor: 1.0,
            maxFactor: 10.0
        )

        #expect(ZoomMath.rawVideoZoomFactor(for: 8.0, capabilities: caps) == 10.0)
        #expect(ZoomMath.availablePresets(for: caps) == [.zeroPointFive, .one, .two, .four])
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.1, baseDisplayZoom: 1.0, capabilities: caps) == 5.0)
    }

    @Test func testSingleWideFallbackHidesZeroPointFiveAndUnreachableZoomPresets() {
        let caps = ZoomDeviceCapabilities(
            hasUltraWide: false,
            switchOverFactors: [],
            minFactor: 1.0,
            maxFactor: 5.0
        )

        #expect(ZoomMath.rawVideoZoomFactor(for: 0.5, capabilities: caps) == 1.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 1.0, capabilities: caps) == 1.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 2.0, capabilities: caps) == 2.0)
        #expect(ZoomMath.availablePresets(for: caps) == [.one, .two, .four])
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 1.0, baseDisplayZoom: 0.5, capabilities: caps) == 1.0)
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.1, baseDisplayZoom: 1.0, capabilities: caps) == 5.0)
    }

    @Test func testTargetDisplayZoomDefaultAndTripleCameraBounds() {
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.05, baseDisplayZoom: 1.0) == 8.0)
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 1.0, baseDisplayZoom: 0.4) == 0.5)

        let triple = ZoomDeviceCapabilities(
            hasUltraWide: true,
            switchOverFactors: [2.0, 6.0],
            minFactor: 1.0,
            maxFactor: 30.0
        )
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.05, baseDisplayZoom: 1.0, capabilities: triple) == 8.0)
    }

    @Test func testTargetDisplayZoomRespectsScanSceneTwoXCap() {
        let triple = ZoomDeviceCapabilities(
            hasUltraWide: true,
            switchOverFactors: [2.0, 6.0],
            minFactor: 1.0,
            maxFactor: 30.0
        )
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.1, baseDisplayZoom: 1.0, maxDisplayZoom: 2.0) == 2.0)
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.1, baseDisplayZoom: 1.0, capabilities: triple, maxDisplayZoom: 2.0) == 2.0)
        #expect(ZoomMath.targetDisplayZoom(forNormalizedBoxWidth: 0.8, baseDisplayZoom: 1.0, capabilities: triple, maxDisplayZoom: 2.0) == 1.25)
    }
}
