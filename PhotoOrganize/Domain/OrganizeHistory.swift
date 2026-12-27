import Foundation

enum RoundPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case custom, unreviewed, thisMonth, randomTwenty
    var id: String { rawValue }
    var title: String {
        switch self {
        case .custom: L("自定义范围")
        case .unreviewed: L("只看未整理")
        case .thisMonth: L("本月未整理")
        case .randomTwenty: L("随机一组")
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
    private var viewDates: [String: [String: Date]]?

    func recentViews(for source: LibrarySource) -> [String: Date] { viewDates?[source.rawValue] ?? [:] }

    mutating func recordView(_ id: String, source: LibrarySource, at date: Date) {
        if viewDates == nil { viewDates = [:] }
        viewDates?[source.rawValue, default: [:]][id] = date
    }

    mutating func expireViews(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-14 * 86_400)
        viewDates = viewDates?.mapValues { $0.filter { $0.value >= cutoff } }
    }

    func record(_ id: String, source: LibrarySource) -> PhotoHistoryRecord? { records["\(source.rawValue):\(id)"] }
    /// The snapshot writer encodes the records separately, so a save re-encodes
    /// only the decisions that changed rather than the whole history.
    func withoutRecords(keeping placeholder: PhotoHistoryRecord? = nil) -> OrganizeHistory {
        var result = self
        result.records = placeholder.map { [$0.id: $0] } ?? [:]
        return result
    }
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
        for id in ids {
            records["\(source.rawValue):\(id)"] = nil
            viewDates?[source.rawValue]?[id] = nil
        }
    }
    mutating func resetDemo() {
        records = records.filter { $0.value.source != .demo }
        viewDates?[LibrarySource.demo.rawValue] = nil
    }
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
        var statusByPhotoID: [String: PhotoHistoryStatus] = [:]
        statusByPhotoID.reserveCapacity(records.count)
        var deletedExtras: [PhotoItem] = []
        for record in records.values where record.source == source {
            statusByPhotoID[record.photo.id] = record.status
            if record.status == .deleted { deletedExtras.append(record.photo) }
        }

        // Deduplicate by photo ID while preserving only our confirmed outcomes as removed.
        var seen = Set<String>()
        seen.reserveCapacity(photos.count + deletedExtras.count)

        struct MonthKey: Hashable {
            let year: Int
            let month: Int
        }
        var monthStartCache: [MonthKey: Date] = [:]
        var buckets: [Int: MonthProgress] = [:]
        var unknownBucket: MonthProgress?

        func ingest(_ photo: PhotoItem) {
            guard seen.insert(photo.id).inserted else { return }
            let status = statusByPhotoID[photo.id]
            let isDecided = status?.isDecided == true
            let isLater = status == .later
            let isDeleted = status == .deleted
            // Use an accessible, unmarked photo for the month preview. No
            // second pass over the full library or scan for each visible row.
            let cover = status == nil || status == .keep ? photo.id : nil

            if let createdAt = photo.createdAt {
                let comps = calendar.dateComponents([.year, .month], from: createdAt)
                if let year = comps.year, let month = comps.month {
                    let bucketID = year &* 16 &+ month
                    if var existing = buckets[bucketID] {
                        if existing.coverID == nil { existing.coverID = cover }
                        existing.total += 1
                        if isDecided { existing.decided += 1 }
                        if isLater { existing.later += 1 }
                        if isDeleted { existing.deleted += 1 }
                        buckets[bucketID] = existing
                    } else {
                        let mKey = MonthKey(year: year, month: month)
                        let start: Date?
                        if let cached = monthStartCache[mKey] {
                            start = cached
                        } else if let resolved = calendar.dateInterval(of: .month, for: createdAt)?.start {
                            monthStartCache[mKey] = resolved
                            start = resolved
                        } else {
                            start = nil
                        }
                        let keyString = start.map { String($0.timeIntervalSince1970) } ?? "unknown"
                        buckets[bucketID] = MonthProgress(
                            id: keyString,
                            start: start,
                            total: 1,
                            decided: isDecided ? 1 : 0,
                            later: isLater ? 1 : 0,
                            deleted: isDeleted ? 1 : 0,
                            coverID: cover
                        )
                    }
                    return
                }
            }
            var progress = unknownBucket ?? MonthProgress(id: "unknown", start: nil)
            if progress.coverID == nil { progress.coverID = cover }
            progress.total += 1
            if isDecided { progress.decided += 1 }
            if isLater { progress.later += 1 }
            if isDeleted { progress.deleted += 1 }
            unknownBucket = progress
        }

        for photo in photos { ingest(photo) }
        for photo in deletedExtras { ingest(photo) }

        var result = Array(buckets.values)
        if let unknownBucket { result.append(unknownBucket) }
        return result.sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }
}

