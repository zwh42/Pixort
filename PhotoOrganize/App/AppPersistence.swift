import Foundation
import os

enum AppSnapshotRead: Sendable {
    case absent, loaded(AppSnapshot), unreadable, invalid
}

/// Deep persistence module owning dual-file snapshot storage:
/// - Compact core JSON (`state-v2.json`) for user decisions, sessions, pending queue, and protection.
/// - Rebuildable binary plist sidecar (`*.analysis-index.plist`) for heavy analysis/place/camera indexes.
/// Monotonic revisions guarantee slower background writes can never overwrite newer user commits.
@MainActor
final class AppPersistence {
    static let defaultURL: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PhotoOrganize/state-v2.json")

    static let saveFailureMessage = "本次进度保存失败，最新选择尚未保存。请暂时不要退出 App，释放存储空间后重试。"

    let snapshotURL: URL
    private let snapshotWriter: AppSnapshotWriter
    private let indexWriter: AppIndexSnapshotWriter
    private var snapshotRevision: UInt64 = 0
    private var indexRevision: UInt64 = 0
    private(set) var isBlocked = false
    private(set) var indexDirty = false
    private(set) var indexPersistedInSidecar = false

    init(snapshotURL: URL) {
        self.snapshotURL = snapshotURL
        self.snapshotWriter = AppSnapshotWriter(url: snapshotURL)
        self.indexWriter = AppIndexSnapshotWriter(url: AppIndexSnapshotWriter.sidecarURL(for: snapshotURL))
    }

    func markBlocked() { isBlocked = true }
    func markIndexDirty() { indexDirty = true }

    func configureAfterRestore(indexInSidecar: Bool, hasInlineIndexes: Bool) {
        indexPersistedInSidecar = indexInSidecar
        indexDirty = !indexInSidecar && hasInlineIndexes
    }

    nonisolated static func readSnapshot(_ url: URL, migrateDefaults: Bool) -> AppSnapshotRead {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let saved = exists ? try? Data(contentsOf: url)
            : (migrateDefaults ? UserDefaults.standard.data(forKey: "photo-organize.snapshot.v1") : nil)
        guard let saved else { return exists ? .unreadable : .absent }
        guard let snapshot = try? JSONDecoder().decode(AppSnapshot.self, from: saved) else { return .invalid }
        if snapshot.indexInSidecar == true,
           let sidecarData = try? Data(contentsOf: AppIndexSnapshotWriter.sidecarURL(for: url)),
           let index = try? PropertyListDecoder().decode(AppIndexSnapshot.self, from: sidecarData) {
            return .loaded(snapshot.merging(index: index))
        }
        return .loaded(snapshot)
    }

    @discardableResult
    func saveCore(_ core: AppSnapshot, index: AppIndexSnapshot) -> Bool {
        guard !isBlocked else { return false }
        if indexDirty {
            indexRevision += 1
            do {
                try indexWriter.write(index, revision: indexRevision)
                indexDirty = false
            } catch {
                return false
            }
        }
        snapshotRevision += 1
        do {
            try snapshotWriter.write(core, revision: snapshotRevision)
            indexPersistedInSidecar = true
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func saveIndex(_ index: AppIndexSnapshot, coreIfNeeded: () -> AppSnapshot) -> Bool {
        guard indexPersistedInSidecar else { return saveCore(coreIfNeeded(), index: index) }
        guard !isBlocked else { return false }
        indexRevision += 1
        do {
            try indexWriter.write(index, revision: indexRevision)
            indexDirty = false
            return true
        } catch {
            return false
        }
    }

    /// Offloads heavy index serialization off MainActor while preserving monotonic commit safety.
    func saveIndexAsync(_ index: AppIndexSnapshot, coreIfNeeded: () -> AppSnapshot) async -> Bool {
        guard !isBlocked else { return false }
        indexRevision += 1
        let revision = indexRevision
        let writer = indexWriter
        let saved = await Task.detached(priority: .utility) {
            (try? writer.write(index, revision: revision)) != nil
        }.value
        if saved {
            if revision == indexRevision { indexDirty = false }
        } else {
            return revision != indexRevision
        }
        // Upgrade legacy inline snapshots so the next launch reads the sidecar instead of stale inline fields.
        if !indexPersistedInSidecar {
            snapshotRevision += 1
            let coreRevision = snapshotRevision
            let coreSnapshot = coreIfNeeded()
            let coreWriter = snapshotWriter
            let coreSaved = await Task.detached(priority: .utility) {
                (try? coreWriter.write(coreSnapshot, revision: coreRevision)) != nil
            }.value
            if coreSaved {
                indexPersistedInSidecar = true
            } else if coreRevision == snapshotRevision {
                return false
            }
        }
        return true
    }
}

/// Background analysis and synchronous user actions save the same file. Each
/// encodes independently; a slower older write cannot replace a newer commit.
struct AppSnapshotWriter: Sendable {
    let url: URL
    private let committedRevision = OSAllocatedUnfairLock(initialState: UInt64(0))

    func write(_ snapshot: AppSnapshot, revision: UInt64) throws {
        let data = try JSONEncoder().encode(snapshot)
        try committedRevision.withLock { committed in
            guard revision > committed else { return }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            committed = revision
        }
    }
}

/// Separate binary-plist writer for rebuildable indexes so analysis checkpoints
/// never contend with or bloat synchronous decision writes.
struct AppIndexSnapshotWriter: Sendable {
    let url: URL
    private let committedRevision = OSAllocatedUnfairLock(initialState: UInt64(0))

    static func sidecarURL(for snapshotURL: URL) -> URL {
        snapshotURL.deletingPathExtension().appendingPathExtension("analysis-index.plist")
    }

    func write(_ snapshot: AppIndexSnapshot, revision: UInt64) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(snapshot)
        try committedRevision.withLock { committed in
            guard revision > committed else { return }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var fileURL = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? fileURL.setResourceValues(values)
            committed = revision
        }
    }
}
