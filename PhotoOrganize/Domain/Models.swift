import Foundation

enum LibrarySource: String, Codable, Sendable {
    case demo, system
    var title: String { self == .demo ? L("演示图库") : L("系统相册") }
}

enum OrganizeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case swipe, batch
    var id: String { rawValue }
    var title: String { self == .swipe ? L("滑动整理") : L("批量整理") }
    var shortTitle: String { self == .swipe ? L("滑动") : L("批量") }
}

enum PhotoCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case duplicates, similar, all, screenshots, nonScreenshots, people, noPeople, pets, food, nature, textDocuments, unclassified
    case portraits, panoramas, live, videos, recordings, bursts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .duplicates: L("重复照片")
        case .similar: L("相似照片")
        case .all: L("全部照片")
        case .screenshots: L("截图")
        case .nonScreenshots: L("非截图照片")
        case .people: L("有人物")
        case .noPeople: L("未检出人物")
        case .pets: L("猫狗宠物")
        case .food: L("美食")
        case .nature: L("自然风景")
        case .textDocuments: L("文字资料")
        case .unclassified: L("待识别照片")
        case .portraits: L("人像模式")
        case .panoramas: L("全景照片")
        case .live: L("实况照片")
        case .videos: L("视频")
        case .recordings: L("屏幕录制")
        case .bursts: L("连拍")
        }
    }
    var isGroup: Bool { self == .duplicates || self == .similar }
    static let contentCategories: [PhotoCategory] = [.people, .noPeople, .pets, .food, .nature, .textDocuments, .unclassified]
    static let mediaCategories: [PhotoCategory] = [.nonScreenshots, .portraits, .panoramas, .live, .videos, .recordings, .bursts]
    var isContent: Bool { Self.contentCategories.contains(self) }
}

struct PhotoItem: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var createdAt: Date?
    var latitude: Double?
    var longitude: Double?
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var isScreenshot = false
    var isLive = false
    var isVideo = false
    var isScreenRecording = false
    var burstID: String?
    var isFavorite = false
    var demoResource: String?
    var isCloudPlaceholder = false
    var modifiedAt: Date?
    var camera: CameraMetadata?
    var albums: [PhotoAlbum]?
    var sourceTags: Set<SourceTag>?
    var place: PhotoPlace?
    var isOriginalAvailableLocally: Bool? = nil
    var contentClassification: PhotoContentClassification? = nil
    // Optional for migration: old snapshots did not retain these PhotoKit flags.
    var isPortrait: Bool? = nil
    var isPanorama: Bool? = nil

    var subtitle: String {
        if isScreenshot { return L("截图") }
        if isScreenRecording { return L("录屏") }
        if isLive { return "LIVE" }
        if isVideo { return L("视频") }
        return L("照片")
    }

    /// Retain identity, dates and media flags while stripping rebuildable index
    /// payloads before persisting inside long-lived history records.
    var compactForHistory: PhotoItem {
        PhotoItem(
            id: id,
            createdAt: createdAt,
            latitude: latitude,
            longitude: longitude,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            isScreenshot: isScreenshot,
            isLive: isLive,
            isVideo: isVideo,
            isScreenRecording: isScreenRecording,
            burstID: burstID,
            isFavorite: isFavorite,
            demoResource: demoResource,
            isCloudPlaceholder: isCloudPlaceholder,
            modifiedAt: modifiedAt,
            isPortrait: isPortrait,
            isPanorama: isPanorama
        )
    }
}

enum PhotoGroupKind: String, Codable, Sendable { case duplicate, similar }

struct PhotoGroup: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var kind: PhotoGroupKind
    var memberIDs: [String]
    var suggestedKeepID: String
    var reason: String
}

struct GeographicScope: Codable, Equatable, Sendable {
    var latitude: Double
    var longitude: Double
    var radiusKM: Double = 5
    // Persist the stable default key; translate only when presenting it.
    var name: String = "地图选定区域"
    var includesUnknown = false

