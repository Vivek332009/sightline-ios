import CoreGraphics
import CoreVideo
import Testing
@testable import VivekcamCore

struct SceneScannerTests {
    @Test func testScanCacheCyclesAndInvalidatesAboveSixDegrees() {
        #expect(ScanCache.shouldInvalidate(angularDeltaDegrees: 5.9) == false)
        #expect(ScanCache.shouldInvalidate(angularDeltaDegrees: 6.1) == true)

        var cache = ScanCache()
        let r1 = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.3)
        let r2 = CGRect(x: 0.4, y: 0.2, width: 0.3, height: 0.3)
        let r3 = CGRect(x: 0.2, y: 0.5, width: 0.4, height: 0.4)
        cache.store([
            CompositionCandidate(rect: r1, score: 0.9),
            CompositionCandidate(rect: r2, score: 0.8),
            CompositionCandidate(rect: r3, score: 0.7)
        ])

        #expect(cache.nextCandidate() == r1)
        #expect(cache.nextCandidate() == r2)
        #expect(cache.nextCandidate() == r3)
        #expect(cache.nextCandidate() == r1)

        cache.invalidate()
        #expect(cache.nextCandidate() == nil)
    }

    @Test func testVisionScannerRunsOnSyntheticSubjectImage() async throws {
        let width = 300
        let height = 400
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            Issue.record("Failed to allocate CGContext")
            return
        }

        // Green background + bright blue subject box on lower-left
        ctx.setFillColor(CGColor(red: 0.18, green: 0.42, blue: 0.22, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(red: 0.15, green: 0.45, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: 45, y: 180, width: 55, height: 55))

        guard let cgImage = ctx.makeImage() else {
            Issue.record("Failed to build CGImage")
            return
        }

        let scanner = SceneScanner()
        let results = try await scanner.scan(cgImage: cgImage, aspect: .threeFour)
        #expect(!results.isEmpty)
        for c in results {
            #expect(c.rect.minX >= 0 && c.rect.maxX <= 1.0001)
            #expect(c.rect.minY >= 0 && c.rect.maxY <= 1.0001)
        }
    }

    @Test func testExtractHeatmapPeaksRejectsUnsupportedPixelFormat() {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            16,
            16,
            kCVPixelFormatType_32BGRA,
            nil,
            &pixelBuffer
        )
        #expect(status == kCVReturnSuccess)
        guard let pb = pixelBuffer else { return }
        #expect(SceneScanner.extractHeatmapPeaks(from: pb).isEmpty)
    }

    @Test func testExtractHeatmapPeaksAppliesNonMaximumSuppressionAndIgnoresNonFinite() {
        let size = 20
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            size,
            size,
            kCVPixelFormatType_OneComponent32Float,
            nil,
            &pixelBuffer
        )
        #expect(status == kCVReturnSuccess)
        guard let pb = pixelBuffer else { return }

        CVPixelBufferLockBaseAddress(pb, [])
        if let base = CVPixelBufferGetBaseAddress(pb) {
            let stride = CVPixelBufferGetBytesPerRow(pb) / MemoryLayout<Float32>.stride
            let ptr = base.assumingMemoryBound(to: Float32.self)
            for y in 0..<size {
                for x in 0..<size {
                    ptr[y * stride + x] = 0.0
                }
            }
            // Primary peak at (5, 5), nearby peak at (8, 5) (distance 3 < 5 -> suppressed),
            // distant peak at (15, 15) (kept), and non-finite peak at (5, 15) (ignored).
            ptr[5 * stride + 5] = 0.95
            ptr[5 * stride + 8] = 0.80
            ptr[15 * stride + 15] = 0.70
            ptr[15 * stride + 5] = .nan
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        let peaks = SceneScanner.extractHeatmapPeaks(from: pb)
        #expect(peaks.count == 2)
        // First peak near (5/20, 5/20) = (0.25, 0.25); second near (15/20, 15/20) = (0.75, 0.75)
        #expect(abs(peaks[0].midX - 0.25) < 0.06 && abs(peaks[0].midY - 0.25) < 0.06)
        #expect(abs(peaks[1].midX - 0.75) < 0.06 && abs(peaks[1].midY - 0.75) < 0.06)
    }

    @Test func testEndToEndScanAndDarkroomCropOnMultiToneScene() async throws {
        let width = 600
        let height = 800
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            Issue.record("Failed to allocate CGContext")
            return
        }

        // Rich sky + horizon + foreground meadow + off-center subject silhouette
        ctx.setFillColor(CGColor(red: 0.25, green: 0.52, blue: 0.88, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 420, width: width, height: 380))
        ctx.setFillColor(CGColor(red: 0.16, green: 0.36, blue: 0.20, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: 420))
        ctx.setFillColor(CGColor(red: 0.94, green: 0.72, blue: 0.34, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 340, y: 240, width: 120, height: 180))

        guard let sceneImage = ctx.makeImage() else {
            Issue.record("Failed to build scene CGImage")
            return
        }

        let scanner = SceneScanner()
        let candidates = try await scanner.scan(cgImage: sceneImage, aspect: .threeFour)
        #expect(!candidates.isEmpty)

        // Crop using top candidate and render with Portra 400 LUT
        let topRect = candidates[0].rect
        let cropped = FilmLookPipeline.cropCGImage(sceneImage, normalizedCrop: topRect, viewfinderAspect: 3.0 / 4.0)
        #expect(cropped != nil)
        #expect((cropped?.width ?? 0) > 10 && (cropped?.height ?? 0) > 10)
    }
}
