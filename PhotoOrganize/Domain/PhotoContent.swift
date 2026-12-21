import CryptoKit
import Foundation
import os

/// Content labels can overlap. Absence of a successful result is never “no people”.
enum PhotoContentTag: String, Codable, CaseIterable, Sendable {
    case pets, food, nature, text
}

struct PhotoContentClassification: Codable, Equatable, Hashable, Sendable {
    var hasPeople: Bool
    var tags: Set<PhotoContentTag> = []
}

struct PhotoContentInput: Codable, Equatable, Sendable {
    var id: String
    var modifiedAt: Date?
    var width: Int
    var height: Int
    var video: Bool
    init(_ item: PhotoItem) {
        id = item.id; modifiedAt = item.modifiedAt
        width = item.pixelWidth; height = item.pixelHeight; video = item.isVideo
    }
}

struct PhotoContentRecord: Codable, Equatable, Sendable {
    static let version = "content-v1-face3-human2-animal2-classify2-text1-"
    var input: PhotoContentInput
    var signature: String
    var classification: PhotoContentClassification?
    var checkedAt: Date

    init(item: PhotoItem, classification: PhotoContentClassification?, checkedAt: Date = Date()) {
        input = PhotoContentInput(item)
        signature = Self.signature(for: item)
        self.classification = classification
        self.checkedAt = checkedAt
    }

    func matches(_ item: PhotoItem) -> Bool { signature.hasPrefix(Self.version) && input == PhotoContentInput(item) }
    func shouldRetry(now: Date = Date()) -> Bool {
        classification == nil && now.timeIntervalSince(checkedAt) >= 60 * 60
    }

    static func signature(for item: PhotoItem) -> String {
        // Independent of duplicate/feature caches; tuning content labels doesn't
        // invalidate hashes, keeper suggestions, user labels or active sessions.
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let input = PhotoContentInput(item)
        let data = (try? encoder.encode(input)) ?? Data(item.id.utf8)
        return Self.version + SHA256.hash(data: data).hexEncoded
    }
}

struct PhotoContentIndex: Codable, Equatable, Sendable {
    var records: [String: PhotoContentRecord] = [:]

    func record(for item: PhotoItem) -> PhotoContentRecord? {
        guard let record = records[item.id], record.matches(item) else { return nil }
        return record
    }
    func applying(to item: PhotoItem) -> PhotoItem {
        guard !records.isEmpty else { return item }
        var item = item
        item.contentClassification = record(for: item)?.classification
        return item
    }
    mutating func retainOnly(_ photos: [PhotoItem]) {
        let ids = Set(photos.map(\.id))
        records = records.filter { ids.contains($0.key) }
    }
}

/// Aggregate only numeric observations; OCR text, faces and identity embeddings
/// are never stored. These cutoffs are app heuristics, not an accuracy guarantee.
enum PhotoContentRules {
    static let foodIdentifiers: Set<String> = ["food", "dessert", "seafood", "fruit", "vegetable", "baked_goods", "drink", "coffee", "tea_drink", "bread", "pizza", "cake", "salad", "soup", "pasta", "sandwich", "sushi"]
    static let natureIdentifiers: Set<String> = ["beach", "forest", "mountain", "waterfall", "ocean", "lake", "river", "desert", "flower", "snow", "garden", "grass", "tree", "hill", "moon"]
    static let textIdentifiers: Set<String> = ["document", "receipt"]

    static func classify(faceConfidences: [Float], humanConfidences: [Float], petConfidences: [Float],
                         labels: [String: Float], textRegionAreas: [Double]) -> PhotoContentClassification {
        let people = faceConfidences.contains { $0.isFinite && $0 >= 0.6 }
            || humanConfidences.contains { $0.isFinite && $0 >= 0.6 }
        var tags = Set<PhotoContentTag>()
        if petConfidences.contains(where: { $0.isFinite && $0 >= 0.7 }) { tags.insert(.pets) }
        func matches(_ identifiers: Set<String>, threshold: Float) -> Bool {
            identifiers.contains { id in labels[id].map { $0.isFinite && $0 >= threshold } ?? false }
        }
        if matches(["cat", "dog"], threshold: 0.65) { tags.insert(.pets) }
        let beverageWithContainer = matches(["drink"], threshold: 0.4)
            && matches(["cup", "drinking_glass"], threshold: 0.8)
        if matches(foodIdentifiers, threshold: 0.55) || beverageWithContainer { tags.insert(.food) }
        if matches(natureIdentifiers, threshold: 0.55) { tags.insert(.nature) }
        // Detect text regions without transcribing private documents. A small sign
        // alone does not make a photo a text document; labels and region coverage help.
        let regions = textRegionAreas.filter { $0.isFinite && $0 >= 0.002 && $0 <= 1 }
        if matches(textIdentifiers, threshold: 0.55) || (regions.count >= 3 && regions.reduce(0, +) >= 0.06) {
            tags.insert(.text)
        }
        return PhotoContentClassification(hasPeople: people, tags: tags)
    }
}

/// A per-asset atomic checkpoint survives a kill before the AppStore next saves.
struct PhotoContentCache: Sendable {
    let directory: URL
    // A full classification saves one checkpoint per photo; prepare the directory once.
    private let directoryPrepared = OSAllocatedUnfairLock(initialState: false)
    func record(for item: PhotoItem) -> PhotoContentRecord? {
        guard let data = try? Data(contentsOf: url(item.id)),
              let record = try? PropertyListDecoder().decode(PhotoContentRecord.self, from: data), record.matches(item) else { return nil }
        return record
    }
    func save(_ record: PhotoContentRecord, id: String) {
        do {
            try prepareDirectory()
            let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
            let data = try encoder.encode(record)
            #if os(iOS)
            try data.write(to: url(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url(id), options: .atomic)
            #endif
        } catch { /* An unavailable cache never suppresses this run's result. */ }
    }
    private func prepareDirectory() throws {
        if directoryPrepared.withLock({ $0 }) { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resourceURL = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? resourceURL.setResourceValues(values)
        directoryPrepared.withLock { $0 = true }
    }
    func retainOnly(_ ids: Set<String>) {
        let allowed = Set(ids.map { url($0).lastPathComponent })
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "plist" && !allowed.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
    private func url(_ id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).hexEncoded
        return directory.appendingPathComponent(key + ".plist")
    }
}
