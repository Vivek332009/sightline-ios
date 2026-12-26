import CoreGraphics
import Testing
@testable import VivekcamCore

struct HorizonAndRevealTests {
    @Test func testRollDegreesFromPortraitGravity() {
        // Upright portrait: gravity points straight down along -Y
        let upright = HorizonMath.rollDegreesFromGravity(x: 0.0, y: -1.0)
        #expect(abs(upright) < 0.01)

        // Tilted 45 degrees right
        let tilted = HorizonMath.rollDegreesFromGravity(x: 0.70710678, y: -0.70710678)
        #expect(abs(tilted - 45.0) < 0.2)
    }

    @Test func testHorizonLevelStateThresholds() {
        #expect(HorizonMath.state(rollDegrees: 0.0) == .level)
        #expect(HorizonMath.state(rollDegrees: 1.4) == .level)
        #expect(HorizonMath.state(rollDegrees: -1.5) == .level)
        #expect(HorizonMath.state(rollDegrees: 4.0) == .tilted(degrees: 4.0))
        #expect(HorizonMath.state(rollDegrees: 12.0) == .tilted(degrees: 12.0))
        #expect(HorizonMath.state(rollDegrees: 12.1) == .hidden)
        #expect(HorizonMath.state(rollDegrees: -25.0) == .hidden)
        // Flat-lay / overhead shot where planar gravity is tiny -> hidden cleanly
        #expect(HorizonMath.state(gravityX: 0.02, gravityY: -0.02, gravityZ: -0.999) == .hidden)
        // Upright portrait -> level
        #expect(HorizonMath.state(gravityX: 0.0, gravityY: -1.0, gravityZ: 0.0) == .level)
    }

    @Test func testRevealTimelineHoldsWideZoomsSmoothlyThenHoldsLocked() {
        let target = CGRect(x: 0.14, y: 0.36, width: 0.28, height: 0.37)

        // At t=0.0 and t=0.20 (during initial yellow-box hold), viewport is full wide [0,0,1,1]
        let startCrop = RevealAnimatorMath.cropRect(at: 0.0, targetRect: target)
        let holdCrop = RevealAnimatorMath.cropRect(at: 0.20, targetRect: target)
        #expect(startCrop == CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(holdCrop == CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(RevealAnimatorMath.boxAlpha(at: 0.15) == 1.0)
        #expect(RevealAnimatorMath.projectedBoxRect(targetRect: target, inCrop: startCrop) == target)

        // Mid-zoom (t=0.50) should be halfway between wide and target
        let midCrop = RevealAnimatorMath.cropRect(at: 0.50, targetRect: target)
        #expect(midCrop.minX > 0.01 && midCrop.minX < target.minX)
        #expect(midCrop.width < 1.0 && midCrop.width > target.width)
        let midProjected = RevealAnimatorMath.projectedBoxRect(targetRect: target, inCrop: midCrop)
        #expect(midProjected.width > target.width && midProjected.width < 1.0)

        // End hold (t=0.80 and t=1.0) arrives cleanly at targetRect with yellow box faded out
        let endCrop = RevealAnimatorMath.cropRect(at: 0.90, targetRect: target)
        #expect(abs(endCrop.minX - target.minX) < 0.001)
        #expect(abs(endCrop.width - target.width) < 0.001)
        #expect(RevealAnimatorMath.boxAlpha(at: 0.90) == 0.0)
        let endProjected = RevealAnimatorMath.projectedBoxRect(targetRect: target, inCrop: endCrop)
        #expect(abs(endProjected.minX) < 0.001 && abs(endProjected.width - 1.0) < 0.001)
    }

    @Test func testRevealAnimatorGuardsNonFiniteAndOutOfBoundsProgress() {
        let target = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)

        #expect(RevealAnimatorMath.cropRect(at: .nan, targetRect: target) == full)
        #expect(RevealAnimatorMath.cropRect(at: .infinity, targetRect: target) == full)
        #expect(RevealAnimatorMath.cropRect(at: -.infinity, targetRect: target) == full)
        #expect(RevealAnimatorMath.boxAlpha(at: .nan) == 0.0)
        #expect(RevealAnimatorMath.boxAlpha(at: .infinity) == 0.0)
        #expect(RevealAnimatorMath.boxAlpha(at: -.infinity) == 0.0)
        #expect(RevealAnimatorMath.cropRect(at: -0.5, targetRect: target) == full)
        #expect(RevealAnimatorMath.cropRect(at: 1.5, targetRect: target) == target)
    }
}
