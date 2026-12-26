import CoreImage
import MetalKit
import SwiftUI
import VivekcamCore

private final class PreviewRenderConfig: @unchecked Sendable {
    private let lock = NSLock()
    private var targetCropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var preset: FilmPreset = .clean
    private var grainEnabled = false
    private var halationEnabled = false

    func update(targetCrop: CGRect, preset: FilmPreset, grain: Bool, halation: Bool) {
        lock.lock()
        self.targetCropRect = targetCrop
        self.preset = preset
        self.grainEnabled = grain
        self.halationEnabled = halation
        lock.unlock()
    }

    func snapshot() -> (CGRect, FilmPreset, Bool, Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (targetCropRect, preset, grainEnabled, halationEnabled)
    }
}

/// Metal-backed live viewfinder applying smooth off-center crop zoom and film looks at display rate.
public struct MetalPreviewView: UIViewRepresentable {
    public let cameraManager: CameraManager
    public let lockedRect: CGRect?
    public let preset: FilmPreset
    public let grainEnabled: Bool
    public let halationEnabled: Bool
    public let isPaused: Bool
    public let preferredFPS: Int

    public init(
        cameraManager: CameraManager,
        lockedRect: CGRect?,
        preset: FilmPreset,
        grainEnabled: Bool,
        halationEnabled: Bool,
        isPaused: Bool = false,
        preferredFPS: Int = 30
    ) {
        self.cameraManager = cameraManager
        self.lockedRect = lockedRect
        self.preset = preset
        self.grainEnabled = grainEnabled
        self.halationEnabled = halationEnabled
        self.isPaused = isPaused
        self.preferredFPS = preferredFPS
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(cameraManager: cameraManager)
    }

    public func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = context.coordinator.device
        mtkView.framebufferOnly = false
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.isPaused = isPaused
        mtkView.enableSetNeedsDisplay = false
        mtkView.preferredFramesPerSecond = preferredFPS
        mtkView.contentMode = .scaleAspectFill
        if let metalLayer = mtkView.layer as? CAMetalLayer {
            metalLayer.colorspace = context.coordinator.displayColorSpace
        }
        mtkView.delegate = context.coordinator
        return mtkView
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.isPaused = isPaused
        if uiView.preferredFramesPerSecond != preferredFPS {
            uiView.preferredFramesPerSecond = preferredFPS
        }
        context.coordinator.config.update(
            targetCrop: lockedRect ?? CGRect(x: 0, y: 0, width: 1, height: 1),
            preset: preset,
            grain: grainEnabled,
            halation: halationEnabled
        )
    }

    public final class Coordinator: NSObject, MTKViewDelegate, @unchecked Sendable {
        let device: MTLDevice?
        fileprivate let config = PreviewRenderConfig()
        private let commandQueue: MTLCommandQueue?
        private let ciContext: CIContext?
        fileprivate let displayColorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        private let cameraManager: CameraManager
        private let pipeline = FilmLookPipeline.shared
        private var currentCropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        private var lastRenderedSequence: UInt64?
        private var lastRenderedPreset: FilmPreset?
        private var lastRenderedGrain = false
        private var lastRenderedHalation = false

        init(cameraManager: CameraManager) {
            self.cameraManager = cameraManager
            let mtlDevice = MTLCreateSystemDefaultDevice()
            self.device = mtlDevice
            self.commandQueue = mtlDevice?.makeCommandQueue()
            if let mtlDevice {
                let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                let linearP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) ?? p3
                self.ciContext = CIContext(mtlDevice: mtlDevice, options: [
                    .cacheIntermediates: false,
                    .workingColorSpace: linearP3,
                    .outputColorSpace: p3
                ])
            } else {
                self.ciContext = nil
            }
        }

        public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        public func draw(in view: MTKView) {
            guard let (frame, frameSeq) = cameraManager.latestFrame(),
                  let commandQueue,
                  let ciContext else {
                return
            }

            let (targetCropRect, preset, grainEnabled, halationEnabled) = config.snapshot()

            // Smooth spring-like interpolation when locking or resetting framing box
            let cropDelta = max(
                abs(targetCropRect.origin.x - currentCropRect.origin.x),
                abs(targetCropRect.origin.y - currentCropRect.origin.y),
                abs(targetCropRect.width - currentCropRect.width),
                abs(targetCropRect.height - currentCropRect.height)
            )
            let isSettled = cropDelta < 0.0005
            if lastRenderedSequence == frameSeq
                && isSettled
                && lastRenderedPreset == preset
                && lastRenderedGrain == grainEnabled
                && lastRenderedHalation == halationEnabled {
                return
            }

            guard let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue.makeCommandBuffer() else {
                return
            }

            if isSettled {
                currentCropRect = targetCropRect
            } else {
                let ease: CGFloat = 0.22
                currentCropRect = CGRect(
                    x: currentCropRect.origin.x + (targetCropRect.origin.x - currentCropRect.origin.x) * ease,
                    y: currentCropRect.origin.y + (targetCropRect.origin.y - currentCropRect.origin.y) * ease,
                    width: currentCropRect.width + (targetCropRect.width - currentCropRect.width) * ease,
                    height: currentCropRect.height + (targetCropRect.height - currentCropRect.height) * ease
                )
            }

            let isDefaultCrop = abs(currentCropRect.minX) < 0.002
                && abs(currentCropRect.minY) < 0.002
                && abs(currentCropRect.width - 1.0) < 0.002
                && abs(currentCropRect.height - 1.0) < 0.002

            let graded = pipeline.apply(
                to: frame,
                preset: preset,
                grainEnabled: grainEnabled,
                halationEnabled: halationEnabled,
                normalizedCrop: isDefaultCrop ? nil : currentCropRect,
                viewfinderAspect: 3.0 / 4.0
            )

            let drawableSize = view.drawableSize
            guard drawableSize.width > 0, drawableSize.height > 0, graded.extent.width > 0, graded.extent.height > 0 else {
                return
            }

            let scaleX = drawableSize.width / graded.extent.width
            let scaleY = drawableSize.height / graded.extent.height
            let scale = isDefaultCrop ? max(scaleX, scaleY) : min(scaleX, scaleY)

            let translatedToOrigin = graded.transformed(
                by: CGAffineTransform(translationX: -graded.extent.minX, y: -graded.extent.minY)
            )
            let scaled = translatedToOrigin.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let dx = (drawableSize.width - scaled.extent.width) * 0.5
            let dy = (drawableSize.height - scaled.extent.height) * 0.5
            let canvasBounds = CGRect(origin: .zero, size: drawableSize)
            let blackBG = CIImage(color: .black).cropped(to: canvasBounds)
            let positioned = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy))
                .composited(over: blackBG)
                .cropped(to: canvasBounds)

            let destination = CIRenderDestination(
                width: Int(drawableSize.width),
                height: Int(drawableSize.height),
                pixelFormat: view.colorPixelFormat,
                commandBuffer: commandBuffer,
                mtlTextureProvider: { drawable.texture }
            )
            destination.colorSpace = displayColorSpace

            do {
                try ciContext.startTask(toRender: positioned, to: destination)
                commandBuffer.present(drawable)
                commandBuffer.commit()
                lastRenderedSequence = frameSeq
                lastRenderedPreset = preset
                lastRenderedGrain = grainEnabled
                lastRenderedHalation = halationEnabled
            } catch {
                // Skip single frame render errors cleanly
            }
        }
    }
}
