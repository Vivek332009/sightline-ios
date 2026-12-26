@preconcurrency import AVFoundation
import CoreGraphics
import CoreImage
import ImageIO
import Observation
import os
import UIKit
import Vision
import VivekcamCore

private let cameraLogger = Logger(subsystem: "com.vivekkemekar.vivekcam", category: "Camera")

private final class SendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

public struct CapturedPhotoResult: @unchecked Sendable {
    public let wideImage: UIImage
    public let finalImage: UIImage
    public let ungradedCroppedImage: UIImage?
    public let rawOriginalData: Data?
    public let deferredProxyData: Data?
    public let metadata: PhotoMetadataBox?
    public let lockedRect: CGRect?
    public let preset: FilmPreset
    public let grain: Bool
    public let halation: Bool
    public let savedAssetIdentifier: String?

    public init(
        wideImage: UIImage,
        finalImage: UIImage,
        ungradedCroppedImage: UIImage? = nil,
        rawOriginalData: Data? = nil,
        deferredProxyData: Data? = nil,
        metadata: PhotoMetadataBox? = nil,
        lockedRect: CGRect?,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool,
        savedAssetIdentifier: String? = nil
    ) {
        self.wideImage = wideImage
        self.finalImage = finalImage
        self.ungradedCroppedImage = ungradedCroppedImage
        self.rawOriginalData = rawOriginalData
        self.deferredProxyData = deferredProxyData
        self.metadata = metadata
        self.lockedRect = lockedRect
        self.preset = preset
        self.grain = grain
        self.halation = halation
        self.savedAssetIdentifier = savedAssetIdentifier
    }

    public func withSavedAssetIdentifier(_ id: String?) -> CapturedPhotoResult {
        CapturedPhotoResult(
            wideImage: wideImage,
            finalImage: finalImage,
            ungradedCroppedImage: ungradedCroppedImage,
            rawOriginalData: rawOriginalData,
            deferredProxyData: deferredProxyData,
            metadata: metadata,
            lockedRect: lockedRect,
            preset: preset,
            grain: grain,
            halation: halation,
            savedAssetIdentifier: id
        )
    }
}

public enum CameraCaptureError: Error, LocalizedError, Sendable {
    case unauthorized
    case deviceUnavailable
    case missingPhotoData
    case renderFailed

    public var errorDescription: String? {
        switch self {
        case .unauthorized: return "Camera access is required to shoot with Sightline."
        case .deviceUnavailable: return "No compatible back camera was found."
        case .missingPhotoData: return "Failed to capture photo data."
        case .renderFailed: return "Failed to process captured image."
        }
    }
}

private final class LatestFrameStore: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: CVPixelBuffer?
    private var sequence: UInt64 = 0

    func update(_ pixelBuffer: CVPixelBuffer) {
        lock.lock()
        buffer = pixelBuffer
        sequence &+= 1
        lock.unlock()
    }

    func latestCIImage() -> CIImage? {
        lock.lock()
        let current = buffer
        lock.unlock()
        guard let current else { return nil }
        return CIImage(cvPixelBuffer: current)
    }

    func latestFrame() -> (image: CIImage, sequence: UInt64)? {
        lock.lock()
        let current = buffer
        let seq = sequence
        lock.unlock()
        guard let current else { return nil }
        return (CIImage(cvPixelBuffer: current), seq)
    }
}