    func contains(_ item: PhotoItem) -> Bool {
        guard let lat = item.latitude, let lon = item.longitude else { return includesUnknown }
        let factor = Double.pi / 180
        let dlat = (lat - latitude) * factor
        let dlon = (lon - longitude) * factor
        let a = pow(sin(dlat / 2), 2) + cos(latitude * factor) * cos(lat * factor) * pow(sin(dlon / 2), 2)
        let distance = 6371 * 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return distance <= radiusKM
    }
}

struct PhotoScope: Codable, Equatable, Sendable {
    var category: PhotoCategory = .all
    var startDate: Date?
    var endDate: Date?
    var location: GeographicScope?
    var cameraKeys: Set<String>?
    var albumIDs: Set<String>?
    var favoriteFilter: FavoriteFilter?
    var sourceTags: Set<SourceTag>?
    var place: PhotoPlaceScope?

    func contains(_ item: PhotoItem, groups: [PhotoGroup], calendar: Calendar = .current) -> Bool {
        if startDate != nil || endDate != nil {
            guard let date = item.createdAt else { return false }
            if let startDate, date < calendar.startOfDay(for: startDate) { return false }
            if let endDate,
               let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)),
               date >= exclusiveEnd { return false }
        }
        if let place {
            if !place.contains(item) { return false }
        } else if let location, !location.contains(item) { return false } // Saved legacy sessions only.
        if let keys = cameraKeys, !keys.isEmpty, !keys.contains(item.camera?.key ?? CameraMetadata.unreadKey) { return false }
        if let ids = albumIDs, !ids.isEmpty, !ids.contains(where: { id in item.albums?.contains(where: { $0.id == id }) == true }) { return false }
        if favoriteFilter == .only && !item.isFavorite { return false }
        if favoriteFilter == .exclude && item.isFavorite { return false }
        if let tags = sourceTags, !tags.isEmpty, tags.isDisjoint(with: item.sourceTags ?? []) { return false }
        switch category {
        case .all: return true
        case .screenshots: return item.isScreenshot
        case .nonScreenshots: return !item.isVideo && !item.isScreenshot
        case .people: return !item.isVideo && item.contentClassification?.hasPeople == true
        case .noPeople: return !item.isVideo && item.contentClassification?.hasPeople == false
        case .pets: return !item.isVideo && item.contentClassification?.tags.contains(.pets) == true
        case .food: return !item.isVideo && item.contentClassification?.tags.contains(.food) == true
        case .nature: return !item.isVideo && item.contentClassification?.tags.contains(.nature) == true
        case .textDocuments: return !item.isVideo && item.contentClassification?.tags.contains(.text) == true
        case .unclassified: return !item.isVideo && item.contentClassification == nil
        case .portraits: return !item.isVideo && item.isPortrait == true
        case .panoramas: return !item.isVideo && item.isPanorama == true
        case .live: return item.isLive
        case .videos: return item.isVideo
        case .recordings: return item.isScreenRecording
        case .bursts: return item.burstID != nil
        case .duplicates, .similar:
            let kind: PhotoGroupKind = category == .duplicates ? .duplicate : .similar
            return groups.contains { $0.kind == kind && $0.memberIDs.contains(item.id) }
        }
    }

    func filtered(_ items: [PhotoItem], groups: [PhotoGroup], calendar: Calendar = .current) -> [PhotoItem] {
        guard category.isGroup else { return items.filter { contains($0, groups: groups, calendar: calendar) } }
        // Apply common boundaries once, then intersect group members by ID. A
        // group category must not search every group for every library asset.
        var boundary = self
        boundary.category = .all
        let candidates = items.filter { boundary.contains($0, groups: [], calendar: calendar) }
        let ids = Set(candidates.map(\.id))
        let kind: PhotoGroupKind = category == .duplicates ? .duplicate : .similar
        let groupedIDs = Set(groups.filter { $0.kind == kind && $0.memberIDs.filter(ids.contains).count >= 2 }.flatMap(\.memberIDs))
        return candidates.filter { groupedIDs.contains($0.id) }
    }
}

