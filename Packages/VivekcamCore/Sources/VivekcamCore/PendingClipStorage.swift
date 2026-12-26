import Foundation

/// Result of attempting to move an unsaved temporary video clip into durable app storage.
public enum PendingClipPreserveOutcome: Sendable, Equatable {
    case movedToPending(URL)
    case keptTemporary(URL, reason: String)

    public var url: URL {
        switch self {
        case .movedToPending(let url), .keptTemporary(let url, _):
            return url
        }
    }

    public var isDurable: Bool {
        if case .movedToPending = self { return true }
        return false
    }

    public func userFacingMessage(saveError: String) -> String {
        switch self {
        case .movedToPending(let dest):
            return "Could not add video to Photos (\(saveError)). Clip preserved in PendingVideos/\(dest.lastPathComponent)."
        case .keptTemporary(let temp, let reason):
            return "Could not add video to Photos (\(saveError)), and moving to PendingVideos failed (\(reason)). Temporary clip remains at \(temp.lastPathComponent)."
        }
    }
}

/// Moves unsaved video clips out of temporary storage into `Documents/PendingVideos` with explicit failure reporting.
public enum PendingClipStorage {
    public static func preserveClip(
        at sourceURL: URL,
        in baseDocumentsDirectory: URL? = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
        fileManager: FileManager = .default
    ) -> PendingClipPreserveOutcome {
        guard let baseDocumentsDirectory else {
            return .keptTemporary(sourceURL, reason: "Documents directory unavailable")
        }
        let pendingDir = baseDocumentsDirectory.appendingPathComponent("PendingVideos", isDirectory: true)
        do {
            try fileManager.createDirectory(at: pendingDir, withIntermediateDirectories: true)
            let dest = pendingDir.appendingPathComponent(sourceURL.lastPathComponent)
            if fileManager.fileExists(atPath: dest.path) {
                try fileManager.removeItem(at: dest)
            }
            try fileManager.moveItem(at: sourceURL, to: dest)
            return .movedToPending(dest)
        } catch {
            return .keptTemporary(sourceURL, reason: error.localizedDescription)
        }
    }
}
