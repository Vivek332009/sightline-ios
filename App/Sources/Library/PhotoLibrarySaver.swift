import AVFoundation
import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// Thread-safe Sendable container for immutable ImageIO EXIF/camera property dictionaries.
public struct PhotoMetadataBox: @unchecked Sendable {
    public let properties: [CFString: Any]

    public init(_ properties: [CFString: Any]) {
        self.properties = (properties as NSDictionary).copy() as? [CFString: Any] ?? properties
    }
}

public enum PhotoLibrarySaveError: Error, LocalizedError, Sendable {
    case permissionDenied
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Photos permission is required to save captures."
        case .encodingFailed:
            return "Could not encode final image."
        }
    }
}

private final class OnceContinuation<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }
}

/// Saves untouched raw camera bytes, Display-P3 HEIC/JPEG crops, and video clips directly to iPhone Photos,
/// and fetches recent gallery thumbnails/assets for the bottom-left shutter preview strip.
public enum PhotoLibrarySaver {
    /// Checks current Photos read-write status without prompting.
    public static func currentLibraryStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// Checks current Photos add-only status without prompting.
    public static func currentAddOnlyStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .addOnly)
    }

    /// Requests full Photos read-write permission at startup so Sightline can display the recent gallery thumbnail and save straight to Photos.
    @discardableResult
    public static func requestLibraryAccessIfNeeded() async -> PHAuthorizationStatus {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        return current
    }

    /// Requests Photos add-only permission if undetermined.
    @discardableResult
    public static func requestAddOnlyAccessIfNeeded() async -> PHAuthorizationStatus {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if current == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        return current
    }

    private static func ensureCanWriteToPhotos() async throws {
        let rw = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if rw == .authorized || rw == .limited {
            return
        }
        let currentAdd = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if currentAdd == .authorized || currentAdd == .limited {
            return
        }
        if currentAdd == .notDetermined {
            let addStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            if addStatus == .authorized || addStatus == .limited {
                return
            }
        }
        print("[Sightline] Photos write denied/restricted (rw=\(rw.rawValue), add=\(currentAdd.rawValue))")
        throw PhotoLibrarySaveError.permissionDenied
    }

    /// Fetches the single newest asset thumbnail from the user's Photos library (for the bottom-left camera thumbnail).
    public static func fetchLatestThumbnail(pixelSize: CGFloat = 160) async -> (image: UIImage?, isVideo: Bool) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return (nil, false) }

        let result = fetchAllAssetsSync(limit: 1)
        guard result.count > 0 else { return (nil, false) }
        let latest = result.object(at: 0)
        let thumb = await loadThumbnail(for: latest, targetSize: CGSize(width: pixelSize, height: pixelSize))
        return (thumb, latest.mediaType == .video)
    }

    /// Fetches ALL photos & videos from the user's Photos library (newest first, zero cap).
    public static func fetchAllAssets() async -> PHFetchResult<PHAsset>? {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        return fetchAllAssetsSync(limit: 0)
    }

    private static func fetchAllAssetsSync(limit: Int) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit
        options.predicate = NSPredicate(
            format: "mediaType == %d || mediaType == %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        return PHAsset.fetchAssets(with: options)
    }

    /// Loads a square-cropped crisp thumbnail for a `PHAsset`.
    public static func loadThumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let once = OnceContinuation<UIImage?>(continuation)
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                once.resume(returning: image)
            }
        }
    }

    /// Loads a high-resolution display image for a `PHAsset`.
    public static func loadFullImage(for asset: PHAsset, maxPixelSize: CGFloat = 2400) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let once = OnceContinuation<UIImage?>(continuation)
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: maxPixelSize, height: maxPixelSize),
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                once.resume(returning: image)
            }
        }
    }

    /// Loads a full-resolution `UIImage` plus its original EXIF/camera metadata dictionary in a single fetch.
    public static func loadImageAndMetadata(for asset: PHAsset, maxPixelSize: CGFloat = 2400) async -> (image: UIImage?, metadata: PhotoMetadataBox?) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(UIImage?, PhotoMetadataBox?), Never>) in
            let once = OnceContinuation<(UIImage?, PhotoMetadataBox?)>(continuation)
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                guard let data,
                      let src = CGImageSourceCreateWithData(data as CFData, nil) else {
                    once.resume(returning: (nil, nil))
                    return
                }
                let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
                ]
                let cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
                let image = cgThumb.map { UIImage(cgImage: $0) }
                once.resume(returning: (image, props.map { PhotoMetadataBox($0) }))
            }
        }
    }

    /// Loads an `AVPlayerItem` for video playback from a `PHAsset`.
    public static func loadVideoPlayerItem(for asset: PHAsset) async -> AVPlayerItem? {
        guard asset.mediaType == .video else { return nil }
        return await withCheckedContinuation { continuation in
            let once = OnceContinuation<AVPlayerItem?>(continuation)
            let options = PHVideoRequestOptions()
            options.deliveryMode = .automatic
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                once.resume(returning: item)
            }
        }
    }

    /// Saves raw `AVCapturePhoto` file bytes untouched (preserving full Apple Photonic Engine, Smart HDR, Display P3, and EXIF).
    @discardableResult
    public static func saveRawPhotoData(_ rawData: Data) async throws -> String? {
        try await ensureCanWriteToPhotos()

        var savedIdentifier: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: rawData, options: nil)
            savedIdentifier = request.placeholderForCreatedAsset?.localIdentifier
        }
        return savedIdentifier
    }

    /// Saves an `AVCaptureDeferredPhotoProxy` payload with `.photoProxy` so Photos runs Apple's background 24MP/48MP Photonic Engine finalization.
    @discardableResult
    public static func saveDeferredPhotoProxyData(_ proxyData: Data) async throws -> String? {
        try await ensureCanWriteToPhotos()

        var savedIdentifier: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photoProxy, data: proxyData, options: nil)
            savedIdentifier = request.placeholderForCreatedAsset?.localIdentifier
        }
        return savedIdentifier
    }

    /// Saves a `UIImage` preserving its Display P3 color profile and optional EXIF metadata at 0.98 HEIC/JPEG quality.
    @discardableResult
    public static func save(_ image: UIImage, metadata: PhotoMetadataBox? = nil) async throws -> String? {
        try await ensureCanWriteToPhotos()

        guard let cgImage = image.cgImage else {
            throw PhotoLibrarySaveError.encodingFailed
        }

        let encodedData = encodeHighQualityData(from: cgImage, metadata: metadata?.properties)
            ?? image.jpegData(compressionQuality: 0.98)
        guard let finalData = encodedData else {
            throw PhotoLibrarySaveError.encodingFailed
        }

        var savedIdentifier: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: finalData, options: nil)
            savedIdentifier = request.placeholderForCreatedAsset?.localIdentifier
        }
        return savedIdentifier
    }

    @discardableResult
    public static func saveVideo(at fileURL: URL) async throws -> String? {
        try await ensureCanWriteToPhotos()

        var savedIdentifier: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            savedIdentifier = request?.placeholderForCreatedAsset?.localIdentifier
        }
        return savedIdentifier
    }

    private static func encodeHighQualityData(from cgImage: CGImage, metadata: [CFString: Any]?) -> Data? {
        let outData = NSMutableData()
        let heicType = UTType.heic.identifier as CFString
        let jpegType = UTType.jpeg.identifier as CFString

        guard let dest = CGImageDestinationCreateWithData(outData, heicType, 1, nil)
                ?? CGImageDestinationCreateWithData(outData, jpegType, 1, nil) else {
            return nil
        }

        var props: [CFString: Any] = metadata ?? [:]
        props[kCGImagePropertyOrientation] = 1
        props[kCGImagePropertyPixelWidth] = cgImage.width
        props[kCGImagePropertyPixelHeight] = cgImage.height
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = cgImage.width
            exif[kCGImagePropertyExifPixelYDimension] = cgImage.height
            props[kCGImagePropertyExifDictionary] = exif
        }
        props[kCGImageDestinationLossyCompressionQuality] = 0.98

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outData as Data
    }
}
