import CryptoKit
import Foundation

enum PhotoAnalysisNetwork: Sendable, Equatable {
    case unknown, offline, wifi, wired, cellular, other

    var isOnline: Bool { self != .offline && self != .unknown }
    var downloadsWithoutConsent: Bool { self == .wifi || self == .wired }
}

struct LocalOriginalRecord: Codable, Equatable, Sendable {
    var modifiedAt: Date?
    var available: Bool
    var checkedAt: Date? = Date()

    /// A sorting hint, never proof for a PhotoKit read or deletion. iOS may evict
    /// originals without changing the asset's modification date.
    var isRecent: Bool { checkedAt.map { Date().timeIntervalSince($0) < 24 * 60 * 60 } ?? false }
}

/// Saves coverage even when no groups were found. The signature covers only inputs
/// used by the analyzer, so reading camera metadata or resolving places stays cheap.
struct PhotoAnalysisSnapshot: Codable, Equatable, Sendable {
    var signature: String
    var totalCount: Int
    var analyzedCount: Int
    var unavailableCount: Int
    var isComplete: Bool
    var cloudUnavailableCount: Int? = nil
    var networkDownloadsAllowed: Bool? = nil

    init(photos: [PhotoItem], result: AnalysisResult, completed: Bool, networkDownloadsAllowed: Bool = false) {
        self.init(signature: Self.signature(for: photos), totalCount: photos.count, result: result,
                  completed: completed, networkDownloadsAllowed: networkDownloadsAllowed)
    }

    init(signature: String, totalCount: Int, result: AnalysisResult, completed: Bool, networkDownloadsAllowed: Bool) {
        self.signature = signature
        self.totalCount = totalCount
        analyzedCount = result.analyzedCount
        unavailableCount = result.unavailableCount
        isComplete = completed && result.analyzedCount >= totalCount
        cloudUnavailableCount = result.cloudUnavailableCount
        self.networkDownloadsAllowed = networkDownloadsAllowed
    }

    func matches(_ photos: [PhotoItem]) -> Bool {
        // A protection change can invalidate the snapshot without rehashing the entire library.
        totalCount == photos.count && signature == Self.signature(for: photos)
    }

    /// Album membership, locations and UI metadata can refresh while a scan is
    /// running. Only changes to the analyzer's actual inputs require a restart.
    static func hasSameInputs(_ previous: [PhotoItem], _ current: [PhotoItem]) -> Bool {
        guard previous.count == current.count else { return false }
        let inputs = Dictionary(previous.map { ($0.id, Input(photo: $0)) }, uniquingKeysWith: { _, last in last })
        return current.allSatisfy { inputs[$0.id] == Input(photo: $0) }
    }

    // Bump this version when feature extraction, thresholds or grouping change.
    private static let assetDomain = "photo-analysis-v1-vision2-0.32-2h-30"
    private static let libraryDomain = "photo-analysis-v2-vision2-burst1"

    static func signature(for photos: [PhotoItem], assetOnly: Bool = false) -> String {
        var digest = SHA256()
        digest.update(data: Data((assetOnly ? assetDomain : libraryDomain).utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for photo in photos.sorted(by: { $0.id < $1.id }) {
            guard feed(photo, into: &digest, encoder: encoder) else { return UUID().uuidString }
        }
        return digest.finalize().hexEncoded
    }

    /// The asset-only signature of one photo, as consumed by `signature(for:assetOnly:)`.
    static func assetSignature(for photo: PhotoItem, encoder: JSONEncoder) -> String {
        var digest = SHA256()
        digest.update(data: Data(assetDomain.utf8))
        guard feed(photo, into: &digest, encoder: encoder) else { return UUID().uuidString }
        return digest.finalize().hexEncoded
    }

    /// Input contains only finite PhotoKit dates, strings, integers and booleans.
    private static func feed(_ photo: PhotoItem, into digest: inout SHA256, encoder: JSONEncoder) -> Bool {
        guard let data = try? encoder.encode(Input(photo: photo)) else { return false }
        digest.update(data: data)
        digest.update(data: Data([0x0A]))
        return true
    }

    private struct Input: Encodable, Equatable {
        var id: String
        var createdAt: Date?
        var modifiedAt: Date?
        var width: Int
        var height: Int
        var screenshot: Bool
        var live: Bool
        var video: Bool
        var favorite: Bool

        init(photo: PhotoItem) {
            id = photo.id; createdAt = photo.createdAt; modifiedAt = photo.modifiedAt
            width = photo.pixelWidth; height = photo.pixelHeight
            screenshot = photo.isScreenshot; live = photo.isLive
            video = photo.isVideo; favorite = photo.isFavorite
        }
    }
}

extension Sequence where Element == UInt8 {
    /// Lowercase hexadecimal, two digits per byte. Every cache key and signature
    /// is produced per asset, where `String(format:)` costs more than the hash.
    var hexEncoded: String {
        let digits = Array("0123456789abcdef".utf8)
        var text = [UInt8]()
        text.reserveCapacity(64)
        for byte in self {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: text, as: UTF8.self)
    }
}