private final class LiveVideoRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.vivekkemekar.vivekcam.videowriter")
    private let stateLock = NSLock()
    private let outputURL: URL
    private let preset: FilmPreset
    private let grain: Bool
    private let halation: Bool
    private let aspect: AspectPreset
    private let includeAudio: Bool
    private let recordingRotationDegrees: Double
    private let pipeline: FilmLookPipeline
    private let ciContext: CIContext

    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioInput: AVAssetWriterInput?
    private var isActive = true
    private var sessionStarted = false
    private var hasAppendedVideoFrame = false
    private var lastVideoPTS: CMTime = .invalid
    private var lastAudioPTS: CMTime = .invalid
    private var inFlightVideoFrames = 0
    private var inFlightAudioBuffers = 0
    private var observedAudioSampleRate: Double?
    private var observedAudioChannels: Int?
    private var previewCG: CGImage?
    private var writerErrorMessage: String?

    init(
        outputURL: URL,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool,
        aspect: AspectPreset,
        includeAudio: Bool,
        recordingRotationDegrees: Double,
        initialAudioFormat: (sampleRate: Double, channels: Int)?,
        pipeline: FilmLookPipeline,
        ciContext: CIContext
    ) {
        self.outputURL = outputURL
        self.preset = preset
        self.grain = grain
        self.halation = halation
        self.aspect = aspect
        self.includeAudio = includeAudio
        self.recordingRotationDegrees = recordingRotationDegrees
        self.observedAudioSampleRate = initialAudioFormat?.sampleRate
        self.observedAudioChannels = initialAudioFormat?.channels
        self.pipeline = pipeline
        self.ciContext = ciContext
    }

    private var needsProcessing: Bool {
        preset != .clean || grain || halation || aspect != .threeFour
    }

    func checkActive() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return isActive
    }

    private func markInactive() {
        stateLock.lock()
        isActive = false
        stateLock.unlock()
    }

    func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        stateLock.lock()
        let active = isActive
        let busy = inFlightVideoFrames >= 2
        if active && !busy {
            inFlightVideoFrames += 1
        }
        stateLock.unlock()
        guard active, !busy else { return }

        let bufBox = SendableBox(sampleBuffer)
        queue.async { [self] in
            defer {
                stateLock.lock()
                inFlightVideoFrames = max(0, inFlightVideoFrames - 1)
                stateLock.unlock()
            }
            guard checkActive(), let pb = CMSampleBufferGetImageBuffer(bufBox.value) else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(bufBox.value)

            if writer == nil {
                guard configureWriter(for: pb) else {
                    markInactive()
                    return
                }
            }
            guard let writer, writer.status == .writing, let videoInput, let pixelAdaptor else { return }

            if lastVideoPTS.isValid && CMTimeCompare(pts, lastVideoPTS) <= 0 {
                return
            }

            if !sessionStarted {
                writer.startSession(atSourceTime: pts)
                sessionStarted = true
            }

            guard videoInput.isReadyForMoreMediaData else { return }

            let pbW = CVPixelBufferGetWidth(pb)
            let pbH = CVPixelBufferGetHeight(pb)
            var appended = false
            if !needsProcessing && (pbW & 1) == 0 && (pbH & 1) == 0 {
                if pixelAdaptor.append(pb, withPresentationTime: pts) {
                    lastVideoPTS = pts
                    appended = true
                } else if let err = writer.error {
                    writerErrorMessage = err.localizedDescription
                }
            } else if let pool = pixelAdaptor.pixelBufferPool {
                var outBuffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outBuffer) == kCVReturnSuccess,
                      let targetPB = outBuffer else { return }
                let outW = CVPixelBufferGetWidth(targetPB)
                let outH = CVPixelBufferGetHeight(targetPB)
                let processed = applyLookIfNeeded(to: CIImage(cvPixelBuffer: pb))
                let translated = processed.transformed(
                    by: CGAffineTransform(translationX: -processed.extent.minX, y: -processed.extent.minY)
                )
                let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                ciContext.render(
                    translated,
                    to: targetPB,
                    bounds: CGRect(x: 0, y: 0, width: outW, height: outH),
                    colorSpace: p3
                )
                if pixelAdaptor.append(targetPB, withPresentationTime: pts) {
                    lastVideoPTS = pts
                    appended = true
                } else if let err = writer.error {
                    writerErrorMessage = err.localizedDescription
                }
            }

            if appended {
                hasAppendedVideoFrame = true
                if previewCG == nil {
                    let previewCI = applyLookIfNeeded(to: CIImage(cvPixelBuffer: pb))
                    previewCG = ciContext.createCGImage(previewCI, from: previewCI.extent)
                }
            }
        }
    }

    func appendAudio(_ sampleBuffer: CMSampleBuffer) {
        let formatSampleRateAndChannels = Self.extractAudioFormat(from: sampleBuffer)
        stateLock.lock()
        if let formatSampleRateAndChannels {
            if observedAudioSampleRate == nil {
                observedAudioSampleRate = formatSampleRateAndChannels.sampleRate
            }
            if observedAudioChannels == nil {
                observedAudioChannels = formatSampleRateAndChannels.channels
            }
        }
        let active = isActive
        let busy = inFlightAudioBuffers >= 16
        if active && !busy {
            inFlightAudioBuffers += 1
        }
        stateLock.unlock()
        guard active, !busy else { return }

        let bufBox = SendableBox(sampleBuffer)
        queue.async { [self] in
            defer {
                stateLock.lock()
                inFlightAudioBuffers = max(0, inFlightAudioBuffers - 1)
                stateLock.unlock()
            }
            guard checkActive(),
                  sessionStarted,
                  let writer,
                  writer.status == .writing,
                  let audioInput,
                  audioInput.isReadyForMoreMediaData else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(bufBox.value)
            if lastVideoPTS.isValid && CMTimeCompare(pts, lastVideoPTS) < 0 && !lastAudioPTS.isValid {
                return
            }
            if lastAudioPTS.isValid && CMTimeCompare(pts, lastAudioPTS) <= 0 {
                return
            }
            if audioInput.append(bufBox.value) {
                lastAudioPTS = pts
            } else if let err = writer.error {
                writerErrorMessage = err.localizedDescription
            }
        }
    }

    func cancel() {
        markInactive()
        queue.async { [self] in
            writer?.cancelWriting()
            writer = nil
            videoInput = nil
            audioInput = nil
            pixelAdaptor = nil
            try? FileManager.default.removeItem(at: outputURL)
        }
    }

    func finish() async -> (url: URL?, thumbnail: UIImage?, error: String?) {
        markInactive()

        return await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard let writer, sessionStarted, hasAppendedVideoFrame else {
                    writer?.cancelWriting()
                    try? FileManager.default.removeItem(at: outputURL)
                    continuation.resume(returning: (nil, nil, writerErrorMessage))
                    return
                }
                videoInput?.markAsFinished()
                audioInput?.markAsFinished()
                let thumb = previewCG.map { UIImage(cgImage: $0) }
                let url = outputURL
                let capturedError = writerErrorMessage
                let writerBox = SendableBox(writer)
                writerBox.value.finishWriting {
                    if writerBox.value.status == .completed {
                        continuation.resume(returning: (url, thumb, nil))
                    } else {
                        let errMsg = writerBox.value.error?.localizedDescription ?? capturedError ?? "Could not finalize video file."
                        cameraLogger.error("AVAssetWriter finishWriting failed: \(errMsg, privacy: .public)")
                        try? FileManager.default.removeItem(at: url)
                        continuation.resume(returning: (nil, nil, errMsg))
                    }
                }
            }
        }
    }

    private func configureWriter(for pixelBuffer: CVPixelBuffer) -> Bool {
        let rawW = CVPixelBufferGetWidth(pixelBuffer)
        let rawH = CVPixelBufferGetHeight(pixelBuffer)
        guard rawW > 1, rawH > 1 else { return false }

        let targetW: Int
        let targetH: Int
        if needsProcessing && aspect != .threeFour {
            let norm = CropGeometry.centerCropRect(for: aspect, containerAspect: 3.0 / 4.0)
            let cropRect = CropGeometry.pixelCropRect(
                normalizedRect: norm,
                imageSize: CGSize(width: rawW, height: rawH),
                viewfinderAspect: 3.0 / 4.0
            )
            targetW = max(2, Int(cropRect.width.rounded()) & ~1)
            targetH = max(2, Int(cropRect.height.rounded()) & ~1)
        } else {
            targetW = max(2, rawW & ~1)
            targetH = max(2, rawH & ~1)
        }

        do {
            try? FileManager.default.removeItem(at: outputURL)
            let assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: targetW,
                AVVideoHeightKey: targetH,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 22_000_000,
                    AVVideoExpectedSourceFrameRateKey: 30
                ]
            ]
            let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vInput.expectsMediaDataInRealTime = true
            vInput.transform = Self.videoTransform(
                forRotationDegrees: recordingRotationDegrees,
                width: CGFloat(targetW),
                height: CGFloat(targetH)
            )
            guard assetWriter.canAdd(vInput) else {
                writerErrorMessage = "Cannot configure video encoder input."
                return false
            }
            assetWriter.add(vInput)

            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: targetW,
                kCVPixelBufferHeightKey as String: targetH,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
            self.pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: vInput,
                sourcePixelBufferAttributes: attrs
            )

            if includeAudio {
                stateLock.lock()
                let obsRate = observedAudioSampleRate
                let obsChannels = observedAudioChannels
                stateLock.unlock()
                let audioSession = AVAudioSession.sharedInstance()
                let sampleRate: Double
                if let obsRate, obsRate > 0 {
                    sampleRate = obsRate
                } else if audioSession.sampleRate > 0 {
                    sampleRate = audioSession.sampleRate
                } else {
                    sampleRate = 48_000
                }
                let channels: Int
                if let obsChannels, obsChannels > 0 {
                    channels = max(1, min(2, obsChannels))
                } else if audioSession.inputNumberOfChannels > 0 {
                    channels = max(1, min(2, audioSession.inputNumberOfChannels))
                } else {
                    channels = 1
                }
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitRateKey: channels >= 2 ? 256_000 : 192_000
                ]
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                aInput.expectsMediaDataInRealTime = true
                if assetWriter.canAdd(aInput) {
                    assetWriter.add(aInput)
                    self.audioInput = aInput
                } else {
                    writerErrorMessage = "Audio track could not be added to video writer."
                    cameraLogger.error("AVAssetWriter cannot add audio input")
                    return false
                }
            }

            guard assetWriter.startWriting() else {
                writerErrorMessage = assetWriter.error?.localizedDescription ?? "Failed to start video writer."
                cameraLogger.error("AVAssetWriter startWriting failed: \(self.writerErrorMessage ?? "unknown", privacy: .public)")
                return false
            }
            self.writer = assetWriter
            self.videoInput = vInput
            return true
        } catch {
            writerErrorMessage = error.localizedDescription
            cameraLogger.error("AVAssetWriter init error: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func applyLookIfNeeded(to image: CIImage) -> CIImage {
        let cropNorm: CGRect? = aspect != .threeFour
            ? CropGeometry.centerCropRect(for: aspect, containerAspect: 3.0 / 4.0)
            : nil
        if !needsProcessing {
            return image
        }
        return pipeline.apply(
            to: image,
            preset: preset,
            grainEnabled: grain,
            halationEnabled: halation,
            normalizedCrop: cropNorm,
            viewfinderAspect: 3.0 / 4.0
        )
    }

    static func extractAudioFormat(from sampleBuffer: CMSampleBuffer) -> (sampleRate: Double, channels: Int)? {
        guard let fmt = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt) else {
            return nil
        }
        let rate = asbdPtr.pointee.mSampleRate
        let channels = Int(asbdPtr.pointee.mChannelsPerFrame)
        guard rate > 0, channels > 0 else { return nil }
        return (rate, max(1, min(2, channels)))
    }

    private static func videoTransform(
        forRotationDegrees degrees: Double,
        width: CGFloat,
        height: CGFloat
    ) -> CGAffineTransform {
        switch Int(degrees.rounded()) {
        case 90:
            // landscapeLeft: portrait buffer rotated -90 deg so top stays upright
            return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
        case -90:
            // landscapeRight: portrait buffer rotated +90 deg so top stays upright
            return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
        case 180, -180:
            return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
        default:
            return .identity
        }
    }
}

