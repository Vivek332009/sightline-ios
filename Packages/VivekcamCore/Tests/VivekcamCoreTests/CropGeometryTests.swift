import CoreGraphics
import Testing
@testable import VivekcamCore

struct CropGeometryTests {
    @Test func testDragPreservesAspectAndClampsToUnitSquare() {
        let container = CGSize(width: 300, height: 400)

        // Tiny 3px drag near bottom-right corner
        let tiny = CropGeometry.rectFromDrag(
            start: CGPoint(x: 296, y: 396),
            current: CGPoint(x: 299, y: 399),
            containerSize: container,
            aspect: .threeFour
        )
        #expect(tiny.width >= CropGeometry.minNormalizedWidth - 0.001)
        #expect(tiny.minX >= 0 && tiny.maxX <= 1.0001)
        #expect(tiny.minY >= 0 && tiny.maxY <= 1.0001)
        #expect(abs((tiny.width * 0.75 / tiny.height) - AspectPreset.threeFour.ratio) < 0.01)

        // 1:1 aspect drag
        let square = CropGeometry.rectFromDrag(
            start: CGPoint(x: 30, y: 60),
            current: CGPoint(x: 180, y: 200),
            containerSize: container,
            aspect: .oneOne
        )
        let visualAspect = (square.width * container.width) / (square.height * container.height)
        #expect(abs(visualAspect - 1.0) < 0.01)
        #expect(square.minX >= 0 && square.maxX <= 1.0001)
        #expect(square.minY >= 0 && square.maxY <= 1.0001)
    }

    @Test func testCornerResizeAnchorsOppositeCorner() {
        let container = CGSize(width: 300, height: 400)
        let initial = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let resized = CropGeometry.resizeRect(
            initial,
            handle: .topLeft,
            delta: CGSize(width: -30, height: -40),
            containerSize: container,
            aspect: .threeFour
        )
        // Bottom-right corner of initial is (0.6, 0.6)
        #expect(abs(resized.maxX - 0.6) < 0.01)
        #expect(abs(resized.maxY - 0.6) < 0.01)
        #expect(resized.width > initial.width)
    }

    @Test func testPixelCropRectMapsOffCenterRectToPortraitAndLandscapeImage() {
        let offCenterLeft = CGRect(x: 0.10, y: 0.40, width: 0.30, height: 0.30)

        // Portrait 3:4 image (3024 x 4032)
        let portraitCrop = CropGeometry.pixelCropRect(
            normalizedRect: offCenterLeft,
            imageSize: CGSize(width: 3024, height: 4032),
            viewfinderAspect: 3.0 / 4.0
        )
        #expect(abs(portraitCrop.minX - 302.4) < 1.0)
        #expect(abs(portraitCrop.width - 907.2) < 1.0)
        #expect(portraitCrop.minY >= 0 && portraitCrop.maxY <= 4032.1)

        // Landscape 4:3 image (4032 x 3024) inside 3:4 aspect-fill viewport
        let landscapeCrop = CropGeometry.pixelCropRect(
            normalizedRect: offCenterLeft,
            imageSize: CGSize(width: 4032, height: 3024),
            viewfinderAspect: 3.0 / 4.0
        )
        // Visible width of 4:3 image inside 3:4 container is 3024 * (3/4) = 2268, centered at (4032 - 2268)/2 = 882
        #expect(landscapeCrop.minX > 882)
        #expect(abs(landscapeCrop.width - (0.30 * 2268)) < 2.0)
    }

    @Test func testCenterCropRectCentersOneOneAndNineSixteenInThreeFour() {
        let oneOne = CropGeometry.centerCropRect(for: .oneOne, containerAspect: 3.0 / 4.0)
        #expect(abs(oneOne.width - 1.0) < 0.001)
        #expect(abs(oneOne.height - 0.75) < 0.001)
        #expect(abs(oneOne.minX - 0.0) < 0.001)
        #expect(abs(oneOne.minY - 0.125) < 0.001)

        let nineSixteen = CropGeometry.centerCropRect(for: .nineSixteen, containerAspect: 3.0 / 4.0)
        #expect(abs(nineSixteen.height - 1.0) < 0.001)
        #expect(abs(nineSixteen.width - 0.75) < 0.001)
        #expect(abs(nineSixteen.minX - 0.125) < 0.001)
        #expect(abs(nineSixteen.minY - 0.0) < 0.001)
    }

    @Test func testBottomRightResizePreservesMinWidthAndClampsNearEdge() {
        let container = CGSize(width: 300, height: 400)
        let normal = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let grown = CropGeometry.resizeRect(
            normal,
            handle: .bottomRight,
            delta: CGSize(width: 60, height: 80),
            containerSize: container,
            aspect: .threeFour
        )
        #expect(abs(grown.minX - 0.2) < 0.001)
        #expect(abs(grown.minY - 0.2) < 0.001)
        #expect(grown.width > normal.width)

        // Anchor pushed very close to bottom-right edge must not shrink below minNormalizedWidth
        let nearEdge = CGRect(x: 0.92, y: 0.92, width: 0.14, height: 0.14)
        let clamped = CropGeometry.resizeRect(
            nearEdge,
            handle: .bottomRight,
            delta: CGSize(width: -100, height: -100),
            containerSize: container,
            aspect: .threeFour
        )
        #expect(clamped.width >= CropGeometry.minNormalizedWidth - 0.0001)
        #expect(clamped.minX >= 0 && clamped.maxX <= 1.0001)
        #expect(clamped.minY >= 0 && clamped.maxY <= 1.0001)
    }

    @Test func testPixelCropRectStaysPositiveWhenNormalizedOriginAtOrPastOne() {
        let crop = CropGeometry.pixelCropRect(
            normalizedRect: CGRect(x: 1.0, y: 1.2, width: 0.3, height: 0.3),
            imageSize: CGSize(width: 300, height: 400),
            viewfinderAspect: 3.0 / 4.0
        )
        #expect(crop.width >= 2.9 && crop.height >= 3.9)
        #expect(crop.maxX <= 300.01 && crop.maxY <= 400.01)
    }
}
