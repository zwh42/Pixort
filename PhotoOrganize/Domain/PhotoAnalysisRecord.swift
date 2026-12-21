import Foundation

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
