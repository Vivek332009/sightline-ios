import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

/// Fine-grained darkroom tonal & lens adjustments applied alongside film presets.
public struct FilmAdjustments: Equatable, Sendable {
    public var exposureEV: Double
    public var contrast: Double
    public var warmth: Double
    public var highlights: Double
    public var shadows: Double
    public var vignette: Double

    public static let neutral = FilmAdjustments()

    public init(
        exposureEV: Double = 0.0,
        contrast: Double = 1.0,
        warmth: Double = 0.0,
        highlights: Double = 1.0,
        shadows: Double = 0.0,
        vignette: Double = 0.0
    ) {
        self.exposureEV = exposureEV
        self.contrast = contrast
        self.warmth = warmth
        self.highlights = highlights
        self.shadows = shadows
        self.vignette = vignette
    }

    public var isNeutral: Bool {
        abs(exposureEV) < 0.01 &&
        abs(contrast - 1.0) < 0.01 &&
        abs(warmth) < 0.01 &&
        abs(highlights - 1.0) < 0.01 &&
        abs(shadows) < 0.01 &&
        abs(vignette) < 0.01
    }
}

/// Applies framing crop, `.cube` film LUTs, tonal adjustments, film grain, and highlight halation.
public struct FilmLookPipeline: Sendable {
    private let luts: [FilmPreset: CubeLUTData]
    public nonisolated(unsafe) static let sharedContext: CIContext = {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) ?? p3
        return CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: linearP3,
            .outputColorSpace: p3
        ])
    }()
    public static let shared = FilmLookPipeline.bundled()

    public init(luts: [FilmPreset: CubeLUTData] = [:]) {
        self.luts = luts
    }

    /// Presets whose `.cube` 3D LUT files were successfully loaded from bundle resources.
    public var loadedLUTPresets: Set<FilmPreset> {
        Set(luts.keys)
    }

    /// Loads bundled `.cube` LUTs from `VivekcamCore` resources.
    public static func bundled() -> FilmLookPipeline {
        var loaded: [FilmPreset: CubeLUTData] = [:]
        for preset in FilmPreset.allCases {
            guard let name = preset.cubeResourceName,
                  let url = Bundle.module.url(forResource: name, withExtension: "cube", subdirectory: "LUTs")
                    ?? Bundle.module.url(forResource: name, withExtension: "cube"),
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  let lut = try? CubeLUTParser.parse(text) else {
                continue
            }
            loaded[preset] = lut
        }
        return FilmLookPipeline(luts: loaded)
    }

    /// Applies optional normalized crop, color LUT, tonal adjustments, halation bloom, and film grain while keeping extent finite.
    public func apply(
        to image: CIImage,
        preset: FilmPreset,
        grainEnabled: Bool,
        halationEnabled: Bool,
        adjustments: FilmAdjustments = .neutral,
        normalizedCrop: CGRect?,
        viewfinderAspect: CGFloat
    ) -> CIImage {
        var current = image

        if let norm = normalizedCrop {
            let extent = current.extent
            let cropInImage = CropGeometry.pixelCropRect(
                normalizedRect: norm,
                imageSize: extent.size,
                viewfinderAspect: viewfinderAspect
            )
            // CoreImage uses bottom-left origin; flip Y from top-left normalized coordinates
            let imageExtent = current.extent.integral
            let rawCICrop = CGRect(
                x: extent.minX + cropInImage.minX,
                y: extent.minY + (extent.height - cropInImage.maxY),
                width: max(cropInImage.width, 1),
                height: max(cropInImage.height, 1)
            ).integral
            let intersected = rawCICrop.intersection(imageExtent)
            let ciCrop = (!intersected.isNull && intersected.width >= 1 && intersected.height >= 1)
                ? intersected
                : imageExtent
            current = current.cropped(to: ciCrop)
        }

        let targetExtent = current.extent

        if preset != .clean {
            if let lut = luts[preset], let filter = CIFilter(name: "CIColorCubeWithColorSpace") {
                filter.setValue(lut.dimension, forKey: "inputCubeDimension")
                filter.setValue(lut.cubeData, forKey: "inputCubeData")
                filter.setValue(CGColorSpace(name: CGColorSpace.sRGB), forKey: "inputColorSpace")
                filter.setValue(current, forKey: kCIInputImageKey)
                if let graded = filter.outputImage {
                    current = graded.cropped(to: targetExtent)
                }
            } else {
                current = applyFallbackGrade(to: current, preset: preset).cropped(to: targetExtent)
            }
        }

        if !adjustments.isNeutral {
            if abs(adjustments.exposureEV) >= 0.01 {
                let exp = CIFilter.exposureAdjust()
                exp.inputImage = current
                exp.ev = Float(adjustments.exposureEV)
                if let out = exp.outputImage { current = out.cropped(to: targetExtent) }
            }
            if abs(adjustments.contrast - 1.0) >= 0.01 {
                let ctrl = CIFilter.colorControls()
                ctrl.inputImage = current
                ctrl.contrast = Float(adjustments.contrast)
                if let out = ctrl.outputImage { current = out.cropped(to: targetExtent) }
            }
            if abs(adjustments.warmth) >= 0.01 {
                let targetTemp = 6500.0 - (adjustments.warmth * 1600.0)
                current = current.applyingFilter("CITemperatureAndTint", parameters: [
                    "inputNeutral": CIVector(x: 6500, y: 0),
                    "inputTargetNeutral": CIVector(x: targetTemp, y: 0)
                ]).cropped(to: targetExtent)
            }
            if abs(adjustments.highlights - 1.0) >= 0.01 || abs(adjustments.shadows) >= 0.01 {
                let hs = CIFilter.highlightShadowAdjust()
                hs.inputImage = current
                hs.highlightAmount = Float(adjustments.highlights)
                hs.shadowAmount = Float(adjustments.shadows)
                if let out = hs.outputImage { current = out.cropped(to: targetExtent) }
            }
            if adjustments.vignette >= 0.01 {
                let vig = CIFilter.vignette()
                vig.inputImage = current
                vig.intensity = Float(min(max(adjustments.vignette, 0), 1.0))
                vig.radius = 1.0
                if let out = vig.outputImage { current = out.cropped(to: targetExtent) }
            }
        }

        if halationEnabled {
            let bloom = CIFilter.bloom()
            bloom.inputImage = current
            bloom.radius = Float(max(4, min(14, targetExtent.width * 0.015)))
            bloom.intensity = 0.28
            if let bloomed = bloom.outputImage {
                current = bloomed.cropped(to: targetExtent)
            }
        }

        if grainEnabled {
            // Force alpha to 1.0 before CIColorMatrix so random low alpha in CIRandomGenerator
            // never explodes RGB during unpremultiplication, then map RGB equally into
            // centered monochrome grain in [0.44, 0.56] (midpoint 0.50) for CISoftLightBlendMode.
            let noise = CIFilter.randomGenerator().outputImage?
                .cropped(to: targetExtent)
                .settingAlphaOne(in: targetExtent)
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0.04, y: 0.04, z: 0.04, w: 0),
                    "inputGVector": CIVector(x: 0.04, y: 0.04, z: 0.04, w: 0),
                    "inputBVector": CIVector(x: 0.04, y: 0.04, z: 0.04, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    "inputBiasVector": CIVector(x: 0.44, y: 0.44, z: 0.44, w: 0)
                ])
            if let noise, let blended = CIFilter(
                name: "CISoftLightBlendMode",
                parameters: [kCIInputImageKey: noise, kCIInputBackgroundImageKey: current]
            )?.outputImage {
                current = blended.cropped(to: targetExtent)
            }
        }

        return current.cropped(to: targetExtent)
    }

    /// Returns a valid RGB color space for `.RGBA8` `CIContext` output, preserving Display P3 / RGB spaces and falling back for monochrome/grayscale inputs.
    public static func rgbOutputColorSpace(for cgImage: CGImage) -> CGColorSpace {
        if let space = cgImage.colorSpace, space.model == .rgb {
            return space
        }
        return CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
    }

    /// Normalizes EXIF-rotated CGImage pixels into an upright CGImage.
    public static func orientedCGImage(
        from image: CGImage,
        orientation: CGImagePropertyOrientation
    ) -> CGImage? {
        if orientation == .up { return image }
        let ci = CIImage(cgImage: image).oriented(orientation)
        let normalized = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
        return sharedContext.createCGImage(normalized, from: normalized.extent)
    }

    /// Directly crops a CGImage without CoreImage color resampling, preserving Display P3 and bit depth.
    public static func cropCGImage(
        _ image: CGImage,
        normalizedCrop: CGRect,
        viewfinderAspect: CGFloat
    ) -> CGImage? {
        guard image.width > 0, image.height > 0 else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let rawCrop = CropGeometry.pixelCropRect(
            normalizedRect: normalizedCrop,
            imageSize: size,
            viewfinderAspect: viewfinderAspect
        )
        let cropRect = clampedPixelCropRect(from: rawCrop, imageSize: size)
        return image.cropping(to: cropRect)
    }

    /// Center-crops `image` to match `aspect` (e.g., `3:4` viewfinder) so scan and framing coordinates match 1:1.
    public static func aspectFilledCGImage(_ image: CGImage, aspect: CGFloat) -> CGImage? {
        guard image.width > 0, image.height > 0 else { return image }
        let size = CGSize(width: image.width, height: image.height)
        let rawCrop = CropGeometry.pixelCropRect(
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            imageSize: size,
            viewfinderAspect: aspect
        )
        let cropRect = clampedPixelCropRect(from: rawCrop, imageSize: size)
        guard cropRect.width > 0, cropRect.height > 0 else { return image }
        return image.cropping(to: cropRect)
    }

    /// Downscales large photos for responsive interactive previews while keeping full-res for export.
    public static func downscaledCGImage(_ image: CGImage, maxDimension: CGFloat) -> CGImage? {
        let longest = CGFloat(max(image.width, image.height))
        guard longest > maxDimension, maxDimension > 0 else { return image }
        let scale = maxDimension / longest
        let ci = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let targetExtent = ci.extent.integral
        guard targetExtent.width > 0, targetExtent.height > 0 else { return image }
        return sharedContext.createCGImage(ci, from: targetExtent)
    }

    private static func clampedPixelCropRect(from rawCrop: CGRect, imageSize size: CGSize) -> CGRect {
        let x = min(max(rawCrop.minX.rounded(), 0), size.width - 1)
        let y = min(max(rawCrop.minY.rounded(), 0), size.height - 1)
        let width = min(max(rawCrop.width.rounded(), 1), size.width - x)
        let height = min(max(rawCrop.height.rounded(), 1), size.height - y)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func applyFallbackGrade(to image: CIImage, preset: FilmPreset) -> CIImage {
        switch preset {
        case .clean:
            return image
        case .warmGold, .portra400, .kodachrome64:
            return image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 5200, y: 12)
            ])
        case .cineCool, .cinestill800T, .tokyoNight:
            return image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 7800, y: -10)
            ])
        case .velvia50:
            return image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.25,
                kCIInputContrastKey: 1.15
            ])
        case .softPastel, .matteFade:
            return image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 0.85,
                kCIInputContrastKey: 0.92,
                kCIInputBrightnessKey: 0.04
            ])
        case .bwClassic, .noirHP5:
            return image.applyingFilter("CIPhotoEffectNoir")
        }
    }
}