struct MonthProgress: Identifiable, Equatable, Sendable {
    var id: String
    var start: Date?
    var total = 0
    var decided = 0
    var later = 0
    var deleted = 0
    var coverID: String?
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
                   now: Date = Date(), calendar: Calendar = .current, targetCount: Int = 20) -> ScopePreviewSummary? {
        let catalog = PhotoCatalog(
            photos: photos, source: source, protection: protection,
            origins: origins, places: places, contentIndex: contentIndex,
            localOriginals: localOriginals
        )
        guard let items = catalog.activePhotos(includeLocalOriginals: true, checkCancellation: true) else { return nil }
        var summary = ScopePreviewSummary()
        summary.libraryCount = items.count
        var boundary = scope
        boundary.category = .all
        let dateBounds = PhotoScope.DateBounds(startDate: boundary.startDate, endDate: boundary.endDate, calendar: calendar)
        let candidates = items.filter { boundary.contains($0, groups: [], dateBounds: dateBounds) }
        if scope.hasPhotoInfo { summary.photoInfo = scope.photoInfoSummary(example: candidates.first, includingPlace: false) }
        // The covers share the same permission, protection and filter boundaries
        // as the counts. Keep a few IDs, never photos or full group indices.
        if !candidates.isEmpty {
            let step = max(1, candidates.count / 3)
            summary.covers[.all] = stride(from: 0, to: candidates.count, by: step).prefix(3).map { candidates[$0].id }
        }
        // Count all 16 non-group categories in one linear pass instead of 16 sweeps.
        var allCount = 0, screenshots = 0, nonScreenshots = 0
        var people = 0, noPeople = 0, pets = 0, food = 0, nature = 0, textDocs = 0, unclassified = 0
        var portraits = 0, panoramas = 0, live = 0, videos = 0, recordings = 0, bursts = 0
        for item in candidates {
            allCount += 1
            if item.isScreenshot {
                if screenshots < 2 { summary.covers[.screenshots, default: []].append(item.id) }
                screenshots += 1
            }
            if item.isLive { live += 1 }
            if item.isVideo {
                videos += 1
            } else {
                if !item.isScreenshot { nonScreenshots += 1 }
                if item.isPortrait == true { portraits += 1 }
                if item.isPanorama == true { panoramas += 1 }
                if item.personNames?.isEmpty == false || item.contentClassification?.hasPeople == true { people += 1 }
                else if item.contentClassification != nil { noPeople += 1 }
                if let cls = item.contentClassification {
                    if cls.tags.contains(.pets) { pets += 1 }
                    if cls.tags.contains(.food) { food += 1 }
                    if cls.tags.contains(.nature) { nature += 1 }
                    if cls.tags.contains(.text) { textDocs += 1 }
                } else {
                    unclassified += 1
                }
            }
            if item.isScreenRecording { recordings += 1 }
            if item.burstID != nil { bursts += 1 }
        }
        summary.categoryCounts = [
            .all: allCount,
            .screenshots: screenshots,
            .nonScreenshots: nonScreenshots,
            .people: people,
            .noPeople: noPeople,
            .pets: pets,
            .food: food,
            .nature: nature,
            .textDocuments: textDocs,
            .unclassified: unclassified,
            .portraits: portraits,
            .panoramas: panoramas,
            .live: live,
            .videos: videos,
            .recordings: recordings,
            .bursts: bursts
        ]
        let allowed = Set(candidates.map(\.id))
        for category in [PhotoCategory.duplicates, .similar] {
            let kind: PhotoGroupKind = category == .duplicates ? .duplicate : .similar
            var count = 0
            for group in groups where group.kind == kind {
                let matching = group.memberIDs.lazy.filter(allowed.contains)
                guard matching.prefix(2).count == 2 else { continue }
                if count == 0 { summary.covers[category] = Array(matching.prefix(3)) }
                count += 1
            }
            summary.categoryCounts[category] = count
        }
        guard !Task.isCancelled else { return nil }
        if preset == .custom && !scope.category.isGroup && pendingReviews.isEmpty {
            // No decisions can carry over. Reuse the count without materializing
            // a second copy of the matching photos in the common case.
            summary.photoCount = summary.categoryCounts[scope.category, default: 0]
            summary.newCount = summary.photoCount
            summary.swipeCount = summary.photoCount
        } else {
            let selectedIDs: [String]
            if preset == .custom {
                // Date, place, camera and other boundaries already apply here.
                let category = PhotoScope(category: scope.category)
                selectedIDs = category.filtered(candidates, groups: groups, calendar: calendar).map(\.id)
                summary.newCount = selectedIDs.count
            } else {
                let handled = history.ids(for: source).union(pendingReviews.map { $0.photo.id })
                let plan = RoundPlanner.plan(photos: items, groups: groups, scope: scope, preset: preset,
                                             handled: handled, seed: seed, now: now, calendar: calendar, viewed: history.recentViews(for: source), targetCount: targetCount)
                selectedIDs = plan.photoIDs
                summary.newCount = plan.newCount
            }
            let prefilled = RoundPlanner.initialDecisions(for: selectedIDs, category: scope.category, preset: preset,
                                                         history: history, source: source, pendingReviews: pendingReviews)
            summary.photoCount = selectedIDs.count
            summary.swipeCount = selectedIDs.count - prefilled.count
        }
        summary.contentTotal = items.lazy.filter { !$0.isVideo }.count
        summary.contentRecognized = items.lazy.filter { !$0.isVideo && $0.contentClassification != nil }.count
        return Task.isCancelled ? nil : summary
    }
}

