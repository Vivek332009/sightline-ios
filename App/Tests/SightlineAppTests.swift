import XCTest
import UIKit
import VivekcamCore
@testable import Sightline

@MainActor
final class SightlineAppTests: XCTestCase {
    func testCameraManagerInitialStateAndStorageCheck() {
        let manager = CameraManager()
        XCTAssertFalse(manager.isRecordingVideo)
        XCTAssertFalse(manager.isContinuousTorchOn)
        XCTAssertFalse(manager.preferRAWCapture)
        XCTAssertGreaterThanOrEqual(manager.activeDisplayZoom, 0.5)
        XCTAssertTrue(CameraManager.hasSufficientStorage())
    }

    func testMotionTrackerStartsAndResetsCleanly() {
        let tracker = MotionTracker()
        XCTAssertEqual(tracker.horizonState, .hidden)
        tracker.stop()
    }

    func testPendingClipStorageRoundTripInAppContainer() throws {
        let fm = FileManager.default
        let tempURL = fm.temporaryDirectory.appendingPathComponent("sightline-app-test-\(UUID().uuidString).mov")
        try Data("test-clip".utf8).write(to: tempURL)

        let outcome = PendingClipStorage.preserveClip(at: tempURL)
        XCTAssertTrue(outcome.isDurable)
        XCTAssertTrue(fm.fileExists(atPath: outcome.url.path))
        try? fm.removeItem(at: outcome.url)
    }

    func testBundledFilmPipelineRendersAllTwelvePresetsOnUIImage() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format)
        let img = renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 16, y: 16, width: 32, height: 32))
        }
        let ciImage = try XCTUnwrap(CIImage(image: img))
        let pipeline = FilmLookPipeline.bundled()
        XCTAssertEqual(pipeline.loadedLUTPresets.count, 11)

        for preset in FilmPreset.allCases {
            let out = pipeline.apply(
                to: ciImage,
                preset: preset,
                grainEnabled: preset == .noirHP5,
                halationEnabled: preset == .cinestill800T,
                normalizedCrop: nil,
                viewfinderAspect: 3.0 / 4.0
            )
            XCTAssertFalse(out.extent.isInfinite)
            XCTAssertEqual(Int(out.extent.width), 64)
            XCTAssertEqual(Int(out.extent.height), 64)
        }
    }
}
