import CryptoKit
import Foundation
import os

/// Content results survive process death independently of the UI snapshot. Never
/// infer present-day local availability from a cached digest: iOS can evict originals.
struct PhotoAnalysisRecord: Codable, Sendable {
    var signature: String
    var localOriginal: LocalOriginalRecord?
    var digest: String?
    var originalChecked = false
    var originalNeedsNetwork = false
    var feature: Data?
    var fingerprint: BurstFingerprint?
    var fingerprintChecked: Bool?
    var featureChecked = false
    var featureNeedsNetwork = false
    /// When true, the asset had unique pixel dimensions in its library so full-file
    /// hashing was safely skipped; re-hashed automatically if a matching size arrives.
    var skippedUniqueDimensions: Bool? = nil
    /// When true, the original lives in iCloud and its local thumbnail Vision feature
    /// had no near-duplicate candidate among same-dimension photos, avoiding a multi-GB
    /// cloud download. Re-evaluated automatically if a visually matching photo arrives.
    var skippedCloudVisualPrefilter: Bool? = nil
    /// Timestamp of the last cloud-unavailable probe to avoid re-probing thousands
    /// of iCloud-only assets on every offline/metered relaunch.
    var cloudCheckedAt: Date? = nil

    static let signaturePrefix = "asset-cache-v1-"

    init(item: PhotoItem) { signature = Self.signature(for: item) }

    var isFullyCheckedForLocalPass: Bool {
        originalChecked && !originalNeedsNetwork && featureChecked && !featureNeedsNetwork
    }

    static func signature(for item: PhotoItem) -> String {
        var input = item
        // Favorites affect the keeper suggestion, not the bytes or Vision feature.
        input.isFavorite = false
        return signaturePrefix + PhotoAnalysisSnapshot.signature(for: [input], assetOnly: true)
    }

    /// The same value as `signature(for:)` for each item. A scan needs every
    /// asset's signature twice, to validate its record and to identify its block.
    static func signatures(for items: [PhotoItem]) -> [String: String] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var result: [String: String] = [:]
        result.reserveCapacity(items.count)
        for item in items {
            var input = item
            input.isFavorite = false
            result[item.id] = signaturePrefix + PhotoAnalysisSnapshot.assetSignature(for: input, encoder: encoder)
        }
        return result
    }
}

/// Cached Vision similarity clusters for one temporally independent (<=2h) photo block.
struct PhotoSimilarityBlockCache: Codable, Sendable {
    var signature: String
    var clusters: [[String]]
    var unavailableCount: Int
    var cloudUnavailableCount: Int
}

/// Compact aggregate index paired with per-asset atomic checkpoints.
/// Bulk load reads a single binary plist instead of opening tens of thousands of files,
/// while single-asset checkpoints still survive mid-batch termination.
struct PhotoAnalysisCache: Sendable {
    let directory: URL
    private let directoryPrepared = OSAllocatedUnfairLock(initialState: false)

    init(directory: URL) {
        self.directory = directory
    }

    private struct CompactIndex: Codable {
        var version = 2
        var records: [String: PhotoAnalysisRecord] = [:]
        var blocks: [String: PhotoSimilarityBlockCache] = [:]
    }

    private var indexURL: URL { directory.appendingPathComponent("compact-index.plist") }

    func record(for item: PhotoItem) -> PhotoAnalysisRecord {
        if let perAsset = readPerAsset(for: item) { return perAsset }
        if let index = readCompactIndex(),
           let cached = index.records[item.id],
           cached.signature == PhotoAnalysisRecord.signature(for: item) {
            return cached
        }
        return PhotoAnalysisRecord(item: item)
    }

    struct LoadedState: Sendable {
        var records: [String: PhotoAnalysisRecord]
        var blocks: [String: PhotoSimilarityBlockCache]
        /// Asset IDs loaded from standalone per-asset checkpoints rather than
        /// compact-index.plist (e.g., mid-batch interruption or external repair).
        var perAssetIDs: Set<String>
        /// Valid records for assets outside the current analysis subset so partial
        /// runs never discard cached records for the rest of the library.
        var preservedRecords: [String: PhotoAnalysisRecord]
    }

    /// Load all valid cached asset records and similarity block clusters in one pass.
    /// Per-asset checkpoint files take precedence over the compact index because they
    /// may have been written just before an unexpected termination.
    /// `signatures` are the caller's precomputed `PhotoAnalysisRecord.signatures(for:)`.
    func loadState(for items: [PhotoItem], signatures: [String: String]? = nil) -> LoadedState {
        let compact = readCompactIndex()
        let baseRecords = compact?.records ?? [:]
        let baseBlocks = compact?.blocks ?? [:]

        // Discover any newer per-asset checkpoint files once via a single directory listing
        // rather than issuing 17,000+ stat/open syscalls on missing files.
        var perAssetFiles = Set<String>()
        if let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) {
            for name in files where name.hasSuffix(".plist") && name != "compact-index.plist" {
                perAssetFiles.insert(name)
            }
        }

