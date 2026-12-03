import Foundation

enum RoundPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case custom, thisMonth, randomTwenty
    var id: String { rawValue }
    var title: String {
        switch self {
        case .custom: L("自定义范围")
        case .thisMonth: L("本月未整理")
        case .randomTwenty: L("随机20张")
        }
    }
}

enum PhotoHistoryStatus: String, Codable, Sendable {
    case keep, pendingDeletion, later, deleted
    var title: String {
        switch self {
        case .keep: L("已保留")
        case .pendingDeletion: L("待删")
        case .later: L("稍后再看")
        case .deleted: L("已确认删除")
        }
    }
    var isDecided: Bool { self != .later }
    init(_ decision: PhotoDecision) {
        switch decision {
        case .keep: self = .keep
        case .delete: self = .pendingDeletion
        case .later: self = .later
        }
    }
}

struct PhotoHistoryRecord: Codable, Equatable, Identifiable, Sendable {
    var source: LibrarySource
    var photo: PhotoItem
    var status: PhotoHistoryStatus
    var updatedAt: Date
    var id: String { "\(source.rawValue):\(photo.id)" }
}

/// Latest explicit outcome per asset, independent of the active task and its cache.
struct OrganizeHistory: Codable, Equatable, Sendable {
    private(set) var records: [String: PhotoHistoryRecord] = [:]

    func record(_ id: String, source: LibrarySource) -> PhotoHistoryRecord? { records["\(source.rawValue):\(id)"] }
    func items(for source: LibrarySource) -> [PhotoHistoryRecord] {
        records.values.filter { $0.source == source }.sorted {
            $0.updatedAt == $1.updatedAt ? $0.id < $1.id : $0.updatedAt > $1.updatedAt
        }
    }
    func ids(for source: LibrarySource) -> Set<String> { Set(records.values.filter { $0.source == source }.map { $0.photo.id }) }
    mutating func set(_ status: PhotoHistoryStatus, photo: PhotoItem, source: LibrarySource, now: Date = Date()) {
        let record = PhotoHistoryRecord(source: source, photo: photo.compactForHistory, status: status, updatedAt: now)
        records[record.id] = record
    }
    mutating func restore(_ record: PhotoHistoryRecord?, id: String, source: LibrarySource) {
        records["\(source.rawValue):\(id)"] = record
    }
    mutating func remove(_ ids: Set<String>, source: LibrarySource) {
        for id in ids { records["\(source.rawValue):\(id)"] = nil }
    }
    mutating func resetDemo() { records = records.filter { $0.value.source != .demo } }
    mutating func refreshPhotos(_ photos: [PhotoItem], source: LibrarySource) {
        for photo in photos {
            let key = "\(source.rawValue):\(photo.id)"
            if records[key] != nil { records[key]?.photo = photo.compactForHistory }
        }
    }
    mutating func migrate(_ session: OrganizeSession?, queue: PendingReviewQueue, photos: [PhotoItem]) {
        let lookup = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        if let session {
            for id in session.photoIDs where record(id, source: session.source) == nil {
                let photo = lookup[id] ?? PhotoItem(id: id)
                if session.deletedIDs.contains(id) { set(.deleted, photo: photo, source: session.source) }
                else if let decision = session.decisions[id] { set(PhotoHistoryStatus(decision), photo: photo, source: session.source) }
            }
        }
        for item in queue.records {
            set(PhotoHistoryStatus(item.intent), photo: item.photo, source: item.source, now: item.updatedAt)
        }
    }

    func months(photos: [PhotoItem], source: LibrarySource, calendar: Calendar = .current) -> [MonthProgress] {
        var available = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        // Only our confirmed outcomes count as removed, never inaccessible assets.
        for record in records.values where record.source == source && record.status == .deleted {
            if available[record.photo.id] == nil { available[record.photo.id] = record.photo }
        }
        var buckets: [String: MonthProgress] = [:]
        for photo in available.values {
            let month = photo.createdAt.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
            let key = month.map { String($0.timeIntervalSince1970) } ?? "unknown"
            var progress = buckets[key] ?? MonthProgress(id: key, start: month)
            progress.total += 1
            if let status = record(photo.id, source: source)?.status {
                if status.isDecided { progress.decided += 1 }
                if status == .later { progress.later += 1 }
                if status == .deleted { progress.deleted += 1 }
            }
            buckets[key] = progress
        }
        return buckets.values.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }
}

