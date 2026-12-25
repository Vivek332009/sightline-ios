import CoreGraphics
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
}
