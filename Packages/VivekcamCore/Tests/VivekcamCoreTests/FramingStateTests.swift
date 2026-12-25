import CoreGraphics
import Testing
@testable import VivekcamCore

struct FramingStateTests {
    @Test func testFramingStateLifecycleTransitionsAndCopy() {
        var state = FramingState()
        #expect(state.phase == .idle)
        #expect(state.guidanceText == "Tap ✨ to scan a new scene")

        let rect = CGRect(x: 0.2, y: 0.3, width: 0.3, height: 0.3)
        state.beginOrUpdateDrag(rect: rect)
        #expect(state.phase == .sizing(rect))
        #expect(state.guidanceText == "Size the frame. It locks when you let go.")

        state.lock()
        #expect(state.phase == .locked(rect))
        #expect(state.guidanceText == nil)

        // Dragging while locked is ignored until reset
        state.beginOrUpdateDrag(rect: CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2))
        #expect(state.phase == .locked(rect))

        // Entering zoomed state updates guidance and zoomed target
        state.enterZoomed(targetZoom: 7.8)
        #expect(state.phase == .zoomed(targetZoom: 7.8))
        #expect(state.guidanceText == nil)

        state.reset()
        #expect(state.phase == .idle)
        #expect(state.guidanceText == "Tap ✨ to scan a new scene")

        // Scan candidate locks cleanly
        state.applyScanCandidate(rect)
        #expect(state.phase == .locked(rect))

        // Changing aspect while locked resets cleanly to idle
        state.setAspect(.oneOne)
        #expect(state.aspect == .oneOne)
        #expect(state.phase == .idle)
    }
}
