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

    @Test func testDualWideNonProClampsEightXToMaxFactor() {
        let caps = ZoomDeviceCapabilities(
            hasUltraWide: true,
            switchOverFactors: [2.0],
            minFactor: 1.0,
            maxFactor: 10.0
        )

        #expect(ZoomMath.rawVideoZoomFactor(for: 8.0, capabilities: caps) == 10.0)
        #expect(ZoomMath.availablePresets(for: caps) == [.zeroPointFive, .one, .two, .four, .eight])
    }

    @Test func testSingleWideFallbackHidesZeroPointFivePreset() {
        let caps = ZoomDeviceCapabilities(
            hasUltraWide: false,
            switchOverFactors: [],
            minFactor: 1.0,
            maxFactor: 5.0
        )

        #expect(ZoomMath.rawVideoZoomFactor(for: 0.5, capabilities: caps) == 1.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 1.0, capabilities: caps) == 1.0)
        #expect(ZoomMath.rawVideoZoomFactor(for: 2.0, capabilities: caps) == 2.0)
        #expect(ZoomMath.availablePresets(for: caps) == [.one, .two, .four, .eight])
    }
}