struct MonthProgress: Identifiable, Equatable, Sendable {
    var id: String
    var start: Date?
    var total = 0
    var decided = 0
    var later = 0
    var deleted = 0
    var unreviewed: Int { max(0, total - decided - later) }
    var title: String {
        start.map { $0.formatted(.dateTime.year().month(.wide).locale(AppLanguage.shared.locale)) } ?? L("日期未知")
    }
    func contains(_ photo: PhotoItem, calendar: Calendar = .current) -> Bool {
        guard let start else { return photo.createdAt == nil }
        guard let date = photo.createdAt, let interval = calendar.dateInterval(of: .month, for: start) else { return false }
        return date >= interval.start && date < interval.end
    }
}

struct RoundPlan: Sendable {
    var scope: PhotoScope
    var photoIDs: [String]
    var groups: [PhotoGroup]
    var newCount: Int
}

/// Immutable inputs captured cheaply on MainActor, evaluated on a worker. The
/// scope screen needs counts, not a freshly sorted copy of every asset per frame.
struct ScopePreviewInput: Sendable {
    var photos: [PhotoItem]
    var groups: [PhotoGroup]
    var source: LibrarySource
    var protection: PhotoProtection
    var origins: PhotoOriginIndex
    var places: PhotoPlaceIndex
    var contentIndex: PhotoContentIndex
    var localOriginals: [String: LocalOriginalRecord]
    var history: OrganizeHistory
    var pendingReviews: [PendingReview]

    func summarize(scope: PhotoScope, preset: RoundPreset, seed: UInt64,
                   now: Date = Date(), calendar: Calendar = .current) -> ScopePreviewSummary? {
        let excluded = protection.ids(for: source)
        var items: [PhotoItem] = []
        items.reserveCapacity(photos.count)
        for photo in photos where !excluded.contains(photo.id) {
            guard !Task.isCancelled else { return nil }
            var item = places.applying(to: origins.applying(to: photo, source: source), source: source)
            if source == .system {
                item = contentIndex.applying(to: item)
                if let record = localOriginals[item.id], record.modifiedAt == item.modifiedAt, record.isRecent {
                    item.isOriginalAvailableLocally = record.available
                }
            }
            items.append(item)
        }
        var summary = ScopePreviewSummary()
        summary.libraryCount = items.count
        var boundary = scope
        boundary.category = .all
        let candidates = items.filter { boundary.contains($0, groups: [], calendar: calendar) }
        // Apply date/place/source constraints once, then count all categories.
        // Group membership is indexed once instead of searching every group per photo.
        for category in PhotoCategory.allCases where !category.isGroup {
            guard !Task.isCancelled else { return nil }
            let filter = PhotoScope(category: category)
            summary.categoryCounts[category] = candidates.reduce(0) {
                $0 + (filter.contains($1, groups: [], calendar: calendar) ? 1 : 0)
            }
        }
        let allowed = Set(candidates.map(\.id))
        for category in [PhotoCategory.duplicates, .similar] {
            let kind: PhotoGroupKind = category == .duplicates ? .duplicate : .similar
            summary.categoryCounts[category] = groups.reduce(0) { count, group in
                count + (group.kind == kind && group.memberIDs.lazy.filter(allowed.contains).prefix(2).count == 2 ? 1 : 0)
            }
        }
        guard !Task.isCancelled else { return nil }
        if preset == .custom {
            summary.photoCount = scope.category.isGroup
                ? scope.filtered(candidates, groups: groups, calendar: calendar).count
                : summary.categoryCounts[scope.category, default: 0]
            summary.newCount = summary.photoCount
        } else {
            let handled = history.ids(for: source).union(pendingReviews.map { $0.photo.id })
            let plan = RoundPlanner.plan(photos: items, groups: groups, scope: scope, preset: preset,
                                         handled: handled, seed: seed, now: now, calendar: calendar)
            summary.photoCount = plan.photoIDs.count
            summary.newCount = plan.newCount
        }
        summary.contentTotal = items.lazy.filter { !$0.isVideo }.count
        summary.contentRecognized = items.lazy.filter { !$0.isVideo && $0.contentClassification != nil }.count
        return Task.isCancelled ? nil : summary
    }
}

