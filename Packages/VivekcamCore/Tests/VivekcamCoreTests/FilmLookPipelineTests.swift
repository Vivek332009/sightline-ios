import CoreGraphics
import CoreImage
import ImageIO
import Testing
@testable import VivekcamCore

struct FilmLookPipelineTests {
    @Test func testCubeLUTParserParsesValid3DTable() throws {
        let sampleCube = """
        TITLE "Identity2"
        LUT_3D_SIZE 2
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """
        let parsed = try CubeLUTParser.parse(sampleCube)
        #expect(parsed.dimension == 2)
        // 2*2*2 entries * 4 floats * 4 bytes = 128 bytes
        #expect(parsed.cubeData.count == 128)
    }

    @Test func testPipelinePreservesFiniteExtentWithGrainAndHalationEnabled() {
        let base = CIImage(color: CIColor(red: 0.4, green: 0.6, blue: 0.8, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 300, height: 400))
        let pipeline = FilmLookPipeline()
        let crop = CGRect(x: 0.10, y: 0.20, width: 0.50, height: 0.50)

        let output = pipeline.apply(
            to: base,
            preset: .warmGold,
            grainEnabled: true,
            halationEnabled: true,
            normalizedCrop: crop,
            viewfinderAspect: 3.0 / 4.0
        )

        #expect(!output.extent.isInfinite)
        #expect(abs(output.extent.width - 150) < 1.0)
        #expect(abs(output.extent.height - 200) < 1.0)
    }

