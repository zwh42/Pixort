import Foundation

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

enum PhotoDateOrder: String, Codable, CaseIterable, Sendable {
    case newestFirst, oldestFirst

    var title: String { self == .oldestFirst ? L("从旧到新") : L("从新到旧") }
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
    /// Absent in old snapshots. Nil preserves the local-originals-first feed.
    var dateOrder: PhotoDateOrder?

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

/// Date shortcuts return inclusive local calendar days. No 24-hour arithmetic:
/// DST, leap years and month boundaries are handled by the selected calendar.
enum PhotoDateShortcut: String, CaseIterable, Sendable {
    case lastWeek, lastThirtyDays, thisMonth, lastMonth, thisYear, lastYear

    func dates(at now: Date, calendar: Calendar = .current) -> ClosedRange<Date>? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .lastWeek, .lastThirtyDays:
            guard let start = calendar.date(byAdding: .day, value: self == .lastWeek ? -6 : -29, to: today) else { return nil }
            return start...today
        case .thisMonth, .lastMonth, .thisYear, .lastYear:
            let unit: Calendar.Component = self == .thisMonth || self == .lastMonth ? .month : .year
            let offset = self == .lastMonth || self == .lastYear ? -1 : 0
            guard let reference = calendar.date(byAdding: unit, value: offset, to: today),
                  let period = calendar.dateInterval(of: unit, for: reference),
                  let lastDay = calendar.date(byAdding: .day, value: -1, to: period.end) else { return nil }
            return period.start...lastDay
        }
    }
}
