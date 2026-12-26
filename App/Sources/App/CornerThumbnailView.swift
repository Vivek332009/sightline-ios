import AVFoundation
import AVKit
import Photos
import SwiftUI
import UIKit
import VivekcamCore

/// Bottom-left rounded thumbnail showing the most recent photo/video (just like default iPhone Camera).
public struct CornerThumbnailView: View {
    public let image: UIImage?
    public let isVideo: Bool
    public let borderColor: Color
    public let onTap: () -> Void

    public init(
        image: UIImage?,
        isVideo: Bool = false,
        borderColor: Color = Color.primary.opacity(0.22),
        onTap: @escaping () -> Void
    ) {
        self.image = image
        self.isVideo = isVideo
        self.borderColor = borderColor
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottomTrailing) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.16))
                        .overlay(
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.secondary)
                        )
                }

                if isVideo {
                    Image(systemName: "video.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(3)
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(borderColor, lineWidth: 1.2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Gallery")
        .accessibilityIdentifier("gallery_thumb_button")
    }
}

/// Default-Camera-style full-screen swipeable Photos/Video viewer opened from the bottom-left corner thumbnail.
public struct CameraGallerySheet: View {
    public let latestSessionCapture: CapturedPhotoResult?
    public let latestCaptureAssetID: String?
    public let onAssetDeleted: (String) -> Void
    public let onOpenImport: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var fetchResult: PHFetchResult<PHAsset>?
    @State private var assets: [PHAsset] = []
    @State private var selectedAssetID: String?
    @State private var windowLimit: Int = 100
    @State private var isLoadingAssets = true
    @State private var editingTarget: EditorPayload?
    @State private var shareItems: SharePayload?
    @State private var isDeleting = false
    @State private var showGalleryError = false
    @State private var galleryErrorMessage = ""
    @State private var libraryStatus: PHAuthorizationStatus = PhotoLibrarySaver.currentLibraryStatus()

    private let frameYellow = EditorialPalette.frameYellow

    private var totalLibraryCount: Int {
        fetchResult?.count ?? 0
    }

    private struct SharePayload: Identifiable {
        let id = UUID()
        let items: [Any]
    }

    private struct EditorPayload: Identifiable {
        let id = UUID()
        let image: UIImage
        let wideImage: UIImage?
        let lockedRect: CGRect?
        let metadata: PhotoMetadataBox?
        let preset: FilmPreset
        let grain: Bool
        let halation: Bool
    }

    public init(
        latestSessionCapture: CapturedPhotoResult?,
        latestCaptureAssetID: String? = nil,
        onAssetDeleted: @escaping (String) -> Void = { _ in },
        onOpenImport: @escaping () -> Void
    ) {
        self.latestSessionCapture = latestSessionCapture
        self.latestCaptureAssetID = latestCaptureAssetID
        self.onAssetDeleted = onAssetDeleted
        self.onOpenImport = onOpenImport
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if isLoadingAssets {
                    ProgressView()
                        .tint(.white)
                } else if assets.isEmpty {
                    emptyOrLimitedState
                } else {
                    VStack(spacing: 0) {
                        TabView(selection: $selectedAssetID) {
                            ForEach(assets, id: \.localIdentifier) { asset in
                                GalleryAssetPageView(asset: asset)
                                    .tag(Optional(asset.localIdentifier))
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))

                        thumbnailScrubber
                    }
                    .onChange(of: selectedAssetID) { _, newID in
                        guard let newID,
                              let idx = assets.firstIndex(where: { $0.localIdentifier == newID }) else { return }
                        if idx >= assets.count - 8, windowLimit < totalLibraryCount {
                            windowLimit = min(totalLibraryCount, windowLimit + 100)
                            rebuildAssetsWindow()
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black.opacity(0.85), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .principal) {
                    galleryHeaderView
                }
                if libraryStatus == .limited {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("All Photos") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }
                if let currentAsset {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task { await shareAsset(currentAsset) }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("Share")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .destructive) {
                            Task { await deleteAsset(currentAsset) }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(isDeleting ? 0.4 : 0.9))
                        }
                        .disabled(isDeleting)
                        .accessibilityLabel("Delete")
                    }
                    if currentAsset.mediaType == .image {
                        ToolbarItem(placement: .bottomBar) {
                            Spacer()
                        }
                        ToolbarItem(placement: .bottomBar) {
                            Button("Darkroom") {
                                Task { await openDarkroom(for: currentAsset) }
                            }
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(frameYellow, in: Capsule())
                        }
                        ToolbarItem(placement: .bottomBar) {
                            Spacer()
                        }
                    }
                }
            }
        }
        .task {
            await loadLibrary()
        }
        .fullScreenCover(item: $editingTarget) { payload in
            PhotoEditorView(
                baseImage: payload.image,
                wideImage: payload.wideImage,
                lockedRect: payload.lockedRect,
                metadata: payload.metadata,
                initialPreset: payload.preset,
                initialGrain: payload.grain,
                initialHalation: payload.halation
            )
        }
        .sheet(item: $shareItems) { payload in
            ActivityShareSheet(items: payload.items)
        }
        .alert("Gallery", isPresented: $showGalleryError, presenting: galleryErrorMessage) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private var currentIndex: Int? {
        guard let selectedAssetID else { return nil }
        return assets.firstIndex(where: { $0.localIdentifier == selectedAssetID })
    }

    private var currentAsset: PHAsset? {
        guard let idx = currentIndex, idx >= 0, idx < assets.count else { return nil }
        return assets[idx]
    }

    @ViewBuilder
    private var galleryHeaderView: some View {
        if let asset = currentAsset, let idx = currentIndex {
            let total = max(totalLibraryCount, assets.count)
            VStack(spacing: 1) {
                HStack(spacing: 5) {
                    Text("\(idx + 1)")
                        .font(.system(size: 12.5, weight: .bold, design: .serif))
                        .italic()
                        .foregroundStyle(frameYellow)
                        .monospacedDigit()
                    Text("of \(total)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.7))
                        .monospacedDigit()
                }

                if let date = asset.creationDate {
                    let dayLabel = Calendar.current.isDateInToday(date)
                        ? "Today"
                        : date.formatted(.dateTime.month(.abbreviated).day())
                    let timeLabel = date.formatted(.dateTime.hour().minute())
                    Text("\(dayLabel) · \(timeLabel)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                }
            }
        } else {
            Text(latestSessionCapture != nil ? "LATEST SHOT" : "GALLERY")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.88))
        }
    }

    @ViewBuilder
    private var emptyOrLimitedState: some View {
        VStack(spacing: 16) {
            if let capture = latestSessionCapture {
                Image(uiImage: capture.finalImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16)

                Button("Open in Darkroom") {
                    editingTarget = EditorPayload(
                        image: capture.ungradedCroppedImage ?? capture.finalImage,
                        wideImage: capture.wideImage,
                        lockedRect: capture.lockedRect,
                        metadata: capture.metadata,
                        preset: capture.preset,
                        grain: capture.grain,
                        halation: capture.halation
                    )
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(frameYellow, in: Capsule())
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 40))
                    .foregroundStyle(.white.opacity(0.6))
                    .accessibilityHidden(true)
                Text(libraryStatus == .denied || libraryStatus == .restricted
                     ? "Allow Photos access to browse your Gallery here"
                     : "No photos in Gallery yet")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                HStack(spacing: 12) {
                    if libraryStatus == .denied || libraryStatus == .restricted {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .frame(minHeight: 44)
                        .background(frameYellow, in: Capsule())
                    }

                    Button("Import Photo…") {
                        onOpenImport()
                        dismiss()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .frame(minHeight: 44)
                    .background(Color.white.opacity(0.16), in: Capsule())
                }
            }
        }
    }

    private var thumbnailScrubber: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 2) {
                    ForEach(Array(assets.enumerated()), id: \.element.localIdentifier) { idx, asset in
                        let isSelected = asset.localIdentifier == selectedAssetID
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectedAssetID = asset.localIdentifier
                            }
                        } label: {
                            GalleryStripThumb(
                                asset: asset,
                                isSelected: isSelected
                            )
                            .frame(minWidth: 44, minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(asset.localIdentifier)
                        .accessibilityLabel("\(asset.mediaType == .video ? "Video" : "Photo") \(idx + 1) of \(max(totalLibraryCount, assets.count))")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .frame(height: 68)
            .background(Color.black.opacity(0.9))
            .onChange(of: selectedAssetID) { _, newID in
                guard let newID else { return }
                withAnimation {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }

    private func rebuildAssetsWindow() {
        guard let fetchResult else {
            assets = []
            return
        }
        let capped = min(fetchResult.count, windowLimit)
        var list: [PHAsset] = []
        list.reserveCapacity(capped)
        for idx in 0..<capped {
            list.append(fetchResult.object(at: idx))
        }
        assets = list
    }

    private func loadLibrary() async {
        isLoadingAssets = true
        let status = PhotoLibrarySaver.currentLibraryStatus() == .notDetermined
            ? await PhotoLibrarySaver.requestLibraryAccessIfNeeded()
            : PhotoLibrarySaver.currentLibraryStatus()
        guard !Task.isCancelled else { return }
        libraryStatus = status
        fetchResult = await PhotoLibrarySaver.fetchAllAssets()
        guard !Task.isCancelled else { return }
        rebuildAssetsWindow()
        selectedAssetID = assets.first?.localIdentifier
        isLoadingAssets = false
    }

    private func openDarkroom(for asset: PHAsset) async {
        let matchedID = latestCaptureAssetID ?? latestSessionCapture?.savedAssetIdentifier
        if let matchedID,
           asset.localIdentifier == matchedID,
           let cap = latestSessionCapture,
           asset.mediaType == .image {
            editingTarget = EditorPayload(
                image: cap.ungradedCroppedImage ?? cap.finalImage,
                wideImage: cap.wideImage,
                lockedRect: cap.lockedRect,
                metadata: cap.metadata,
                preset: cap.preset,
                grain: cap.grain,
                halation: cap.halation
            )
            return
        }
        let loaded = await PhotoLibrarySaver.loadImageAndMetadata(for: asset)
        guard let full = loaded.image else {
            presentError("Couldn't download this photo from iCloud. Check your connection and try again.")
            return
        }
        editingTarget = EditorPayload(
            image: full,
            wideImage: nil,
            lockedRect: nil,
            metadata: loaded.metadata,
            preset: .clean,
            grain: false,
            halation: false
        )
    }

    private func shareAsset(_ asset: PHAsset) async {
        if asset.mediaType == .video {
            if let item = await PhotoLibrarySaver.loadVideoPlayerItem(for: asset),
               let urlAsset = item.asset as? AVURLAsset {
                shareItems = SharePayload(items: [urlAsset.url])
            } else {
                presentError("Couldn't load this video for sharing. Check your connection and try again.")
            }
        } else if let full = await PhotoLibrarySaver.loadFullImage(for: asset) {
            shareItems = SharePayload(items: [full])
        } else {
            presentError("Couldn't load this photo for sharing. Check your connection and try again.")
        }
    }

    private func deleteAsset(_ asset: PHAsset) async {
        guard !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        let deletedID = asset.localIdentifier
        let previousIndex = assets.firstIndex(where: { $0.localIdentifier == deletedID }) ?? 0

        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetChangeRequest.deleteAssets([asset] as NSArray)
            }
            onAssetDeleted(deletedID)
            fetchResult = await PhotoLibrarySaver.fetchAllAssets()
            rebuildAssetsWindow()
            if assets.isEmpty {
                selectedAssetID = nil
            } else {
                let nextIdx = min(previousIndex, assets.count - 1)
                selectedAssetID = assets[nextIdx].localIdentifier
            }
        } catch {
            let nsError = error as NSError
            if nsError.domain == PHPhotosErrorDomain && nsError.code == PHPhotosError.userCancelled.rawValue {
                return
            }
            presentError(error.localizedDescription)
        }
    }

    private func presentError(_ message: String) {
        galleryErrorMessage = message
        showGalleryError = true
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct GalleryAssetPageView: View {
    let asset: PHAsset

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var loadFailed = false
    @State private var retryToken = 0
    @State private var zoomScale: CGFloat = 1.0
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var basePanOffset: CGSize = .zero

    private var taskKey: String {
        "\(asset.localIdentifier)#\(retryToken)"
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if loadFailed {
                    VStack(spacing: 12) {
                        Image(systemName: "icloud.slash")
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.7))
                        Text("Couldn't load media from iCloud")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                        Button("Retry") {
                            retryToken += 1
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .frame(minHeight: 44)
                        .background(EditorialPalette.frameYellow, in: Capsule())
                    }
                } else if asset.mediaType == .video {
                    if let player {
                        VideoPlayer(player: player)
                            .onDisappear { player.pause() }
                    } else {
                        ProgressView().tint(.white)
                    }
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoomScale)
                        .offset(panOffset)
                        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.25, dampingFraction: 0.8), value: zoomScale)
                        .onTapGesture(count: 2) {
                            let target: CGFloat = zoomScale > 1.2 ? 1.0 : 2.5
                            zoomScale = target
                            baseZoomScale = target
                            if target <= 1.02 {
                                panOffset = .zero
                                basePanOffset = .zero
                            } else {
                                let clamped = clampedPanOffset(panOffset, scale: target, imageSize: image.size, containerSize: geo.size)
                                panOffset = clamped
                                basePanOffset = clamped
                            }
                        }
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    let nextScale = min(max(baseZoomScale * value, 1.0), 4.0)
                                    zoomScale = nextScale
                                    let clamped = clampedPanOffset(panOffset, scale: nextScale, imageSize: image.size, containerSize: geo.size)
                                    panOffset = clamped
                                }
                                .onEnded { _ in
                                    if zoomScale < 1.05 {
                                        zoomScale = 1.0
                                        panOffset = .zero
                                        basePanOffset = .zero
                                    } else {
                                        let clamped = clampedPanOffset(panOffset, scale: zoomScale, imageSize: image.size, containerSize: geo.size)
                                        panOffset = clamped
                                        basePanOffset = clamped
                                    }
                                    baseZoomScale = zoomScale
                                }
                        )
                        .highPriorityGesture(
                            DragGesture(minimumDistance: zoomScale > 1.02 ? 8 : 10_000)
                                .onChanged { value in
                                    guard zoomScale > 1.02 else { return }
                                    let proposed = CGSize(
                                        width: basePanOffset.width + value.translation.width,
                                        height: basePanOffset.height + value.translation.height
                                    )
                                    panOffset = clampedPanOffset(proposed, scale: zoomScale, imageSize: image.size, containerSize: geo.size)
                                }
                                .onEnded { _ in
                                    guard zoomScale > 1.02 else { return }
                                    let clamped = clampedPanOffset(panOffset, scale: zoomScale, imageSize: image.size, containerSize: geo.size)
                                    panOffset = clamped
                                    basePanOffset = clamped
                                },
                            including: zoomScale > 1.02 ? .all : .none
                        )
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .onDisappear {
            resetZoom()
        }
        .task(id: taskKey) {
            resetZoom()
            loadFailed = false
            image = nil
            player = nil
            if asset.mediaType == .video {
                let item = await PhotoLibrarySaver.loadVideoPlayerItem(for: asset)
                guard !Task.isCancelled else { return }
                if let item {
                    player = AVPlayer(playerItem: item)
                } else {
                    loadFailed = true
                }
            } else {
                let loaded = await PhotoLibrarySaver.loadFullImage(for: asset)
                guard !Task.isCancelled else { return }
                if let loaded {
                    image = loaded
                } else {
                    loadFailed = true
                }
            }
        }
    }

    private func resetZoom() {
        zoomScale = 1.0
        baseZoomScale = 1.0
        panOffset = .zero
        basePanOffset = .zero
    }

    private func clampedPanOffset(_ offset: CGSize, scale: CGFloat, imageSize: CGSize, containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }
        let widthRatio = containerSize.width / imageSize.width
        let heightRatio = containerSize.height / imageSize.height
        let fitScale = min(widthRatio, heightRatio)
        let scaledW = imageSize.width * fitScale * scale
        let scaledH = imageSize.height * fitScale * scale
        let maxX = max(0, (scaledW - containerSize.width) * 0.5)
        let maxY = max(0, (scaledH - containerSize.height) * 0.5)
        return CGSize(
            width: min(max(offset.width, -maxX), maxX),
            height: min(max(offset.height, -maxY), maxY)
        )
    }
}

private struct GalleryStripThumb: View {
    let asset: PHAsset
    let isSelected: Bool
    @State private var thumb: UIImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let thumb {
                Image(uiImage: thumb)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.white.opacity(0.12)
            }
            if asset.mediaType == .video {
                Image(systemName: "play.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.white)
                    .padding(3)
                    .background(Color.black.opacity(0.6), in: Circle())
                    .padding(2)
            }
        }
        .frame(width: isSelected ? 44 : 38, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(isSelected ? Color.white : Color.clear, lineWidth: 2)
        )
        .task(id: asset.localIdentifier) {
            let loaded = await PhotoLibrarySaver.loadThumbnail(for: asset, targetSize: CGSize(width: 120, height: 120))
            guard !Task.isCancelled else { return }
            thumb = loaded
        }
    }
}
