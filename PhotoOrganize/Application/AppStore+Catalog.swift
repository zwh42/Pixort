import Foundation

extension AppStore {
    var protectedPhotos: [ProtectedPhoto] { protection.items(for: source) }

    var catalog: PhotoCatalog {
        PhotoCatalog(
            photos: photos, source: source, protection: protection,
            origins: origins, places: places, contentIndex: contentIndex,
            localOriginals: localOriginals
        )
    }

    var cleaningPhotos: [PhotoItem] {
        catalog.activePhotos(includeLocalOriginals: true) ?? []
    }

    // Without groups every eligible unit has one photo: local priority can
    // change which twenty are selected, but cannot change the preview counts.
    var scopePreviewUsesOriginalPriority: Bool { source == .system && !usableGroups.isEmpty }

    func scopePreviewInput(preset: RoundPreset) -> ScopePreviewInput {
        ScopePreviewInput(photos: photos, groups: usableGroups, source: source,
                          protection: protection, origins: origins, places: places,
                          contentIndex: contentIndex,
                          localOriginals: preset == .randomTwenty && scopePreviewUsesOriginalPriority ? localOriginals : [:],
                          history: history, pendingReviews: pendingReviews)
    }

    func locationPreviewInput() -> LocationScopePreviewInput {
        LocationScopePreviewInput(photos: photos, groups: usableGroups, source: source,
                                  protection: protection, origins: origins, places: places,
                                  contentIndex: contentIndex)
    }

    func sourceFiltersPreviewInput() -> SourceFiltersPreviewInput {
        SourceFiltersPreviewInput(photos: photos, groups: usableGroups, source: source,
                                  protection: protection, origins: origins, places: places,
                                  contentIndex: contentIndex)
    }

    func refreshLibraryDay(now: Date = Date()) {
        let today = Calendar.current.startOfDay(for: now)
        guard today != libraryDay else { return }
        libraryDay = today
        scopeRevision &+= 1
    }

    var hasCleaningPhotos: Bool {
        let excluded = protection.ids(for: source)
        return photos.contains { !excluded.contains($0.id) }
    }

    func items(in scope: PhotoScope) -> [PhotoItem] { scope.filtered(cleaningPhotos, groups: usableGroups) }

    var groupAnalysisStatus: String? {
        if analyzing { return "分析中" }
        if source == .system {
            if analysisPausedByUser && !hasAnalyzed { return "分析已暂停" }
            if analysisNeedsUpdate { return "需重新分析" }
            if !hasAnalyzed { return analysisSnapshot == nil ? "待分析" : "分析未完成" }
        }
        return nil
    }

    func scopeTitle(_ category: PhotoCategory) -> String {
        category == .all && hasLimitedPhotoAccess ? L("已授权照片") : category.title
    }

    func countLabel(for category: PhotoCategory, scope: PhotoScope) -> String {
        var filter = scope
        filter.category = category
        if category.isGroup {
            let kind: PhotoGroupKind = category == .duplicates ? .duplicate : .similar
            if let status = groupAnalysisStatus {
                if hasUsablePartialGroups {
                    let ids = Set(items(in: filter).map(\.id))
                    let count = usableGroups.filter { $0.kind == kind && $0.memberIDs.filter(ids.contains).count >= 2 }.count
                    if count > 0 { return "已发现 \(count) 组" }
                }
                return status
            }
            let ids = Set(items(in: filter).map(\.id))
            let count = usableGroups.filter { $0.kind == kind && $0.memberIDs.filter(ids.contains).count >= 2 }.count
            return "\(count) 组"
        }
        return "\(items(in: filter).count) 项"
    }

    func recordViewedPhoto(_ id: String) {
        let now = Date()
        guard !deleting, !persistenceBlocked, photoIndex[id] != nil, !isProtected(id),
              history.record(id, source: source) == nil else { return }
        if let last = history.recentViews(for: source)[id], Calendar.current.isDate(last, inSameDayAs: now) { return }
        let previous = history
        history.recordView(id, source: source, at: now)
        if !save(deferringIndex: true) { history = previous }
    }

    func roundPlan(scope: PhotoScope, preset: RoundPreset, seed: UInt64 = 0, now: Date = Date()) -> RoundPlan {
        let handled = history.ids(for: source).union(pendingReviews.map { $0.photo.id })
        return RoundPlanner.plan(photos: cleaningPhotos, groups: usableGroups, scope: scope,
                                 preset: preset, handled: handled, seed: seed, now: now, viewed: history.recentViews(for: source))
    }

    private func ensureHomeMetricsCache() {
        // The key is read on every evaluation: a view showing these metrics is
        // refreshed when any input moves, and not when an unrelated index does.
        let key = HomeMetricsKey(summary: summaryRevision, analyzing: analyzing,
                                 publishesPartial: analysisPublishedPartial, day: libraryDay)
        guard cachedHomeMetricsKey != key else { return }
        cachedHomeMetricsKey = key
        cachedHomeMetrics = HomeMetricsSnapshot.compute(
            photos: photos,
            groups: usableGroups,
            source: source,
            protection: protection,
            history: history,
            pendingReviews: pendingReviews,
            now: libraryDay
        )
    }

    var homeMetrics: HomeMetricsSnapshot {
        ensureHomeMetricsCache()
        return cachedHomeMetrics
    }

    /// Monthly progress only depends on photo IDs, creation dates, protection, and history;
    /// reusing the summary-cached snapshot avoids rescanning 17k+ assets per render.
    var monthProgress: [MonthProgress] { homeMetrics.months }
    var quickMonthProgress: [MonthProgress] { homeMetrics.months }
    var overviewStats: OrganizeOverviewStats { homeMetrics.overview }
    var memoryThrowback: MemoryThrowback? { homeMetrics.throwback }
    var screenshotCount: Int { homeMetrics.screenshotCount }
    var duplicateGroupCount: Int { homeMetrics.duplicateGroupCount }
    var similarGroupCount: Int { homeMetrics.similarGroupCount }

    func hasPhoto(_ id: String) -> Bool { photoIndex[id] != nil }
    func photo(_ id: String) -> PhotoItem? { photoIndex[id].map { places.applying(to: origins.applying(to: $0, source: source), source: source) } }

    func estimatedBytes(for ids: some Sequence<String>) -> Int64 {
        ids.reduce(into: Int64(0)) { total, id in
            if let item = photoIndex[id] { total += PhotoStorageEstimator.estimatedBytes(for: item) }
        }
    }
}
