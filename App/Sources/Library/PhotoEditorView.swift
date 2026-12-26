import Observation
import SwiftUI
import UIKit
import VivekcamCore

public enum EditorTab: String, CaseIterable, Identifiable, Sendable {
    case looks = "Looks"
    case adjust = "Adjust"
    case effects = "Effects"
    case frames = "Frames"
    public var id: String { rawValue }
}

public enum GalleryFrameStyle: String, CaseIterable, Identifiable, Sendable {
    case none = "None"
    case white = "Gallery White"
    case obsidian = "Obsidian"
    case specs = "Specs Bar"
    public var id: String { rawValue }
}

@MainActor
@Observable
final class DarkroomEditClipboard {
    static let shared = DarkroomEditClipboard()

    struct Recipe: Equatable {
        let preset: FilmPreset
        let grainEnabled: Bool
        let halationEnabled: Bool
        let adjustments: FilmAdjustments
    }

    var recipe: Recipe?
}

/// Pro Darkroom Editor (`Looks | Adjust | Effects | Frames`) for newly captured or imported photos.
public struct PhotoEditorView: View {
    public let baseImage: UIImage
    public let wideImage: UIImage?
    public let lockedRect: CGRect?
    public let metadata: PhotoMetadataBox?
    public let initialPreset: FilmPreset
    public let initialGrain: Bool
    public let initialHalation: Bool

    @Environment(\.dismiss) private var dismiss

    @State private var activeTab: EditorTab = .looks
    @State private var preset: FilmPreset
    @State private var grainEnabled: Bool
    @State private var halationEnabled: Bool
    @State private var adjustments = FilmAdjustments.neutral
    @State private var frameStyle: GalleryFrameStyle = .none
    @State private var renderedPreview: UIImage?
    @State private var lookThumbnails: [FilmPreset: UIImage] = [:]
    @State private var isComparingOriginal = false
    @State private var isSplitCompare = false
    @State private var splitFraction: CGFloat = 0.5
    @State private var clipboard = DarkroomEditClipboard.shared
    @State private var isSaving = false
    @State private var isExportingReveal = false
    @State private var statusBanner: String?
    @State private var previewCGImage: CGImage?
    @State private var previewOriginalImage: UIImage?
    @State private var uprightCGImage: CGImage?
    @State private var previewTask: Task<Void, Never>?
    @State private var bannerTask: Task<Void, Never>?

    private let pipeline = FilmLookPipeline.shared
    private let frameYellow = Color(red: 1.0, green: 212.0 / 255.0, blue: 59.0 / 255.0)

    public init(
        baseImage: UIImage,
        wideImage: UIImage? = nil,
        lockedRect: CGRect? = nil,
        metadata: PhotoMetadataBox? = nil,
        initialPreset: FilmPreset = .clean,
        initialGrain: Bool = false,
        initialHalation: Bool = false
    ) {
        self.baseImage = baseImage
        self.wideImage = wideImage
        self.lockedRect = lockedRect
        self.metadata = metadata
        self.initialPreset = initialPreset
        self.initialGrain = initialGrain
        self.initialHalation = initialHalation
        _preset = State(initialValue: initialPreset)
        _grainEnabled = State(initialValue: initialGrain)
        _halationEnabled = State(initialValue: initialHalation)
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.04, green: 0.04, blue: 0.05).ignoresSafeArea()

