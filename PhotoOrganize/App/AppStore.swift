import Foundation
import Observation
import Photos
import UIKit

@MainActor @Observable
final class AppStore {
    var source: LibrarySource = .system {
        didSet {
            pendingReviews = pendingQueue.items(for: source)
            scopeRevision &+= 1
            summaryRevision &+= 1
            if oldValue != source { finishedKeeps = []; lastFiling = nil; persistence.markIndexDirty() }
        }
    }
    var photos: [PhotoItem] = [] {
        didSet {
            // A refresh builds this index off the main actor and hands it over here.
            let prepared = preparedPhotoIndex
            preparedPhotoIndex = nil
            photoIndex = prepared ?? Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            scopeRevision &+= 1
            summaryRevision &+= 1
        }
    }
    @ObservationIgnored private var preparedPhotoIndex: [String: PhotoItem]?
    private var photoIndex: [String: PhotoItem] = [:]
    var groups: [PhotoGroup] = [] { didSet { scopeRevision &+= 1; summaryRevision &+= 1; persistence.markIndexDirty() } }
    var session: OrganizeSession? {
        didSet { if session?.id != oldValue?.id { groupLookup = nil } }
    }
    var history = OrganizeHistory() { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    var loading = false
    var analyzing = false
    var analyzedCount = 0
    var unavailableCount = 0
    var hasAnalyzed = false
    private(set) var analysisSnapshot: PhotoAnalysisSnapshot? { didSet { persistence.markIndexDirty() } }
    private(set) var analysisIsCurrent = false { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    private(set) var analysisTotalCount = 0
    private(set) var analysisPausedByUser = false
    private(set) var automaticAnalysisEnabled = true
    private(set) var localOriginals: [String: LocalOriginalRecord] = [:] {
        didSet { originalAvailabilityRevision &+= 1; persistence.markIndexDirty() }
    }
    private(set) var analysisNetwork: PhotoAnalysisNetwork = .unknown
    private(set) var analysisDownloadProgress: Double?
    private(set) var analysisLocalCheckCount: Int?
    private(set) var analysisUsesLocalCheck = false
    private(set) var analysisRestoringCache = false
    private(set) var analysisRestoredCount = 0
    private(set) var analysisPublishedPartial = false
    private(set) var analysisCellularConsentRequired = false
    var analysisNeedsUpdate: Bool { source == .system && !analysisIsCurrent && (analysisSnapshot != nil || !groups.isEmpty) }
    private(set) var albumShortcuts = AlbumShortcuts()
    private(set) var savedRounds: [SavedRound] = []
    private(set) var corrections = SimilarityCorrections() { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }

    @ObservationIgnored private var signatureCache = PhotoSignatureCache()

    func isDismissed(_ group: PhotoGroup) -> Bool {
        // Value copy: unchanged passes keep the cached hashes without rehashing any member.
        var signatures = signatureCache
        let items = photoIndex
        let hidden = corrections.hides(group, source: source) { id in items[id].map { signatures.signature(for: $0) } }
        signatureCache = signatures
        return hidden
    }

    @discardableResult func correctSimilarity(_ group: PhotoGroup?, restore: Bool) -> Bool {
        guard allowTaskMutation() else { return false }
        let previous = corrections
        if restore {
            corrections.restore(source, group: group)
        } else {
            guard let group, group.kind == .similar,
                  sessionGroups.contains(where: { $0.id == group.id && $0.memberIDs == group.memberIDs }) else { return false }
            corrections.dismiss(group, source: source, items: photoIndex)
        }
        guard save() else { corrections = previous; return false }
        return true
    }

    private var usableGroups: [PhotoGroup] {
        guard source == .demo || analysisIsCurrent || (analyzing && analysisPublishedPartial) else { return [] }
        return corrections.isEmpty ? groups : groups.filter { !isDismissed($0) }
    }
    var usableGroupCount: Int { usableGroups.count }
    var hasUsablePartialGroups: Bool { source == .system && !hasAnalyzed && !usableGroups.isEmpty }
    var message: String?
    var showingSettings = false
    let backdrop: AmbientBackdropStore
    var photoBackdropEnabled: Bool {
        get { backdrop.isEnabled }
        set { backdrop.isEnabled = newValue }
    }
    var ambientFeaturedPhotoID: String? { backdrop.featuredPhotoID }
    var customBackdropImage: UIImage? { backdrop.customImage }
    var customBackdropRevision: UInt64 { backdrop.customRevision }
    var deleting = false
    var simulateFailure = false
    var permission: PHAuthorizationStatus = .notDetermined
    var removedDemoIDs: Set<String> = []
    var pendingQueue = PendingReviewQueue() {
        didSet { pendingReviews = pendingQueue.items(for: source) }
    }
    var protection = PhotoProtection() { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    var origins = PhotoOriginIndex() {
        didSet {
            scopeRevision &+= 1
            if !updatingSourceTagsOnly { persistence.markIndexDirty() }
        }
    }
    var places = PhotoPlaceIndex() { didSet { scopeRevision &+= 1; persistence.markIndexDirty() } }
    private(set) var contentIndex = PhotoContentIndex() { didSet { scopeRevision &+= 1; contentRevision &+= 1; persistence.markIndexDirty() } }
    private(set) var classifyingContent = false
    private(set) var contentProcessedCount = 0
    private(set) var contentTotalCount = 0
    private(set) var contentPausedByUser = false
    var readingPlaces = false
    var placesReadCount = 0
    var placesReadTotal = 0
    var placeStatus: String?
    var readingMetadata = false
    var metadataReadCount = 0
    var metadataReadTotal = 0
    var notice: String? { didSet { noticeRevision &+= 1 } }
    // The same message can be shown twice in a row; the dismissal timer follows this.
    private(set) var noticeRevision: UInt64 = 0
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
    // Counts depend on library/filter metadata, not per-photo analysis progress.
    // Only a random round's membership can change with local-original priority.
    private(set) var scopeRevision: UInt64 = 0
    private(set) var originalAvailabilityRevision: UInt64 = 0
    // What the derived summaries read (usable groups, monthly progress, content
    // coverage). scopeRevision also moves with every place, camera and content
    // record a background read resolves, none of which those summaries use.
    private(set) var summaryRevision: UInt64 = 0
    private(set) var contentRevision: UInt64 = 0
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

    var networkAvailable: Bool?
    var simulateOffline = false
    var previewEpoch = UUID()
    var undeletableIDs: Set<String> = []
    enum ReviewResult {
        case deleted(DeletionSummary)
        case message(String)
    }

    private var reviewResult: ReviewResult?
    var latestReviewResult: ReviewResult? {
        reviewResult ?? session?.lastDeletionSummary.map(ReviewResult.deleted)
            ?? session?.lastResult.map(ReviewResult.message)
    }
    var isOnline: Bool { source == .demo && simulateOffline ? false : networkAvailable == true }
    private(set) var pendingReviews: [PendingReview] = [] { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    private(set) var starting = false
    private(set) var hasStarted = false
    private(set) var hasLoadedSystemLibrary = false
    @ObservationIgnored private var demoOptIn = false

    @ObservationIgnored let library = PhotoLibraryService()
    @ObservationIgnored private let previewCoordinator = PendingPreviewCoordinator()
    @ObservationIgnored private var connectivity: ConnectivityMonitor?
    @ObservationIgnored private var libraryObserver: LibraryChangeObserver?
    @ObservationIgnored private var promptGate = RecoveryPromptGate()
    @ObservationIgnored private let persistence: AppPersistence
    @ObservationIgnored private var updatingSourceTagsOnly = false
    @ObservationIgnored private var metadataTask: Task<Void, Never>?
    @ObservationIgnored private var cameraResults: [(PhotoItem, CameraMetadata)] = []
    @ObservationIgnored private let placeResolver: any PhotoPlaceResolving
    @ObservationIgnored private var placeTask: Task<Void, Never>?
    @ObservationIgnored private var placeGeneration = UUID()
    @ObservationIgnored private var metadataGeneration = UUID()
    @ObservationIgnored private var applicationInBackground = false
    @ObservationIgnored private var performingBackgroundAnalysis = false
    @ObservationIgnored private var contentTask: Task<Void, Never>?
    @ObservationIgnored private var contentGeneration = UUID()
    @ObservationIgnored private var contentWasAutomatic = false
    @ObservationIgnored private let contentAnalyzer: any PhotoContentAnalyzing
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var automaticAnalysisTask: Task<Void, Never>?
    @ObservationIgnored private var analysisWasAutomatic = false
    @ObservationIgnored private var analysisUsedNetwork = false
    @ObservationIgnored private var analysisCellularChoice: Bool?
    @ObservationIgnored private var analysisConsentWaiters: [CheckedContinuation<Bool, Never>] = []
    @ObservationIgnored private var indexFlushTask: Task<Void, Never>?
    @ObservationIgnored private var networkAnalysisRestart: Bool?
    @ObservationIgnored private let analyzer: any PhotoAnalyzing
    @ObservationIgnored private let automaticAnalysisDelay: Duration
    @ObservationIgnored private var sourceGeneration = UUID()
    @ObservationIgnored private var refreshGeneration = UUID()
    @ObservationIgnored private var analysisGeneration = UUID()
    private struct HomeMetricsKey: Equatable {
        var summary: UInt64
        var analyzing: Bool
        var publishesPartial: Bool
        var day: Date
    }
    @ObservationIgnored private var cachedHomeMetricsKey: HomeMetricsKey?
    @ObservationIgnored private var cachedHomeMetrics = HomeMetricsSnapshot()
    private var snapshotURL: URL { persistence.snapshotURL }
    private var persistenceBlocked: Bool { persistence.isBlocked }

    init(snapshotURL: URL? = nil, startServices: Bool = true, placeResolver: (any PhotoPlaceResolving)? = nil,
         analyzer: (any PhotoAnalyzing)? = nil, contentAnalyzer: (any PhotoContentAnalyzing)? = nil, automaticAnalysisDelay: Duration = .milliseconds(500), preloadedSnapshot: AppSnapshotRead? = nil) {
        self.automaticAnalysisDelay = automaticAnalysisDelay
        self.placeResolver = placeResolver ?? PhotoPlaceResolver()
        let resolvedURL = snapshotURL ?? AppPersistence.defaultURL
        self.persistence = AppPersistence(snapshotURL: resolvedURL)
        self.backdrop = AmbientBackdropStore(directory: resolvedURL.deletingLastPathComponent())
        self.analyzer = analyzer ?? PhotoAnalyzer(cacheURL: resolvedURL.deletingPathExtension().appendingPathExtension("analysis-assets"))
        self.contentAnalyzer = contentAnalyzer ?? PhotoContentAnalyzer(cacheURL: resolvedURL.deletingPathExtension().appendingPathExtension("content-assets"))
        #if DEBUG
        let allowsDemoFixtures = !startServices || ProcessInfo.processInfo.environment["PIXORT_DEMO_FIXTURES"] == "1"
        #else
        let allowsDemoFixtures = false
        #endif
        let restored = preloadedSnapshot ?? AppPersistence.readSnapshot(resolvedURL, migrateDefaults: startServices)
        switch restored {
        case .loaded(let snapshot):
            source = snapshot.sourceForLaunch(allowDemoFixtures: allowsDemoFixtures)
            demoOptIn = snapshot.demoOptIn == true
            session = source == snapshot.source ? snapshot.session : nil
            removedDemoIDs = snapshot.removedDemoIDs
            groups = source == snapshot.source ? snapshot.groups ?? [] : []
            analysisSnapshot = source == snapshot.source ? snapshot.analysis : nil
            automaticAnalysisEnabled = snapshot.automaticAnalysisEnabled ?? true
            corrections = snapshot.corrections ?? SimilarityCorrections()
            albumShortcuts = snapshot.albumShortcuts ?? AlbumShortcuts()
            savedRounds = snapshot.savedRounds ?? []
            localOriginals = snapshot.localOriginals ?? [:]
            pendingQueue = snapshot.pendingQueue ?? PendingReviewQueue()
            if snapshot.pendingQueue == nil { pendingQueue.migrate(session, photos: source == .demo ? DemoLibrary.photos : []) }
            pendingQueue.recoverInterruptedTransactions()
            origins = snapshot.origins ?? PhotoOriginIndex()
            places = snapshot.places ?? PhotoPlaceIndex()
            contentIndex = snapshot.contentIndex ?? PhotoContentIndex()
            protection = snapshot.protection ?? PhotoProtection()
            history = snapshot.history ?? OrganizeHistory()
            history.expireViews()
            if snapshot.history == nil {
                history.migrate(snapshot.session, queue: pendingQueue,
                                photos: snapshot.source == .demo ? DemoLibrary.photos : [])
            }
            for librarySource in [LibrarySource.demo, .system] {
                history.remove(protection.ids(for: librarySource), source: librarySource)
            }
            protection.enforce(session: &session, queue: &pendingQueue)
            session?.resumeSwiping()
            let hasInlineIndexes = !groups.isEmpty || analysisSnapshot != nil || !origins.cameras.isEmpty
                || !places.records.isEmpty || !localOriginals.isEmpty || !contentIndex.records.isEmpty
            persistence.configureAfterRestore(indexInSidecar: snapshot.indexInSidecar == true, hasInlineIndexes: hasInlineIndexes)
        case .invalid:
            persistence.markBlocked()
            message = "上次的整理记录无法读取，原文件已保留。为避免覆盖，暂不能修改任务或删除照片。"
        case .unreadable:
            persistence.markBlocked()
            message = "整理记录暂时无法读取，原记录未改动。请解锁设备后重新打开。"
        case .absent:
            persistence.configureAfterRestore(indexInSidecar: false, hasInlineIndexes: false)
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--reset-demo"), !persistenceBlocked {
            savedRounds.removeAll { $0.source == .demo }
            albumShortcuts.clear(.demo)
            corrections.restore(.demo)
            protection.resetDemoForTesting()
            origins.resetDemo()
            history.resetDemo()
            demoOptIn = true
            source = .demo; session = nil; removedDemoIDs = []
            pendingQueue.remove(source: .demo, ids: pendingQueue.items(for: .demo).map { $0.photo.id })
        }
        if ProcessInfo.processInfo.arguments.contains("--reset-system"), !persistenceBlocked {
            demoOptIn = false
            source = .system
            session = nil
            groups = []
            analysisSnapshot = nil
        }
        if ProcessInfo.processInfo.arguments.contains("--offline-demo") { simulateOffline = true }
        #endif
        pendingReviews = pendingQueue.items(for: source)
        permission = library.authorization
        if source == .demo { loadDemo() }
        if startServices { connectivity = ConnectivityMonitor { [weak self] connection in self?.updateConnectivity(connection) } }
        if preloadedSnapshot == nil { save() }
    }

    /// Decode the potentially multi-megabyte index off the UI executor before
    /// installing the restored state. Mutating decisions still save atomically.
    static func restoredForLaunch(snapshotURL: URL? = nil, startServices: Bool = true) async -> AppStore {
        let url = snapshotURL ?? AppPersistence.defaultURL
        let restored = await Task.detached(priority: .userInitiated) {
            AppPersistence.readSnapshot(url, migrateDefaults: startServices)
        }.value
        return AppStore(snapshotURL: url, startServices: startServices, preloadedSnapshot: restored)
    }

    /// `deferringIndex` leaves a dirty rebuildable index to a coalesced background
    /// checkpoint, so a decision never serializes it on the main actor.
    @discardableResult func save(deferringIndex: Bool = false) -> Bool {
        guard persistence.saveCore(currentCoreSnapshot, index: currentIndexSnapshot, flushIndex: !deferringIndex) else {
            if !persistence.isBlocked { message = AppPersistence.saveFailureMessage }
            return false
        }
        if deferringIndex { scheduleIndexFlush() }
        return true
    }

    private var currentCoreSnapshot: AppSnapshot {
        let userLabels = origins.labels.isEmpty && origins.peopleMarks == nil ? nil :
            PhotoOriginIndex(cameras: [:], labels: origins.labels, peopleMarks: origins.peopleMarks)
        return AppSnapshot(source: source, session: session, removedDemoIDs: removedDemoIDs, groups: nil,
                           pendingQueue: pendingQueue, protection: protection, origins: userLabels, places: nil,
                           demoOptIn: demoOptIn, analysis: nil, automaticAnalysisEnabled: automaticAnalysisEnabled,
                           history: history, localOriginals: nil, contentIndex: nil, indexInSidecar: true,
                           corrections: corrections.isEmpty ? nil : corrections, albumShortcuts: albumShortcuts, savedRounds: savedRounds.isEmpty ? nil : savedRounds)
    }

    private var currentIndexSnapshot: AppIndexSnapshot {
        AppIndexSnapshot(source: source, groups: groups, analysis: analysisSnapshot,
                         cameras: origins.cameras, places: places,
                         localOriginals: localOriginals, contentIndex: contentIndex)
    }

    @discardableResult private func saveAnalysisState() async -> Bool {
        let ok = await persistence.saveIndexAsync(currentIndexSnapshot, coreIfNeeded: { currentCoreSnapshot })
        if !ok && !persistence.isBlocked { message = AppPersistence.saveFailureMessage }
        return ok
    }

    /// One delayed, off-main write per burst of index changes. It stops on failure:
    /// the next explicit save, or backgrounding, retries with a full synchronous write.
    private func scheduleIndexFlush() {
        guard persistence.indexDirty, indexFlushTask == nil else { return }
        indexFlushTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(750)) } catch {}
            guard let self else { return }
            self.indexFlushTask = nil
            guard self.persistence.indexDirty else { return }
            if await self.saveAnalysisState() { self.scheduleIndexFlush() }
        }
    }

    func loadDemo() {
        analysisSnapshot = nil
        analysisIsCurrent = true
        photos = DemoLibrary.photos.filter { !removedDemoIDs.contains($0.id) }.map { photo in
            var result = photo
            if let added = albumShortcuts.demoAssignments[photo.id] { result.albums = (result.albums ?? []) + added }
            return result
        }
        history.refreshPhotos(photos, source: .demo)
        if ProcessInfo.processInfo.arguments.contains("--offline-location-fixtures"), let lookup = OfflinePlaceLookup.shared {
            photos = lookup.applying(to: photos.map { var photo = $0; photo.place = nil; return photo })
        }
        groups = DemoLibrary.groups.compactMap { original in
            var group = original
            group.memberIDs.removeAll { removedDemoIDs.contains($0) }
            return group.memberIDs.count >= 2 ? group : nil
        }
        hasAnalyzed = true
        pickAmbientFeaturedPhotoIfNeeded()
    }

    /// Permission is requested once on entry; reactivation only refreshes the current source.
    func start() async {
        guard !hasStarted, UIApplication.shared.applicationState != .background else { return }
        hasStarted = true
        starting = true
        defer { starting = false }
        if source == .system { permission = await library.requestAccess() }
        await refresh()
    }

    func refresh() async {
        guard !loading, !deleting else { return }
        guard source == .system else { loadDemo(); await cleanPreviewCache(); return }
        stopMetadataReading()
        stopPlaceReading()
        let sourceToken = sourceGeneration
        let refreshToken = UUID()
        refreshGeneration = refreshToken
        loading = true
        defer { if refreshGeneration == refreshToken { loading = false } }
        let previousPermission = permission
        permission = library.authorization
        if libraryObserver == nil, permission == .authorized || permission == .limited {
            libraryObserver = LibraryChangeObserver { [weak self] in
                Task { @MainActor in self?.scheduleLibraryRefresh() }
            }
        }
        let loaded = await library.loadPhotos { [weak self] initial in
            guard let self, self.photos.isEmpty, self.source == .system,
                  self.sourceGeneration == sourceToken, self.refreshGeneration == refreshToken else { return }
            self.photos = initial
            self.pickAmbientFeaturedPhotoIfNeeded()
        }
        guard source == .system, sourceGeneration == sourceToken,
              refreshGeneration == refreshToken, !Task.isCancelled else { return }
        permission = library.authorization
        let accessible = permission == .authorized || permission == .limited
        let currentPhotos = accessible ? loaded : []
        // Reconciling walks every asset and rehashes the analysis signature, so it
        // runs away from the main actor: a deletion's presentation is still
        // animating now. Background indexing keeps changing these inputs, so the
        // result is installed only when nothing moved while it was computed.
        let revision = scopeRevision, originalsRevision = originalAvailabilityRevision
        let diff = await Task.detached(priority: .userInitiated) {
            [library, photos, analysisSnapshot, protection, history, origins, places, contentIndex, localOriginals] in
            LibraryDiff(previous: photos, current: currentPhotos, snapshot: analysisSnapshot, protection: protection,
                        history: history, origins: origins, places: places, contentIndex: contentIndex,
                        localOriginals: localOriginals, library: library)
        }.value
        guard source == .system, sourceGeneration == sourceToken,
              refreshGeneration == refreshToken, !Task.isCancelled else { return }
        if scopeRevision == revision, originalAvailabilityRevision == originalsRevision, analysisSnapshot == diff.snapshot {
            if localOriginals != diff.retainedOriginals { localOriginals = diff.retainedOriginals }
            if history != diff.history { history = diff.history }
            if places.records != diff.places.records { places = diff.places }
            if contentIndex != diff.contentIndex { contentIndex = diff.contentIndex }
            if diff.origins.cameras != origins.cameras { origins = diff.origins }
        } else {
            localOriginals = localOriginals.filter { id, record in
                guard let item = diff.photosByID[id] else { return false }
                return item.modifiedAt == record.modifiedAt
            }
            history.refreshPhotos(currentPhotos, source: .system)
            origins.retainCameras(for: currentPhotos, source: .system)
            places.retainOnly(currentPhotos)
            contentIndex.retainOnly(currentPhotos)
        }
        if diff.libraryChanged {
            if diff.changedImages { invalidateAnalysis() }
            preparedPhotoIndex = diff.photosByID
            photos = currentPhotos
        }
        pickAmbientFeaturedPhotoIfNeeded()
        reconcileAnalysis(current: diff.analysisCurrent)
        undeletableIDs = diff.undeletable
        pendingQueue.reconcile(source: .system, accessible: currentPhotos, undeletable: undeletableIDs)
        if diff.changedImages || previousPermission != permission { previewEpoch = UUID() }
        if source == .system {
            for record in pendingReviews where record.reason != .inaccessible { cachePreview(record.photo) }
        }
        save(deferringIndex: true)
        hasLoadedSystemLibrary = accessible
        loading = false
        // Prune on-disk caches asynchronously after releasing `loading` so disk I/O
        // never blocks user actions in ReviewView or Settings.
        let retainedIDs = Set(diff.ids)
        let snapshotURL = self.snapshotURL
        Task.detached(priority: .utility) {
            let contentCache = PhotoContentCache(directory: snapshotURL.deletingPathExtension().appendingPathExtension("content-assets"))
            contentCache.retainOnly(retainedIDs)
            let analysisCache = PhotoAnalysisCache(directory: snapshotURL.deletingPathExtension().appendingPathExtension("analysis-assets"))
            analysisCache.retainOnly(retainedIDs)
        }
        Task { await self.cleanPreviewCache() }
        restartAnalysisAfterNetworkChangeIfNeeded()
        if !Task.isCancelled { scheduleAutomaticAnalysis() }
        // The core is already durable. The rebuildable index this refresh may have
        // dirtied follows off the main actor, before the caller continues.
        if persistence.indexDirty { await saveAnalysisState() }
    }

    func connectSystemLibrary() async {
        guard allowTaskMutation() else { return }
        let previousSource = source
        invalidateSourceWork()
        let sourceToken = sourceGeneration
        let requestedPermission = await library.requestAccess()
        guard !Task.isCancelled, !deleting, sourceGeneration == sourceToken,
              source == previousSource else { return }
        permission = requestedPermission
        guard permission == .authorized || permission == .limited else {
            message = "未获得相册访问权限。请在系统设置中允许访问照片。"
            return
        }
        demoOptIn = false
        source = .system
        reviewResult = nil
        session = nil
        groups = []
        analysisSnapshot = nil
        analysisIsCurrent = false
        analysisPausedByUser = false
        contentPausedByUser = false
        hasAnalyzed = false
        analyzedCount = 0
        unavailableCount = 0
        save()
        await refresh()
    }

    func switchToDemo(reset: Bool = false) {
        guard allowTaskMutation() else { return }
        invalidateSourceWork()
        demoOptIn = true
        source = .demo
        reviewResult = nil
        session = nil
        undeletableIDs = []
        if reset {
            savedRounds.removeAll { $0.source == .demo }
            albumShortcuts.clear(.demo)
            corrections.restore(.demo)
            origins.resetDemo()
            history.resetDemo()
            removedDemoIDs = []
            pendingQueue.remove(source: .demo, ids: pendingQueue.items(for: .demo).map { $0.photo.id })
        }
        analyzing = false
        loadDemo()
        save()
    }

    func analyze() {
        startAnalysis(automatically: false)
    }

    private func startAnalysis(automatically: Bool, preservingCellularChoice: Bool = false) {
        guard !automatically || (!energyLimited && SortingEnergy.permitsAnalysis), source == .system, !analyzing, !loading, !deleting,
              (!applicationInBackground || performingBackgroundAnalysis), allowTaskMutation() else { return }
        let snapshot = protection.excluding(photos, source: source)
        guard !snapshot.isEmpty else { return }
        automaticAnalysisTask?.cancel()
        automaticAnalysisTask = nil
        analysisPausedByUser = false
        analysisWasAutomatic = automatically
        if !preservingCellularChoice { analysisCellularChoice = nil }
        analysisUsedNetwork = false
        analysisDownloadProgress = nil
        analysisLocalCheckCount = nil
        analysisUsesLocalCheck = false
        analysisRestoringCache = true
        analysisRestoredCount = 0
        analysisPublishedPartial = false
        analyzing = true
        analyzedCount = 0
        unavailableCount = 0
        analysisTotalCount = snapshot.count
        let sourceToken = sourceGeneration
        let analysisToken = UUID()
        analysisGeneration = analysisToken
        let retryCloudAssets = analysisNetwork.isOnline
            && (analysisNetwork.downloadsWithoutConsent || (!performingBackgroundAnalysis && analysisCellularChoice != false))
        let updates = PhotoAnalysisUIBuffer { [weak self] update in
            guard let self, self.source == .system,
                  self.sourceGeneration == sourceToken,
                  self.analysisGeneration == analysisToken, self.analyzing else { return }
            if let count = update.processed {
                self.analyzedCount = max(self.analyzedCount, count)
                if count > 0 { self.analysisRestoringCache = false }
            }
            if let count = update.restoredCount {
                self.analysisRestoredCount = count
                self.analysisRestoringCache = false
            }
            if update.hasLocalCheck {
                self.analysisUsesLocalCheck = true
                self.analysisLocalCheckCount = update.localCheck
            }
            if update.hasDownload { self.analysisDownloadProgress = update.download.map { min(1, max(0, $0)) } }
            if let partial = update.partialGroups {
                if self.groups != partial { self.groups = partial }
                if !partial.isEmpty { self.analysisPublishedPartial = true }
            }
            if !update.cachedOriginals.isEmpty || !update.originals.isEmpty {
                // Merge once: cached callbacks can contain thousands of records.
                var records = self.localOriginals
                var changed = false
                for (id, record) in update.cachedOriginals {
                    guard let item = self.photoIndex[id], item.modifiedAt == record.modifiedAt,
                          (records[id]?.checkedAt ?? .distantPast) < (record.checkedAt ?? .distantPast) else { continue }
                    records[id] = record
                    changed = true
                }
                for (id, available) in update.originals {
                    if let item = self.photoIndex[id] {
                        records[id] = LocalOriginalRecord(modifiedAt: item.modifiedAt, available: available)
                        changed = true
                    }
                }
                if changed { self.localOriginals = records }
            }
        }
        let analyzer = self.analyzer
        let access = PhotoAnalysisAccess(requestDownload: { [weak self] in
            await withTaskCancellationHandler {
                guard !Task.isCancelled else { return false }
                return await self?.requestAnalysisDownload(for: analysisToken) ?? false
            } onCancel: {
                Task { @MainActor [weak self] in
                    guard let self, self.analysisGeneration == analysisToken else { return }
                    self.finishAnalysisDownloadConsent(allow: false)
                }
            }
        }, downloadProgress: { value in
            updates.update { $0.hasDownload = true; $0.download = value }
        }, originalAvailability: { id, available in
            updates.update { $0.originals[id] = available }
        }, cachedOriginalAvailability: { id, record in
            updates.update { $0.cachedOriginals[id] = record }
        }, localCheckProgress: { count in
            updates.update { $0.hasLocalCheck = true; $0.localCheck = count }
        }, cacheRestored: { count in
            updates.update { $0.restoredCount = count }
        }, retryCloudAssets: retryCloudAssets, partialGroups: { partial in
            updates.update { $0.partialGroups = partial }
        })
        analysisTask = Task(priority: .utility) { [weak self] in
            let result = await analyzer.analyze(snapshot, access: access) { count, _ in
                updates.update { $0.processed = count }
            }
            guard self?.analysisGeneration == analysisToken else { return }
            let signature = await Task.detached(priority: .utility) {
                PhotoAnalysisSnapshot.signature(for: snapshot)
            }.value
            updates.flush()
            guard let self, self.source == .system,
                  self.sourceGeneration == sourceToken,
                  self.analysisGeneration == analysisToken else { return }
            self.groups = result.groups
            self.analysisSnapshot = PhotoAnalysisSnapshot(signature: signature, totalCount: snapshot.count, result: result,
                completed: !Task.isCancelled, networkDownloadsAllowed: self.analysisUsedNetwork)
            self.analysisIsCurrent = true
            self.analyzedCount = result.analyzedCount
            self.unavailableCount = result.unavailableCount
            self.hasAnalyzed = self.analysisSnapshot?.isComplete == true
            await self.saveAnalysisState()
            guard self.analysisGeneration == analysisToken else { return }
            self.analyzing = false
            self.analysisRestoringCache = false
            self.analysisTask = nil
            self.analysisWasAutomatic = false
            self.analysisDownloadProgress = nil
            self.analysisLocalCheckCount = nil
            // A path change during the write can request a restart even though
            // the scan had already finished. Recheck whether it can add results.
            if self.hasAnalyzed && !self.needsCloudAnalysisUpgrade { self.networkAnalysisRestart = nil }
            self.restartAnalysisAfterNetworkChangeIfNeeded()
            self.scheduleContentAnalysis(retryUnavailable: true)
            // A quick off/on toggle may re-enable automatic analysis while the
            // cancelled worker is still shutting down. Schedule its replacement.
            if Task.isCancelled { self.scheduleAutomaticAnalysis() }
        }
    }

    func applicationDidEnterBackground() {
        applicationInBackground = true
        automaticAnalysisTask?.cancel()
        automaticAnalysisTask = nil
        if !performingBackgroundAnalysis {
            finishAnalysisDownloadConsent(allow: false)
            analysisTask?.cancel()
            contentTask?.cancel()
        }
        save()
    }

    private(set) var libraryDay = Calendar.current.startOfDay(for: Date())

    func refreshLibraryDay(now: Date = Date()) {
        let today = Calendar.current.startOfDay(for: now)
        guard today != libraryDay else { return }
        libraryDay = today
        scopeRevision &+= 1
    }

    func applicationDidBecomeActive() {
        refreshLibraryDay()
        energyLimited = !SortingEnergy.permitsAnalysis
        applicationInBackground = false
        scheduleAutomaticAnalysis()
    }

    /// Uses the same store, cache, generation guards and privacy policy as the UI.
    /// A background launch never requests Photos permission or cellular consent.
    func performBackgroundAnalysis() async -> Bool {
        guard SortingEnergy.permitsAnalysis, automaticAnalysisEnabled, source == .system, !analysisPausedByUser,
              !persistenceBlocked, !performingBackgroundAnalysis,
              library.authorization == .authorized || library.authorization == .limited else { return false }
        performingBackgroundAnalysis = true
        defer { performingBackgroundAnalysis = false }
        if let running = analysisTask {
            await withTaskCancellationHandler { await running.value } onCancel: { running.cancel() }
        }
        guard !Task.isCancelled else { return false }
        if let content = contentTask {
            await withTaskCancellationHandler { await content.value } onCancel: { content.cancel() }
        }
        guard !Task.isCancelled else { return false }
        await refresh()
        automaticAnalysisTask?.cancel()
        automaticAnalysisTask = nil
        guard !Task.isCancelled else { return false }
        startContentAnalysis(automatically: true, retryUnavailable: true, allowBackground: true)
        let content = contentTask
        await withTaskCancellationHandler { await content?.value } onCancel: { content?.cancel() }
        guard !Task.isCancelled else { return false }
        // Retry deferred cloud assets once per system opportunity, including a
        // prior failed Wi-Fi transfer. This never schedules an in-process loop.
        let deferredCloud = (analysisSnapshot?.cloudUnavailableCount ?? 0) > 0
        if !hasAnalyzed || needsCloudAnalysisUpgrade || deferredCloud { startAnalysis(automatically: true) }
        let running = analysisTask
        await withTaskCancellationHandler {
            await running?.value
        } onCancel: {
            running?.cancel()
        }
        return !Task.isCancelled && hasAnalyzed
    }

    func stopAnalysis() {
        networkAnalysisRestart = nil
        finishAnalysisDownloadConsent(allow: false)
        analysisPausedByUser = true
        automaticAnalysisTask?.cancel()
        automaticAnalysisTask = nil
        analysisTask?.cancel()
    }

    func recordOriginalAvailability(_ available: Bool, id: String) {
        guard source == .system, let item = photoIndex[id] else { return }
        localOriginals[id] = LocalOriginalRecord(modifiedAt: item.modifiedAt, available: available)
    }

    @discardableResult func setAutomaticAnalysisEnabled(_ enabled: Bool) -> Bool {
        guard allowTaskMutation() else { return false }
        guard automaticAnalysisEnabled != enabled else { return true }
        let previous = automaticAnalysisEnabled
        automaticAnalysisEnabled = enabled
        guard save() else { automaticAnalysisEnabled = previous; return false }
        if enabled {
            analysisPausedByUser = false
            contentPausedByUser = false
            scheduleAutomaticAnalysis()
        } else {
            automaticAnalysisTask?.cancel()
            automaticAnalysisTask = nil
            if analyzing && analysisWasAutomatic { stopAnalysis() }
            if classifyingContent && contentWasAutomatic { contentTask?.cancel() }
        }
        return true
    }

    private(set) var energyLimited = !SortingEnergy.permitsAnalysis

    func energyDidChange(limited: Bool = !SortingEnergy.permitsAnalysis) {
        energyLimited = limited
        if energyLimited {
            automaticAnalysisTask?.cancel()
            automaticAnalysisTask = nil
            if analysisWasAutomatic {
                networkAnalysisRestart = nil
                finishAnalysisDownloadConsent(allow: false)
                analysisTask?.cancel()
            }
            if contentWasAutomatic { contentTask?.cancel() }
        } else if !applicationInBackground {
            scheduleAutomaticAnalysis()
        }
    }

    private var canAutomaticallyAnalyze: Bool {
        guard !energyLimited, !applicationInBackground, automaticAnalysisEnabled && source == .system && (permission == .authorized || permission == .limited)
            && !loading && !deleting && !analyzing && (!hasAnalyzed || needsCloudAnalysisUpgrade)
            && !analysisPausedByUser && !persistenceBlocked else { return false }
        let excluded = protection.ids(for: source)
        return photos.contains { !excluded.contains($0.id) }
    }

    private var needsCloudAnalysisUpgrade: Bool {
        guard let snapshot = analysisSnapshot, analysisIsCurrent,
              (snapshot.cloudUnavailableCount ?? snapshot.unavailableCount) > 0,
              snapshot.networkDownloadsAllowed != true, analysisNetwork.isOnline else { return false }
        return analysisNetwork.downloadsWithoutConsent || analysisCellularChoice != false
    }

    func updateConnectivity(_ connection: PhotoAnalysisNetwork) {
        let changed = analysisNetwork != connection
        analysisNetwork = connection
        networkAvailable = connection.isOnline
        guard changed, source == .system else { return }
        if analyzing {
            // PhotoKit exposes a network-access flag, but no per-request cellular
            // switch. Cancel active requests as soon as a path change is observed.
            networkAnalysisRestart = analysisWasAutomatic
            finishAnalysisDownloadConsent(allow: false)
            analysisTask?.cancel()
        } else {
            scheduleAutomaticAnalysis()
        }
    }

    private func restartAnalysisAfterNetworkChangeIfNeeded() {
        guard let automatically = networkAnalysisRestart, !analyzing, !loading, !deleting else { return }
        networkAnalysisRestart = nil
        guard !analysisPausedByUser, !automatically || automaticAnalysisEnabled else { return }
        startAnalysis(automatically: automatically, preservingCellularChoice: true)
    }

    private func requestAnalysisDownload(for token: UUID) async -> Bool {
        guard analysisGeneration == token, analyzing, !Task.isCancelled, !analysisPausedByUser else { return false }
        if analysisNetwork.downloadsWithoutConsent {
            analysisUsedNetwork = true
            return true
        }
        guard analysisNetwork.isOnline, !applicationInBackground, !performingBackgroundAnalysis else { return false }
        if let choice = analysisCellularChoice {
            if choice { analysisUsedNetwork = true }
            return choice
        }
        return await withCheckedContinuation { continuation in
            analysisConsentWaiters.append(continuation)
            analysisCellularConsentRequired = true
        }
    }

    func respondToAnalysisCellularConsent(allow: Bool) {
        guard analysisCellularConsentRequired else { return }
        let permitted = allow && analysisNetwork.isOnline
        analysisCellularChoice = permitted
        if permitted { analysisUsedNetwork = true }
        finishAnalysisDownloadConsent(allow: permitted)
    }

    private func finishAnalysisDownloadConsent(allow: Bool) {
        analysisCellularConsentRequired = false
        let waiters = analysisConsentWaiters
        analysisConsentWaiters = []
        for waiter in waiters { waiter.resume(returning: allow) }
    }

    /// Coalesce library changes and recheck state before starting. Explicit pause
    /// lasts for this app run; a later launch retries any unfinished scan.
    @discardableResult func scheduleAutomaticAnalysis() -> Bool {
        scheduleContentAnalysis()
        guard canAutomaticallyAnalyze, automaticAnalysisTask == nil else { return false }
        let delay = automaticAnalysisDelay
        automaticAnalysisTask = Task(priority: .utility) { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.automaticAnalysisTask = nil
            guard self.canAutomaticallyAnalyze else { return }
            self.startAnalysis(automatically: true)
        }
        return true
    }

    /// Called after loading the current accessible library, never against the empty
    /// startup placeholder. Groups remain available to the existing task snapshot.
    func reconcileAnalysis() {
        reconcileAnalysis(current: analysisSnapshot?.matches(protection.excluding(photos, source: source)) == true)
    }

    private func reconcileAnalysis(current: Bool) {
        guard source == .system, !analyzing else { return }
        analysisIsCurrent = current
        analysisTotalCount = analysisIsCurrent ? analysisSnapshot?.totalCount ?? 0 : 0
        hasAnalyzed = analysisIsCurrent && analysisSnapshot?.isComplete == true
        analyzedCount = analysisIsCurrent ? analysisSnapshot?.analyzedCount ?? 0 : 0
        unavailableCount = analysisIsCurrent ? analysisSnapshot?.unavailableCount ?? 0 : 0
    }

    /// Protecting or releasing an asset changes the analyzer's input by that one
    /// photo. A snapshot that matches can only stop matching, which its fixed count
    /// already proves; a stale one is rechecked away from the main actor.
    private func reconcileAnalysisAfterProtectionChange(_ id: String) {
        // An asset that is no longer in the library never reached the analyzer,
        // so releasing it changes nothing.
        guard hasPhoto(id) else { return }
        if analysisIsCurrent {
            reconcileAnalysis(current: false)
        } else {
            reconcileAnalysisLater()
        }
    }

    private func reconcileAnalysisLater() {
        guard source == .system, !analyzing else { return }
        let snapshot = analysisSnapshot, protection = protection, photos = photos
        let generation = analysisGeneration, sourceToken = sourceGeneration
        Task { [weak self] in
            let current = await Task.detached(priority: .utility) {
                snapshot?.matches(protection.excluding(photos, source: .system)) == true
            }.value
            guard let self, self.source == .system, self.analysisGeneration == generation,
                  self.sourceGeneration == sourceToken, !self.analyzing, self.analysisSnapshot == snapshot else { return }
            self.reconcileAnalysis(current: current)
            self.scheduleAutomaticAnalysis()
        }
    }

    func togglePin(_ album: PhotoAlbum) {
        guard allowTaskMutation() else { return }
        let previous = albumShortcuts
        albumShortcuts.toggle(album.id, source: source)
        if !save() { albumShortcuts = previous }
    }

    private(set) var filing = false
    private(set) var lastFiling: AlbumReceipt?
    @ObservationIgnored private var albumRefresh: Task<Void, Never>?
    private func scheduleLibraryRefresh() {
        guard source == .system else { return }
        albumRefresh?.cancel()
        albumRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self, source == .system else { return }
            if filing || loading || deleting { scheduleLibraryRefresh(); return }
            albumRefresh = nil
            await refresh()
        }
    }

