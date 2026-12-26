@preconcurrency import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import UIKit
import VivekcamCore

public enum RevealExportError: Error, LocalizedError, Sendable {
    case writerFailed

    public var errorDescription: String? {
        switch self {
        case .writerFailed: return "Failed to encode 3s Reveal MP4."
        }
    }
}

/// Renders a 3-second vertical 3:4 Reel MP4 showing the wide scene zooming into the locked yellow frame.
public enum RevealExporter {
    public static func exportRevealVideo(
        wideCGImage: CGImage,
        lockedRect: CGRect,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool,
        adjustments: FilmAdjustments = .neutral
    ) async throws -> URL {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vivekcam-reveal-\(UUID().uuidString).mp4")

        let width = 1080
        let height = 1440
        let fps: Int32 = 30
        let totalFrames = 90

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 8_000_000
            ]
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: pixelAttrs
        )

        guard writer.canAdd(writerInput) else {
            throw RevealExportError.writerFailed
        }
        writer.add(writerInput)

        guard writer.startWriting() else {
            throw writer.error ?? RevealExportError.writerFailed
        }
        writer.startSession(atSourceTime: .zero)

        let pipeline = FilmLookPipeline.shared
        let ciContext = FilmLookPipeline.sharedContext
        let alignedThreeFour = FilmLookPipeline.aspectFilledCGImage(wideCGImage, aspect: 3.0 / 4.0) ?? wideCGImage
        let workingCG = FilmLookPipeline.downscaledCGImage(alignedThreeFour, maxDimension: 2400) ?? alignedThreeFour
        let baseCI = CIImage(cgImage: workingCG)

        do {
            for frameIndex in 0..<totalFrames {
                try Task.checkCancellation()
                while !writerInput.isReadyForMoreMediaData {
                    try Task.checkCancellation()
                    guard writer.status == .writing else {
                        throw writer.error ?? RevealExportError.writerFailed
                    }
                    try await Task.sleep(for: .milliseconds(5))
                }

                let progress = Double(frameIndex) / Double(totalFrames - 1)
                let crop = RevealAnimatorMath.cropRect(at: progress, targetRect: lockedRect)
                let isWide = crop.width > 0.998 && crop.height > 0.998
                let activeCrop = isWide ? CGRect(x: 0, y: 0, width: 1, height: 1) : crop

                let appended: Bool = try autoreleasepool {
                    let graded = pipeline.apply(
                        to: baseCI,
                        preset: preset,
                        grainEnabled: grain,
                        halationEnabled: halation,
                        adjustments: adjustments,
                        normalizedCrop: isWide ? nil : crop,
                        viewfinderAspect: 3.0 / 4.0
                    )

                    guard let pool = adaptor.pixelBufferPool else {
                        throw RevealExportError.writerFailed
                    }
                    var maybeBuffer: CVPixelBuffer?
                    let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &maybeBuffer)
                    guard status == kCVReturnSuccess, let pixelBuffer = maybeBuffer else {
                        throw RevealExportError.writerFailed
                    }

                    renderFrame(
                        graded,
                        into: pixelBuffer,
                        width: width,
                        height: height,
                        isWide: isWide,
                        activeCrop: activeCrop,
                        targetRect: lockedRect,
                        boxAlpha: RevealAnimatorMath.boxAlpha(at: progress),
                        ciContext: ciContext
                    )

                    let pts = CMTime(value: CMTimeValue(frameIndex), timescale: fps)
                    return adaptor.append(pixelBuffer, withPresentationTime: pts)
                }

                if !appended {
                    throw writer.error ?? RevealExportError.writerFailed
                }
            }

            writerInput.markAsFinished()
            await writer.finishWriting()

            guard writer.status == .completed else {
                throw writer.error ?? RevealExportError.writerFailed
            }
            return outputURL
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    private static func renderFrame(
        _ graded: CIImage,
        into pixelBuffer: CVPixelBuffer,
        width: Int,
        height: Int,
        isWide: Bool,
        activeCrop: CGRect,
        targetRect: CGRect,
        boxAlpha: Double,
        ciContext: CIContext
    ) {
        let canvasSize = CGSize(width: width, height: height)
        let scaleX = canvasSize.width / max(graded.extent.width, 1)
        let scaleY = canvasSize.height / max(graded.extent.height, 1)
        let scale = isWide ? max(scaleX, scaleY) : min(scaleX, scaleY)

        let originZero = graded.transformed(
            by: CGAffineTransform(translationX: -graded.extent.minX, y: -graded.extent.minY)
        )
        let scaled = originZero.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (canvasSize.width - scaled.extent.width) * 0.5
        let dy = (canvasSize.height - scaled.extent.height) * 0.5
        let positioned = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
        let blackBG = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: canvasSize))
        let composited = positioned.composited(over: blackBG).cropped(to: CGRect(origin: .zero, size: canvasSize))

        let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        ciContext.render(composited, to: pixelBuffer, bounds: composited.extent, colorSpace: p3)

        guard boxAlpha > 0.01 else { return }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let cgCtx = CGContext(
            data: baseAddr,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return }

        // Flip to top-left coordinates and project targetRect into current zoomed image frame
        cgCtx.translateBy(x: 0, y: CGFloat(height))
        cgCtx.scaleBy(x: 1, y: -1)

        let projected = RevealAnimatorMath.projectedBoxRect(targetRect: targetRect, inCrop: activeCrop)
        let renderedTopLeftY = canvasSize.height - dy - scaled.extent.height
        let boxRect = CGRect(
            x: dx + projected.minX * scaled.extent.width,
            y: renderedTopLeftY + projected.minY * scaled.extent.height,
            width: projected.width * scaled.extent.width,
            height: projected.height * scaled.extent.height
        )
        cgCtx.setStrokeColor(CGColor(red: 1.0, green: 212.0 / 255.0, blue: 59.0 / 255.0, alpha: boxAlpha))
        cgCtx.setLineWidth(7)
        cgCtx.stroke(boxRect)
    }
}