private final class VideoFrameRelay: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let store: LatestFrameStore
    private let recorderLock = NSLock()
    private var activeRecorder: LiveVideoRecorder?
    private let audioFormatLock = NSLock()
    private var lastAudioFormat: (sampleRate: Double, channels: Int)?
    private let telemetryLock = NSLock()
    private var telemetryEnabled = true
    var onHistogram: (@Sendable ([Float]) -> Void)?
    var onSubjectTrackedOffset: (@Sendable (CGSize?) -> Void)?
    private var frameCounter: Int = 0

    // Lightweight Vision object tracker for moving subjects during lock-to-zoom aim phase
    private let trackerLock = NSLock()
    private var trackingHandler: VNSequenceRequestHandler?
    private var trackingObservation: VNDetectedObjectObservation?
    private var trackingAnchorUICenter: CGPoint = .zero
    private var smoothedTrackOffset: CGSize = .zero
    private var isTrackingActive = false
    private var trackingGeneration: UInt64 = 0

    init(store: LatestFrameStore) {
        self.store = store
    }

    func setRecorder(_ recorder: LiveVideoRecorder?) {
        recorderLock.lock()
        activeRecorder = recorder
        recorderLock.unlock()
    }

    func setTelemetryEnabled(_ enabled: Bool) {
        telemetryLock.lock()
        telemetryEnabled = enabled
        telemetryLock.unlock()
    }

    func latestAudioFormat() -> (sampleRate: Double, channels: Int)? {
        audioFormatLock.lock()
        defer { audioFormatLock.unlock() }
        return lastAudioFormat
    }

    func startTracking(normalizedUIRect rect: CGRect) {
        let visionBox = CGRect(
            x: min(max(rect.minX, 0.01), 0.96),
            y: min(max(1.0 - rect.maxY, 0.01), 0.96),
            width: min(max(rect.width, 0.04), 0.98),
            height: min(max(rect.height, 0.04), 0.98)
        )
        trackerLock.lock()
        trackingGeneration &+= 1
        trackingHandler = VNSequenceRequestHandler()
        trackingObservation = VNDetectedObjectObservation(boundingBox: visionBox)
        trackingAnchorUICenter = CGPoint(x: rect.midX, y: rect.midY)
        smoothedTrackOffset = .zero
        isTrackingActive = true
        trackerLock.unlock()
        onSubjectTrackedOffset?(.zero)
    }

    func stopTracking() {
        trackerLock.lock()
        trackingGeneration &+= 1
        isTrackingActive = false
        trackingHandler = nil
        trackingObservation = nil
        smoothedTrackOffset = .zero
        trackerLock.unlock()
        onSubjectTrackedOffset?(nil)
    }

    private func stopTrackingIfCurrent(generation: UInt64) {
        var didStop = false
        trackerLock.lock()
        if isTrackingActive && trackingGeneration == generation {
            trackingGeneration &+= 1
            isTrackingActive = false
            trackingHandler = nil
            trackingObservation = nil
            smoothedTrackOffset = .zero
            didStop = true
        }
        trackerLock.unlock()
        if didStop {
            onSubjectTrackedOffset?(nil)
        }
    }

    private func currentRecorder() -> LiveVideoRecorder? {
        recorderLock.lock()
        defer { recorderLock.unlock() }
        return activeRecorder
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if output is AVCaptureAudioDataOutput {
            if let fmt = LiveVideoRecorder.extractAudioFormat(from: sampleBuffer) {
                audioFormatLock.lock()
                lastAudioFormat = fmt
                audioFormatLock.unlock()
            }
            currentRecorder()?.appendAudio(sampleBuffer)
            return
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        store.update(pixelBuffer)
        currentRecorder()?.appendVideo(sampleBuffer)

        frameCounter &+= 1
        if frameCounter % 3 == 0 {
            updateVisualTrackingIfNeeded(pixelBuffer: pixelBuffer)
        }
        if frameCounter % 12 == 0, let onHistogram {
            telemetryLock.lock()
            let shouldHistogram = telemetryEnabled
            telemetryLock.unlock()
            if shouldHistogram {
                let bins = Self.computeLumaHistogram(pixelBuffer)
                onHistogram(bins)
            }
        }
    }

    private func updateVisualTrackingIfNeeded(pixelBuffer: CVPixelBuffer) {
        trackerLock.lock()
        let active = isTrackingActive
        let gen = trackingGeneration
        let handler = trackingHandler
        let currentObs = trackingObservation
        let anchor = trackingAnchorUICenter
        let prevOffset = smoothedTrackOffset
        trackerLock.unlock()

        guard active, let handler, let currentObs else { return }

        let request = VNTrackObjectRequest(detectedObjectObservation: currentObs)
        request.trackingLevel = .fast

        do {
            try handler.perform([request], on: pixelBuffer, orientation: .up)
            guard let updated = request.results?.first as? VNDetectedObjectObservation,
                  updated.confidence >= 0.35 else {
                stopTrackingIfCurrent(generation: gen)
                return
            }

            let trackedMidX = updated.boundingBox.midX
            let trackedMidY = 1.0 - updated.boundingBox.midY
            let rawOffset = CGSize(width: trackedMidX - anchor.x, height: trackedMidY - anchor.y)
            let nextOffset = CGSize(
                width: prevOffset.width * 0.35 + rawOffset.width * 0.65,
                height: prevOffset.height * 0.35 + rawOffset.height * 0.65
            )

            trackerLock.lock()
            let stillCurrent = isTrackingActive && trackingGeneration == gen
            if stillCurrent {
                trackingObservation = updated
                smoothedTrackOffset = nextOffset
            }
            trackerLock.unlock()

            if stillCurrent {
                onSubjectTrackedOffset?(nextOffset)
            }
        } catch {
            stopTrackingIfCurrent(generation: gen)
        }
    }

    private static func computeLumaHistogram(_ pixelBuffer: CVPixelBuffer) -> [Float] {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width > 0, height > 0, let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return Array(repeating: 0, count: 24)
        }

        let ptr = base.assumingMemoryBound(to: UInt8.self)
        var counts = [Int](repeating: 0, count: 24)
        let stepX = max(1, width / 40)
        let stepY = max(1, height / 40)
        var total = 0

        for y in stride(from: 0, to: height, by: stepY) {
            let row = ptr + y * bytesPerRow
            for x in stride(from: 0, to: width, by: stepX) {
                let px = x * 4
                let b = Int(row[px])
                let g = Int(row[px + 1])
                let r = Int(row[px + 2])
                let luma = (r * 77 + g * 150 + b * 29) >> 8
                let bin = min(23, (luma * 24) / 256)
                counts[bin] += 1
                total += 1
            }
        }

        guard total > 0 else { return Array(repeating: 0, count: 24) }
        let peak = max(counts.max() ?? 1, 1)
        return counts.map { Float($0) / Float(peak) }
    }
}

private enum CapturedPhotoPayload: @unchecked Sendable {
    case processed(Data)
    case deferredProxy(data: Data, previewCG: CGImage?, orientationRaw: UInt32?)
}

private final class PhotoCaptureDelegateProxy: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<CapturedPhotoPayload, Error>?

    init(continuation: CheckedContinuation<CapturedPhotoPayload, Error>) {
        self.continuation = continuation
    }

    private func takeContinuation() -> CheckedContinuation<CapturedPhotoPayload, Error>? {
        lock.lock()
        defer { lock.unlock() }
        let c = continuation
        continuation = nil
        return c
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        guard let cont = takeContinuation() else { return }
        if let error {
            cont.resume(throwing: error)
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            cont.resume(throwing: CameraCaptureError.missingPhotoData)
            return
        }
        cont.resume(returning: .processed(data))
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCapturingDeferredPhotoProxy deferredPhotoProxy: AVCaptureDeferredPhotoProxy?,
        error: Error?
    ) {
        guard let cont = takeContinuation() else { return }
        if let error {
            cont.resume(throwing: error)
            return
        }
        guard let deferredPhotoProxy,
              let data = deferredPhotoProxy.fileDataRepresentation() else {
            cont.resume(throwing: CameraCaptureError.missingPhotoData)
            return
        }
        let previewCG = deferredPhotoProxy.cgImageRepresentation()
        let orientationRaw = deferredPhotoProxy.metadata[kCGImagePropertyOrientation as String] as? UInt32
        cont.resume(returning: .deferredProxy(data: data, previewCG: previewCG, orientationRaw: orientationRaw))
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        guard let cont = takeContinuation() else { return }
        cont.resume(throwing: error ?? CameraCaptureError.missingPhotoData)
    }
}

/// Manages the multi-lens `AVCaptureSession`, live pixel stream, and full-res photo capture.
@MainActor
@Observable
public final class CameraManager {
    public private(set) var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    public private(set) var isReady = false
    public private(set) var capabilities = ZoomDeviceCapabilities(
        hasUltraWide: true,
        switchOverFactors: [2.0],
        minFactor: 1.0,
        maxFactor: 10.0
    )
    public private(set) var activeZoom: ZoomPreset = .zeroPointFive
    public private(set) var activeDisplayZoom: CGFloat = 0.5
    public private(set) var cameraPosition: AVCaptureDevice.Position = .back
    public var flashMode: AVCaptureDevice.FlashMode = .off
    public var isContinuousTorchOn: Bool = false {
        didSet {
            guard oldValue != isContinuousTorchOn else { return }
            syncContinuousTorch()
        }
    }
    public private(set) var errorMessage: String?

    // Pro Telemetry & Manual Focus/Exposure State
    public private(set) var liveISO: Int = 64
    public private(set) var liveShutterText: String = "1/120s"
    public private(set) var liveShutterSeconds: Double = 1.0 / 120.0
    public private(set) var liveExposureBias: Float = 0.0
    public private(set) var isAEAFLocked: Bool = false
    public private(set) var isManualExposureActive: Bool = false
    public private(set) var supportsManualExposure: Bool = false
    public private(set) var minSupportedISO: Float = 32
    public private(set) var maxSupportedISO: Float = 3200
    public private(set) var minSupportedShutterSeconds: Double = 1.0 / 4000.0
    public private(set) var maxSupportedShutterSeconds: Double = 0.5
    public private(set) var lumaHistogram: [Float] = Array(repeating: 0.1, count: 24)
    public private(set) var supportsRAW: Bool = false
    public var preferRAWCapture: Bool = false
    @ObservationIgnored private var cachedHasProRAW: Bool = false
    @ObservationIgnored private var cachedHasBayerRAW: Bool = false
    public var isEffectiveRAWActive: Bool {
        guard preferRAWCapture, supportsRAW else { return false }
        if cachedHasProRAW {
            return true
        }
        let targetRawZoom = ZoomMath.rawVideoZoomFactor(for: activeDisplayZoom, capabilities: capabilities)
        return cachedHasBayerRAW && abs(targetRawZoom - capabilities.oneXBaseFactor) < 0.05
    }
    private var sessionObservers: [NSObjectProtocol] = []
    public private(set) var isRecordingVideo: Bool = false
    public private(set) var recordingDurationSeconds: Int = 0
    public private(set) var trackedSubjectOffset: CGSize?
    public private(set) var isThermallyThrottled: Bool = false
    public private(set) var interfaceRotationDegrees: Double = 0
    public var mirrorFrontCamera: Bool = true {
        didSet {
            guard oldValue != mirrorFrontCamera, cameraPosition == .front else { return }
            updateFrontPhotoMirroring()
        }
    }
    public var telemetryEnabled: Bool = true {
        didSet {
            guard oldValue != telemetryEnabled else { return }
            videoRelay.setTelemetryEnabled(telemetryEnabled)
        }
    }

