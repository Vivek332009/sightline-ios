import Foundation
import Testing
@testable import VivekcamCore

struct PendingClipStorageTests {
    @Test func testPreserveClipMovesToPendingVideosOnSuccess() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sightline-clip-ok-\(UUID().uuidString)", isDirectory: true)
        let docs = root.appendingPathComponent("Docs", isDirectory: true)
        try fm.createDirectory(at: docs, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let tempClip = root.appendingPathComponent("sightline-test.mov")
        try Data("mov-bytes".utf8).write(to: tempClip)

        let outcome = PendingClipStorage.preserveClip(at: tempClip, in: docs, fileManager: fm)
        #expect(outcome.isDurable)
        #expect(!fm.fileExists(atPath: tempClip.path))
        #expect(fm.fileExists(atPath: outcome.url.path))
        #expect(outcome.url.path.contains("PendingVideos/sightline-test.mov"))
        let msg = outcome.userFacingMessage(saveError: "Photos denied")
        #expect(msg.contains("PendingVideos/sightline-test.mov"))
    }

    @Test func testPreserveClipReportsFailureWhenDocumentsUnavailableOrMoveFails() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sightline-clip-fail-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let tempClip = root.appendingPathComponent("sightline-fail.mov")
        try Data("mov-bytes".utf8).write(to: tempClip)

        // 1. Nil documents directory reports keptTemporary truthfully
        let nilDocsOutcome = PendingClipStorage.preserveClip(at: tempClip, in: nil, fileManager: fm)
        #expect(!nilDocsOutcome.isDurable)
        #expect(fm.fileExists(atPath: tempClip.path))
        #expect(nilDocsOutcome.userFacingMessage(saveError: "Disk full").contains("moving to PendingVideos failed"))

        // 2. Regular file blocking PendingVideos directory creation reports keptTemporary truthfully
        let blockerFile = root.appendingPathComponent("BlockedDocs")
        try Data("not-a-directory".utf8).write(to: blockerFile)
        let blockedOutcome = PendingClipStorage.preserveClip(at: tempClip, in: blockerFile, fileManager: fm)
        #expect(!blockedOutcome.isDurable)
        #expect(fm.fileExists(atPath: tempClip.path))
        #expect(blockedOutcome.userFacingMessage(saveError: "Photos denied").contains("Temporary clip remains"))
    }
}
