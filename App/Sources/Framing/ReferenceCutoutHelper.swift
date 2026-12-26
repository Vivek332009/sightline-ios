import CoreGraphics
import CoreImage
import ImageIO
import UIKit
import Vision

/// Isolates the foreground subject from a reference photo using Vision so users can toggle
/// between a full-photo ghost overlay and a clean subject-only cutout.
public struct ReferenceCutoutHelper {
    private static let maxInputDimension: CGFloat = 1280
    private nonisolated(unsafe) static let sharedContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func extractSubjectCutout(from image: UIImage) async -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let uiOrientation = image.imageOrientation
        let cgOrientation = CGImagePropertyOrientation(uiOrientation)
        return await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil }
            let workingCG = downscaledIfNeeded(cgImage, maxDimension: maxInputDimension)
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: workingCG, orientation: cgOrientation, options: [:])
            do {
                try handler.perform([request])
                guard !Task.isCancelled,
                      let observation = request.results?.first,
                      !observation.allInstances.isEmpty else {
                    return nil
                }
                let maskedBuffer = try observation.generateMaskedImage(
                    ofInstances: observation.allInstances,
                    from: handler,
                    croppedToInstancesExtent: false
                )
                guard !Task.isCancelled else { return nil }
                let ci = CIImage(cvPixelBuffer: maskedBuffer)
                guard let outCG = sharedContext.createCGImage(ci, from: ci.extent) else {
                    return nil
                }
                return UIImage(cgImage: outCG, scale: 1.0, orientation: uiOrientation)
            } catch {
                return nil
            }
        }.value
    }

    private static func downscaledIfNeeded(_ cgImage: CGImage, maxDimension: CGFloat) -> CGImage {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let longest = max(width, height)
        guard longest > maxDimension else { return cgImage }

        let scale = maxDimension / longest
        let targetW = max(1, Int((width * scale).rounded()))
        let targetH = max(1, Int((height * scale).rounded()))
        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return cgImage
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? cgImage
    }
}

private extension CGImagePropertyOrientation {
    init(_ uiOrientation: UIImage.Orientation) {
        switch uiOrientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