    public var liveFocalLengthMM: Int {
        Int((activeDisplayZoom * 26.0).rounded())
    }

    @ObservationIgnored private let session = AVCaptureSession()
    @ObservationIgnored private let sessionQueue = DispatchQueue(label: "com.vivekkemekar.vivekcam.camera.session")
    @ObservationIgnored private let videoQueue = DispatchQueue(label: "com.vivekkemekar.vivekcam.camera.video", qos: .userInteractive)
    @ObservationIgnored private let audioQueue = DispatchQueue(label: "com.vivekkemekar.vivekcam.camera.audio", qos: .userInteractive)
    @ObservationIgnored private let frameStore = LatestFrameStore()
    @ObservationIgnored private let videoRelay: VideoFrameRelay
    @ObservationIgnored private let photoOutput = AVCapturePhotoOutput()
    @ObservationIgnored private var activeDevice: AVCaptureDevice?
    @ObservationIgnored private var hasAudioOutput = false
    @ObservationIgnored private var didBeginExclusiveAudio = false
    @ObservationIgnored private var activeRecorder: LiveVideoRecorder?
    @ObservationIgnored private var recordingTimerTask: Task<Void, Never>?
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var isConfiguring = false
    @ObservationIgnored private var pendingRestart = false
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private var isGeneratingOrientation = false
    @ObservationIgnored private var pendingExposureUpdates = 0
    @ObservationIgnored private let pipeline = FilmLookPipeline.shared
    @ObservationIgnored private let renderContext = FilmLookPipeline.sharedContext
    @ObservationIgnored private var activePhotoDelegate: PhotoCaptureDelegateProxy?
    @ObservationIgnored private var telemetryTask: Task<Void, Never>?
    @ObservationIgnored private var orientationTask: Task<Void, Never>?
    @ObservationIgnored private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var videoDataOutput: AVCaptureVideoDataOutput?
    @ObservationIgnored private var audioDataOutput: AVCaptureAudioDataOutput?

    public init() {
        let store = frameStore
        let relay = VideoFrameRelay(store: store)
        self.videoRelay = relay
        relay.onHistogram = { [weak self] bins in
            Task { @MainActor [weak self] in
                self?.lumaHistogram = bins
            }
        }
        relay.onSubjectTrackedOffset = { [weak self] offset in
            Task { @MainActor [weak self] in
                self?.trackedSubjectOffset = offset
            }
        }
    }

    public func startSubjectTracking(normalizedUIRect rect: CGRect) {
        trackedSubjectOffset = .zero
        videoRelay.startTracking(normalizedUIRect: rect)
    }

    public func stopSubjectTracking() {
        videoRelay.stopTracking()
        trackedSubjectOffset = nil
    }

