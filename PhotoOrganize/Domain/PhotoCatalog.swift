import Foundation

/// Single source of truth for enriching raw library assets with origin metadata,
/// resolved places, content classifications, and local-original hints.
/// Centralizing enrichment eliminates duplicated per-photo loops across AppStore
/// and every asynchronous scope preview.
struct PhotoCatalog: Sendable {
    var photos: [PhotoItem]
    var source: LibrarySource
    var protection: PhotoProtection
    var origins: PhotoOriginIndex
    var places: PhotoPlaceIndex
    var contentIndex: PhotoContentIndex
    var localOriginals: [String: LocalOriginalRecord] = [:]

    @inline(__always)
    func enrich(_ photo: PhotoItem, includeLocalOriginal: Bool = false) -> PhotoItem {
        var item = places.applying(to: origins.applying(to: photo, source: source), source: source)
        if source == .system {
            item = contentIndex.applying(to: item)
            if includeLocalOriginal,
               let record = localOriginals[item.id],
               record.modifiedAt == item.modifiedAt,
               record.isRecent {
                item.isOriginalAvailableLocally = record.available
            }
        }
        return item
    }

    /// Read-only context may extend beyond a random sample, never beyond its filters.
    /// For grouped categories, preserve the frozen membership (including midnight splits).
    func dayContext(for anchor: PhotoItem, session: OrganizeSession?,
                    calendar: Calendar = .current) -> [PhotoItem] {
        guard let date = anchor.createdAt, let day = calendar.dateInterval(of: .day, for: date),
              session == nil || session?.source == source else { return [] }
        let excluded = protection.ids(for: source).union(session?.deletedIDs ?? [])
        var scope = session?.scope ?? PhotoScope()
        let groupIDs = scope.category.isGroup ? Set(session?.photoIDs ?? []) : nil
        if groupIDs != nil { scope.category = .all }
        let bounds = PhotoScope.DateBounds(startDate: scope.startDate, endDate: scope.endDate, calendar: calendar)
        var items: [PhotoItem] = []
        for photo in photos {
            if Task.isCancelled { return [] }
            guard let time = photo.createdAt, time >= day.start, time < day.end,
                  !excluded.contains(photo.id), groupIDs?.contains(photo.id) != false else { continue }
            let item = enrich(photo)
            if scope.contains(item, groups: [], dateBounds: bounds) { items.append(item) }
        }
        guard items.contains(where: { $0.id == anchor.id }) else { return [] }
        return items.sorted {
            let lhs = $0.createdAt ?? .distantPast, rhs = $1.createdAt ?? .distantPast
            return lhs == rhs ? $0.id < $1.id : lhs < rhs
        }
    }

    /// Returns all accessible, unprotected photos enriched for filtering or planning.
    /// Returns `nil` early when called inside a cancelled background task.
    func activePhotos(includeLocalOriginals: Bool = false, checkCancellation: Bool = false) -> [PhotoItem]? {
        let excluded = protection.ids(for: source)
        var items: [PhotoItem] = []
        items.reserveCapacity(photos.count)
        for photo in photos where !excluded.contains(photo.id) {
            if checkCancellation, Task.isCancelled { return nil }
            items.append(enrich(photo, includeLocalOriginal: includeLocalOriginals))
        }
        return items
    }
}

/// Precomputed Home dashboard snapshot. The store keeps it until one of the
/// inputs below changes, preventing 17k+ library rescans on every SwiftUI body
/// evaluation or background index update.
struct HomeMetricsSnapshot: Equatable, Sendable {
    var months: [MonthProgress] = []
    var overview = OrganizeOverviewStats(
        totalPhotos: 0, decidedCount: 0, deletedCount: 0,
        completedMonths: 0, totalMonths: 0, estimatedFreedBytes: 0
    )
    var throwback: MemoryThrowback?
    var screenshotCount = 0
    var duplicateGroupCount = 0
    var similarGroupCount = 0
    var featuredPhotos: [PhotoItem] = []
    var laterCount = 0

    static func compute(
        photos: [PhotoItem],
        groups: [PhotoGroup],
        source: LibrarySource,
        protection: PhotoProtection,
        history: OrganizeHistory,
        pendingReviews: [PendingReview],
        now: Date = Date()
    ) -> HomeMetricsSnapshot {
        let excluded = protection.ids(for: source)
        var active: [PhotoItem] = []
        active.reserveCapacity(photos.count)
        var screenshots = 0
        let handled = history.ids(for: source).union(pendingReviews.map { $0.photo.id })
        var memories: [PhotoItem] = []

        for item in photos where !excluded.contains(item.id) {
            active.append(item)
            if item.isScreenshot { screenshots += 1 }
            if !item.isScreenshot, !item.isScreenRecording, !handled.contains(item.id) {
                memories.append(item)
            }
        }

        let months = history.months(photos: active, source: source)
        let laterCount = months.reduce(0) { $0 + $1.later }
        let overview = PhotoJoyInsights.overview(months: months, history: history, source: source)
        let throwback = PhotoJoyInsights.throwback(in: memories, handled: [], now: now)
        let featured: [PhotoItem]
        if let throwback {
            featured = Array(throwback.photos.prefix(20))
        } else if let latest = memories.compactMap(\.createdAt).max(),
                  let day = Calendar.current.dateInterval(of: .day, for: latest) {
            featured = Array(memories.lazy.filter { item in
                guard let date = item.createdAt else { return false }
                return date >= day.start && date < day.end
            }.prefix(20))
        } else {
            featured = Array(memories.prefix(20))
        }

        var dups = 0, sims = 0
        let allowed = Set(active.map(\.id))
        for group in groups where group.memberIDs.lazy.filter(allowed.contains).prefix(2).count == 2 {
            if group.kind == .duplicate { dups += 1 } else { sims += 1 }
        }

        return HomeMetricsSnapshot(
            months: months,
            overview: overview,
            throwback: throwback,
            screenshotCount: screenshots,
            duplicateGroupCount: dups,
            similarGroupCount: sims,
            featuredPhotos: featured,
            laterCount: laterCount
        )
    }
}
