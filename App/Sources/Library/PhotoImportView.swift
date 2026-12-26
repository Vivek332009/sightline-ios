import CoreImage
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import VivekcamCore

/// Dedicated Camera Roll wide-photo importer supporting `✨` AI scan, manual framing, film looks, and Save Copy.
public struct PhotoImportView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var pickerItem: PhotosPickerItem?
    @State private var uprightCGImage: CGImage?
    @State private var sourceMetadata: PhotoMetadataBox?
    @State private var previewCGImage: CGImage?
    @State private var loadGeneration: UInt64 = 0
    @State private var renderedPreview: UIImage?
    @State private var framingState = FramingState()
    @State private var scanCache = ScanCache()
    @State private var scanner = SceneScanner()

    @State private var selectedPreset: FilmPreset = .clean
    @State private var grainEnabled = false
    @State private var halationEnabled = false
    @State private var isScanning = false
    @State private var isSaving = false
    @State private var isExportingReel = false
    @State private var isLoadingPhoto = false
    @State private var savedBanner: String?
    @State private var previewTask: Task<Void, Never>?
    @State private var bannerTask: Task<Void, Never>?

    private let initialItem: PhotosPickerItem?
    private let pipeline = FilmLookPipeline.shared
    private let ciContext = FilmLookPipeline.sharedContext
    private let frameYellow = EditorialPalette.frameYellow

    public init(initialItem: PhotosPickerItem? = nil) {
        self.initialItem = initialItem
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 12) {
                importHeader
                    .padding(.horizontal, 18)
                    .padding(.top, 10)

                if let preview = renderedPreview {
                    canvasSection(preview: preview)

                    if framingState.phase != .idle,
                       let cand = scanCache.activeCandidate {
                        Text("\(cand.detailTip) · Pick \(scanCache.activeIndex + 1)/\(max(1, scanCache.candidates.count))")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(frameYellow)
                            .lineLimit(1)
                    } else {
                        Text(isScanning ? "Analyzing faces, subjects & light…" : (framingState.guidanceText ?? "Locked · Save or tap ✕ to reset"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(frameYellow)
                            .lineLimit(1)
                    }

                    filmPresetStrip

                    actionBar
                } else if isLoadingPhoto {
                    Spacer()
                    ProgressView()
                        .tint(frameYellow)
                    Text("Loading photo…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                } else {
                    Spacer()
                    emptyPickerCard
                    Spacer()
                }

                if let savedBanner {
                    Text(savedBanner)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(frameYellow, in: Capsule())
                }
            }
            .padding(.bottom, 16)
        }
        .preferredColorScheme(.dark)
        .task {
            if let initialItem, pickerItem == nil {
                pickerItem = initialItem
                await loadPhoto(from: initialItem)
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadPhoto(from: newItem) }
        }
        .onChange(of: framingState.phase.lockedRect) { _, _ in
            updatePreview()
        }
        .onChange(of: selectedPreset) { _, _ in updatePreview() }
        .onChange(of: grainEnabled) { _, _ in updatePreview() }
        .onChange(of: halationEnabled) { _, _ in updatePreview() }
    }

    private var importHeader: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Text("Close")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)

            Spacer()

            Text("IMPORT PHOTO")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1.8)
                .foregroundStyle(.white.opacity(0.75))

            Spacer()

            HStack(spacing: 12) {
                Button {
                    framingState.setAspect(framingState.aspect.next)
                    scanCache.invalidate()
                } label: {
                    Text(framingState.aspect.label)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(frameYellow)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyPickerCard: some View {
        PhotosPicker(selection: $pickerItem, matching: .images) {
            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(frameYellow.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        .frame(width: 84, height: 104)

                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(frameYellow)
                }

                Text("Select a Photo")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)

                Text("Choose from Library")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(frameYellow, in: Capsule())
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 36)
            .frame(maxWidth: 320)
            .background(Color(white: 0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func canvasSection(preview: UIImage) -> some View {
        let isLocked = framingState.phase.lockedRect != nil
        return ZStack {
            Group {
                if isLocked {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()

            if framingState.phase == .idle {
                AspectGuideOverlay(aspect: framingState.aspect)
            }

            if !isLocked {
                GridOverlayView()
            }

            ScanSweepOverlayView(isScanning: isScanning)

            FramingOverlayView(
                framingState: $framingState,
                showLockGuide: false,
                aiBadgeText: activeAIBadgeText
            )
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .background(Color.black)
        .clipped()
    }

    private var filmPresetStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FilmPreset.allCases) { preset in
                    let active = selectedPreset == preset
                    Button {
                        selectedPreset = preset
                    } label: {
                        Text(preset.displayName)
                            .font(.system(size: 12, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? .black : .white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? frameYellow : Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    grainEnabled.toggle()
                } label: {
                    Text("Grain")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(grainEnabled ? .black : .white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(grainEnabled ? frameYellow : Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    halationEnabled.toggle()
                } label: {
                    Text("Halation")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(halationEnabled ? .black : .white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(halationEnabled ? frameYellow : Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button {
                Task { await scanImportedPhoto() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                    Text(framingState.phase == .idle ? "Scan" : (scanCache.candidates.count > 1 ? "Next \(scanCache.activeIndex + 1)/\(scanCache.candidates.count)" : "Next"))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(frameYellow)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isScanning)

            Button {
                Task { await saveCopy() }
            } label: {
                Text(isSaving ? "Saving…" : "Save")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isSaving)

            if let lockedRect = framingState.phase.lockedRect {
                Button {
                    Task { await exportRevealVideo(lockedRect: lockedRect) }
                } label: {
                    Image(systemName: isExportingReel ? "hourglass" : "film")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 40, height: 40)
                        .background(frameYellow, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isExportingReel)

                Button {
                    framingState.reset()
                    scanCache.invalidate()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func loadPhoto(from item: PhotosPickerItem) async {
        loadGeneration &+= 1
        let gen = loadGeneration
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            showImportBanner("Could not load photo")
            return
        }

        let decoded: (CGImage, CGImage, PhotoMetadataBox?)? = await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let rawCG = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let rawOrientation = (props?[kCGImagePropertyOrientation] as? UInt32)
                .flatMap { CGImagePropertyOrientation(rawValue: $0) } ?? .up
            let normalized = FilmLookPipeline.orientedCGImage(from: rawCG, orientation: rawOrientation) ?? rawCG
            let visibleThreeFour = FilmLookPipeline.aspectFilledCGImage(normalized, aspect: 3.0 / 4.0) ?? normalized
            let preview = FilmLookPipeline.downscaledCGImage(visibleThreeFour, maxDimension: 1400) ?? visibleThreeFour
            let box = props.map { PhotoMetadataBox($0) }
            return (visibleThreeFour, preview, box)
        }.value

        guard loadGeneration == gen else { return }
        guard let (visibleThreeFour, preview, box) = decoded else {
            showImportBanner("Unsupported image format")
            return
        }
        uprightCGImage = visibleThreeFour
        sourceMetadata = box
        previewCGImage = preview
        framingState.reset()
        scanCache.invalidate()
        savedBanner = nil
        updatePreview()
    }

    private func scanImportedPhoto() async {
        guard let uprightCGImage, !isScanning else { return }
        let scanAspect = framingState.aspect
        let gen = loadGeneration

        if scanCache.isEmpty {
            isScanning = true
            defer { isScanning = false }
            if let candidates = try? await scanner.scan(
                cgImage: uprightCGImage,
                aspect: scanAspect,
                containerAspect: 3.0 / 4.0,
                maxCount: 3
            ) {
                guard loadGeneration == gen, framingState.aspect == scanAspect else { return }
                scanCache.store(candidates)
            }
        }
        guard loadGeneration == gen, framingState.aspect == scanAspect else { return }
        if let rect = scanCache.nextCandidate() {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            framingState.applyScanCandidate(rect)
        }
    }

    private var activeAIBadgeText: String? {
        guard framingState.phase != .idle,
              let cand = scanCache.activeCandidate else {
            return nil
        }
        if cand.confidencePercent > 0 {
            let isTop = scanCache.activeIndex == 0
            return isTop ? "✦ \(cand.label.uppercased()) · BEST MATCH" : "✦ \(cand.label.uppercased())"
        }
        return "✦ SUGGESTED FRAME"
    }

    private func showImportBanner(_ text: String) {
        savedBanner = text
        bannerTask?.cancel()
        bannerTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            savedBanner = nil
        }
    }

    private func updatePreview() {
        guard let source = previewCGImage ?? uprightCGImage else { return }
        let locked = framingState.phase.lockedRect
        let aspect = framingState.aspect
        let preset = selectedPreset
        let grain = grainEnabled
        let halation = halationEnabled
        let pipe = pipeline
        let ctx = ciContext

        previewTask?.cancel()
        previewTask = Task {
            let rendered: UIImage? = await Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled else { return nil }
                return Self.renderCGImage(
                    source,
                    lockedRect: locked,
                    aspect: aspect,
                    preset: preset,
                    grain: grain,
                    halation: halation,
                    forExport: false,
                    pipeline: pipe,
                    ciContext: ctx
                ).map { UIImage(cgImage: $0) }
            }.value
            guard !Task.isCancelled, let rendered else { return }
            renderedPreview = rendered
        }
    }

    private nonisolated static func renderCGImage(
        _ cgImage: CGImage,
        lockedRect: CGRect?,
        aspect: AspectPreset,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool,
        forExport: Bool,
        pipeline: FilmLookPipeline,
        ciContext: CIContext
    ) -> CGImage? {
        let cropToApply: CGRect?
        if let lockedRect {
            cropToApply = lockedRect
        } else if forExport && aspect != .threeFour {
            cropToApply = CropGeometry.centerCropRect(for: aspect, containerAspect: 3.0 / 4.0)
        } else {
            cropToApply = nil
        }

        // Lossless direct CGImage crop when Clean + no grain/halation
        if preset == .clean && !grain && !halation {
            if let cropToApply {
                return FilmLookPipeline.cropCGImage(
                    cgImage,
                    normalizedCrop: cropToApply,
                    viewfinderAspect: 3.0 / 4.0
                )
            }
            return cgImage
        }

        let baseCI = CIImage(cgImage: cgImage)
        let output = pipeline.apply(
            to: baseCI,
            preset: preset,
            grainEnabled: grain,
            halationEnabled: halation,
            normalizedCrop: cropToApply,
            viewfinderAspect: 3.0 / 4.0
        )
        let targetSpace = FilmLookPipeline.rgbOutputColorSpace(for: cgImage)
        return ciContext.createCGImage(
            output,
            from: output.extent,
            format: .RGBA8,
            colorSpace: targetSpace
        )
    }

    private func saveCopy() async {
        guard let uprightCGImage, !isSaving else { return }
        isSaving = true
        savedBanner = nil
        defer { isSaving = false }

        let locked = framingState.phase.lockedRect
        let aspect = framingState.aspect
        let preset = selectedPreset
        let grain = grainEnabled
        let halation = halationEnabled
        let pipe = pipeline

        let renderTask = Task.detached(priority: .userInitiated) {
            return Self.renderCGImage(
                uprightCGImage,
                lockedRect: locked,
                aspect: aspect,
                preset: preset,
                grain: grain,
                halation: halation,
                forExport: true,
                pipeline: pipe,
                ciContext: FilmLookPipeline.sharedContext
            )
        }
        guard let finalCG = await renderTask.value else {
            savedBanner = PhotoLibrarySaveError.encodingFailed.localizedDescription
            return
        }

        do {
            try await PhotoLibrarySaver.save(UIImage(cgImage: finalCG), metadata: sourceMetadata)
            savedBanner = "Saved copy to Photos"
        } catch {
            savedBanner = error.localizedDescription
        }
    }

    private func exportRevealVideo(lockedRect: CGRect) async {
        guard let uprightCGImage, !isExportingReel else { return }
        isExportingReel = true
        savedBanner = nil
        defer { isExportingReel = false }
        do {
            let url = try await RevealExporter.exportRevealVideo(
                wideCGImage: uprightCGImage,
                lockedRect: lockedRect,
                preset: selectedPreset,
                grain: grainEnabled,
                halation: halationEnabled
            )
            defer { try? FileManager.default.removeItem(at: url) }
            try await PhotoLibrarySaver.saveVideo(at: url)
            savedBanner = "Saved 3s Reveal Video to Photos"
        } catch {
            savedBanner = error.localizedDescription
        }
    }
}