    /// One pass over the selected metadata, never the whole library or PhotoKit.
    func filingCounts(for ids: [String]) async -> [String: Int]? {
        guard source == .demo || permission == .authorized else { return nil }
        let index = photoIndex
        let task = Task.detached(priority: .userInitiated) { () -> [String: Int]? in
            var counts = [String: Int]()
            for id in Set(ids) {
                guard !Task.isCancelled, let albums = index[id]?.albums else { return nil }
                for album in albums { counts[album.id, default: 0] += 1 }
            }
            return counts
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    func filingDestinations() async -> [PhotoAlbum] {
        if source == .demo {
            return (albumShortcuts.demoAlbums ?? []) + Array(Set(DemoLibrary.photos.flatMap { $0.albums ?? [] })).sorted { $0.id < $1.id }
        }
        return await library.writableAlbums()
    }

    func addToAlbum(_ album: PhotoAlbum, photoID: String) async throws {
        _ = try await filePhotos([photoID], target: album)
    }

    @discardableResult
    func filePhotos(_ requested: [String], target: PhotoAlbum?, name: String = "") async throws -> AlbumReceipt {
        let ids = Array(Set(requested)).sorted()
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard allowTaskMutation(), !filing, !ids.isEmpty, target != nil || !title.isEmpty,
              ids.allSatisfy({ hasPhoto($0) && !isProtected($0) && session?.deletedIDs.contains($0) != true }) else {
            throw PhotoLibraryServiceError.inaccessibleAssets(ids.count)
        }
        let token = sourceGeneration
        filing = true
        defer { filing = false }
        let receipt: AlbumReceipt
        if source == .system {
            receipt = try await library.file(ids, in: target, newName: title)
        } else {
            let album = target ?? PhotoAlbum(id: "demo-" + UUID().uuidString, name: title)
            let newIDs = ids.filter { id in photoIndex[id]?.albums?.contains { $0.id == album.id } != true }
            receipt = AlbumReceipt(album: album, ids: newIDs, source: source)
        }
        guard source == receipt.source, token == sourceGeneration else { throw PhotoLibraryServiceError.cancelled }
        let previous = albumShortcuts
        if target == nil, source == .demo { albumShortcuts.created(receipt.album) }
        for id in receipt.ids { albumShortcuts.used(receipt.album, photoID: id, source: source) }
        if !save() {
            albumShortcuts = previous
            if source == .demo { throw PhotoLibraryServiceError.failed(nil) }
        }
        if source == .demo {
            let changed = Set(receipt.ids)
            photos = photos.map { item in
                var item = item
                if changed.contains(item.id) { item.albums = (item.albums ?? []) + [receipt.album] }
                return item
            }
        } else { scheduleLibraryRefresh() }
        if !receipt.ids.isEmpty { lastFiling = receipt }
        return receipt
    }

    func undoAlbum(_ receipt: AlbumReceipt) async throws {
        guard allowTaskMutation(), !filing, lastFiling?.id == receipt.id, source == receipt.source,
              receipt.ids.allSatisfy({ hasPhoto($0) && !isProtected($0) }) else { throw PhotoLibraryServiceError.failed(nil) }
        filing = true
        defer { filing = false }
        if source == .system {
            try await library.undoFiling(receipt)
            scheduleLibraryRefresh()
        } else {
            let previous = albumShortcuts
            albumShortcuts.removeDemoMembership(receipt)
            guard save() else { albumShortcuts = previous; throw PhotoLibraryServiceError.failed(nil) }
            let changed = Set(receipt.ids)
            photos = photos.map { item in
                var item = item
                if changed.contains(item.id) { item.albums?.removeAll { $0.id == receipt.album.id } }
                return item
            }
        }
        lastFiling = nil
    }

    @discardableResult func markPerson(_ raw: String?, photo: PhotoItem, bounds: CGRect?, replacing: UUID? = nil) -> Bool {
        guard allowTaskMutation(), let current = photoIndex[photo.id], !isProtected(photo.id),
              current.modifiedAt == photo.modifiedAt, !current.isVideo else { return false }
        var marks = origins.marks(for: photo.id, source: source)
        if let replacing { marks.removeAll { $0.id == replacing } }
        if let raw {
            let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
            guard !name.isEmpty else { return false }
            if let bounds { marks.removeAll { $0.modifiedAt == current.modifiedAt && $0.matches(bounds) } }
            marks.removeAll { $0.name == name }
            marks.append(PersonMark(name: name, bounds: bounds, modifiedAt: current.modifiedAt))
        }
        let previous = origins
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        origins.setMarks(marks, id: photo.id, source: source)
        guard save() else { origins = previous; return false }
        return true
    }

    func renamePerson(_ edit: PersonRename, to raw: String) -> Bool {
        guard allowTaskMutation() else { return false }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = origins, saved = session, pins = savedRounds
        var updated = origins
        guard updated.renamePerson(edit, to: name, source: source) else { return false }
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        origins = updated
        for i in savedRounds.indices where savedRounds[i].source == source && savedRounds[i].scope.personName == edit.original {
            savedRounds[i].scope.personName = name
        }
        if session?.source == source, session?.scope.personName == edit.original { session?.scope.personName = name }
        guard save() else { origins = previous; session = saved; savedRounds = pins; return false }
        return true
    }

    @discardableResult func forgetPerson(_ name: String?) -> Bool {
        guard allowTaskMutation() else { return false }
        let previous = origins, saved = session, savedPins = savedRounds
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        origins.removePerson(name, source: source)
        savedRounds.removeAll { pin in
            pin.source == source && pin.scope.personName != nil && (name == nil || pin.scope.personName == name)
        }
        if name == nil || session?.scope.personName == name { session?.scope.personName = nil }
        guard save() else { origins = previous; session = saved; savedRounds = savedPins; return false }
        return true
    }

    /// User labels do not change session membership, deletion decisions or system photo metadata.
    @discardableResult func tagPhotos(_ ids: Set<String>, adding tag: SourceTag?, removing: Bool = false) -> Bool {
        guard allowTaskMutation() else { return false }
        let valid = ids.intersection(Set(photos.map(\.id)))
        guard !valid.isEmpty else { return false }
        let previous = origins
        updatingSourceTagsOnly = true
        defer { updatingSourceTagsOnly = false }
        for id in valid {
            var tags = photo(id)?.sourceTags ?? []
            if let tag {
                if removing { tags.remove(tag) } else { tags.insert(tag) }
            } else { tags.removeAll() }
            origins.setTags(tags, id: id, source: source)
        }
        guard save() else { origins = previous; return false }
        notice = "来源标签已保存"
        return true
    }

    func readCameraMetadata(in scope: PhotoScope) {
        guard source == .system, !readingMetadata, !loading, !deleting, !persistenceBlocked else { return }
        let filter = scope.metadataScanScope
        let candidates = Task.detached(priority: .utility) { [catalog, groups = usableGroups] in
            guard let items = catalog.activePhotos(includeLocalOriginals: true, checkCancellation: true) else { return [PhotoItem]() }
            let scoped = filter.filtered(items, groups: groups)
            return catalog.origins.pendingCameraReads(in: scoped, source: catalog.source)
        }
        let token = UUID(), sourceToken = sourceGeneration
        metadataGeneration = token
        readingMetadata = true; metadataReadCount = 0; metadataReadTotal = 0
        metadataTask = Task(priority: .utility) { [weak self] in
            let snapshot = await withTaskCancellationHandler {
                await candidates.value
            } onCancel: {
                candidates.cancel()
            }
            guard let self, !Task.isCancelled, self.metadataGeneration == token else { return }
            self.metadataReadTotal = snapshot.count
            for photo in snapshot {
                guard !Task.isCancelled, self.metadataGeneration == token, self.sourceGeneration == sourceToken else { return }
                let result = self.isProtected(photo.id) ? nil : await Self.readAccessibleMetadata(photo.id, library: self.library)
                guard !Task.isCancelled, self.metadataGeneration == token, self.sourceGeneration == sourceToken,
                      self.source == .system else { return }
                if let result { self.cameraResults.append((photo, result)) }
                self.metadataReadCount += 1
                if self.metadataReadCount % 20 == 0 || self.metadataReadCount == snapshot.count,
                   self.publishCameraResults() {
                    let saved = await self.persistence.saveIndexAsync(self.currentIndexSnapshot, coreIfNeeded: { self.currentCoreSnapshot })
                    guard self.metadataGeneration == token else { return }
                    if !saved { self.message = AppPersistence.saveFailureMessage; break }
                }
            }
            self.readingMetadata = false; self.metadataTask = nil
        }
    }

    private nonisolated static func readAccessibleMetadata(_ id: String, library: PhotoLibraryService) async -> CameraMetadata? {
        let result = await library.cameraMetadata(for: id)
        guard !Task.isCancelled, library.canAccess(id) else { return nil }
        return result ?? CameraMetadata(status: .failed)
    }

    /// Commit one catalog revision per checkpoint, including a partial batch on pause.
    private func publishCameraResults() -> Bool {
        guard !cameraResults.isEmpty else { return false }
        var index = origins
        for (photo, result) in cameraResults {
            guard let current = photoIndex[photo.id], current.modifiedAt == photo.modifiedAt, !isProtected(photo.id) else { continue }
            index.record(result, for: photo, source: .system)
        }
        cameraResults.removeAll(keepingCapacity: true)
        origins = index
        return true
    }

    func stopMetadataReading() {
        metadataGeneration = UUID()
        metadataTask?.cancel(); metadataTask = nil
        readingMetadata = false
        if publishCameraResults() { Task { await saveAnalysisState() } }
    }

    func readPlaces(in scope: PhotoScope) {
        guard source == .system, !readingPlaces, !loading, isOnline, allowTaskMutation() else { return }
        var filter = scope
        filter.location = nil; filter.place = nil
        let pending = places.pending(in: items(in: filter))
        guard !pending.isEmpty else { return }
        let token = UUID(), sourceToken = sourceGeneration
        placeGeneration = token
        readingPlaces = true; placesReadCount = 0; placesReadTotal = pending.count; placeStatus = nil
        placeTask = Task { [weak self] in
            guard let self else { return }
            // Checkpoint in small batches off the main actor. Writing the whole index
            // synchronously for every resolved coordinate froze the UI up to 20 times per request.
            var unsaved = 0
            for photo in pending {
                guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                guard self.isOnline else { self.placeStatus = "已暂停识别，联网后可继续。"; break }
                guard !self.isProtected(photo.id), self.library.canAccess(photo.id) else { continue }
                do {
                    let place = try await self.placeResolver.resolve(photo)
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken,
                          self.source == .system else { return }
                    guard self.library.canAccess(photo.id), let current = self.photoIndex[photo.id],
                          PhotoPlaceIndex.coordinateKey(current) == PhotoPlaceIndex.coordinateKey(photo) else { continue }
                    self.places.record(place, for: photo)
                    self.placesReadCount += 1
                } catch PhotoPlaceResolver.Failure.noPlace {
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                    self.places.record(PhotoPlace(names: []), for: photo)
                    self.placesReadCount += 1
                    self.placeStatus = "部分坐标未找到地名，已跳过；一天后可重试。"
                } catch {
                    guard !Task.isCancelled, self.placeGeneration == token else { return }
                    self.placeStatus = "地点服务暂不可用，已保存识别结果，请稍后重试。"
                    break
                }
                unsaved += 1
                if unsaved >= 5 {
                    let saved = await self.saveAnalysisState()
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                    guard saved else { self.stopPlaceReading(); return }
                    unsaved = 0
                }
            }
            if unsaved > 0 { _ = await self.saveAnalysisState() }
            guard self.placeGeneration == token else { return }
            self.readingPlaces = false; self.placeTask = nil
        }
    }

    func stopPlaceReading() {
        placeGeneration = UUID()
        placeTask?.cancel(); placeTask = nil
        placeResolver.cancel()
        readingPlaces = false
        scheduleIndexFlush()
    }

    var hasCleaningPhotos: Bool {
        let excluded = protection.ids(for: source)
        return photos.contains { !excluded.contains($0.id) }
    }

    private struct CoverageKey: Equatable {
        var summary: UInt64
        var content: UInt64
    }
    @ObservationIgnored private var cachedCoverageKey: CoverageKey?
    @ObservationIgnored private var cachedCoverage: (recognized: Int, total: Int) = (0, 0)

    /// One library pass per change of its inputs, not per Settings evaluation.
    var contentCoverage: (recognized: Int, total: Int) {
        let key = CoverageKey(summary: summaryRevision, content: contentRevision)
        if cachedCoverageKey != key {
            let excluded = protection.ids(for: source)
            var recognized = 0
            var total = 0
            for photo in photos where !photo.isVideo && !excluded.contains(photo.id) {
                total += 1
                if source == .system {
                    if contentIndex.record(for: photo)?.classification != nil { recognized += 1 }
                } else if photo.contentClassification != nil {
                    recognized += 1
                }
            }
            cachedCoverageKey = key
            cachedCoverage = (recognized, total)
        }
        return cachedCoverage
    }

    var contentRecognizedCount: Int { contentCoverage.recognized }

    func analyzeContent() {
        contentPausedByUser = false
        startContentAnalysis(automatically: false, retryUnavailable: true)
    }

    func stopContentAnalysis() {
        contentPausedByUser = true
        contentTask?.cancel()
    }

    private func scheduleContentAnalysis(retryUnavailable: Bool = false) {
        guard !energyLimited, automaticAnalysisEnabled, !contentPausedByUser, !applicationInBackground,
              SortingEnergy.permitsAnalysis else { return }
        startContentAnalysis(automatically: true, retryUnavailable: retryUnavailable)
    }

    private func startContentAnalysis(automatically: Bool, retryUnavailable: Bool, allowBackground: Bool = false) {
        guard source == .system, !loading, !deleting, !classifyingContent, !persistenceBlocked,
              !automatically || (!contentPausedByUser && SortingEnergy.permitsAnalysis),
              permission == .authorized || permission == .limited,
              !applicationInBackground || allowBackground else { return }
        let excluded = protection.ids(for: source)
        let pending = photos.filter { item in
            guard !item.isVideo, !excluded.contains(item.id) else { return false }
            guard let record = contentIndex.record(for: item) else { return true }
            return record.classification == nil && (retryUnavailable || record.shouldRetry())
        }
        guard !pending.isEmpty else { return }
        let token = UUID(), sourceToken = sourceGeneration
        contentGeneration = token
        contentWasAutomatic = automatically
        classifyingContent = true
        contentProcessedCount = 0; contentTotalCount = pending.count
        let buffer = PhotoContentUpdateBuffer { [weak self] records, count, total in
            guard let self, self.source == .system, self.sourceGeneration == sourceToken,
                  self.contentGeneration == token, self.classifyingContent else { return }
            var index = self.contentIndex
            var changed = false
            for (item, record) in records {
                guard let current = self.photoIndex[item.id], record.matches(current),
                      index.records[item.id] != record else { continue }
                index.records[item.id] = record
                changed = true
            }
            if changed { self.contentIndex = index }
            self.contentProcessedCount = count; self.contentTotalCount = total
        }
        let analyzer = contentAnalyzer
        contentTask = Task(priority: .utility) { [weak self] in
            await analyzer.analyze(pending, retryUnavailable: retryUnavailable) { item, record, count, total in
                buffer.update(item, record: record, count: count, total: total)
            }
            buffer.flush()
            guard let self, self.sourceGeneration == sourceToken, self.contentGeneration == token else { return }
            await self.saveAnalysisState()
            guard self.contentGeneration == token else { return }
            self.classifyingContent = false; self.contentTask = nil
            // A foreground return or quick off/on can race the old worker's exit.
            if Task.isCancelled { self.scheduleContentAnalysis() }
        }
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

    func preheatPreviews(for ids: [String], size: CGSize) {
        guard source == .system else { return }
        library.invalidateImageCache(for: previewEpoch)
        library.preheat(ids: ids, targetSize: size)
    }

    // MARK: - Ambient Photo Backdrop

    var hasFeaturedBackdropCandidates: Bool {
        !backdrop.featuredCandidates(in: photos, protectedIDs: protection.ids(for: source)).isEmpty
    }

    var ambientFeaturedPhoto: PhotoItem? {
        guard let id = backdrop.featuredPhotoID, !isProtected(id) else { return nil }
        return photoIndex[id]
    }

    func pickAmbientFeaturedPhotoIfNeeded() {
        backdrop.syncFeatured(in: photos, protectedIDs: protection.ids(for: source))
    }

    func shuffleAmbientFeaturedPhoto() {
        backdrop.shuffleFeatured(in: photos, protectedIDs: protection.ids(for: source))
    }

    @discardableResult func beginCustomBackdropImport() -> UUID {
        backdrop.beginImport()
    }

    func setCustomBackdrop(imageData: Data) {
        if !backdrop.applyCustom(imageData: imageData) {
            notice = "无法更新背景照片，请稍后重试。"
        }
    }

    func setCustomBackdropAsync(imageData: Data, importID: UUID) async -> Bool {
        let saved = await backdrop.applyCustomAsync(imageData: imageData, importID: importID)
        if !saved { notice = "无法更新背景照片，请稍后重试。" }
        return saved
    }

    func setCustomBackdropAsync(image: UIImage, importID: UUID) async -> Bool {
        let saved = await backdrop.applyCustomAsync(image: image, importID: importID)
        if !saved { notice = "无法更新背景照片，请稍后重试。" }
        return saved
    }

    func clearCustomBackdrop() {
        if !backdrop.clearCustom(photos: photos, protectedIDs: protection.ids(for: source)) {
            notice = "无法更新背景照片，请稍后重试。"
        }
    }

    func estimatedBytes(for ids: [String]) -> Int64 {
        ids.reduce(into: Int64(0)) { total, id in
            if let item = photoIndex[id] { total += PhotoStorageEstimator.estimatedBytes(for: item) }
        }
    }

    func estimatedBytes(for ids: Set<String>) -> Int64 {
        ids.reduce(into: Int64(0)) { total, id in
            if let item = photoIndex[id] { total += PhotoStorageEstimator.estimatedBytes(for: item) }
        }
    }

    @discardableResult func toggleSavedRound(_ task: SavedRound) -> Bool {
        guard allowTaskMutation(), task.source == source, !task.anniversary else { return false }
        let previous = savedRounds
        if let index = savedRounds.firstIndex(where: { $0.id == task.id }) {
            savedRounds.remove(at: index)
        } else {
            guard !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            savedRounds.insert(task, at: 0)
        }
        guard save() else { savedRounds = previous; return false }
        return true
    }

    /// Planning may touch every asset. Only publish if the input is still current.
    func startRound(_ task: SavedRound, seed: UInt64 = .random(in: .min ... .max), now: Date = Date()) async -> Bool {
        guard allowTaskMutation(), source == task.source else { return false }
        let revision = scopeRevision, previous = session?.id
        let input = scopePreviewInput(preset: task.preset)
        let worker = Task.detached(priority: .userInitiated) {
            input.makeRound(task, seed: seed, now: now)
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, let result else { return false }
        guard revision == scopeRevision, source == task.source, previous == session?.id, allowTaskMutation() else {
            notice = "相册有更新，请再选一次。"
            return false
        }
        if task.anniversary && result.photoIDs.isEmpty {
            notice = "历年今天没有待整理的照片。"
            return false
        }
        return installSession(plan: result, preset: task.preset, roundSize: task.size,
                              anniversaryDate: task.anniversary ? now : nil)
    }

    @discardableResult func startSession(mode _: OrganizeMode = .swipe, scope: PhotoScope, preset: RoundPreset = .custom,
                                        seed: UInt64 = UInt64.random(in: .min ... .max)) -> Bool {
        guard allowTaskMutation() else { return false }
        let plan = roundPlan(scope: scope, preset: preset, seed: seed)
        return installSession(plan: plan, preset: preset)
    }

    /// Only prepare a new round when the user actually makes the first choice.
    /// Opening the app or its tools must never replace a saved round.
    func homeSwipeIDs(limit: Int = 2) -> [String] {
        guard limit > 0, source != .system || permission == .authorized || permission == .limited else { return [] }
        var ids: [String] = []
        let protected = protection.ids(for: source)
        if let session {
            for id in session.photoIDs where session.decisions[id] == nil && !session.deletedIDs.contains(id)
                && !protected.contains(id) && photoIndex[id] != nil {
                ids.append(id)
                if ids.count == limit { break }
            }
            // Explicit filters are a hard boundary, including after the last
            // keep or deletion. Only the default home feed paginates itself.
            if !ids.isEmpty || session.startedFromSwipeHome != true { return ids }
        }

        let librarySource = source, previous = history, queue = pendingQueue
        for item in photos where !protected.contains(item.id) && previous.record(item.id, source: librarySource) == nil
            && queue.record(source: librarySource, id: item.id) == nil {
            ids.append(item.id)
            if ids.count == limit { break }
        }
        return ids
    }

    func decideFromHome(_ decision: PhotoDecision, photoID: String, source displayedSource: LibrarySource,
                        sessionID: UUID?) {
        guard source == displayedSource, session?.id == sessionID,
              homeSwipeIDs(limit: 1).first == photoID, allowTaskMutation() else { return }
        if decision == .delete && undeletableIDs.contains(photoID) {
            notice = "系统暂不允许删除"
            return
        }
        if let session, session.photoIDs.contains(photoID), session.decisions[photoID] == nil {
            decide(decision, ids: [photoID])
            return
        }
        let ids = homeSwipeIDs(limit: 20)
        let allowed = Set(ids)
        let groups = usableGroups.compactMap { $0.restricted(to: allowed) }
        let plan = RoundPlan(scope: PhotoScope(), photoIDs: ids, groups: groups, newCount: ids.count)
        _ = installSession(plan: plan, preset: .custom, firstDecision: decision)
    }

    /// Only this run's delete intents are offered by Done. Other tasks, inherited
    /// choices, protected items and deferred previews stay in their own lists.
    var swipeReviewIDs: Set<String> {
        guard let session, session.source == source else { return [] }
        return Set(pendingReviews.lazy.filter { record in
            let id = record.photo.id
            guard record.intent == .delete, !self.isProtected(id),
                  !session.deletedIDs.contains(id), session.inheritedPendingIDs?.contains(id) != true else { return false }
            if let run = session.swipeRunID, record.originalSessionID == run { return true }
            return session.decisions[id] == .delete
        }.map { $0.photo.id })
    }

    private(set) var finishedKeeps = [String]()

    func favoriteIDs(in ids: [String]) -> Set<String> {
        Set(ids.filter { photoIndex[$0]?.isFavorite == true && !isProtected($0) })
    }

    func keptIDs(_ current: OrganizeSession) -> [String] {
        (current.recentKeptIDs ?? []) + current.photoIDs.filter {
            current.decisions[$0] == .keep && !current.wasPrefilled($0) && !current.deletedIDs.contains($0)
        }
    }

    /// Only an explicit Done releases an exhausted pool.
    func finishSwipeRun() -> Bool {
        guard allowTaskMutation(), swipeReviewIDs.isEmpty else { return false }
        guard let current = session else { return true }
        finishedKeeps = keptIDs(current)
        if current.startedFromSwipeHome != true && !homeSwipeIDs(limit: 1).isEmpty { return true }
        session = nil
        guard save() else { session = current; return false }
        reviewResult = nil
        return true
    }

    /// Open exactly the photos shown on the home card, in cover order.
    func startFeaturedSession(_ featured: [PhotoItem]) -> Bool {
        guard allowTaskMutation() else { return false }
        let ids = featured.map(\.id)
        guard ids == homeMetrics.featuredPhotos.map(\.id) else {
            notice = "相册有更新，请再选一次。"
            return false
        }
        let allowed = Set(ids)
        let groups = usableGroups.compactMap { $0.restricted(to: allowed) }
        let plan = RoundPlan(scope: PhotoScope(), photoIDs: ids, groups: groups, newCount: ids.count)
        return installSession(plan: plan, preset: .custom, isFeatured: true)
    }

    private func installSession(plan: RoundPlan, preset: RoundPreset, isFeatured: Bool = false,
                                firstDecision: PhotoDecision? = nil, roundSize: Int = 20, anniversaryDate: Date? = nil) -> Bool {
        let prefilled = RoundPlanner.initialDecisions(for: plan.photoIDs, category: plan.scope.category,
                                                     preset: preset, history: history, source: source,
                                                     pendingReviews: pendingReviews)
        let swipeCount = plan.photoIDs.count - prefilled.count
        guard swipeCount > 0 else { notice = "这个范围没有未整理照片，可查看月份进度或稍后清单。"; return false }
        let previousSession = session, previousResult = reviewResult
        reviewResult = nil
        var baseline: [String: PhotoHistoryRecord] = [:]
        for id in plan.photoIDs { baseline[id] = history.record(id, source: source) }
        session = OrganizeSession(source: source, mode: .swipe, scope: plan.scope, photoIDs: plan.photoIDs,
                                  decisions: prefilled, roundPreset: preset, roundSize: preset == .randomTwenty ? roundSize : nil,
                                  anniversaryDate: anniversaryDate, startedFromSwipeHome: firstDecision == nil ? nil : true,
                                  isFeatured: isFeatured ? true : nil, initialSwipeCount: swipeCount,
                                  groupSnapshot: plan.groups, historyBaseline: baseline,
                                  inheritedPendingIDs: Set(prefilled.keys.filter { prefilled[$0] != .keep }))
        if firstDecision != nil, let previousSession, previousSession.startedFromSwipeHome == true,
           previousSession.source == source {
            session?.swipeRunID = previousSession.swipeRunID ?? previousSession.id
            session?.recentKeptIDs = Array(keptIDs(previousSession).suffix(100))
        }
        let previousHistory = history, previousQueue = pendingQueue
        if let firstDecision, let id = plan.photoIDs.first {
            let previousDecisions = session?.decisions ?? [:]
            session?.setDecision(firstDecision, for: [id])
            syncQueue(changedFrom: previousDecisions, changedID: id)
        }
        guard save(deferringIndex: true) else {
            session = previousSession
            reviewResult = previousResult
            history = previousHistory
            pendingQueue = previousQueue
            return false
        }
        return true
    }

    /// A history reset clears only the app's decision. It never deletes or unlocks an asset.
    @discardableResult func revisitHistory(_ id: String) -> Bool {
        guard allowTaskMutation(), !isProtected(id), photo(id) != nil else { return false }
        // History resets must never discard an unresolved delete/later intention.
        guard pendingQueue.record(source: source, id: id) == nil,
              let status = history.record(id, source: source)?.status,
              status == .keep || status == .deleted else { return false }
        return returnToUnreviewed(id)
    }

    /// Losing access to a deferred photo must not force a keep or delete choice.
    @discardableResult func cancelUnavailableDeferral(_ record: PendingReview) -> Bool {
        let id = record.photo.id
        guard allowTaskMutation(), record.source == source, !hasPhoto(id),
              record.intent == .later, record.reason != .submitting,
              pendingQueue.record(source: source, id: id) == record else { return false }
        return returnToUnreviewed(id)
    }

    private func returnToUnreviewed(_ id: String) -> Bool {
        let previousHistory = history, previousSession = session, previousQueue = pendingQueue
        pendingQueue.remove(source: source, ids: [id])
        history.remove([id], source: source)
        if var current = session {
            if current.wasPrefilled(id), current.decisions[id] != nil {
                current.initialSwipeCount? += 1
            }
            current.setDecision(nil, for: [id])
            // Use a value copy: reading the observable session while mutating
            // one of its nested properties violates Swift's exclusive access.
            current.undoHistory = current.undoHistory.compactMap { changes in
                let remaining = changes.filter { $0.photoID != id }
                return remaining.isEmpty ? nil : remaining
            }
            current.historyBaseline?[id] = nil
            session = current
        }
        guard save(deferringIndex: true) else {
            history = previousHistory
            session = previousSession
            pendingQueue = previousQueue
            return false
        }
        notice = "已放回未整理照片"
        return true
    }

    var sessionPhotos: [PhotoItem] {
        guard let session else { return [] }
        let protected = protection.ids(for: source)
        // Resolve only this task, without enriching/copying the entire library.
        // Availability callbacks must not invalidate a scrolling batch grid.
        return session.photoIDs.filter { !session.deletedIDs.contains($0) && !protected.contains($0) }.compactMap(photo)
    }

    var sessionGroups: [PhotoGroup] {
        guard let session else { return [] }
        let allowed = Set(session.photoIDs).subtracting(session.deletedIDs).subtracting(protection.ids(for: source))
        return (session.groupSnapshot ?? groups).compactMap { original in
            guard !isDismissed(original) else { return nil }
            var group = original
            group.memberIDs = group.memberIDs.filter(allowed.contains)
            return group.memberIDs.count >= 2 && !isDismissed(group) ? group : nil
        }
    }

    /// One pass per review revision. No group scans in individual list cells.
    func reviewGroups(for ids: Set<String>) async -> [String: PhotoGroup] {
        guard !ids.isEmpty else { return [:] }
        let frozen = session?.groupSnapshot ?? []
        let current = source == .demo || analysisIsCurrent || analysisPublishedPartial ? groups : []
        let items = photoIndex, src = source, hidden = corrections, protected = protection.ids(for: source)
        let known = signatureCache
        let work = Task.detached(priority: .utility) {
            // The pass owns a copy of the hash cache; the main actor merges what it learned.
            var signatures = known
            var index = [String: PhotoGroup]()
            func isHidden(_ group: PhotoGroup) -> Bool {
                hidden.hides(group, source: src) { id in items[id].map { signatures.signature(for: $0) } }
            }
            for list in [frozen, current] {
                for group in list {
                    if Task.isCancelled {
                        let discarded: [String: PhotoGroup] = [:]
                        return (discarded, signatures)
                    }
                    guard group.memberIDs.contains(where: ids.contains), !isHidden(group) else { continue }
                    var accessible = group
                    accessible.memberIDs = group.memberIDs.filter { items[$0] != nil && !protected.contains($0) }
                    guard accessible.memberIDs.count > 1, !isHidden(accessible) else { continue }
                    for id in accessible.memberIDs where ids.contains(id) && index[id] == nil { index[id] = accessible }
                }
            }
            return (index, signatures)
        }
        let (index, learned) = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        signatureCache.merge(learned)
        return index
    }

    // Sessions freeze group membership. Index once and check live protection,
    // deletions and corrections on each lookup without rebuilding the entire set.
    @ObservationIgnored private var groupLookup: (sessionID: UUID, count: Int, allowed: Set<String>, offsets: [String: [Int]])?

    func sessionGroup(containing photoID: String) -> PhotoGroup? {
        guard let session else { return nil }
        let sourceGroups = session.groupSnapshot ?? groups
        guard !sourceGroups.isEmpty else { return nil }
        let offsets: [Int], allowed: Set<String>
        if session.groupSnapshot != nil {
            if groupLookup?.sessionID != session.id || groupLookup?.count != session.photoIDs.count {
                var index = [String: [Int]]()
                for (offset, group) in sourceGroups.enumerated() {
                    for id in group.memberIDs { index[id, default: []].append(offset) }
                }
                groupLookup = (session.id, session.photoIDs.count, Set(session.photoIDs), index)
            }
            guard let lookup = groupLookup, let matches = lookup.offsets[photoID] else { return nil }
            offsets = matches
            allowed = lookup.allowed
        } else {
            offsets = sourceGroups.indices.filter { sourceGroups[$0].memberIDs.contains(photoID) }
            allowed = Set(session.photoIDs)
        }
        let protected = protection.ids(for: source)
        for index in offsets where sourceGroups.indices.contains(index) {
            var group = sourceGroups[index]
            guard !isDismissed(group) else { continue }
            group.memberIDs = group.memberIDs.filter { allowed.contains($0) && !session.deletedIDs.contains($0) && !protected.contains($0) }
            if group.memberIDs.count > 1 && group.memberIDs.contains(photoID) && !isDismissed(group) { return group }
        }
        return nil
    }

    func hasPhoto(_ id: String) -> Bool { photoIndex[id] != nil }
    func photo(_ id: String) -> PhotoItem? { photoIndex[id].map { places.applying(to: origins.applying(to: $0, source: source), source: source) } }
    func decision(_ id: String) -> PhotoDecision? { session?.decisions[id] }

    func togglePendingDeletion(_ id: String) {
        // A library asset can be selected even when its preview or original is unavailable.
        decide(decision(id) == .delete ? nil : .delete, ids: [id])
    }

    func updateSimilarDraft(_ draft: SimilarGroupDraft, groupID: String) -> Bool {
        guard allowTaskMutation(), var current = session else { return false }
        let previous = current
        if current.similarDrafts == nil { current.similarDrafts = [:] }
        current.similarDrafts?[groupID] = draft
        session = current
        guard save(deferringIndex: true) else { session = previous; return false }
        return true
    }

    func similarSelection(for group: PhotoGroup, readable: Set<String>, unavailable: Set<String> = []) -> SimilarGroupSelection? {
        guard let session, group.kind == .similar else { return nil }
        return SimilarGroupSelection(group: group, members: group.memberIDs.compactMap(photo), session: session,
                                     readable: readable, unavailable: unavailable, undeletable: undeletableIDs,
                                     previewEpoch: previewEpoch)
    }

    @discardableResult func saveSimilarSelection(_ plan: SimilarGroupSelection.Plan) -> Bool {
        guard !plan.decisions.isEmpty,
              let group = sessionGroups.first(where: { $0.id == plan.groupID }),
              similarSelection(for: group, readable: plan.readable, unavailable: plan.unavailable)?
                .plan(plan.action) == plan else { return false }
        return editDecisions { current in
            current.setDecisions(plan.decisions.mapValues(Optional.some), adoptingInherited: true)
            current.similarDrafts?[group.id] = nil
        }
    }

    /// Decisions, pending review and cross-round history share one durable transaction.
    @discardableResult private func editDecisions(changedID: String? = nil, _ edit: (inout OrganizeSession) -> Void) -> Bool {
        guard allowTaskMutation(), var current = session else { return false }
        let previous = current, previousQueue = pendingQueue, previousHistory = history
        edit(&current)
        session = current
        syncQueue(changedFrom: previous.decisions, changedID: changedID)
        guard save(deferringIndex: true) else {
            session = previous
            pendingQueue = previousQueue
            history = previousHistory
            return false
        }
        return true
    }

    func decide(_ decision: PhotoDecision?, ids: [String]) {
        editDecisions(changedID: ids.count == 1 ? ids.first : nil) {
            $0.setDecision(decision, for: ids.filter { !isProtected($0) })
        }
    }

    func undo() {
        let changes = session?.undoHistory.last
        editDecisions(changedID: changes?.count == 1 ? changes?.first?.photoID : nil) { $0.undo() }
    }

    @discardableResult func commitDeletion(ids selectedIDs: Set<String>? = nil,
                                          onResolved: ((Bool) -> Void)? = nil) async -> Bool {
        func reject() -> Bool {
            onResolved?(false)
            return false
        }
        guard allowTaskMutation() else { return reject() }
        let targetSource = source
        let selected = protection.allowingDeletion(selectedIDs ?? swipeReviewIDs, source: source)
        let accessible = selected.filter { photoIndex[$0] != nil }
        let ids = pendingQueue.allowedDeletionIDs(source: source, selected: selected,
            accessible: accessible, undeletable: undeletableIDs)
        guard !ids.isEmpty else { message = "没有可提交的已选照片。无法访问或不可删除的项目仍在待复核清单中。"; return reject() }
        let submittedPhotos = Dictionary(ids.compactMap { id -> (String, PhotoItem)? in
            guard let photo = photo(id) ?? pendingQueue.record(source: source, id: id)?.photo else { return nil }
            return (id, photo)
        }, uniquingKeysWith: { _, last in last })
        let videoCount = submittedPhotos.values.lazy.filter(\.isVideo).count
        let summary = DeletionSummary(photoCount: ids.count - videoCount, videoCount: videoCount,
            estimatedBytes: PhotoStorageEstimator.estimatedBytes(for: submittedPhotos.values),
            libraryCountBeforeDeletion: photoIndex.count)
        // Persist the transaction boundary before invoking PhotoKit. A process
        // interruption becomes unknown, never a silently retried deletion.
        pendingQueue.setReason(.submitting, source: source, ids: ids, attempt: true)
        guard save() else {
            pendingQueue.setReason(.failed, source: source, ids: ids)
            return reject()
        }
        invalidateAnalysis()
        refreshGeneration = UUID()
        loading = false
        let confirmed: Bool
        if targetSource == .demo {
            if simulateFailure {
                simulateFailure = false
                message = "演示：处理暂未完成。你的选择已保存，下次可以继续。"
                session?.lastResult = "有 \(ids.count) 项待重试"
                pendingQueue.setReason(.failed, source: source, ids: ids)
                session?.lastDeletionSummary = nil
                reviewResult = .message("处理未完成，选择已保存")
                save()
                return reject()
            }
            removedDemoIDs.formUnion(ids)
            for photo in submittedPhotos.values { history.set(.deleted, photo: photo, source: targetSource) }
            session?.recordDeleted(ids)
            session?.excludeDeletedFromOtherTasks(Set(ids))
            session?.lastResult = "已从演示图库移除 \(ids.count) 项"
            pendingQueue.remove(source: targetSource, ids: ids)
            loadDemo()
            confirmed = true
        } else {
            deleting = true
            defer { deleting = false }
            do {
                try await library.delete(ids)
                for photo in submittedPhotos.values { history.set(.deleted, photo: photo, source: targetSource) }
                session?.recordDeleted(ids)
                session?.excludeDeletedFromOtherTasks(Set(ids))
                session?.lastResult = "已提交删除 \(ids.count) 项。可在系统最近删除中查看。"
                pendingQueue.remove(source: targetSource, ids: ids)
                let deletedIDs = Set(ids)
                photos.removeAll { deletedIDs.contains($0.id) }
                groups = groups.compactMap { original in
                    var group = original
                    group.memberIDs.removeAll { deletedIDs.contains($0) }
                    return group.memberIDs.count >= 2 ? group : nil
                }
                confirmed = true
            } catch {
                let cancelled = (error as? PhotoLibraryServiceError)?.isCancellation == true
                pendingQueue.setReason(cancelled ? .cancelled : .failed, source: targetSource, ids: ids)
                session?.lastResult = "处理未完成，选择已保存"
                session?.lastDeletionSummary = nil
                reviewResult = .message("处理未完成，选择已保存")
                message = error.localizedDescription
                confirmed = false
            }
        }
        if confirmed {
            session?.lastDeletionSummary = summary
            reviewResult = .deleted(summary)
        }
        save(deferringIndex: true)
        // The system transaction is complete. Presentation can now overlap
        // index reconciliation, without keeping a large library on a spinner.
        onResolved?(confirmed)
        if targetSource == .system {
            // Reconcile changes deferred during confirmation, even if the initiating UI task was cancelled.
            await Task { await refresh() }.value
        } else {
            await cleanPreviewCache()
        }
        // The index just lost the deleted members. It is rebuildable, so it was
        // not serialized on the main actor while the presentation started; it is
        // persisted before the deletion is reported complete.
        if persistence.indexDirty { await saveAnalysisState() }
        return confirmed
    }

    func shouldShowRecovery(atEntry: Bool) -> Bool {
        promptGate.shouldPresent(records: pendingReviews, online: isOnline, atEntry: atEntry)
    }

    func markRecoveryReviewed() { promptGate.markReviewed(pendingReviews) }

    @discardableResult func resolveReview(_ id: String, decision: PhotoDecision) -> Bool {
        resolveReviews([id], decision: decision)
    }

    /// One queue pass, one undo entry and one durable write for the entire batch.
    @discardableResult func resolveReviews(_ ids: Set<String>, decision: PhotoDecision) -> Bool {
        guard allowTaskMutation() else { return false }
        let allowed = ids.intersection(Set(pendingReviews.map { $0.photo.id })).subtracting(protection.ids(for: source))
        guard !allowed.isEmpty else { return false }
        let previousQueue = pendingQueue, previousSession = session, previousHistory = history
        for id in allowed {
            if let item = photo(id) ?? pendingQueue.record(source: source, id: id)?.photo {
                history.set(PhotoHistoryStatus(decision), photo: item, source: source)
            }
        }
        pendingQueue.resolve(allowed, source: source, decision: decision, reason: isOnline ? .marked : .offline)
        if var current = session {
            // Reconsidering a deferred photo in the global list must not
            // silently transfer a prior pool's deletion into this round.
            let inherited = current.inheritedPendingIDs
            current.setDecision(decision, for: Array(allowed))
            if decision == .delete { current.inheritedPendingIDs = inherited }
            session = current
        }
        guard save(deferringIndex: true) else { pendingQueue = previousQueue; session = previousSession; history = previousHistory; return false }
        if decision == .keep { Task { await cleanPreviewCache() } }
        return true
    }

    func deferPhoto(_ photo: PhotoItem, reason: PendingReason) {
        guard allowTaskMutation(), !isProtected(photo.id) else { return }
        let previousQueue = pendingQueue, previousSession = session, previousHistory = history
        history.set(.later, photo: photo, source: source)
        pendingQueue.apply(.later, photo: photo, source: source, sessionID: session?.id)
        pendingQueue.setReason(reason, source: source, ids: [photo.id])
        if session?.photoIDs.contains(photo.id) == true { session?.setDecision(.later, for: [photo.id]) }
        guard save(deferringIndex: true) else { pendingQueue = previousQueue; session = previousSession; history = previousHistory; return }
        cachePreview(photo)
    }

    private func syncQueue(changedFrom previous: [String: PhotoDecision], changedID: String?) {
        guard let session else { return }
        var queue = pendingQueue
        var previews: [PhotoItem] = []
        var removedPreview = false
        // Protection is enforced when protecting/restoring. A single swipe or
        // undo must not walk the full task, re-sort the queue or prune every
        // cached preview just to keep a previously undecided photo.
        let candidates = changedID.map { [$0] } ?? session.photoIDs
        for id in candidates where previous[id] != session.decisions[id] && !isProtected(id) {
            let item = photo(id) ?? queue.record(source: source, id: id)?.photo ?? PhotoItem(id: id)
            if let decision = session.decisions[id] { history.set(PhotoHistoryStatus(decision), photo: item, source: source) }
            else {
                let baseline = session.historyBaseline?[id]
                // Clearing an inherited pending choice cancels that intention.
                // Restoring it only in history would leave a phantom queue item.
                history.restore(baseline?.status == .keep || baseline?.status == .deleted ? baseline : nil,
                                id: id, source: source)
            }
            let decision = session.decisions[id]
            if decision == .delete || decision == .later {
                queue.apply(decision, photo: item, source: source, sessionID: session.swipeRunID ?? session.id,
                            reason: isOnline ? .marked : .offline)
                previews.append(item)
            } else if queue.record(source: source, id: id) != nil {
                queue.remove(source: source, ids: [id])
                removedPreview = true
            }
        }
        guard removedPreview || !previews.isEmpty else { return }
        pendingQueue = queue
        for item in previews { cachePreview(item) }
        if removedPreview && source == .system { Task { await cleanPreviewCache() } }
    }

    func preview(for photo: PhotoItem, size: CGSize, allowNetwork: Bool) async -> UIImage? {
        if case .image(let image) = await previewFetch(for: photo, size: size, allowNetwork: allowNetwork) { return image }
        return nil
    }

    /// A preview that lost its library revision while loading was never judged.
    private func previewFetch(for photo: PhotoItem, size: CGSize, allowNetwork: Bool) async -> PendingPreviewFetch {
        guard photoIndex[photo.id] != nil else { return .unavailable }
        let revision = previewEpoch
        let loaded = await library.image(for: photo.id, targetSize: size, allowNetwork: allowNetwork, revision: revision)
        guard !Task.isCancelled, previewEpoch == revision else { return .superseded }
        guard photoIndex[photo.id] != nil else { return .unavailable }
        if let loaded { return .image(loaded) }
        let cached = await previewCoordinator.cachedImage(for: photo.id)
        guard !Task.isCancelled, previewEpoch == revision else { return .superseded }
        return cached.map(PendingPreviewFetch.image) ?? .unavailable
    }

    private func cachePreview(_ photo: PhotoItem) {
        guard source == .system else { return }
        previewCoordinator.enqueue(
            photo,
            fetchImage: { [weak self] item, size in
                await self?.previewFetch(for: item, size: size, allowNetwork: false) ?? .unavailable
            },
            isStillQueued: { [weak self] id in
                self?.pendingQueue.record(source: .system, id: id) != nil
            },
            isAccessible: { [weak self] id in
                self?.library.canAccess(id) == true
            },
            onPreviewUnavailable: { [weak self] id in
                guard let self,
                      let record = self.pendingQueue.record(source: .system, id: id),
                      [.marked, .offline].contains(record.reason) else { return }
                self.pendingQueue.setReason(.needsPreview, source: .system, ids: [id])
                self.save(deferringIndex: true)
            }
        )
    }

    private func cleanPreviewCache() async {
        let allowed = library.accessibleIDs(pendingQueue.items(for: .system).map { $0.photo.id })
        await previewCoordinator.prune(retaining: allowed)
    }

    private func allowTaskMutation() -> Bool {
        guard !persistenceBlocked else { message = "保存记录暂时无法读取，修改已暂停，原文件未被覆盖。"; return false }
        guard !deleting else {
            message = "正在等待系统处理结果，请稍后再修改选择、开始新任务或切换照片来源。"
            return false
        }
        return true
    }

    func isProtected(_ id: String) -> Bool { protection.contains(id, source: source) }

    @discardableResult func protect(_ photo: PhotoItem) -> Bool {
        guard allowTaskMutation(), !isProtected(photo.id), self.photo(photo.id) != nil else { return false }
        let previousProtection = protection, previousSession = session, previousQueue = pendingQueue, previousHistory = history
        history.remove([photo.id], source: source)
        protection.protect(photo, source: source, session: &session, queue: &pendingQueue)
        guard save() else {
            protection = previousProtection; session = previousSession; pendingQueue = previousQueue; history = previousHistory
            return false
        }
        invalidateAnalysis()
        reconcileAnalysisAfterProtectionChange(photo.id)
        scheduleAutomaticAnalysis()
        pickAmbientFeaturedPhotoIfNeeded()
        notice = "已收藏并保护，可在高级功能中查看"
        Task { await cleanPreviewCache() }
        return true
    }

    @discardableResult func unprotectFromCollection(_ id: String) -> Bool {
        guard allowTaskMutation(), isProtected(id) else { return false }
        let previous = protection
        protection.unprotect(id, source: source)
        guard save() else { protection = previous; return false }
        invalidateAnalysis()
        reconcileAnalysisAfterProtectionChange(id)
        scheduleAutomaticAnalysis()
        notice = "已解除保护，下次新建整理时可见"
        return true
    }

    private func invalidateAnalysis() {
        analysisRestoringCache = false
        analysisRestoredCount = 0
        analysisPublishedPartial = false
        networkAnalysisRestart = nil
        finishAnalysisDownloadConsent(allow: false)
        analysisDownloadProgress = nil
        automaticAnalysisTask?.cancel()
        automaticAnalysisTask = nil
        contentGeneration = UUID()
        contentTask?.cancel()
        contentTask = nil
        classifyingContent = false
        analysisGeneration = UUID()
        analysisTask?.cancel()
        analysisTask = nil
        analysisWasAutomatic = false
        analyzing = false
    }

    private func invalidateSourceWork() {
        albumRefresh?.cancel()
        lastFiling = nil
        finishedKeeps = []
        sourceGeneration = UUID()
        refreshGeneration = UUID()
        stopMetadataReading()
        stopPlaceReading()
        loading = false
        hasLoadedSystemLibrary = false
        invalidateAnalysis()
    }
}

/// The pure part of a library refresh. It is evaluated away from the main actor
/// and installed only if none of its inputs changed while it was computed.
private struct LibraryDiff: Sendable {
    var photosByID: [String: PhotoItem]
    var retainedOriginals: [String: LocalOriginalRecord]
    var history: OrganizeHistory
    var origins: PhotoOriginIndex
    var places: PhotoPlaceIndex
    var contentIndex: PhotoContentIndex
    var undeletable: Set<String>
    var ids: [String]
    var libraryChanged: Bool
    var changedImages: Bool
    var analysisCurrent: Bool
    let snapshot: PhotoAnalysisSnapshot?

    init(previous: [PhotoItem], current: [PhotoItem], snapshot: PhotoAnalysisSnapshot?, protection: PhotoProtection,
         history: OrganizeHistory, origins: PhotoOriginIndex, places: PhotoPlaceIndex, contentIndex: PhotoContentIndex,
         localOriginals: [String: LocalOriginalRecord], library: PhotoLibraryService) {
        self.snapshot = snapshot
        // Locals first: a closure may not touch `self` until every property is set.
        let byID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        retainedOriginals = localOriginals.filter { id, record in
            guard let item = byID[id] else { return false }
            return item.modifiedAt == record.modifiedAt
        }
        photosByID = byID
        var refreshed = history
        refreshed.refreshPhotos(current, source: .system)
        self.history = refreshed
        self.origins = origins
        self.origins.retainCameras(for: current, source: .system)
        self.places = places
        self.places.retainOnly(current)
        self.contentIndex = contentIndex
        self.contentIndex.retainOnly(current)
        libraryChanged = current != previous
        changedImages = libraryChanged && !PhotoAnalysisSnapshot.hasSameInputs(previous, current)
        analysisCurrent = snapshot?.matches(protection.excluding(current, source: .system)) == true
        ids = current.map(\.id)
        undeletable = library.undeletableIDs(ids)
    }
}

/// Coalesce rapid PhotoKit callbacks before publishing observable state. The
/// final drain is awaited before saving, including on analysis cancellation.
private final class PhotoAnalysisUIBuffer: @unchecked Sendable {
    struct Update: Sendable {
        var originals: [String: Bool] = [:]
        var cachedOriginals: [String: LocalOriginalRecord] = [:]
        var processed: Int?
        var restoredCount: Int?
        var hasLocalCheck = false
        var localCheck: Int?
        var hasDownload = false
        var download: Double?
        var partialGroups: [PhotoGroup]?
    }
    private let lock = NSLock()
    private var pending = Update()
    private var scheduled = false
    private let deliver: @MainActor @Sendable (Update) -> Void

    init(deliver: @escaping @MainActor @Sendable (Update) -> Void) { self.deliver = deliver }

    func update(_ mutation: (inout Update) -> Void) {
        lock.lock()
        mutation(&pending)
        let needsSchedule = !scheduled
        scheduled = true
        lock.unlock()
        if needsSchedule {
            Task(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(350))
                await flush()
            }
        }
    }

    private func take() -> Update {
        lock.lock(); defer { lock.unlock() }
        let value = pending
        pending = Update()
        scheduled = false
        return value
    }

    @MainActor func flush() { deliver(take()) }
}