struct ScopePreviewSummary: Equatable, Sendable {
    var photoInfo: String?
    var categoryCounts: [PhotoCategory: Int] = [:]
    var covers: [PhotoCategory: [String]] = [:]
    var libraryCount = 0
    var photoCount = 0
    /// The number of cards the user can actually swipe, excluding earlier decisions.
    var swipeCount = 0
    var newCount = 0
    var contentTotal = 0
    var contentRecognized = 0
}

enum RoundPlanner {
    static let sizes = [10, 20, 50]

    /// The picker and the installed queue must skip exactly the same cards. A
    /// prior keep is only a reference in small rounds and similar-photo groups.
    static func initialDecisions(for ids: [String], category: PhotoCategory, preset: RoundPreset,
                                 history: OrganizeHistory, source: LibrarySource,
                                 pendingReviews: [PendingReview]) -> [String: PhotoDecision] {
        let carriesKeeps = preset != .custom || category == .similar
        guard carriesKeeps || !pendingReviews.isEmpty else { return [:] }
        var pending: [String: PhotoDecision] = [:]
        for record in pendingReviews where record.source == source {
            pending[record.photo.id] = record.intent
        }
        var decisions: [String: PhotoDecision] = [:]
        for id in ids {
            if let intent = pending[id] {
                decisions[id] = intent
            } else if carriesKeeps && history.record(id, source: source)?.status == .keep {
                decisions[id] = .keep
            }
        }
        return decisions
    }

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
                     handled: Set<String>, seed: UInt64, now: Date = Date(), calendar: Calendar = .current,
                     viewed: [String: Date] = [:], targetCount: Int = 20) -> RoundPlan {
        let targetCount = sizes.contains(targetCount) ? targetCount : 20
        let scope = preset == .thisMonth ? monthScope(scope, now: now, calendar: calendar) : scope
        let order = preset == .randomTwenty ? nil : scope.dateOrder
        // Swift's stable sort retains source order for ties. Undated photos are
        // still reachable, after the dated ones, in either calendar direction.
        var candidates = scope.filtered(photos, groups: groups, calendar: calendar)
        candidates.sort { lhs, rhs in
            if let order {
                guard let a = lhs.createdAt else { return false }
                guard let b = rhs.createdAt else { return true }
                return order == .oldestFirst ? a < b : a > b
            }
            return lhs.isOriginalAvailableLocally == true && rhs.isOriginalAvailableLocally != true
        }
        let ids = candidates.map(\.id)
        let allowed = Set(ids)
        let scopedGroups = groups.compactMap { $0.restricted(to: allowed) }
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
        var selected: [String] = [], newCount = 0
        if preset == .randomTwenty {
            let local = Set(candidates.filter { $0.isOriginalAvailableLocally == true }.map(\.id))
            let positions = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
            for unit in randomized(units, handled: handled, viewed: viewed, local: local, seed: seed, now: now, calendar: calendar, targetCount: targetCount) {
                selected += unit.sorted { positions[$0, default: 0] < positions[$1, default: 0] }
                newCount += unit.filter { !handled.contains($0) }.count
                if newCount >= targetCount { break }
            }
        } else {
            let included = Set(units.joined())
            selected = ids.filter(included.contains)
            newCount = selected.filter { !handled.contains($0) }.count
        }
        let selectedIDs = Set(selected)
        return RoundPlan(scope: scope, photoIDs: selected,
                         groups: scopedGroups.filter { $0.memberIDs.allSatisfy(selectedIDs.contains) }, newCount: newCount)
    }

    /// Randomize whole groups, then stably prefer groups that have local originals.
    /// Seeds and whole-day ages give the preview and the started round the same order.
    private static func randomized(_ candidates: [[String]], handled: Set<String>, viewed: [String: Date],
                                   local: Set<String>, seed: UInt64, now: Date, calendar: Calendar, targetCount: Int) -> [[String]] {
        var units = candidates
        var generator = RoundRandomGenerator(state: seed)
        if viewed.isEmpty {
            units.shuffle(using: &generator)
        } else {
            // An exponential race samples intact groups without replacement.
            // Use whole days so preview and launch agree for the same seed.
            let today = calendar.startOfDay(for: now)
            var ranked = units.map { unit in
                let newIDs = unit.filter { !handled.contains($0) }
                var weight = 0.0
                var hasFreshMember = false
                for id in newIDs {
                    let days = viewed[id].map { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: today).day ?? 0 } ?? 14
                    let age = min(14, max(0, days))
                    weight += 0.25 + 0.75 * Double(age) / 14
                    hasFreshMember = hasFreshMember || age >= 2
                }
                let draw = Double.random(in: Double.leastNormalMagnitude...1, using: &generator)
                return (unit: unit, count: newIDs.count, fresh: hasFreshMember,
                        priority: -log(draw) / (weight / Double(newIDs.count)))
            }
            let total = ranked.reduce(0) { $0 + $1.count }
            if total <= targetCount && ranked.contains(where: { $0.fresh }) {
                ranked.removeAll { !$0.fresh }
            }
            units = ranked.sorted { $0.priority < $1.priority }.map(\.unit)
        }
        var available: [[String]] = [], remaining: [[String]] = []
        for unit in units {
            if unit.contains(where: local.contains) { available.append(unit) }
            else { remaining.append(unit) }
        }
        return available + remaining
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