                VStack(spacing: 12) {
                    photoStage
                        .frame(maxHeight: .infinity)

                    if let statusBanner {
                        Text(statusBanner)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(frameYellow, in: Capsule())
                    }

                    tabBar

                    controlsDeck
                        .frame(height: 152)
                }
                .padding(.bottom, 10)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white.opacity(0.85))
                }
                ToolbarItem(placement: .principal) {
                    Text(isComparingOriginal ? "ORIGINAL" : "DARKROOM")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(isComparingOriginal ? frameYellow : .white.opacity(0.7))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                isSplitCompare.toggle()
                                if isSplitCompare {
                                    frameStyle = .none
                                    isComparingOriginal = false
                                }
                            }
                        } label: {
                            Image(systemName: "rectangle.split.2x1")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isSplitCompare ? frameYellow : .white)
                        }
                        .accessibilityLabel("Compare Split")

                        Button {
                            clipboard.recipe = DarkroomEditClipboard.Recipe(
                                preset: preset,
                                grainEnabled: grainEnabled,
                                halationEnabled: halationEnabled,
                                adjustments: adjustments
                            )
                            showStatus("Look copied")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("Copy Look")

                        if let recipe = clipboard.recipe {
                            Button {
                                preset = recipe.preset
                                grainEnabled = recipe.grainEnabled
                                halationEnabled = recipe.halationEnabled
                                adjustments = recipe.adjustments
                                showStatus("Pasted Look")
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(frameYellow)
                            }
                            .accessibilityLabel("Paste Look")
                        }

                        if lockedRect != nil, wideImage != nil {
                            Button {
                                Task { await exportReveal() }
                            } label: {
                                Image(systemName: "film")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .accessibilityLabel("Export Reveal")
                            .disabled(isExportingReveal)
                        }

                        Button {
                            Task { await saveFinalCopy() }
                        } label: {
                            Label(isSaving ? "Saving…" : "Save", systemImage: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(frameYellow, in: Capsule())
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .task {
                if uprightCGImage == nil {
                    let sourceImage = baseImage
                    let (oriented, previewCG, previewUI) = await Task.detached(priority: .userInitiated) {
                        let oriented = Self.orientedCG(from: sourceImage)
                        let preview = oriented.flatMap { FilmLookPipeline.downscaledCGImage($0, maxDimension: 1200) ?? $0 }
                        let previewUI = preview.map { UIImage(cgImage: $0) }
                        return (oriented, preview, previewUI)
                    }.value
                    uprightCGImage = oriented
                    previewCGImage = previewCG
                    previewOriginalImage = previewUI
                }
                async let thumbs: Void = buildLookThumbnails()
                async let prev: Void = refreshPreview()
                _ = await (thumbs, prev)
            }
            .onChange(of: preset) { _, _ in schedulePreviewRefresh() }
            .onChange(of: grainEnabled) { _, _ in schedulePreviewRefresh() }
            .onChange(of: halationEnabled) { _, _ in schedulePreviewRefresh() }
            .onChange(of: adjustments) { _, _ in schedulePreviewRefresh() }
            .onDisappear {
                previewTask?.cancel()
                bannerTask?.cancel()
            }
        }
    }

    private var photoStage: some View {
        let originalDisplay = previewOriginalImage ?? baseImage
        let editedImage = renderedPreview ?? originalDisplay
        let displayImage = isComparingOriginal ? originalDisplay : editedImage

        return Group {
            if isSplitCompare && frameStyle == .none {
                splitCompareStage(originalImage: originalDisplay, editedImage: editedImage)
            } else if frameStyle == .none {
                Image(uiImage: displayImage)
                    .resizable()
                    .scaledToFit()
                    .onLongPressGesture(minimumDuration: 0.12, pressing: { pressing in
                        isComparingOriginal = pressing
                    }, perform: {})
            } else {
                let bgColor: Color = (frameStyle == .obsidian) ? Color(white: 0.08) : .white
                let textColor: Color = (frameStyle == .obsidian) ? .white.opacity(0.75) : .black.opacity(0.75)

                VStack(spacing: 10) {
                    Image(uiImage: displayImage)
                        .resizable()
                        .scaledToFit()
                    HStack {
                        Text(frameStyle == .specs ? Self.formattedSpecsLine(from: metadata) : "SIGHTLINE")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(frameStyle == .specs ? 1.0 : 2.0)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer()
                        Text(preset.displayName.uppercased())
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                    }
                    .foregroundStyle(textColor)
                }
                .padding(frameStyle == .specs ? 14 : 16)
                .background(bgColor)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 12)
                .onLongPressGesture(minimumDuration: 0.12, pressing: { pressing in
                    isComparingOriginal = pressing
                }, perform: {})
            }
        }
        .padding(.horizontal, 16)
    }

    private func splitCompareStage(originalImage: UIImage, editedImage: UIImage) -> some View {
        Image(uiImage: editedImage)
            .resizable()
            .scaledToFit()
            .overlay {
                GeometryReader { geo in
                    let x = max(24, min(geo.size.width - 24, geo.size.width * splitFraction))
                    ZStack(alignment: .leading) {
                        Image(uiImage: originalImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .mask(alignment: .leading) {
                                Rectangle()
                                    .frame(width: x, height: geo.size.height)
                            }

                        Rectangle()
                            .fill(Color.white.opacity(0.95))
                            .frame(width: 2, height: geo.size.height)
                            .offset(x: x - 1)

                        Circle()
                            .fill(Color.black.opacity(0.75))
                            .frame(width: 30, height: 30)
                            .overlay(
                                Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                            )
                            .overlay(
                                Image(systemName: "arrow.left.and.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            )
                            .position(x: x, y: geo.size.height * 0.5)

                        HStack {
                            Text("RAW")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.62), in: Capsule())

                            Spacer()

                            Text(preset.displayName.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(frameYellow.opacity(0.95), in: Capsule())
                        }
                        .padding(10)
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                splitFraction = max(0.08, min(0.92, value.location.x / max(geo.size.width, 1)))
                            }
                    )
                }
            }
    }

    private var tabBar: some View {
        HStack(spacing: 22) {
            ForEach(EditorTab.allCases) { tab in
                let active = activeTab == tab
                Button {
                    activeTab = tab
                } label: {
                    VStack(spacing: 5) {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? frameYellow : .white.opacity(0.55))
                        Capsule()
                            .fill(active ? frameYellow : Color.clear)
                            .frame(width: 18, height: 2.5)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var controlsDeck: some View {
        switch activeTab {
        case .looks:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(FilmPreset.allCases) { item in
                        let selected = preset == item
                        Button {
                            preset = item
                        } label: {
                            VStack(spacing: 6) {
                                Group {
                                    if let thumb = lookThumbnails[item] {
                                        Image(uiImage: thumb)
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Color.white.opacity(0.1)
                                    }
                                }
                                .frame(width: 64, height: 82)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? frameYellow : Color.white.opacity(0.16), lineWidth: selected ? 2.5 : 1)
                                )

                                Text(item.displayName)
                                    .font(.system(size: 10, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? frameYellow : .white.opacity(0.75))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }

        case .adjust:
            ScrollView {
                VStack(spacing: 10) {
                    if !adjustments.isNeutral {
                        HStack {
                            Spacer()
                            Button("Reset Adjust") {
                                adjustments = .neutral
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(frameYellow)
                        }
                    }
                    EditorSlider(title: "Exposure", value: $adjustments.exposureEV, range: -1.5...1.5, accent: frameYellow)
                    EditorSlider(title: "Contrast", value: $adjustments.contrast, range: 0.75...1.35, accent: frameYellow)
                    EditorSlider(title: "Warmth", value: $adjustments.warmth, range: -1.0...1.0, accent: frameYellow)
                    EditorSlider(title: "Highlights", value: $adjustments.highlights, range: 0.4...1.2, accent: frameYellow)
                    EditorSlider(title: "Shadows", value: $adjustments.shadows, range: -0.4...0.6, accent: frameYellow)
                }
                .padding(.horizontal, 20)
            }

        case .effects:
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    EffectToggleTile(title: "Film Grain", icon: "circle.dotted", isOn: $grainEnabled, accent: frameYellow)
                    EffectToggleTile(title: "Halation", icon: "sun.dust", isOn: $halationEnabled, accent: frameYellow)
                }
                EditorSlider(title: "Vignette", value: $adjustments.vignette, range: 0.0...1.0, accent: frameYellow)
            }
            .padding(.horizontal, 20)

        case .frames:
            HStack(spacing: 12) {
                ForEach(GalleryFrameStyle.allCases) { style in
                    let active = frameStyle == style
                    Button {
                        frameStyle = style
                    } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(style == .obsidian ? Color(white: 0.14) : (style == .none ? Color.white.opacity(0.08) : Color.white))
                                    .frame(width: 68, height: 68)
                                if style == .specs {
                                    VStack(spacing: 2) {
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(Color.black.opacity(0.18))
                                            .frame(width: 52, height: 42)
                                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                                            .fill(Color.black.opacity(0.65))
                                            .frame(width: 44, height: 4)
                                    }
                                    .padding(.bottom, 7)
                                }
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(active ? frameYellow : Color.white.opacity(0.2), lineWidth: active ? 2.5 : 1)
                            )
                            Text(style.rawValue)
                                .font(.system(size: 11, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? frameYellow : .white.opacity(0.8))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func schedulePreviewRefresh() {
        previewTask?.cancel()
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(35))
            guard !Task.isCancelled else { return }
            await refreshPreview()
        }
    }

    private func showStatus(_ message: String) {
        statusBanner = message
        bannerTask?.cancel()
        bannerTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            statusBanner = nil
        }
    }

    private nonisolated static func orientedCG(from image: UIImage) -> CGImage? {
        guard let cg = image.cgImage else { return nil }
        let orientation: CGImagePropertyOrientation
        switch image.imageOrientation {
        case .up: orientation = .up
        case .down: orientation = .down
        case .left: orientation = .left
        case .right: orientation = .right
        case .upMirrored: orientation = .upMirrored
        case .downMirrored: orientation = .downMirrored
        case .leftMirrored: orientation = .leftMirrored
        case .rightMirrored: orientation = .rightMirrored
        @unknown default: orientation = .up
        }
        return FilmLookPipeline.orientedCGImage(from: cg, orientation: orientation) ?? cg
    }

    private func buildLookThumbnails() async {
        guard let cg = uprightCGImage ?? Self.orientedCG(from: baseImage) else { return }
        let thumbCG = FilmLookPipeline.downscaledCGImage(cg, maxDimension: 180) ?? cg
        let pipelineCopy = pipeline

        let generated: [FilmPreset: UIImage] = await Task.detached(priority: .utility) {
            let ctx = FilmLookPipeline.sharedContext
            var map: [FilmPreset: UIImage] = [:]
            let ci = CIImage(cgImage: thumbCG)
            let space = FilmLookPipeline.rgbOutputColorSpace(for: thumbCG)
            for item in FilmPreset.allCases {
                let out = pipelineCopy.apply(
                    to: ci,
                    preset: item,
                    grainEnabled: false,
                    halationEnabled: false,
                    normalizedCrop: nil,
                    viewfinderAspect: 3.0 / 4.0
                )
                if let outCG = ctx.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: space) {
                    map[item] = UIImage(cgImage: outCG)
                }
            }
            return map
        }.value
        lookThumbnails = generated
    }

    private func refreshPreview() async {
        guard let previewCG = previewCGImage ?? uprightCGImage ?? Self.orientedCG(from: baseImage) else { return }
        let pipelineCopy = pipeline
        let currentPreset = preset
        let g = grainEnabled
        let h = halationEnabled
        let adj = adjustments

        let result: UIImage? = await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil }
            let ctx = FilmLookPipeline.sharedContext
            let ci = CIImage(cgImage: previewCG)
            let out = pipelineCopy.apply(
                to: ci,
                preset: currentPreset,
                grainEnabled: g,
                halationEnabled: h,
                adjustments: adj,
                normalizedCrop: nil,
                viewfinderAspect: 3.0 / 4.0
            )
            guard !Task.isCancelled else { return nil }
            let space = FilmLookPipeline.rgbOutputColorSpace(for: previewCG)
            guard let outCG = ctx.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: space) else {
                return nil
            }
            return UIImage(cgImage: outCG)
        }.value
        if let result, !Task.isCancelled {
            renderedPreview = result
        }
    }

    private func saveFinalCopy() async {
        let fallbackImage = baseImage
        let cg: CGImage?
        if let uprightCGImage {
            cg = uprightCGImage
        } else {
            cg = await Task.detached(priority: .userInitiated) {
                Self.orientedCG(from: fallbackImage)
            }.value
        }
        guard let cg else { return }
        isSaving = true
        defer { isSaving = false }

        let rendered = await Self.renderFinalImage(
            cg: cg,
            pipeline: pipeline,
            preset: preset,
            grain: grainEnabled,
            halation: halationEnabled,
            adjustments: adjustments,
            frame: frameStyle,
            metadata: metadata
        )

        guard let finalUI = rendered else {
            showStatus("Render failed")
            return
        }
        do {
            try await PhotoLibrarySaver.save(finalUI, metadata: metadata)
            showStatus("Saved to Photos")
        } catch {
            showStatus(error.localizedDescription)
        }
    }

    private nonisolated static func renderFinalImage(
        cg: CGImage,
        pipeline: FilmLookPipeline,
        preset: FilmPreset,
        grain: Bool,
        halation: Bool,
        adjustments: FilmAdjustments,
        frame: GalleryFrameStyle,
        metadata: PhotoMetadataBox?
    ) async -> UIImage? {
        let ctx = FilmLookPipeline.sharedContext
        let ci = CIImage(cgImage: cg)
        let out = pipeline.apply(
            to: ci,
            preset: preset,
            grainEnabled: grain,
            halationEnabled: halation,
            adjustments: adjustments,
            normalizedCrop: nil,
            viewfinderAspect: 3.0 / 4.0
        )
        let space = FilmLookPipeline.rgbOutputColorSpace(for: cg)
        guard let outCG = ctx.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: space) else {
            return nil
        }
        let gradedUI = UIImage(cgImage: outCG)
        if frame == .none {
            return gradedUI
        }
        return renderGalleryFrame(image: gradedUI, style: frame, presetName: preset.displayName, metadata: metadata)
    }

    private func exportReveal() async {
        guard let lockedRect, let wideImage else { return }
        let wideCG = await Task.detached(priority: .userInitiated) {
            Self.orientedCG(from: wideImage)
        }.value
        guard let wideCG else { return }
        isExportingReveal = true
        defer { isExportingReveal = false }
        do {
            let url = try await RevealExporter.exportRevealVideo(
                wideCGImage: wideCG,
                lockedRect: lockedRect,
                preset: preset,
                grain: grainEnabled,
                halation: halationEnabled,
                adjustments: adjustments
            )
            defer { try? FileManager.default.removeItem(at: url) }
            try await PhotoLibrarySaver.saveVideo(at: url)
            showStatus("3s Reveal saved to Photos")
        } catch {
            showStatus(error.localizedDescription)
        }
    }

    private nonisolated static func formattedSpecsLine(from metadata: PhotoMetadataBox?) -> String {
        guard let props = metadata?.properties,
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] else {
            return "SIGHTLINE · 35MM EQUIV · STUDIO"
        }
        var parts: [String] = []
        if let focal35 = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double {
            parts.append("\(Int(focal35.rounded()))MM")
        } else if let focal = exif[kCGImagePropertyExifFocalLength] as? Double {
            parts.append(String(format: "%.0fMM", focal))
        }
        if let fNumber = exif[kCGImagePropertyExifFNumber] as? Double, fNumber > 0 {
            parts.append(String(format: "f/%.1f", fNumber))
        }
        if let exposure = exif[kCGImagePropertyExifExposureTime] as? Double, exposure > 0 {
            if exposure >= 0.5 {
                parts.append(String(format: "%.1fs", exposure))
            } else {
                parts.append("1/\(max(1, Int((1.0 / exposure).rounded())))s")
            }
        }
        if let isos = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isos.first {
            parts.append("ISO \(iso)")
        }
        return parts.isEmpty ? "SIGHTLINE STUDIO" : "SIGHTLINE · " + parts.joined(separator: " · ")
    }

    private nonisolated static func renderGalleryFrame(
        image: UIImage,
        style: GalleryFrameStyle,
        presetName: String,
        metadata: PhotoMetadataBox?
    ) -> UIImage {
        let pad = max(48.0, image.size.width * (style == .specs ? 0.042 : 0.05))
        let footerH = pad * (style == .specs ? 1.65 : 1.45)
        let totalSize = CGSize(width: image.size.width + pad * 2, height: image.size.height + pad * 2 + footerH)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: totalSize, format: format).image { ctx in
            let bg: UIColor = (style == .obsidian) ? UIColor(white: 0.08, alpha: 1) : .white
            let fg: UIColor = (style == .obsidian) ? UIColor.white.withAlphaComponent(0.75) : UIColor.black.withAlphaComponent(0.75)
            bg.setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))
            image.draw(in: CGRect(x: pad, y: pad, width: image.size.width, height: image.size.height))

            let fontSize = max(18, pad * (style == .specs ? 0.30 : 0.34))
            let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
            let y = image.size.height + pad + footerH * 0.32
            let leftText = (style == .specs ? formattedSpecsLine(from: metadata) : "SIGHTLINE") as NSString
            leftText.draw(at: CGPoint(x: pad, y: y), withAttributes: attrs)
            let rightText = presetName.uppercased() as NSString
            let rightSize = rightText.size(withAttributes: attrs)
            rightText.draw(at: CGPoint(x: totalSize.width - pad - rightSize.width, y: y), withAttributes: attrs)
        }
    }
}

private struct EditorSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let accent: Color

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 72, alignment: .leading)
            Slider(value: $value, in: range)
                .tint(accent)
            Text(String(format: "%.2f", value))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 38, alignment: .trailing)
        }
    }
}

private struct EffectToggleTile: View {
    let title: String
    let icon: String
    @Binding var isOn: Bool
    let accent: Color

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(isOn ? .black : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isOn ? accent : Color.white.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
    }
}