struct ScopePreviewSummary: Equatable, Sendable {
    var categoryCounts: [PhotoCategory: Int] = [:]
    var libraryCount = 0
    var photoCount = 0
    var newCount = 0
    var contentTotal = 0
    var contentRecognized = 0
}

enum RoundPlanner {
    static func monthScope(_ scope: PhotoScope, now: Date, calendar: Calendar = .current) -> PhotoScope {
        var result = scope
        if let interval = calendar.dateInterval(of: .month, for: now) {
            result.startDate = interval.start
            result.endDate = calendar.date(byAdding: .day, value: -1, to: interval.end)
        }
        return result
    }

    /// The limit applies to new photos, never to group members. Boundaries imposed
    /// by the user remain authoritative; previously kept members are comparison context.
    static func plan(photos: [PhotoItem], groups: [PhotoGroup], scope: PhotoScope, preset: RoundPreset,
                     handled: Set<String>, seed: UInt64, now: Date = Date(), calendar: Calendar = .current) -> RoundPlan {
        let scope = preset == .thisMonth ? monthScope(scope, now: now, calendar: calendar) : scope
        let candidates = scope.filtered(photos, groups: groups, calendar: calendar).enumerated().sorted {
            let left = $0.element.isOriginalAvailableLocally == true ? 0 : 1
            let right = $1.element.isOriginalAvailableLocally == true ? 0 : 1
            return left == right ? $0.offset < $1.offset : left < right
        }.map(\.element)
        let ids = candidates.map(\.id)
        let allowed = Set(ids)
        let scopedGroups = groups.compactMap { original -> PhotoGroup? in
            var group = original
            group.memberIDs = group.memberIDs.filter(allowed.contains)
            return group.memberIDs.count >= 2 ? group : nil
        }
        if preset == .custom {
            return RoundPlan(scope: scope, photoIDs: ids, groups: scopedGroups, newCount: ids.count)
        }
        // Star edges give linear storage even for a large group. Traversal merges
        // overlapping duplicate/similar groups into one indivisible component.
        var edges: [String: [String]] = [:]
        for group in scopedGroups {
            guard let first = group.memberIDs.first else { continue }
            for id in group.memberIDs.dropFirst() {
                edges[first, default: []].append(id)
                edges[id, default: []].append(first)
            }
        }
        var visited = Set<String>(), units: [[String]] = []
        for id in ids where !visited.contains(id) {
            var stack = [id], unit: [String] = []
            visited.insert(id)
            while let current = stack.popLast() {
                unit.append(current)
                for next in edges[current] ?? [] where visited.insert(next).inserted { stack.append(next) }
            }
            if unit.contains(where: { !handled.contains($0) }) { units.append(unit) }
        }
        if preset == .randomTwenty {
            var generator = RoundRandomGenerator(state: seed)
            units.shuffle(using: &generator)
            let local = Set(candidates.filter { $0.isOriginalAvailableLocally == true }.map(\.id))
            units = units.enumerated().sorted {
                let left = $0.element.contains(where: local.contains) ? 0 : 1
                let right = $1.element.contains(where: local.contains) ? 0 : 1
                return left == right ? $0.offset < $1.offset : left < right
            }.map(\.element)
        }
        var selected: [String] = [], newCount = 0
        for unit in units {
            selected.append(contentsOf: unit)
            newCount += unit.filter { !handled.contains($0) }.count
            if preset == .randomTwenty && newCount >= 20 { break }
        }
        let selectedIDs = Set(selected)
        // Keep the library's order within a group, while randomizing group order.
        let positions = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        if preset == .randomTwenty {
            selected = units.prefix(while: { !$0.isEmpty && selectedIDs.contains($0[0]) })
                .flatMap { $0.sorted { positions[$0, default: 0] < positions[$1, default: 0] } }
        } else { selected = ids.filter(selectedIDs.contains) }
        return RoundPlan(scope: scope, photoIDs: selected,
                         groups: scopedGroups.filter { $0.memberIDs.allSatisfy(selectedIDs.contains) }, newCount: newCount)
    }
}

private struct RoundRandomGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }
}