struct SavedRound: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var source: LibrarySource
    var title: String
    var scope: PhotoScope
    var preset: RoundPreset
    var size: Int = 20
    var anniversary = false
}

extension ScopePreviewInput {
    /// Only inspect creation dates for historical tasks. Keep a fixed set of
    /// IDs for the session rather than stretching its bounds across years.
    func makeRound(_ request: SavedRound, seed: UInt64, now: Date, calendar: Calendar = .current) -> RoundPlan? {
        guard request.source == source else { return nil }
        let handled = history.ids(for: source).union(pendingReviews.map { $0.photo.id })
        if request.anniversary {
            let excluded = protection.ids(for: source).union(handled)
            let today = calendar.dateComponents([.year,.month,.day], from: now)
            var matches = [PhotoItem]()
            for photo in photos {
                if Task.isCancelled { return nil }
                guard let date = photo.createdAt, date < now, !excluded.contains(photo.id) else { continue }
                let day = calendar.dateComponents([.year,.month,.day], from: date)
                if day.year != today.year && day.month == today.month && day.day == today.day { matches.append(photo) }
            }
            let ids = matches.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }.map(\.id)
            let allowed = Set(ids)
            return RoundPlan(scope: PhotoScope(), photoIDs: ids, groups: groups.compactMap { $0.restricted(to: allowed) }, newCount: ids.count)
        }
        let catalog = PhotoCatalog(photos: photos, source: source, protection: protection, origins: origins,
                                   places: places, contentIndex: contentIndex, localOriginals: localOriginals)
        guard let items = catalog.activePhotos(includeLocalOriginals: true, checkCancellation: true) else { return nil }
        return RoundPlanner.plan(photos: items, groups: groups, scope: request.scope, preset: request.preset,
                                 handled: handled, seed: seed, now: now, calendar: calendar,
                                 viewed: history.recentViews(for: source), targetCount: request.size)
    }
}