    public func start() {
        installSessionObservers()
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        authorizationStatus = status

        switch status {
        case .authorized:
            configureAndStartSession()
            startTelemetryPolling()
            startOrientationMonitoring()
        case .notDetermined:
            guard !isConfiguring else { return }
            isConfiguring = true
            let gen = sessionGeneration
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isConfiguring = false
                    self.authorizationStatus = granted ? .authorized : .denied
                    guard self.sessionGeneration == gen else { return }
                    if granted {
                        self.configureAndStartSession()
                        self.startTelemetryPolling()
                        self.startOrientationMonitoring()
                    } else {
                        self.errorMessage = CameraCaptureError.unauthorized.localizedDescription
                    }
                }
            }
        default:
            errorMessage = CameraCaptureError.unauthorized.localizedDescription
        }
    }

    public func stop() {
        sessionGeneration &+= 1
        pendingRestart = false
        isReady = false
        telemetryTask?.cancel()
        telemetryTask = nil
        orientationTask?.cancel()
        orientationTask = nil
        if isGeneratingOrientation {
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
            isGeneratingOrientation = false
        }
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        videoRelay.setRecorder(nil)
        videoRelay.stopTracking()
        trackedSubjectOffset = nil
        let recorderToFinalize = activeRecorder
        activeRecorder = nil
        isRecordingVideo = false
        recordingDurationSeconds = 0
        removeSessionObservers()
        if let recorderToFinalize {
            Task { @MainActor [weak self] in
                let finished = await recorderToFinalize.finish()
                if let url = finished.url {
                    await self?.saveAndCleanupInterruptedVideo(url: url)
                }
            }
        }
        let shouldRestoreAudio = didBeginExclusiveAudio
        didBeginExclusiveAudio = false
        let captureSession = session
        let device = activeDevice
        sessionQueue.async {
            if let device {
                Self.setTorch(enabled: false, on: device)
            }
            if shouldRestoreAudio {
                Self.detachAudio(from: captureSession)
            }
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
            if shouldRestoreAudio {
                Self.endExclusiveRecordingAudioSession()
            }
        }
    }

    public func startVideoRecording(
        aspect: AspectPreset,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool
    ) {
        guard isConfigured, isReady, !isRecordingVideo else { return }
        let audioStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if audioStatus == .notDetermined {
            requestMicrophoneAccessIfNeeded()
        }
        let includeAudio = audioStatus == .authorized
        if !includeAudio {
            errorMessage = "Microphone access unavailable — recording without audio."
        }
        let shouldTorch = cameraPosition == .back
            && activeDevice != nil
            && (isContinuousTorchOn || flashMode == .on || (flashMode == .auto && liveISO >= 600))
        let device = activeDevice
        let captureSession = session
        let relay = videoRelay
        let aQueue = audioQueue
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sightline-\(UUID().uuidString)")
            .appendingPathExtension("mov")
        let recorder = LiveVideoRecorder(
            outputURL: tempURL,
            preset: preset,
            grain: grain,
            halation: halation,
            aspect: aspect,
            includeAudio: includeAudio,
            recordingRotationDegrees: interfaceRotationDegrees,
            initialAudioFormat: relay.latestAudioFormat(),
            pipeline: pipeline,
            ciContext: renderContext
        )
        activeRecorder = recorder
        isRecordingVideo = true
        recordingDurationSeconds = 0
        if includeAudio {
            didBeginExclusiveAudio = true
        }

        // Switch audio session and attach mic input/output only while recording video
        sessionQueue.async { [weak self] in
            if includeAudio {
                Self.beginExclusiveRecordingAudioSession()
                let attached = Self.attachAudio(to: captureSession, relay: relay, queue: aQueue)
                if !attached {
                    Self.detachAudio(from: captureSession)
                    Self.endExclusiveRecordingAudioSession()
                    recorder.cancel()
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.activeRecorder = nil
                        self.isRecordingVideo = false
                        self.didBeginExclusiveAudio = false
                        self.recordingTimerTask?.cancel()
                        self.recordingTimerTask = nil
                        self.errorMessage = "Microphone unavailable — could not start video audio."
                    }
                    return
                }
            }
            guard recorder.checkActive() else { return }
            if shouldTorch, let device {
                Self.setTorch(enabled: true, on: device)
            }
            relay.setRecorder(recorder)
        }

        recordingTimerTask?.cancel()
        let start = Date()
        recordingTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.recordingDurationSeconds = max(0, Int(Date().timeIntervalSince(start)))
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    public func stopVideoRecording() async -> (url: URL?, thumbnail: UIImage?, error: String?) {
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        videoRelay.setRecorder(nil)
        videoRelay.stopTracking()
        trackedSubjectOffset = nil
        let recorder = activeRecorder
        activeRecorder = nil
        isRecordingVideo = false
        recordingDurationSeconds = 0
        let shouldRestoreAudio = didBeginExclusiveAudio
        didBeginExclusiveAudio = false
        let captureSession = session
        if let device = activeDevice, !isContinuousTorchOn {
            sessionQueue.async {
                Self.setTorch(enabled: false, on: device)
            }
        }
        guard let recorder else {
            if shouldRestoreAudio {
                sessionQueue.async {
                    Self.detachAudio(from: captureSession)
                    Self.endExclusiveRecordingAudioSession()
                }
            }
            return (nil, nil, nil)
        }
        let finished = await recorder.finish()
        if shouldRestoreAudio {
            sessionQueue.async {
                Self.detachAudio(from: captureSession)
                Self.endExclusiveRecordingAudioSession()
            }
        }
        return finished
    }

    public func requestMicrophoneAccessAsync() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            hasAudioOutput = true
            return true
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            hasAudioOutput = granted
            return granted
        default:
            hasAudioOutput = false
            return false
        }
    }

    public func requestMicrophoneAccessIfNeeded() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { return }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            guard granted else { return }
            Task { @MainActor [weak self] in
                self?.hasAudioOutput = true
            }
        }
    }

    private func installSessionObservers() {
        guard sessionObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let interrupted = center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isReady = false
                self?.finalizeInterruptedRecording()
            }
        }
        let ended = center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isConfigured else { return }
                self.isReady = self.session.isRunning
            }
        }
        let runtimeError = center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            let err = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            let message = err?.localizedDescription ?? "Camera session encountered a runtime error."
            Task { @MainActor [weak self] in
                self?.isReady = false
                self?.finalizeInterruptedRecording()
                self?.errorMessage = message
            }
        }
        sessionObservers = [interrupted, ended, runtimeError]
    }

    private func finalizeInterruptedRecording() {
        guard isRecordingVideo || activeRecorder != nil else { return }
        recordingTimerTask?.cancel()
        recordingTimerTask = nil
        videoRelay.setRecorder(nil)
        let recorder = activeRecorder
        activeRecorder = nil
        isRecordingVideo = false
        recordingDurationSeconds = 0
        let shouldRestoreAudio = didBeginExclusiveAudio
        didBeginExclusiveAudio = false
        let captureSession = session
        let device = activeDevice
        sessionQueue.async {
            if let device {
                Self.setTorch(enabled: false, on: device)
            }
            if shouldRestoreAudio {
                Self.detachAudio(from: captureSession)
                Self.endExclusiveRecordingAudioSession()
            }
        }
        if let recorder {
            Task { @MainActor [weak self] in
                let finished = await recorder.finish()
                if let url = finished.url {
                    await self?.saveAndCleanupInterruptedVideo(url: url)
                }
            }
        }
    }

    private func saveAndCleanupInterruptedVideo(url: URL) async {
        do {
            _ = try await PhotoLibrarySaver.saveVideo(at: url)
            try? FileManager.default.removeItem(at: url)
        } catch {
            let outcome = PendingClipStorage.preserveClip(at: url)
            errorMessage = outcome.userFacingMessage(saveError: error.localizedDescription)
        }
    }

    private func removeSessionObservers() {
        let center = NotificationCenter.default
        for observer in sessionObservers {
            center.removeObserver(observer)
        }
        sessionObservers.removeAll()
    }

    private func startTelemetryPolling() {
        telemetryTask?.cancel()
        telemetryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.telemetryEnabled, let device = self.activeDevice {
                    if !self.isManualExposureActive || self.supportsManualExposure {
                        let nextISO = Int(device.iso.rounded())
                        if self.liveISO != nextISO {
                            self.liveISO = nextISO
                        }
                        let secs = CMTimeGetSeconds(device.exposureDuration)
                        if secs.isFinite && secs > 0 {
                            self.liveShutterSeconds = secs
                            let nextShutter: String
                            if secs >= 0.5 {
                                nextShutter = String(format: "%.1fs", secs)
                            } else {
                                let denom = max(1, Int((1.0 / secs).rounded()))
                                nextShutter = "1/\(denom)s"
                            }
                            if self.liveShutterText != nextShutter {
                                self.liveShutterText = nextShutter
                            }
                        }
                    }
                    if self.pendingExposureUpdates == 0 {
                        let nextBias = device.exposureTargetBias
                        if abs(self.liveExposureBias - nextBias) >= 0.01 {
                            self.liveExposureBias = nextBias
                        }
                    }
                }
                let thermal = ProcessInfo.processInfo.thermalState
                let throttled = (thermal == .serious || thermal == .critical)
                if self.isThermallyThrottled != throttled {
                    self.isThermallyThrottled = throttled
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func startOrientationMonitoring() {
        if !isGeneratingOrientation {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            isGeneratingOrientation = true
        }
        updateOrientation(UIDevice.current.orientation)
        orientationTask?.cancel()
        orientationTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIDevice.orientationDidChangeNotification) {
                guard !Task.isCancelled else { break }
                self?.updateOrientation(UIDevice.current.orientation)
            }
        }
    }

    private func updateOrientation(_ orientation: UIDeviceOrientation) {
        guard orientation.isValidInterfaceOrientation else { return }
        switch orientation {
        case .landscapeLeft: interfaceRotationDegrees = 90
        case .landscapeRight: interfaceRotationDegrees = -90
        case .portraitUpsideDown: interfaceRotationDegrees = 180
        default: interfaceRotationDegrees = 0
        }

        let coordinator = rotationCoordinator
        let pOut = photoOutput
        let isFront = (cameraPosition == .front)
        let mirrorFront = mirrorFrontCamera
        let videoOrientation: AVCaptureVideoOrientation = {
            switch orientation {
            case .landscapeLeft: return .landscapeRight
            case .landscapeRight: return .landscapeLeft
            case .portraitUpsideDown: return .portraitUpsideDown
            default: return .portrait
            }
        }()

        // Keep videoDataOutput rotation fixed to portrait so MetalPreviewView and active video dimensions never spin mid-recording.
        // LiveVideoRecorder writes orientation transform metadata; photoOutput continues tracking orientation.
        sessionQueue.async {
            let angle: CGFloat = {
                if let coordinator {
                    #if compiler(>=6.3)
                    if #available(iOS 27.0, *) {
                        return coordinator.videoRotationAngleRelative(toDeviceOrientation: videoOrientation)
                    } else {
                        return coordinator.videoRotationAngleForHorizonLevelCapture
                    }
                    #else
                    _ = videoOrientation
                    return coordinator.videoRotationAngleForHorizonLevelCapture
                    #endif
                }
                switch orientation {
                case .landscapeLeft: return isFront ? 180 : 0
                case .landscapeRight: return isFront ? 0 : 180
                case .portraitUpsideDown: return 270
                default: return 90
                }
            }()
            if let pConn = pOut.connection(with: .video) {
                if pConn.isVideoRotationAngleSupported(angle) {
                    pConn.videoRotationAngle = angle
                }
                if pConn.isVideoMirroringSupported {
                    pConn.automaticallyAdjustsVideoMirroring = false
                    pConn.isVideoMirrored = isFront && mirrorFront
                }
            }
        }
    }

    private func updateFrontPhotoMirroring() {
        let pOut = photoOutput
        let vOut = videoDataOutput
        let mirrorFront = mirrorFrontCamera
        sessionQueue.async {
            if let pConn = pOut.connection(with: .video), pConn.isVideoMirroringSupported {
                pConn.automaticallyAdjustsVideoMirroring = false
                pConn.isVideoMirrored = mirrorFront
            }
            if let vConn = vOut?.connection(with: .video), vConn.isVideoMirroringSupported {
                vConn.automaticallyAdjustsVideoMirroring = false
                vConn.isVideoMirrored = mirrorFront
            }
        }
    }

    public static func hasSufficientStorage(minimumBytes: Int64 = 200_000_000) -> Bool {
        let homeURL = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? homeURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let available = values.volumeAvailableCapacityForImportantUsage {
            return available >= minimumBytes
        }
        return true
    }

    public func focusAndExpose(at normalizedPoint: CGPoint, lock: Bool) {
        guard let device = activeDevice else { return }
        let isFront = (cameraPosition == .front)
        let devicePoint = CGPoint(
            x: min(max(normalizedPoint.y, 0), 1),
            y: min(max(isFront ? normalizedPoint.x : (1.0 - normalizedPoint.x), 0), 1)
        )
        isAEAFLocked = lock
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = lock ? .locked : .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = lock ? .locked : .continuousAutoExposure
                }
            } catch {
                // Ignore transient focus lock failure
            }
        }
    }

    public func setExposureBias(_ ev: Float) {
        let clamped = min(max(ev, -2.0), 2.0)
        liveExposureBias = clamped
        guard let device = activeDevice else { return }
        pendingExposureUpdates += 1
        sessionQueue.async { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.pendingExposureUpdates = max(0, self.pendingExposureUpdates - 1)
                }
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                guard device.minExposureTargetBias < device.maxExposureTargetBias else { return }
                let safeBias = min(max(clamped, device.minExposureTargetBias), device.maxExposureTargetBias)
                device.setExposureTargetBias(safeBias)
            } catch {
                // Ignore transient exposure configuration failure
            }
        }
    }

    public func setManualExposure(iso: Float?, shutterSeconds: Double?) {
        guard let device = activeDevice else { return }
        let prevISO = max(Float(liveISO), 1.0)
        let prevSecs = max(liveShutterSeconds, 0.0001)
        let clampedISO = min(max(iso ?? prevISO, minSupportedISO), maxSupportedISO)
        let clampedSecs = min(max(shutterSeconds ?? prevSecs, minSupportedShutterSeconds), maxSupportedShutterSeconds)

        liveISO = Int(clampedISO.rounded())
        liveShutterSeconds = clampedSecs
        liveShutterText = clampedSecs >= 0.5
            ? String(format: "%.1fs", clampedSecs)
            : "1/\(max(1, Int((1.0 / clampedSecs).rounded())))s"
        isManualExposureActive = true

        if !device.isExposureModeSupported(.custom) {
            // Virtual multi-lens cameras don't support `.custom` exposure; map stop delta to EV bias cleanly.
            var deltaEV: Float = 0
            if let iso {
                deltaEV += Float(log2(Double(max(iso, 1.0) / prevISO)))
            }
            if let shutterSeconds {
                deltaEV += Float(log2(max(shutterSeconds, 0.0001) / prevSecs))
            }
            setExposureBias(liveExposureBias + deltaEV)
            return
        }

        isAEAFLocked = true
        pendingExposureUpdates += 1
        sessionQueue.async { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.pendingExposureUpdates = max(0, self.pendingExposureUpdates - 1)
                }
            }
            guard device.isExposureModeSupported(.custom) else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let format = device.activeFormat
                let safeISO = min(max(clampedISO, format.minISO), format.maxISO)
                let minD = CMTimeGetSeconds(format.minExposureDuration)
                let maxD = CMTimeGetSeconds(format.maxExposureDuration)
                let safeSecs = min(max(clampedSecs, minD), maxD)
                let rawDuration = CMTimeMakeWithSeconds(safeSecs, preferredTimescale: 1_000_000_000)
                let duration = CMTimeClampToRange(
                    rawDuration,
                    range: CMTimeRange(start: format.minExposureDuration, end: format.maxExposureDuration)
                )
                device.setExposureModeCustom(duration: duration, iso: safeISO)
            } catch {
                // Ignore transient manual exposure failure
            }
        }
    }

    public func unlockFocusAndExposure() {
        isAEAFLocked = false
        isManualExposureActive = false
        liveExposureBias = 0.0
        guard let device = activeDevice else { return }
        pendingExposureUpdates += 1
        sessionQueue.async { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.pendingExposureUpdates = max(0, self.pendingExposureUpdates - 1)
                }
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                if device.minExposureTargetBias < device.maxExposureTargetBias {
                    let safeZero = min(max(0.0, device.minExposureTargetBias), device.maxExposureTargetBias)
                    device.setExposureTargetBias(safeZero)
                }
            } catch {
                // Ignore
            }
        }
    }

    public func setZoom(_ preset: ZoomPreset) {
        applyZoom(displayZoom: preset.rawValue, preset: preset, rate: 18.0)
    }

    public func rampToDisplayZoom(_ displayZoom: CGFloat, rate: Float = 10.0) {
        applyZoom(displayZoom: displayZoom, preset: nil, rate: rate)
    }

    private func applyZoom(displayZoom: CGFloat, preset: ZoomPreset?, rate: Float) {
        let minAllowed = max(capabilities.hasUltraWide ? 0.5 : 1.0, ZoomMath.displayZoom(for: capabilities.minFactor, capabilities: capabilities))
        let maxAllowed = min(8.0, ZoomMath.displayZoom(for: capabilities.maxFactor, capabilities: capabilities))
        let clampedDisplay = min(max(displayZoom, minAllowed), max(minAllowed, maxAllowed))
        if let preset {
            activeZoom = preset
        }
        let targetFactor = ZoomMath.rawVideoZoomFactor(for: clampedDisplay, capabilities: capabilities)
        activeDisplayZoom = ZoomMath.displayZoom(for: targetFactor, capabilities: capabilities)
        guard let device = activeDevice else { return }
        let caps = capabilities
        sessionQueue.async { [weak self] in
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let clamped = min(max(targetFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
                device.ramp(toVideoZoomFactor: clamped, withRate: rate)
                if abs(clamped - targetFactor) > 0.001 {
                    let actualDisplay = ZoomMath.displayZoom(for: clamped, capabilities: caps)
                    Task { @MainActor [weak self] in
                        self?.activeDisplayZoom = actualDisplay
                    }
                }
            } catch {
                // Ignore transient configuration failure while switching lenses
            }
        }
    }

    public func toggleCameraPosition() {
        guard !isConfiguring, !isRecordingVideo else { return }
        sessionGeneration &+= 1
        stopSubjectTracking()
        isAEAFLocked = false
        liveExposureBias = 0.0
        if let oldDevice = activeDevice {
            sessionQueue.async {
                Self.setTorch(enabled: false, on: oldDevice)
            }
        }
        cameraPosition = (cameraPosition == .back) ? .front : .back
        isConfigured = false
        isReady = false
        configureAndStartSession()
    }

    public nonisolated func latestFrameCIImage() -> CIImage? {
        frameStore.latestCIImage()
    }

    public nonisolated func latestFrame() -> (image: CIImage, sequence: UInt64)? {
        frameStore.latestFrame()
    }

    public func captureSnapshotForScan() -> CGImage? {
        guard let ci = frameStore.latestCIImage() else { return nil }
        return renderContext.createCGImage(ci, from: ci.extent)
    }

    public func captureSnapshotForScanAsync() async -> CGImage? {
        guard let ci = frameStore.latestCIImage() else { return nil }
        let ciBox = SendableBox(ci)
        return await Task.detached(priority: .userInitiated) {
            let image = ciBox.value
            return FilmLookPipeline.sharedContext.createCGImage(image, from: image.extent)
        }.value
    }

    public func capturePhoto(
        lockedRect: CGRect?,
        aspect: AspectPreset,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool
    ) async throws -> CapturedPhotoResult {
        guard isConfigured,
              isReady,
              photoOutput.connection(with: .video)?.isActive == true else {
            throw CameraCaptureError.deviceUnavailable
        }

        let isUnmodifiedClean = preset == .clean && !grain && !halation
        let isUncroppedThreeFour = lockedRect == nil && aspect == .threeFour
        let rawFormats = photoOutput.availableRawPhotoPixelFormatTypes
        let proRAWType = photoOutput.isAppleProRAWEnabled
            ? rawFormats.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
            : nil
        let bayerRAWType = rawFormats.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
        let currentZoom = activeDevice?.videoZoomFactor ?? 1.0
        let isAtNativeOneX = abs(currentZoom - capabilities.oneXBaseFactor) < 0.05
        let useProRAW = preferRAWCapture && proRAWType != nil
        let useBayerRAW = preferRAWCapture && !useProRAW && bayerRAWType != nil && isAtNativeOneX
        let useRAW = useProRAW || useBayerRAW
        if preferRAWCapture && !useRAW && bayerRAWType != nil && !isAtNativeOneX {
            cameraLogger.info("Bayer RAW skipped at zoomFactor=\(currentZoom, privacy: .public) (1x=\(self.capabilities.oneXBaseFactor, privacy: .public)); falling back to processed capture.")
        }

        let payload: CapturedPhotoPayload
        do {
            payload = try await withCheckedThrowingContinuation { continuation in
                let settings: AVCapturePhotoSettings
                if useProRAW, let proRAWType {
                    settings = AVCapturePhotoSettings(rawPixelFormatType: proRAWType)
                } else if useBayerRAW, let bayerRAWType {
                    settings = AVCapturePhotoSettings(rawPixelFormatType: bayerRAWType)
                } else if photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                    settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                } else {
                    settings = AVCapturePhotoSettings()
                }
                if useBayerRAW {
                    settings.photoQualityPrioritization = .speed
                } else {
                    settings.photoQualityPrioritization = .quality
                }
                if !useRAW && photoOutput.isContentAwareDistortionCorrectionEnabled {
                    settings.isAutoContentAwareDistortionCorrectionEnabled = true
                } else if useRAW && photoOutput.isContentAwareDistortionCorrectionEnabled {
                    settings.isAutoContentAwareDistortionCorrectionEnabled = false
                }
                if isContinuousTorchOn {
                    if photoOutput.supportedFlashModes.contains(.off) {
                        settings.flashMode = .off
                    }
                } else if photoOutput.supportedFlashModes.contains(flashMode) {
                    settings.flashMode = flashMode
                }
                let outputMax = photoOutput.maxPhotoDimensions
                if !useBayerRAW, outputMax.width > 0 && outputMax.height > 0 {
                    settings.maxPhotoDimensions = outputMax
                }
                let proxy = PhotoCaptureDelegateProxy(continuation: continuation)
                self.activePhotoDelegate = proxy
                self.photoOutput.capturePhoto(with: settings, delegate: proxy)
            }
            activePhotoDelegate = nil
        } catch {
            activePhotoDelegate = nil
            throw error
        }

        let pipelineCopy = pipeline

        return try await Task.detached(priority: .userInitiated) {
            let sharedCtx = FilmLookPipeline.sharedContext
            let rawCG: CGImage
            let sourceProps: [CFString: Any]?
            let rawOrientation: CGImagePropertyOrientation
            let rawBytesToSave: Data?
            let deferredProxyDataToSave: Data?

            switch payload {
            case .processed(let data):
                guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil),
                      let cg = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
                    throw CameraCaptureError.renderFailed
                }
                rawCG = cg
                sourceProps = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
                rawOrientation = (sourceProps?[kCGImagePropertyOrientation] as? UInt32)
                    .flatMap { CGImagePropertyOrientation(rawValue: $0) } ?? .up
                rawBytesToSave = (isUnmodifiedClean && isUncroppedThreeFour) ? data : nil
                deferredProxyDataToSave = nil

            case .deferredProxy(let proxyData, let previewCG, let orientationRaw):
                if let previewCG {
                    rawCG = previewCG
                    let src = CGImageSourceCreateWithData(proxyData as CFData, nil)
                    sourceProps = src.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
                    let rawOrientValue = orientationRaw ?? (sourceProps?[kCGImagePropertyOrientation] as? UInt32)
                    rawOrientation = rawOrientValue.flatMap { CGImagePropertyOrientation(rawValue: $0) } ?? .up
                } else if let imageSource = CGImageSourceCreateWithData(proxyData as CFData, nil),
                          let cg = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) {
                    rawCG = cg
                    sourceProps = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any]
                    rawOrientation = (sourceProps?[kCGImagePropertyOrientation] as? UInt32)
                        .flatMap { CGImagePropertyOrientation(rawValue: $0) } ?? .up
                } else {
                    throw CameraCaptureError.renderFailed
                }
                rawBytesToSave = nil
                deferredProxyDataToSave = (isUnmodifiedClean && isUncroppedThreeFour) ? proxyData : nil
            }

            let uprightCG = FilmLookPipeline.orientedCGImage(from: rawCG, orientation: rawOrientation) ?? rawCG
            let visibleWideCG = FilmLookPipeline.aspectFilledCGImage(uprightCG, aspect: 3.0 / 4.0) ?? uprightCG

            let effectiveCrop = lockedRect ?? CropGeometry.centerCropRect(for: aspect, containerAspect: 3.0 / 4.0)
            let shouldApplyAspectCrop = lockedRect != nil || aspect != .threeFour

            let ungradedCroppedCG: CGImage
            if shouldApplyAspectCrop {
                ungradedCroppedCG = FilmLookPipeline.cropCGImage(
                    visibleWideCG,
                    normalizedCrop: effectiveCrop,
                    viewfinderAspect: 3.0 / 4.0
                ) ?? visibleWideCG
            } else {
                ungradedCroppedCG = visibleWideCG
            }

            let finalCG: CGImage
            if isUnmodifiedClean {
                finalCG = ungradedCroppedCG
            } else {
                let baseCI = CIImage(cgImage: visibleWideCG)
                let processed = pipelineCopy.apply(
                    to: baseCI,
                    preset: preset,
                    grainEnabled: grain,
                    halationEnabled: halation,
                    normalizedCrop: shouldApplyAspectCrop ? effectiveCrop : nil,
                    viewfinderAspect: 3.0 / 4.0
                )
                let targetSpace = FilmLookPipeline.rgbOutputColorSpace(for: visibleWideCG)
                guard let rendered = sharedCtx.createCGImage(
                    processed,
                    from: processed.extent,
                    format: .RGBA8,
                    colorSpace: targetSpace
                ) else {
                    throw CameraCaptureError.renderFailed
                }
                finalCG = rendered
            }

            let metadataBox = sourceProps.map { PhotoMetadataBox($0) }

            return CapturedPhotoResult(
                wideImage: UIImage(cgImage: visibleWideCG),
                finalImage: UIImage(cgImage: finalCG),
                ungradedCroppedImage: UIImage(cgImage: ungradedCroppedCG),
                rawOriginalData: rawBytesToSave,
                deferredProxyData: deferredProxyDataToSave,
                metadata: metadataBox,
                lockedRect: lockedRect,
                preset: preset,
                grain: grain,
                halation: halation
            )
        }.value
    }

    private func configureAndStartSession() {
        guard !isConfiguring else {
            pendingRestart = true
            return
        }
        let captureSession = session
        let videoDelegate = videoRelay
        let outputPhoto = photoOutput
        let vQueue = videoQueue
        let gen = sessionGeneration
        let targetPosition = cameraPosition
        let mirrorFront = mirrorFrontCamera

        if isConfigured {
            sessionQueue.async { [weak self] in
                if !captureSession.isRunning {
                    captureSession.startRunning()
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.sessionGeneration == gen else {
                        self.sessionQueue.async {
                            if captureSession.isRunning {
                                captureSession.stopRunning()
                            }
                        }
                        return
                    }
                    self.isReady = captureSession.isRunning
                }
            }
            return
        }

        isConfiguring = true
        sessionQueue.async { [weak self] in
            let discovery: AVCaptureDevice.DiscoverySession
            if targetPosition == .front {
                discovery = AVCaptureDevice.DiscoverySession(
                    deviceTypes: [.builtInTrueDepthCamera, .builtInWideAngleCamera],
                    mediaType: .video,
                    position: .front
                )
            } else {
                discovery = AVCaptureDevice.DiscoverySession(
                    deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera],
                    mediaType: .video,
                    position: .back
                )
            }
            guard let device = discovery.devices.first else {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isConfiguring = false
                    if self.pendingRestart {
                        self.pendingRestart = false
                        self.configureAndStartSession()
                    } else if self.sessionGeneration == gen {
                        self.errorMessage = CameraCaptureError.deviceUnavailable.localizedDescription
                    }
                }
                return
            }

            captureSession.beginConfiguration()
            captureSession.automaticallyConfiguresApplicationAudioSession = false
            for existingInput in captureSession.inputs {
                captureSession.removeInput(existingInput)
            }
            for existingOutput in captureSession.outputs {
                captureSession.removeOutput(existingOutput)
            }
            captureSession.sessionPreset = .photo
            captureSession.automaticallyConfiguresCaptureDeviceForWideColor = true

            let rotationCoordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            let portraitAngle: CGFloat
            #if compiler(>=6.3)
            if #available(iOS 27.0, *) {
                portraitAngle = rotationCoordinator.videoRotationAngleRelative(toDeviceOrientation: .portrait)
            } else {
                let horizonAngle = rotationCoordinator.videoRotationAngleForHorizonLevelCapture
                portraitAngle = (horizonAngle == 0 || horizonAngle == 90 || horizonAngle == 180 || horizonAngle == 270) ? horizonAngle : 90
            }
            #else
            let horizonAngle = rotationCoordinator.videoRotationAngleForHorizonLevelCapture
            portraitAngle = (horizonAngle == 0 || horizonAngle == 90 || horizonAngle == 180 || horizonAngle == 270) ? horizonAngle : 90
            #endif

            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard captureSession.canAddInput(input) else {
                    captureSession.commitConfiguration()
                    Task { @MainActor [weak self] in
                        self?.isConfiguring = false
                        self?.isConfigured = false
                        self?.isReady = false
                        self?.errorMessage = "Unable to attach camera input."
                    }
                    return
                }
                captureSession.addInput(input)

                let videoOutput = AVCaptureVideoDataOutput()
                videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                videoOutput.alwaysDiscardsLateVideoFrames = true
                videoOutput.setSampleBufferDelegate(videoDelegate, queue: vQueue)
                guard captureSession.canAddOutput(videoOutput) else {
                    captureSession.commitConfiguration()
                    Task { @MainActor [weak self] in
                        self?.isConfiguring = false
                        self?.isConfigured = false
                        self?.isReady = false
                        self?.errorMessage = "Unable to attach video preview output."
                    }
                    return
                }
                captureSession.addOutput(videoOutput)
                if let conn = videoOutput.connection(with: .video) {
                    if conn.isVideoRotationAngleSupported(portraitAngle) {
                        conn.videoRotationAngle = portraitAngle
                    } else if conn.isVideoRotationAngleSupported(90) {
                        conn.videoRotationAngle = 90
                    }
                    if conn.isVideoMirroringSupported {
                        conn.automaticallyAdjustsVideoMirroring = false
                        conn.isVideoMirrored = (targetPosition == .front)
                    }
                    if conn.isVideoStabilizationSupported {
                        conn.preferredVideoStabilizationMode = .auto
                    }
                }

                // Keep mic detached in photo mode so background music (Spotify/Apple Music) never pauses.
                Self.configureMixableAudioSession()
                let micAuthorized = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

                guard captureSession.canAddOutput(outputPhoto) else {
                    captureSession.commitConfiguration()
                    Task { @MainActor [weak self] in
                        self?.isConfiguring = false
                        self?.isConfigured = false
                        self?.isReady = false
                        self?.errorMessage = "Unable to attach photo capture output."
                    }
                    return
                }
                if captureSession.canAddOutput(outputPhoto) {
                    captureSession.addOutput(outputPhoto)
                    outputPhoto.maxPhotoQualityPrioritization = .quality
                    if outputPhoto.isAppleProRAWSupported {
                        outputPhoto.isAppleProRAWEnabled = true
                    }
                    if outputPhoto.isContentAwareDistortionCorrectionSupported {
                        outputPhoto.isContentAwareDistortionCorrectionEnabled = true
                    }
                    if outputPhoto.isZeroShutterLagSupported {
                        outputPhoto.isZeroShutterLagEnabled = true
                    }
                    if outputPhoto.isResponsiveCaptureSupported {
                        outputPhoto.isResponsiveCaptureEnabled = true
                    }
                    if outputPhoto.isAutoDeferredPhotoDeliverySupported {
                        outputPhoto.isAutoDeferredPhotoDeliveryEnabled = false
                    }
                    if let photoConn = outputPhoto.connection(with: .video) {
                        if photoConn.isVideoRotationAngleSupported(portraitAngle) {
                            photoConn.videoRotationAngle = portraitAngle
                        } else if photoConn.isVideoRotationAngleSupported(90) {
                            photoConn.videoRotationAngle = 90
                        }
                        if photoConn.isVideoMirroringSupported {
                            photoConn.automaticallyAdjustsVideoMirroring = false
                            photoConn.isVideoMirrored = (targetPosition == .front) && mirrorFront
                        }
                    }
                    cameraLogger.info("Camera configured pos=\(targetPosition == .front ? "front" : "back", privacy: .public) portraitAngle=\(portraitAngle, privacy: .public) proRAW=\(outputPhoto.isAppleProRAWEnabled, privacy: .public)")
                    if let maxDims = device.activeFormat.supportedMaxPhotoDimensions.max(by: {
                        Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
                    }) {
                        outputPhoto.maxPhotoDimensions = maxDims
                    }
                }
                captureSession.commitConfiguration()

                let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
                    || device.deviceType == .builtInTripleCamera
                    || device.deviceType == .builtInDualWideCamera
                let switchFactors = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat($0.doubleValue) }
                let caps = ZoomDeviceCapabilities(
                    hasUltraWide: hasUltraWide,
                    switchOverFactors: switchFactors,
                    minFactor: device.minAvailableVideoZoomFactor,
                    maxFactor: device.maxAvailableVideoZoomFactor
                )

                let initialZoom: ZoomPreset = caps.hasUltraWide ? .zeroPointFive : .one
                var appliedDisplayZoom = ZoomMath.displayZoom(
                    for: ZoomMath.rawVideoZoomFactor(for: initialZoom.rawValue, capabilities: caps),
                    capabilities: caps
                )
                do {
                    try device.lockForConfiguration()
                    defer { device.unlockForConfiguration() }
                    let rawTarget = ZoomMath.rawVideoZoomFactor(for: initialZoom.rawValue, capabilities: caps)
                    let clampedRaw = min(max(rawTarget, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
                    device.videoZoomFactor = clampedRaw
                    appliedDisplayZoom = ZoomMath.displayZoom(for: clampedRaw, capabilities: caps)
                } catch {
                    // Continue with default zoom if initial lock fails transiently
                }

                let rawFormats = outputPhoto.availableRawPhotoPixelFormatTypes
                let hasRawSupport = !rawFormats.isEmpty
                let hasProRAW = outputPhoto.isAppleProRAWEnabled
                    && rawFormats.contains(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) })
                let hasBayerRAW = rawFormats.contains(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) })
                let fmtMinISO = device.activeFormat.minISO
                let fmtMaxISO = device.activeFormat.maxISO
                let fmtMinSecs = max(1.0 / 8000.0, CMTimeGetSeconds(device.activeFormat.minExposureDuration))
                let fmtMaxSecs = min(1.0, CMTimeGetSeconds(device.activeFormat.maxExposureDuration))
                captureSession.startRunning()

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isConfiguring = false
                    guard self.sessionGeneration == gen else {
                        self.isReady = false
                        self.isConfigured = false
                        if self.pendingRestart {
                            self.pendingRestart = false
                            self.configureAndStartSession()
                        } else {
                            self.sessionQueue.async {
                                if captureSession.isRunning {
                                    captureSession.stopRunning()
                                }
                            }
                        }
                        return
                    }
                    self.activeDevice = device
                    self.rotationCoordinator = rotationCoordinator
                    self.videoDataOutput = videoOutput
                    self.audioDataOutput = nil
                    self.capabilities = caps
                    self.activeZoom = initialZoom
                    self.activeDisplayZoom = appliedDisplayZoom
                    self.hasAudioOutput = micAuthorized
                    self.supportsRAW = hasRawSupport
                    self.cachedHasProRAW = hasProRAW
                    self.cachedHasBayerRAW = hasBayerRAW
                    self.minSupportedISO = fmtMinISO
                    self.maxSupportedISO = max(fmtMinISO + 1, fmtMaxISO)
                    self.minSupportedShutterSeconds = fmtMinSecs
                    self.maxSupportedShutterSeconds = max(fmtMinSecs, fmtMaxSecs)
                    self.isManualExposureActive = false
                    self.isConfigured = true
                    self.isReady = captureSession.isRunning
                    if self.isContinuousTorchOn && targetPosition == .back {
                        self.syncContinuousTorch()
                    }
                    if self.pendingRestart {
                        self.pendingRestart = false
                        self.configureAndStartSession()
                    }
                }
            } catch {
                captureSession.commitConfiguration()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isConfiguring = false
                    if self.pendingRestart {
                        self.pendingRestart = false
                        self.configureAndStartSession()
                    } else if self.sessionGeneration == gen {
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }

    private func syncContinuousTorch() {
        guard let device = activeDevice else { return }
        let enable = isContinuousTorchOn && cameraPosition == .back
        sessionQueue.async {
            Self.setTorch(enabled: enable, on: device)
        }
    }

    private nonisolated static func setTorch(enabled: Bool, on device: AVCaptureDevice) {
        guard device.hasTorch, device.isTorchAvailable else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if enabled {
                try device.setTorchModeOn(level: 0.75)
            } else {
                device.torchMode = .off
            }
        } catch {
            // Ignore transient torch lock failures
        }
    }

    private nonisolated static func configureMixableAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        } catch {
            // Best-effort so background Spotify/Apple Music playback continues alongside camera preview
        }
    }

    private nonisolated static func attachAudio(
        to captureSession: AVCaptureSession,
        relay: VideoFrameRelay,
        queue: DispatchQueue
    ) -> Bool {
        guard let audioDevice = AVCaptureDevice.default(for: .audio),
              let audioInput = try? AVCaptureDeviceInput(device: audioDevice) else {
            return false
        }
        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }
        guard captureSession.canAddInput(audioInput) else {
            return false
        }
        captureSession.addInput(audioInput)
        let audioOutput = AVCaptureAudioDataOutput()
        audioOutput.setSampleBufferDelegate(relay, queue: queue)
        guard captureSession.canAddOutput(audioOutput) else {
            captureSession.removeInput(audioInput)
            return false
        }
        captureSession.addOutput(audioOutput)
        return true
    }

    private nonisolated static func detachAudio(from captureSession: AVCaptureSession) {
        let audioInputs = captureSession.inputs.compactMap { $0 as? AVCaptureDeviceInput }.filter {
            $0.device.hasMediaType(.audio)
        }
        let audioOutputs = captureSession.outputs.compactMap { $0 as? AVCaptureAudioDataOutput }
        guard !audioInputs.isEmpty || !audioOutputs.isEmpty else { return }
        captureSession.beginConfiguration()
        for input in audioInputs {
            captureSession.removeInput(input)
        }
        for output in audioOutputs {
            output.setSampleBufferDelegate(nil, queue: nil)
            captureSession.removeOutput(output)
        }
        captureSession.commitConfiguration()
    }

    private nonisolated static func beginExclusiveRecordingAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [.defaultToSpeaker]
            )
            try? audioSession.setPreferredSampleRate(48_000)
            try? audioSession.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try audioSession.setActive(true, options: [])
        } catch {
            // Best-effort interruption of background music during active video recording
        }
    }

    private nonisolated static func endExclusiveRecordingAudioSession() {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            cameraLogger.debug("Audio session deactivation returned error: \(error.localizedDescription, privacy: .public)")
        }
        do {
            try audioSession.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        } catch {
            cameraLogger.debug("Audio session category restore failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
