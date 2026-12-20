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
    var personNames: Set<String>?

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

    func restricted(to allowed: Set<String>) -> PhotoGroup? {
        var group = self
        group.memberIDs = memberIDs.filter(allowed.contains)
        return group.memberIDs.count >= 2 ? group : nil
    }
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
    var unfiledOnly: Bool?
    var personName: String?

    var favoriteFilter: FavoriteFilter?
    var sourceTags: Set<SourceTag>?
    var place: PhotoPlaceScope?
    /// Additional photo attributes. Location and camera share the existing filters.
    var infoKeys: [PhotoInfoField: Set<String>]?

    func matchesAlbum(_ item: PhotoItem) -> Bool {
        // A nil membership is still indexing or unavailable under limited access.
        if unfiledOnly == true { return item.albums?.isEmpty == true }
        guard let ids = albumIDs, !ids.isEmpty else { return true }
        return item.albums?.contains { ids.contains($0.id) } == true
    }

    /// Pre-resolves calendar day boundaries once before scanning a large library,
    /// avoiding O(N) Calendar arithmetic inside hot filtering loops.
    struct DateBounds: Sendable {
        let active: Bool
        let start: Date?
        let exclusiveEnd: Date?

        init(startDate: Date?, endDate: Date?, calendar: Calendar) {
            active = startDate != nil || endDate != nil
            start = startDate.map { calendar.startOfDay(for: $0) }
            exclusiveEnd = endDate.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        }

        @inline(__always)
        func contains(_ date: Date?) -> Bool {
            guard active else { return true }
            guard let date else { return false }
            if let start, date < start { return false }
            if let exclusiveEnd, date >= exclusiveEnd { return false }
            return true
        }
    }

    func contains(_ item: PhotoItem, groups: [PhotoGroup], calendar: Calendar = .current) -> Bool {
        contains(item, groups: groups, dateBounds: DateBounds(startDate: startDate, endDate: endDate, calendar: calendar))
    }

    func contains(_ item: PhotoItem, groups: [PhotoGroup], dateBounds: DateBounds) -> Bool {
        guard dateBounds.contains(item.createdAt) else { return false }
        if let place {
            if !place.contains(item) { return false }
        } else if let location, !location.contains(item) { return false } // Saved legacy sessions only.
        if let keys = cameraKeys, !keys.isEmpty, !keys.contains(item.camera?.key ?? CameraMetadata.unreadKey) { return false }
        if let infoKeys {
            for (field, keys) in infoKeys where !keys.isEmpty {
                if !keys.contains(field.key(for: item)) { return false }
            }
        }
        if let personName, item.personNames?.contains(personName) != true { return false }
        guard matchesAlbum(item) else { return false }
        if favoriteFilter == .only && !item.isFavorite { return false }
        if favoriteFilter == .exclude && item.isFavorite { return false }
        if let tags = sourceTags, !tags.isEmpty, tags.isDisjoint(with: item.sourceTags ?? []) { return false }
        switch category {
        case .all: return true
        case .screenshots: return item.isScreenshot
        case .nonScreenshots: return !item.isVideo && !item.isScreenshot
        case .people: return !item.isVideo && (item.personNames?.isEmpty == false || item.contentClassification?.hasPeople == true)
        case .noPeople: return !item.isVideo && item.personNames?.isEmpty != false && item.contentClassification?.hasPeople == false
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
        let bounds = DateBounds(startDate: startDate, endDate: endDate, calendar: calendar)
        guard category.isGroup else { return items.filter { contains($0, groups: groups, dateBounds: bounds) } }
        // Apply common boundaries once, then intersect group members by ID. A
        // group category must not search every group for every library asset.
        var boundary = self
        boundary.category = .all
        let candidates = items.filter { boundary.contains($0, groups: [], dateBounds: bounds) }
        let ids = Set(candidates.map(\.id))
        let kind: PhotoGroupKind = category == .duplicates ? .duplicate : .similar
        let groupedIDs = Set(groups.filter { $0.kind == kind && $0.memberIDs.filter(ids.contains).count >= 2 }.flatMap(\.memberIDs))
        return candidates.filter { groupedIDs.contains($0.id) }
    }
}