        var result: [String: PhotoAnalysisRecord] = [:]
        var perAssetIDs = Set<String>()
        var itemIDs = Set<String>()
        itemIDs.reserveCapacity(items.count)
        result.reserveCapacity(items.count)
        for item in items {
            if Task.isCancelled { break }
            itemIDs.insert(item.id)
            let expectedSignature = signatures?[item.id] ?? PhotoAnalysisRecord.signature(for: item)
            let fileName = perAssetFileName(for: item.id)
            if perAssetFiles.contains(fileName),
               let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)),
               let decoded = try? PropertyListDecoder().decode(PhotoAnalysisRecord.self, from: data),
               decoded.signature == expectedSignature {
                result[item.id] = decoded
                perAssetIDs.insert(item.id)
                continue
            }
            if let cached = baseRecords[item.id], cached.signature == expectedSignature {
                result[item.id] = cached
            }
        }
        let preserved = baseRecords.count > itemIDs.count
            ? baseRecords.filter { !itemIDs.contains($0.key) }
            : [:]
        return LoadedState(records: result, blocks: baseBlocks, perAssetIDs: perAssetIDs, preservedRecords: preserved)
    }

    func save(_ record: PhotoAnalysisRecord, for item: PhotoItem) {
        writeBinaryPlist(record, to: url(for: item.id))
    }

    /// Persist merged asset records and block-level similarity clusters atomically into
    /// one compact binary plist, then remove already-merged per-asset checkpoint files.
    func saveState(records: [String: PhotoAnalysisRecord], preservedRecords: [String: PhotoAnalysisRecord] = [:],
                   blocks: [String: PhotoSimilarityBlockCache], prunePerAssetIDs: [String] = []) {
        var merged = preservedRecords
        for (id, record) in records { merged[id] = record }
        let payload = CompactIndex(records: merged, blocks: blocks)
        guard writeBinaryPlist(payload, to: indexURL) else { return }
        Self.writeLibraryMarker(Self.indexedIDs(records.keys, blocks: blocks.values), to: libraryMarkerURL)
        for id in prunePerAssetIDs {
            try? FileManager.default.removeItem(at: url(for: id))
        }
    }

    /// Per-asset checkpoints are pruned on every call. The compact index is only
    /// decoded once an asset has disappeared: that is the sole way it goes stale,
    /// and for a large library it is tens of megabytes of feature prints.
    func retainOnly(_ ids: Set<String>) {
        let names = Set(ids.map(perAssetFileName(for:)))
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "plist"
                && file.lastPathComponent != "compact-index.plist"
                && !names.contains(file.lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
        let present = Self.fingerprints(ids)
        if let recorded = try? Data(contentsOf: libraryMarkerURL), Self.isSubset(recorded, of: present) { return }
        if var compact = readCompactIndex() {
            let beforeRecords = compact.records.count
            let beforeBlocks = compact.blocks.count
            compact.records = compact.records.filter { ids.contains($0.key) }
            compact.blocks = compact.blocks.filter { _, block in
                block.clusters.allSatisfy { $0.allSatisfy(ids.contains) }
            }
            if compact.records.count != beforeRecords || compact.blocks.count != beforeBlocks {
                _ = writeBinaryPlist(compact, to: indexURL)
            }
            Self.writeLibraryMarker(Self.indexedIDs(compact.records.keys, blocks: compact.blocks.values), to: libraryMarkerURL)
        }
    }

    // MARK: - Staleness marker

    /// Which assets the compact index describes, as sorted 64-bit fingerprints.
    private var libraryMarkerURL: URL { directory.appendingPathComponent("library-ids.bin") }

    private static func indexedIDs<S: Sequence, B: Sequence>(_ records: S, blocks: B) -> Set<String>
    where S.Element == String, B.Element == PhotoSimilarityBlockCache {
        var ids = Set(records)
        for block in blocks { ids.formUnion(block.clusters.joined()) }
        return ids
    }

    private static func fingerprints(_ ids: Set<String>) -> [UInt64] {
        ids.map { id in
            SHA256.hash(data: Data(id.utf8)).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        }.sorted()
    }

    private static func writeLibraryMarker(_ ids: Set<String>, to url: URL) {
        let data = fingerprints(ids).withUnsafeBytes { Data($0) }
        try? data.write(to: url, options: .atomic)
    }

    /// True when no recorded fingerprint is missing. A fingerprint collision can
    /// only keep one already inert record on disk for longer.
    private static func isSubset(_ recorded: Data, of present: [UInt64]) -> Bool {
        let values: [UInt64]? = recorded.withUnsafeBytes { raw in
            guard raw.count % MemoryLayout<UInt64>.size == 0 else { return nil }
            return stride(from: 0, to: raw.count, by: MemoryLayout<UInt64>.size)
                .map { raw.loadUnaligned(fromByteOffset: $0, as: UInt64.self) }
        }
        guard let values else { return false }
        return Set(values).isSubset(of: present)
    }

    private func readPerAsset(for item: PhotoItem) -> PhotoAnalysisRecord? {
        guard let data = try? Data(contentsOf: url(for: item.id)),
              let record = try? PropertyListDecoder().decode(PhotoAnalysisRecord.self, from: data),
              record.signature == PhotoAnalysisRecord.signature(for: item) else {
            return nil
        }
        return record
    }

    private func readCompactIndex() -> CompactIndex? {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? PropertyListDecoder().decode(CompactIndex.self, from: data),
              decoded.version == 2 else { return nil }
        return decoded
    }

    @discardableResult
    private func writeBinaryPlist<T: Encodable>(_ value: T, to destination: URL) -> Bool {
        do {
            try ensureDirectoryPrepared()
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(value)
            #if os(iOS)
            try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: destination, options: .atomic)
            #endif
            return true
        } catch {
            directoryPrepared.withLock { $0 = false }
            // Cache loss costs computation only. The AppStore separately reports
            // failures to save user decisions and the completed group snapshot.
            return false
        }
    }

    private func ensureDirectoryPrepared() throws {
        let alreadyPrepared = directoryPrepared.withLock { $0 }
        if alreadyPrepared { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resourceURL = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? resourceURL.setResourceValues(values)
        directoryPrepared.withLock { $0 = true }
    }

    private func perAssetFileName(for id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).hexEncoded + ".plist"
    }

    private func url(for id: String) -> URL {
        directory.appendingPathComponent(perAssetFileName(for: id))
    }
}