    @Test func testWarmGoldChangesColorValuesComparedToClean() {
        let base = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 30, height: 40))
        let pipeline = FilmLookPipeline.bundled()
        let ctx = CIContext()

        let cleanOut = pipeline.apply(
            to: base,
            preset: .clean,
            grainEnabled: false,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 3.0 / 4.0
        )
        let warmOut = pipeline.apply(
            to: base,
            preset: .warmGold,
            grainEnabled: false,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 3.0 / 4.0
        )

        var cleanPixel = [UInt8](repeating: 0, count: 4)
        var warmPixel = [UInt8](repeating: 0, count: 4)
        let sampleRect = CGRect(x: 10, y: 10, width: 1, height: 1)
        let cs = CGColorSpaceCreateDeviceRGB()

        ctx.render(cleanOut, toBitmap: &cleanPixel, rowBytes: 4, bounds: sampleRect, format: .RGBA8, colorSpace: cs)
        ctx.render(warmOut, toBitmap: &warmPixel, rowBytes: 4, bounds: sampleRect, format: .RGBA8, colorSpace: cs)

        #expect(warmPixel[0] != cleanPixel[0] || warmPixel[2] != cleanPixel[2])
        #expect(warmPixel[0] > warmPixel[2]) // Warm Gold boosts red relative to blue
    }

    @Test func testOrientedCGImageNormalizesRightRotatedInputToUpright() {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 400,
            height: 300,
            bitsPerComponent: 8,
            bytesPerRow: 400 * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let raw = ctx.makeImage() else {
            Issue.record("Failed to allocate raw image")
            return
        }

        let upright = FilmLookPipeline.orientedCGImage(from: raw, orientation: .right)
        #expect(upright?.width == 300)
        #expect(upright?.height == 400)
    }

    @Test func testAspectFilledCGImageCropsLandscapeToThreeFour() {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 400,
            height: 300,
            bitsPerComponent: 8,
            bytesPerRow: 400 * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let raw = ctx.makeImage() else {
            Issue.record("Failed to allocate landscape image")
            return
        }

        let cropped = FilmLookPipeline.aspectFilledCGImage(raw, aspect: 3.0 / 4.0)
        #expect(cropped?.width == 225)
        #expect(cropped?.height == 300)
    }

    @Test func testDirectCGImageCropPreservesDisplayP3ColorSpace() {
        guard let p3 = CGColorSpace(name: CGColorSpace.displayP3),
              let ctx = CGContext(
                data: nil,
                width: 300,
                height: 400,
                bitsPerComponent: 8,
                bytesPerRow: 300 * 4,
                space: p3,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let p3Image = ctx.makeImage() else {
            Issue.record("Failed to allocate Display P3 image")
            return
        }

        let cropped = FilmLookPipeline.cropCGImage(
            p3Image,
            normalizedCrop: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.5),
            viewfinderAspect: 3.0 / 4.0
        )
        #expect(cropped?.width == 150)
        #expect(cropped?.height == 200)
        #expect(cropped?.colorSpace?.name == CGColorSpace.displayP3)
    }

    @Test func testGrayscaleInputRendersCleanlyWithRGBOutputColorSpace() {
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: 120,
            height: 160,
            bitsPerComponent: 8,
            bytesPerRow: 120,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let grayImage = ctx.makeImage() else {
            Issue.record("Failed to allocate grayscale image")
            return
        }

        let targetSpace = FilmLookPipeline.rgbOutputColorSpace(for: grayImage)
        #expect(targetSpace.model == .rgb)

        let pipeline = FilmLookPipeline.bundled()
        let out = pipeline.apply(
            to: CIImage(cgImage: grayImage),
            preset: .warmGold,
            grainEnabled: false,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 3.0 / 4.0
        )
        let ciCtx = CIContext()
        let rendered = ciCtx.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: targetSpace)
        #expect(rendered != nil)
    }

    @Test func testSharedPipelineAndContextExposeDisplayP3() {
        #expect(FilmLookPipeline.sharedContext.workingColorSpace?.name == CGColorSpace.extendedLinearDisplayP3)
        let base = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 20, height: 20))
        let out = FilmLookPipeline.shared.apply(
            to: base,
            preset: .cineCool,
            grainEnabled: false,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 3.0 / 4.0
        )
        #expect(out.extent == base.extent)
    }

    @Test func testVignetteUsesNormalizedRadiusWithoutCrushingCorners() {
        let size = 200
        let base = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: size, height: size))
        let out = FilmLookPipeline.shared.apply(
            to: base,
            preset: .clean,
            grainEnabled: false,
            halationEnabled: false,
            adjustments: FilmAdjustments(vignette: 0.8),
            normalizedCrop: nil,
            viewfinderAspect: 1.0
        )

        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        FilmLookPipeline.sharedContext.render(
            out,
            toBitmap: &pixels,
            rowBytes: size * 4,
            bounds: CGRect(x: 0, y: 0, width: size, height: size),
            format: .RGBA8,
            colorSpace: cs
        )

        let centerIdx = ((size / 2) * size + (size / 2)) * 4
        let cornerIdx = (2 * size + 2) * 4
        let centerLuma = Int(pixels[centerIdx])
        let cornerLuma = Int(pixels[cornerIdx])

        #expect(cornerLuma < centerLuma)
        #expect(cornerLuma > 35) // Moderately darkened, not crushed to black
        #expect(centerLuma > 100)
    }

    @Test func testVignetteClampsIntensityAboveOne() {
        let size = 120
        let base = CIImage(color: CIColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: size, height: size))
        let clampedOut = FilmLookPipeline.shared.apply(
            to: base,
            preset: .clean,
            grainEnabled: false,
            halationEnabled: false,
            adjustments: FilmAdjustments(vignette: 1.0),
            normalizedCrop: nil,
            viewfinderAspect: 1.0
        )
        let overOut = FilmLookPipeline.shared.apply(
            to: base,
            preset: .clean,
            grainEnabled: false,
            halationEnabled: false,
            adjustments: FilmAdjustments(vignette: 5.0),
            normalizedCrop: nil,
            viewfinderAspect: 1.0
        )
        var p1 = [UInt8](repeating: 0, count: 4)
        var p2 = [UInt8](repeating: 0, count: 4)
        let corner = CGRect(x: 2, y: 2, width: 1, height: 1)
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        FilmLookPipeline.sharedContext.render(clampedOut, toBitmap: &p1, rowBytes: 4, bounds: corner, format: .RGBA8, colorSpace: cs)
        FilmLookPipeline.sharedContext.render(overOut, toBitmap: &p2, rowBytes: 4, bounds: corner, format: .RGBA8, colorSpace: cs)
        #expect(p1 == p2)
    }

    @Test func testGrainIsCenteredMonochromeWithoutDarkening() {
        let size = 128
        let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let base = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1, colorSpace: cs)!)
            .cropped(to: CGRect(x: 0, y: 0, width: size, height: size))
        let cleanOut = FilmLookPipeline.shared.apply(
            to: base,
            preset: .clean,
            grainEnabled: false,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 1.0
        )
        let grainOut = FilmLookPipeline.shared.apply(
            to: base,
            preset: .clean,
            grainEnabled: true,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 1.0
        )

        var cleanPixels = [UInt8](repeating: 0, count: size * size * 4)
        var grainPixels = [UInt8](repeating: 0, count: size * size * 4)
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        FilmLookPipeline.sharedContext.render(cleanOut, toBitmap: &cleanPixels, rowBytes: size * 4, bounds: bounds, format: .RGBA8, colorSpace: cs)
        FilmLookPipeline.sharedContext.render(grainOut, toBitmap: &grainPixels, rowBytes: size * 4, bounds: bounds, format: .RGBA8, colorSpace: cs)

        let count = Double(size * size)
        var sumClean = 0.0
        var sumR = 0.0
        var sumG = 0.0
        var sumB = 0.0
        var sumSqDiff = 0.0
        var maxChannelDelta = 0

        for i in stride(from: 0, to: grainPixels.count, by: 4) {
            let r = Int(grainPixels[i])
            let g = Int(grainPixels[i + 1])
            let b = Int(grainPixels[i + 2])
            sumClean += Double(cleanPixels[i]) / 255.0
            sumR += Double(r) / 255.0
            sumG += Double(g) / 255.0
            sumB += Double(b) / 255.0
            maxChannelDelta = max(maxChannelDelta, abs(r - g), abs(g - b), abs(r - b))
        }

        let meanClean = sumClean / count
        let meanR = sumR / count
        let meanG = sumG / count
        let meanB = sumB / count

        for i in stride(from: 0, to: grainPixels.count, by: 4) {
            let d = (Double(grainPixels[i]) / 255.0) - meanR
            sumSqDiff += d * d
        }
        let std = (sumSqDiff / count).squareRoot()

        #expect(abs(meanR - meanClean) < 0.01, "meanClean=\(meanClean) meanR=\(meanR) std=\(std)")
        #expect(abs(meanG - meanClean) < 0.01, "meanClean=\(meanClean) meanG=\(meanG) std=\(std)")
        #expect(abs(meanB - meanClean) < 0.01, "meanClean=\(meanClean) meanB=\(meanB) std=\(std)")
        #expect(maxChannelDelta <= 1) // Strictly monochrome luminance grain
        #expect(std > 0.005) // Actual grain texture present
    }

    @Test func testCropCGImageClampsNearRightBottomEdge() {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 300,
            height: 400,
            bitsPerComponent: 8,
            bytesPerRow: 300 * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let img = ctx.makeImage() else {
            Issue.record("Failed to allocate test image")
            return
        }

        let cropped = FilmLookPipeline.cropCGImage(
            img,
            normalizedCrop: CGRect(x: 0.99, y: 0.99, width: 0.5, height: 0.5),
            viewfinderAspect: 3.0 / 4.0
        )
        #expect(cropped != nil)
        #expect((cropped?.width ?? 0) >= 1 && (cropped?.width ?? 0) <= 300)
        #expect((cropped?.height ?? 0) >= 1 && (cropped?.height ?? 0) <= 400)
    }

    @Test func testCubeLUTParserValidatesBoundsDuplicatesNonFiniteAndDomain() throws {
        let makeCube: (Int) -> String = { n in
            var lines = ["LUT_3D_SIZE \(n)"]
            for _ in 0..<(n * n * n) {
                lines.append("0.5 0.5 0.5")
            }
            return lines.joined(separator: "\n")
        }

        // Size below 2
        #expect(throws: CubeLUTError.invalidSize(1)) {
            _ = try CubeLUTParser.parse(makeCube(1))
        }
        // Size above 65
        #expect(throws: CubeLUTError.invalidSize(66)) {
            _ = try CubeLUTParser.parse("LUT_3D_SIZE 66\n0 0 0")
        }
        // Duplicate header
        #expect(throws: CubeLUTError.duplicateSize) {
            _ = try CubeLUTParser.parse("LUT_3D_SIZE 2\nLUT_3D_SIZE 2\n")
        }
        // Non-finite value
        #expect(throws: CubeLUTError.nonFiniteValue("nan 0.0 0.0")) {
            _ = try CubeLUTParser.parse("LUT_3D_SIZE 2\nnan 0.0 0.0\n")
        }
        #expect(throws: CubeLUTError.nonFiniteValue("0.0 inf 0.0")) {
            _ = try CubeLUTParser.parse("LUT_3D_SIZE 2\n0.0 inf 0.0\n")
        }
        // Non-default DOMAIN_MIN / DOMAIN_MAX
        #expect(throws: CubeLUTError.unsupportedDomain("DOMAIN_MIN 0.1 0.0 0.0")) {
            _ = try CubeLUTParser.parse("DOMAIN_MIN 0.1 0.0 0.0\n" + makeCube(2))
        }
        #expect(throws: CubeLUTError.unsupportedDomain("DOMAIN_MAX 1.0 2.0 1.0")) {
            _ = try CubeLUTParser.parse("DOMAIN_MAX 1.0 2.0 1.0\n" + makeCube(2))
        }
        // Default domain headers remain valid
        let withDefaultDomain = "DOMAIN_MIN 0.0 0.0 0.0\nDOMAIN_MAX 1.0 1.0 1.0\n" + makeCube(2)
        let parsed = try CubeLUTParser.parse(withDefaultDomain)
        #expect(parsed.dimension == 2)
    }

    @Test func testAllTwelvePresetsLoadAndRenderDistinctOutput() {
        #expect(FilmPreset.allCases.count == 12)
        let pipeline = FilmLookPipeline.bundled()
        let expectedLUTPresets = Set(FilmPreset.allCases.filter { $0.cubeResourceName != nil })
        #expect(expectedLUTPresets.count == 11)
        #expect(pipeline.loadedLUTPresets == expectedLUTPresets, "All 11 .cube LUT resources must load from Bundle.module without falling back")

        let ctx = CIContext()
        let cs = CGColorSpaceCreateDeviceRGB()
        let baseCI = CIImage(color: CIColor(red: 0.65, green: 0.45, blue: 0.32, alpha: 1.0))
            .cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40))
        let sampleRect = CGRect(x: 15, y: 15, width: 1, height: 1)

        let cleanOut = pipeline.apply(
            to: baseCI,
            preset: .clean,
            grainEnabled: false,
            halationEnabled: false,
            normalizedCrop: nil,
            viewfinderAspect: 3.0 / 4.0
        )
        var cleanPixel = [UInt8](repeating: 0, count: 4)
        ctx.render(cleanOut, toBitmap: &cleanPixel, rowBytes: 4, bounds: sampleRect, format: .RGBA8, colorSpace: cs)

        for preset in FilmPreset.allCases where preset != .clean {
            let out = pipeline.apply(
                to: baseCI,
                preset: preset,
                grainEnabled: false,
                halationEnabled: false,
                normalizedCrop: nil,
                viewfinderAspect: 3.0 / 4.0
            )
            #expect(!out.extent.isInfinite)
            #expect(Int(out.extent.width) == 40 && Int(out.extent.height) == 40)
            var pixel = [UInt8](repeating: 0, count: 4)
            ctx.render(out, toBitmap: &pixel, rowBytes: 4, bounds: sampleRect, format: .RGBA8, colorSpace: cs)
            let diff = abs(Int(pixel[0]) - Int(cleanPixel[0]))
                + abs(Int(pixel[1]) - Int(cleanPixel[1]))
                + abs(Int(pixel[2]) - Int(cleanPixel[2]))
            #expect(diff > 1, "Expected \(preset.rawValue) to visibly transform color vs Clean")
        }
    }
}