enum PhotoDecision: String, Codable, Sendable { case keep, delete, later }

struct DecisionChange: Codable, Sendable {
    var wasInheritedPending: Bool? = nil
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

struct SimilarGroupDraft: Codable, Equatable, Sendable {
    // Older drafts recorded only keep toggles. A false toggle was not an explicit removal.
    var choices: [String: Bool] = [:]
    var decisions: [String: PhotoDecision]? = nil
    var skipped = false

    var hasChoices: Bool { !choices.isEmpty || decisions?.isEmpty == false }

    func decision(for id: String) -> PhotoDecision? {
        decisions?[id] ?? (choices[id] == true ? .keep : nil)
    }

    mutating func setDecision(_ decision: PhotoDecision, for id: String) {
        if decisions == nil { decisions = [:] }
        decisions?[id] = decision
        choices[id] = nil
        skipped = false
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
    var roundSize: Int? = nil
    var anniversaryDate: Date? = nil
    var startedFromSwipeHome: Bool? = nil
    var isFeatured: Bool? = nil
    /// Fixed when a pool starts. Earlier decisions that are retained for
    /// group context must never look like cards swiped during this round.
    var initialSwipeCount: Int? = nil
    /// Automatic 20-photo pages share one review until the user taps Done.
    var swipeRunID: UUID? = nil
    var recentKeptIDs: [String]? = nil
    var groupSnapshot: [PhotoGroup]? = nil
    var historyBaseline: [String: PhotoHistoryRecord]? = nil
    var similarDrafts: [String: SimilarGroupDraft]? = nil
    // An earlier round's queue entry is only submitted here after an explicit choice.
    var inheritedPendingIDs: Set<String>? = nil
    var similarReviewIDs: Set<String> { Set(pendingIDs).subtracting(inheritedPendingIDs ?? []) }

    var pendingIDs: [String] { photoIDs.filter { decisions[$0] == .delete && !deletedIDs.contains($0) } }
    var decidedCount: Int {
        var count = 0
        for id in photoIDs {
            if deletedIDs.contains(id) { count += 1; continue }
            let d = decisions[id]
            if d == .keep || d == .delete { count += 1 }
        }
        return count
    }
    var remainingIDs: [String] { photoIDs.filter { decisions[$0] == nil && !deletedIDs.contains($0) } }
    var firstUndecidedID: String? {
        photoIDs.first { decisions[$0] == nil && !deletedIDs.contains($0) }
    }
    var laterIDs: [String] { photoIDs.filter { decisions[$0] == .later && !deletedIDs.contains($0) } }
    var isComplete: Bool { !photoIDs.isEmpty && decidedCount == photoIDs.count }

    var swipeProgress: (seen: Int, total: Int) {
        // Decisions and confirmed deletions are disjoint subsets of photoIDs.
        // Protecting a card removes it from photoIDs, so it also counts as seen.
        let remaining = max(0, photoIDs.count - decisions.count - deletedIDs.count)
        let total = max(remaining, initialSwipeCount ?? photoIDs.count)
        return (total - remaining, total)
    }

    var swipeKeepCount: Int {
        decisions.count { id, decision in decision == .keep && !wasPrefilled(id) }
    }

    func wasPrefilled(_ id: String) -> Bool {
        if inheritedPendingIDs?.contains(id) == true { return true }
        switch historyBaseline?[id]?.status {
        case .later, .pendingDeletion: return true
        case .keep: return (roundPreset ?? .custom) != .custom || scope.category == .similar
        default: return false
        }
    }

    /// Existing batch snapshots still decode. Only saved decisions advance
    /// the swipe queue, never tentative marks in an old comparison draft.
    mutating func resumeSwiping() {
        mode = .swipe
        guard initialSwipeCount == nil else { return }
        var inherited = inheritedPendingIDs ?? []
        var count = 0
        for id in photoIDs {
            let prior = historyBaseline?[id]?.status
            if prior == .later || (inheritedPendingIDs == nil && prior == .pendingDeletion) {
                inherited.insert(id)
            }
            if !wasPrefilled(id) { count += 1 }
        }
        initialSwipeCount = count
        inheritedPendingIDs = inherited
    }

    /// Single-pass snapshot of session progress so hot SwiftUI views never rescan
    /// large `photoIDs` arrays repeatedly within a single body evaluation.
    struct ProgressSnapshot: Equatable, Sendable {
        var totalCount = 0
        var decidedCount = 0
        var keepCount = 0
        var pendingCount = 0
        var laterCount = 0
        var remainingCount = 0
        var firstRemainingID: String?
        // Collect the next three IDs during the existing progress traversal.
        var upcomingIDs: [String] = []
        var secondRemainingID: String? { upcomingIDs.first }
        var hasThirdRemaining: Bool { upcomingIDs.count >= 2 }
        var pendingIDs: [String] = []
        var isComplete: Bool { totalCount > 0 && decidedCount == totalCount }
    }

    func progressSnapshot() -> ProgressSnapshot {
        var snap = ProgressSnapshot(totalCount: photoIDs.count)
        for id in photoIDs {
            if deletedIDs.contains(id) {
                snap.decidedCount += 1
                continue
            }
            switch decisions[id] {
            case .keep:
                snap.decidedCount += 1
                snap.keepCount += 1
            case .delete:
                snap.decidedCount += 1
                snap.pendingCount += 1
                snap.pendingIDs.append(id)
            case .later:
                snap.laterCount += 1
            case nil:
                snap.remainingCount += 1
                if snap.firstRemainingID == nil { snap.firstRemainingID = id }
                else if snap.upcomingIDs.count < 3 { snap.upcomingIDs.append(id) }
            }
        }
        return snap
    }

    /// Semantic next step for the Home screen so finished rounds do not nag the user to resume.
    enum HomeDisposition: Equatable, Sendable {
        case hidden
        case resumeWorkspace(decided: Int, total: Int, remaining: Int)
        case reviewPending(count: Int, decided: Int, total: Int, groupsSimilar: Bool)
    }

    var homeDisposition: HomeDisposition {
        let snap = progressSnapshot()
        if snap.remainingCount > 0 {
            return .resumeWorkspace(decided: snap.decidedCount, total: snap.totalCount, remaining: snap.remainingCount)
        }
        let currentPending = snap.pendingIDs.filter { inheritedPendingIDs?.contains($0) != true }.count
        if currentPending > 0 {
            return .reviewPending(count: currentPending, decided: snap.decidedCount, total: snap.totalCount, groupsSimilar: false)
        }
        return .hidden
    }

    mutating func setDecision(_ decision: PhotoDecision?, for ids: [String]) {
        setDecisions(Dictionary(uniqueKeysWithValues: Set(ids).map { ($0, decision) }))
    }

    /// One user operation creates one undo step, including adoption of an old pending item.
    mutating func setDecisions(_ updates: [String: PhotoDecision?], adoptingInherited: Bool = false) {
        // A single swipe needs only a membership check, not a copy of the whole album.
        let allowed = updates.count > 1 ? Set(photoIDs) : nil
        var changes: [DecisionChange] = []
        for (id, decision) in updates where !deletedIDs.contains(id) && (allowed?.contains(id) ?? photoIDs.contains(id)) {
            let inherited = inheritedPendingIDs?.contains(id) == true
            guard decisions[id] != decision || (adoptingInherited && inherited) else { continue }
            changes.append(DecisionChange(wasInheritedPending: inherited ? true : nil, photoID: id, previous: decisions[id]))
            inheritedPendingIDs?.remove(id)
            decisions[id] = decision
        }
        guard !changes.isEmpty else { return }
        undoHistory.append(changes)
        if undoHistory.count > 100 { undoHistory.removeFirst() }
    }

    mutating func undo() {
        guard let changes = undoHistory.popLast() else { return }
        for change in changes where !deletedIDs.contains(change.photoID) {
            decisions[change.photoID] = change.previous
            if change.wasInheritedPending == true { inheritedPendingIDs?.insert(change.photoID) }
        }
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
