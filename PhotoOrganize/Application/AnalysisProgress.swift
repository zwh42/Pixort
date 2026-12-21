import Foundation
import Observation

/// Scan progress is observed separately from the catalog and persisted snapshot.
@MainActor @Observable
final class AnalysisProgress {
    private(set) var download: Double?
    private(set) var localCheck: Int?
    private(set) var usesLocalCheck = false
    private(set) var restoring = false
    private(set) var restoredCount = 0
    private(set) var publishedPartial = false

    func begin() {
        reset()
        localCheck = nil
        usesLocalCheck = false
        restoring = true
    }

    func receive(_ update: PhotoAnalysisUIBuffer.Update) {
        if let count = update.processed, count > 0 { restoring = false }
        if let count = update.restoredCount {
            restoredCount = count
            restoring = false
        }
        if update.hasLocalCheck {
            usesLocalCheck = true
            localCheck = update.localCheck
        }
        if update.hasDownload { download = update.download.map { min(1, max(0, $0)) } }
        if let groups = update.partialGroups, !groups.isEmpty { publishedPartial = true }
    }

    func finish() {
        restoring = false
        download = nil
        localCheck = nil
    }

    func reset() {
        restoring = false
        restoredCount = 0
        publishedPartial = false
        download = nil
    }
}