enum PhotoDecision: String, Codable, Sendable { case keep, delete, later }

struct DecisionChange: Codable, Sendable {
    var photoID: String
    var previous: PhotoDecision?
}

struct DeletionSummary: Codable, Equatable, Sendable {
    let photoCount: Int
    let videoCount: Int
    let estimatedBytes: Int64
    let libraryCountBeforeDeletion: Int

    var libraryFraction: Double {
        guard libraryCountBeforeDeletion > 0 else { return 0 }
        return Double(photoCount + videoCount) / Double(libraryCountBeforeDeletion)
    }
}

struct OrganizeSession: Identifiable, Codable, Sendable {
    var id = UUID()
    var source: LibrarySource
    var mode: OrganizeMode
    var scope: PhotoScope
    var photoIDs: [String]
    var decisions: [String: PhotoDecision] = [:]
    var undoHistory: [[DecisionChange]] = []
    var createdAt = Date()
    var deletedIDs: Set<String> = []
    var lastResult: String?
    var lastDeletionSummary: DeletionSummary? = nil
    var roundPreset: RoundPreset? = nil
    var groupSnapshot: [PhotoGroup]? = nil
    var historyBaseline: [String: PhotoHistoryRecord]? = nil

    var pendingIDs: [String] { photoIDs.filter { decisions[$0] == .delete && !deletedIDs.contains($0) } }
    var decidedCount: Int { photoIDs.filter { decisions[$0] == .keep || decisions[$0] == .delete || deletedIDs.contains($0) }.count }
    var remainingIDs: [String] { photoIDs.filter { decisions[$0] == nil && !deletedIDs.contains($0) } }
    var laterIDs: [String] { photoIDs.filter { decisions[$0] == .later && !deletedIDs.contains($0) } }
    var isComplete: Bool { !photoIDs.isEmpty && decidedCount == photoIDs.count }

    mutating func setDecision(_ decision: PhotoDecision?, for ids: [String]) {
        let allowed = Set(photoIDs).subtracting(deletedIDs)
        let validIDs = Array(Set(ids)).filter { allowed.contains($0) && decisions[$0] != decision }
        guard !validIDs.isEmpty else { return }
        undoHistory.append(validIDs.map { DecisionChange(photoID: $0, previous: decisions[$0]) })
        if undoHistory.count > 100 { undoHistory.removeFirst() }
        for id in validIDs { decisions[id] = decision }
    }

    mutating func undo() {
        guard let changes = undoHistory.popLast() else { return }
        for change in changes where !deletedIDs.contains(change.photoID) { decisions[change.photoID] = change.previous }
    }

    mutating func recordDeleted(_ ids: [String]) {
        let valid = Set(ids).intersection(pendingIDs)
        deletedIDs.formUnion(valid)
        for id in valid { decisions[id] = nil }
        undoHistory.removeAll()
    }

    /// Removes assets confirmed deleted via global review even if they weren't marked
    /// pending inside the active session (prevents ghost "inaccessible" cards in swipe/batch).
    mutating func excludeDeletedFromOtherTasks(_ ids: Set<String>) {
        let overlap = ids.intersection(photoIDs).subtracting(deletedIDs)
        guard !overlap.isEmpty else { return }
        deletedIDs.formUnion(overlap)
        for id in overlap { decisions[id] = nil }
        undoHistory = undoHistory.compactMap { changes in
            let remaining = changes.filter { !overlap.contains($0.photoID) }
            return remaining.isEmpty ? nil : remaining
        }
    }
}

struct AnalysisResult: Sendable {
    var groups: [PhotoGroup]
    var analyzedCount: Int
    var unavailableCount: Int
    var cloudUnavailableCount: Int = 0
}
