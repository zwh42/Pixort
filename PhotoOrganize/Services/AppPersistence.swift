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
    // Bumped by every index mutation. A write that was still in flight when the
    // index changed again must not report that newer state as already persisted.
    private var indexChanges: UInt64 = 0
    private(set) var isBlocked = false
    private(set) var indexDirty = false
    private(set) var indexPersistedInSidecar = false

    init(snapshotURL: URL) {
        self.snapshotURL = snapshotURL
        self.snapshotWriter = AppSnapshotWriter(url: snapshotURL)
        self.indexWriter = AppIndexSnapshotWriter(url: AppIndexSnapshotWriter.sidecarURL(for: snapshotURL))
    }

    func markBlocked() { isBlocked = true }
    func markIndexDirty() { indexDirty = true; indexChanges &+= 1 }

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

    /// A dirty index is written together with the core only when `flushIndex` is
    /// set, or when no sidecar exists yet and the core would otherwise reference
    /// a file that was never written. Interactive callers defer it: serializing
    /// several megabytes on the main actor is what makes a swipe stutter while
    /// background indexing is running.
    @discardableResult
    func saveCore(_ core: AppSnapshot, index: AppIndexSnapshot, flushIndex: Bool = true) -> Bool {
        guard !isBlocked else { return false }
        if indexDirty && (flushIndex || !indexPersistedInSidecar) {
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
        let revision = indexRevision, changes = indexChanges
        let writer = indexWriter
        let saved = await Task.detached(priority: .utility) {
            (try? writer.write(index, revision: revision)) != nil
        }.value
        if saved {
            if revision == indexRevision && changes == indexChanges { indexDirty = false }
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
    // Encoded JSON per history record, keyed by record ID. Between two saves only
    // a few decisions differ, yet the history is nearly the whole file.
    private typealias HistoryFragments = [String: (record: PhotoHistoryRecord, json: Data)]
    private let historyFragments = OSAllocatedUnfairLock(initialState: HistoryFragments())

    func write(_ snapshot: AppSnapshot, revision: UInt64) throws {
        guard revision > committedRevision.withLock({ $0 }) else { return }
        let data = try encoded(snapshot)
        try committedRevision.withLock { committed in
            guard revision > committed else { return }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            committed = revision
        }
    }

    /// The JSON `JSONEncoder` produces for `snapshot`, with the history records
    /// spliced in from the cache. Decoding is unchanged and accepts either form.
    func encoded(_ snapshot: AppSnapshot) throws -> Data {
        guard let history = snapshot.history, !history.records.isEmpty else {
            return try JSONEncoder().encode(snapshot)
        }
        var skeleton = snapshot
        skeleton.history = history.withoutRecords(keeping: Self.placeholder)
        let skeletonData = try JSONEncoder().encode(skeleton)
        let fragments = try Self.fragments(for: history, cache: historyFragments)
        guard let splice = Self.placeholderRange(in: skeletonData), !fragments.isEmpty else {
            return try JSONEncoder().encode(snapshot)
        }
        var data = Data(capacity: skeletonData.count + fragments.reduce(0) { $0 + $1.count })
        data.append(skeletonData[..<splice.lowerBound])
        for (offset, fragment) in fragments.enumerated() {
            if offset > 0 { data.append(contentsOf: [0x2C]) }
            data.append(fragment)
        }
        data.append(skeletonData[splice.upperBound...])
        return data
    }

    private static let placeholder = PhotoHistoryRecord(source: .system, photo: PhotoItem(id: "zz-history-record-placeholder"),
                                                        status: .keep, updatedAt: Date(timeIntervalSinceReferenceDate: 0))

    /// Reuses the cached encoding of every unchanged record and encodes only the rest.
    private static func fragments(for history: OrganizeHistory, cache: OSAllocatedUnfairLock<HistoryFragments>) throws -> [Data] {
        let stale: [(String, PhotoHistoryRecord)]
        var fragments: [Data]
        (fragments, stale) = cache.withLock { cache -> ([Data], [(String, PhotoHistoryRecord)]) in
            var reused: [Data] = [], changed: [(String, PhotoHistoryRecord)] = []
            for (id, record) in history.records {
                if let entry = cache[id], entry.record == record { reused.append(entry.json) }
                else { changed.append((id, record)) }
            }
            cache = cache.filter { history.records[$0.key] != nil }
            return (reused, changed)
        }
        let encoder = JSONEncoder()
        var fresh: [(String, PhotoHistoryRecord, Data)] = []
        for (id, record) in stale {
            // A single-entry object, minus its braces, is the member `"id":{...}`.
            let object = try encoder.encode([id: record])
            fresh.append((id, record, object.subdata(in: (object.startIndex + 1)..<(object.endIndex - 1))))
        }
        cache.withLock { [fresh] cache in
            for (id, record, json) in fresh { cache[id] = (record, json) }
        }
        return fragments + fresh.map(\.2)
    }

    /// The placeholder member inside the skeleton's history records, located by
    /// structure so the result never depends on key order.
    private static func placeholderRange(in data: Data) -> Range<Data.Index>? {
        let key = Data(("\"" + placeholder.id + "\"").utf8)
        guard let keyRange = data.range(of: key),
              let open = data[keyRange.upperBound...].firstIndex(of: UInt8(ascii: "{")) else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = open
        while index < data.endIndex {
            let byte = data[index]
            if inString {
                if escaped { escaped = false }
                else if byte == UInt8(ascii: "\\") { escaped = true }
                else if byte == UInt8(ascii: "\"") { inString = false }
            } else {
                switch byte {
                case UInt8(ascii: "\""): inString = true
                case UInt8(ascii: "{"): depth += 1
                case UInt8(ascii: "}"):
                    depth -= 1
                    if depth == 0 { return keyRange.lowerBound..<data.index(after: index) }
                default: break
                }
            }
            index = data.index(after: index)
        }
        return nil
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
