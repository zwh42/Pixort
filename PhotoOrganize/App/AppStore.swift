import Foundation
import ImageIO
import Observation
import Photos
import UIKit
import os

enum AppSnapshotRead: Sendable {
    case absent, loaded(AppSnapshot), unreadable, invalid
}

@MainActor @Observable
final class AppStore {
    var source: LibrarySource = .system {
        didSet {
            pendingReviews = pendingQueue.items(for: source)
            scopeRevision &+= 1
            if oldValue != source { indexDirty = true }
        }
    }
    var photos: [PhotoItem] = [] {
        didSet {
            photoIndex = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            scopeRevision &+= 1
        }
    }
    private var photoIndex: [String: PhotoItem] = [:]
    var groups: [PhotoGroup] = [] { didSet { scopeRevision &+= 1; indexDirty = true } }
    var session: OrganizeSession?
    var history = OrganizeHistory() { didSet { scopeRevision &+= 1 } }
    var loading = false
    var analyzing = false
    var analyzedCount = 0
    var unavailableCount = 0
    var hasAnalyzed = false
    private(set) var analysisSnapshot: PhotoAnalysisSnapshot? { didSet { indexDirty = true } }
    private(set) var analysisIsCurrent = false { didSet { scopeRevision &+= 1 } }
    private(set) var analysisTotalCount = 0
    private(set) var analysisPausedByUser = false
    private(set) var automaticAnalysisEnabled = true
    private(set) var localOriginals: [String: LocalOriginalRecord] = [:] {
        didSet { originalAvailabilityRevision &+= 1; indexDirty = true }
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
    private var usableGroups: [PhotoGroup] {
        source == .demo || analysisIsCurrent || (analyzing && analysisPublishedPartial) ? groups : []
    }
    var usableGroupCount: Int { usableGroups.count }
    var hasUsablePartialGroups: Bool { source == .system && !hasAnalyzed && !usableGroups.isEmpty }
    var message: String?
    var showingSettings = false
    var photoBackdropEnabled: Bool = true {
        didSet { UserDefaults.standard.set(photoBackdropEnabled, forKey: Self.photoBackdropEnabledKey) }
    }
    private(set) var ambientFeaturedPhotoID: String?
    private(set) var customBackdropImage: UIImage?
    private(set) var customBackdropRevision: UInt64 = 0
    var deleting = false
    var simulateFailure = false
    var permission: PHAuthorizationStatus = .notDetermined
    var removedDemoIDs: Set<String> = []
    var pendingQueue = PendingReviewQueue() {
        didSet { pendingReviews = pendingQueue.items(for: source) }
    }
    var protection = PhotoProtection() { didSet { scopeRevision &+= 1 } }
    var origins = PhotoOriginIndex() {
        didSet {
            scopeRevision &+= 1
            if !updatingSourceTagsOnly { indexDirty = true }
        }
    }
    var places = PhotoPlaceIndex() { didSet { scopeRevision &+= 1; indexDirty = true } }
    private(set) var contentIndex = PhotoContentIndex() { didSet { scopeRevision &+= 1; indexDirty = true } }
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
    var notice: String?
    var protectedPhotos: [ProtectedPhoto] { protection.items(for: source) }
    var cleaningPhotos: [PhotoItem] {
        protection.excluding(photos, source: source).map {
            var item = places.applying(to: origins.applying(to: $0, source: source), source: source)
            if source == .system { item = contentIndex.applying(to: item) }
            if source == .system, let record = localOriginals[item.id], record.modifiedAt == item.modifiedAt, record.isRecent {
                item.isOriginalAvailableLocally = record.available
            }
            return item
        }
    }
    // Counts depend on library/filter metadata, not per-photo analysis progress.
    // Only a random round's membership can change with local-original priority.
    private(set) var scopeRevision: UInt64 = 0
    private(set) var originalAvailabilityRevision: UInt64 = 0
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
    private(set) var pendingReviews: [PendingReview] = [] { didSet { scopeRevision &+= 1 } }
    private(set) var starting = false
    private(set) var hasStarted = false
    private(set) var hasLoadedSystemLibrary = false
    @ObservationIgnored private var demoOptIn = false

    @ObservationIgnored let library = PhotoLibraryService()
    @ObservationIgnored private let previewCache = PreviewCache()
    @ObservationIgnored private var connectivity: ConnectivityMonitor?
    @ObservationIgnored private var libraryObserver: LibraryChangeObserver?
    @ObservationIgnored private var promptGate = RecoveryPromptGate()
    @ObservationIgnored private var cacheTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var cacheWaiting: [String: PhotoItem] = [:]
    @ObservationIgnored private var persistenceBlocked = false
    @ObservationIgnored private let snapshotURL: URL
    @ObservationIgnored private let snapshotWriter: AppSnapshotWriter
    @ObservationIgnored private let indexWriter: AppIndexSnapshotWriter
    @ObservationIgnored private var snapshotRevision: UInt64 = 0
    @ObservationIgnored private var indexRevision: UInt64 = 0
    @ObservationIgnored private var indexDirty = false
    @ObservationIgnored private var indexPersistedInSidecar = false
    @ObservationIgnored private var updatingSourceTagsOnly = false
    @ObservationIgnored private var metadataTask: Task<Void, Never>?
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
    @ObservationIgnored private var networkAnalysisRestart: Bool?
    @ObservationIgnored private let analyzer: any PhotoAnalyzing
    @ObservationIgnored private let automaticAnalysisDelay: Duration
    @ObservationIgnored private var sourceGeneration = UUID()
    @ObservationIgnored private var refreshGeneration = UUID()
    @ObservationIgnored private var analysisGeneration = UUID()
    @ObservationIgnored private let persistenceKey = "photo-organize.snapshot.v1"
    @ObservationIgnored private var backdropImportID = UUID()
    private static let photoBackdropEnabledKey = "kacha.photoBackdropEnabled"
    @ObservationIgnored private var customBackdropURL: URL {
        snapshotURL.deletingLastPathComponent().appendingPathComponent("custom-backdrop.jpg")
    }
    @ObservationIgnored private var cachedHomeMetricsRevision: UInt64 = .max
    @ObservationIgnored private var cachedHomeMetricsSource: LibrarySource?
    @ObservationIgnored private var cachedQuickMonths: [MonthProgress] = []
    @ObservationIgnored private var cachedOverviewStats = OrganizeOverviewStats(totalPhotos: 0, decidedCount: 0, deletedCount: 0, completedMonths: 0, totalMonths: 0, estimatedFreedBytes: 0)
    @ObservationIgnored private var cachedMemoryThrowback: MemoryThrowback?
    @ObservationIgnored private var cachedScreenshotCount: Int = 0

    init(snapshotURL: URL? = nil, startServices: Bool = true, placeResolver: (any PhotoPlaceResolving)? = nil,
         analyzer: (any PhotoAnalyzing)? = nil, contentAnalyzer: (any PhotoContentAnalyzing)? = nil, automaticAnalysisDelay: Duration = .milliseconds(500), preloadedSnapshot: AppSnapshotRead? = nil) {
        self.automaticAnalysisDelay = automaticAnalysisDelay
        self.placeResolver = placeResolver ?? PhotoPlaceResolver()
        let snapshotURL = snapshotURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoOrganize/state-v2.json")
        self.snapshotURL = snapshotURL
        snapshotWriter = AppSnapshotWriter(url: snapshotURL)
        indexWriter = AppIndexSnapshotWriter(url: AppIndexSnapshotWriter.sidecarURL(for: snapshotURL))
        self.analyzer = analyzer ?? PhotoAnalyzer(cacheURL: snapshotURL.deletingPathExtension().appendingPathExtension("analysis-assets"))
        self.contentAnalyzer = contentAnalyzer ?? PhotoContentAnalyzer(cacheURL: snapshotURL.deletingPathExtension().appendingPathExtension("content-assets"))
        #if DEBUG
        let allowsDemoFixtures = !startServices || ProcessInfo.processInfo.environment["PIXORT_DEMO_FIXTURES"] == "1"
        #else
        let allowsDemoFixtures = false
        #endif
        let restored = preloadedSnapshot ?? Self.readSnapshot(snapshotURL, migrateDefaults: startServices)
        switch restored {
        case .loaded(let snapshot):
            source = snapshot.sourceForLaunch(allowDemoFixtures: allowsDemoFixtures)
            demoOptIn = snapshot.demoOptIn == true
            session = source == snapshot.source ? snapshot.session : nil
            removedDemoIDs = snapshot.removedDemoIDs
            groups = source == snapshot.source ? snapshot.groups ?? [] : []
            analysisSnapshot = source == snapshot.source ? snapshot.analysis : nil
            automaticAnalysisEnabled = snapshot.automaticAnalysisEnabled ?? true
            localOriginals = snapshot.localOriginals ?? [:]
            pendingQueue = snapshot.pendingQueue ?? PendingReviewQueue()
            if snapshot.pendingQueue == nil { pendingQueue.migrate(session, photos: source == .demo ? DemoLibrary.photos : []) }
            pendingQueue.recoverInterruptedTransactions()
            origins = snapshot.origins ?? PhotoOriginIndex()
            places = snapshot.places ?? PhotoPlaceIndex()
            contentIndex = snapshot.contentIndex ?? PhotoContentIndex()
            protection = snapshot.protection ?? PhotoProtection()
            history = snapshot.history ?? OrganizeHistory()
            if snapshot.history == nil {
                history.migrate(snapshot.session, queue: pendingQueue,
                                photos: snapshot.source == .demo ? DemoLibrary.photos : [])
            }
            for librarySource in [LibrarySource.demo, .system] {
                history.remove(protection.ids(for: librarySource), source: librarySource)
            }
            protection.enforce(session: &session, queue: &pendingQueue)
            if source == .system, session?.scope.category.isGroup == true, snapshot.groups == nil {
                // Older snapshots contain the individual decisions but no
                // group identities. Swipe mode still exposes every asset.
                session?.mode = .swipe
                message = "已恢复上次的选择。旧版进度没有保存分组，本次先逐张继续；重新分析后可恢复组内比较。"
            }
            let hasInlineIndexes = !groups.isEmpty || analysisSnapshot != nil || !origins.cameras.isEmpty
                || !places.records.isEmpty || !localOriginals.isEmpty || !contentIndex.records.isEmpty
            indexPersistedInSidecar = snapshot.indexInSidecar == true
            indexDirty = !indexPersistedInSidecar && hasInlineIndexes
        case .invalid:
            persistenceBlocked = true
            message = "上次的整理记录无法读取，原文件已保留。为避免覆盖，暂不能修改任务或删除照片。"
        case .unreadable:
            persistenceBlocked = true
            message = "整理记录暂时无法读取，原记录未改动。请解锁设备后重新打开。"
        case .absent:
            indexPersistedInSidecar = false
            indexDirty = false
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--reset-demo"), !persistenceBlocked {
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
        if let savedBackdrop = UserDefaults.standard.object(forKey: Self.photoBackdropEnabledKey) as? Bool {
            photoBackdropEnabled = savedBackdrop
        }
        customBackdropImage = Self.loadCustomBackdropImage(at: snapshotURL.deletingLastPathComponent().appendingPathComponent("custom-backdrop.jpg"))
        if source == .demo { loadDemo() }
        if startServices { connectivity = ConnectivityMonitor { [weak self] connection in self?.updateConnectivity(connection) } }
        if preloadedSnapshot == nil { save() }
    }

    /// Decode the potentially multi-megabyte index off the UI executor before
    /// installing the restored state. Mutating decisions still save atomically.
    static func restoredForLaunch(snapshotURL: URL? = nil, startServices: Bool = true) async -> AppStore {
        let url = snapshotURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoOrganize/state-v2.json")
        let restored = await Task.detached(priority: .userInitiated) {
            readSnapshot(url, migrateDefaults: startServices)
        }.value
        return AppStore(snapshotURL: url, startServices: startServices, preloadedSnapshot: restored)
    }

    nonisolated private static func readSnapshot(_ url: URL, migrateDefaults: Bool) -> AppSnapshotRead {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let saved = exists ? try? Data(contentsOf: url)
            : (migrateDefaults ? UserDefaults.standard.data(forKey: "photo-organize.snapshot.v1") : nil)
        guard let saved else { return exists ? .unreadable : .absent }
        guard let snapshot = try? JSONDecoder().decode(AppSnapshot.self, from: saved) else { return .invalid }
        if snapshot.indexInSidecar == true,
           let sidecarData = try? Data(contentsOf: AppIndexSnapshotWriter.sidecarURL(for: url)),
           let index = try? PropertyListDecoder().decode(AppIndexSnapshot.self, from: sidecarData) {
            return .loaded(snapshot.merging(index: index))
        }
        return .loaded(snapshot)
    }

    @discardableResult func save() -> Bool {
        guard !persistenceBlocked else { return false }
        if indexDirty {
            indexRevision += 1
            do {
                try indexWriter.write(currentIndexSnapshot, revision: indexRevision)
                indexDirty = false
            } catch {
                message = Self.snapshotSaveFailure
                return false
            }
        }
        snapshotRevision += 1
        do {
            try snapshotWriter.write(currentCoreSnapshot, revision: snapshotRevision)
            indexPersistedInSidecar = true
            return true
        } catch {
            message = Self.snapshotSaveFailure
            return false
        }
    }

    @discardableResult private func saveIndex() -> Bool {
        guard indexPersistedInSidecar else { return save() }
        guard !persistenceBlocked else { return false }
        indexRevision += 1
        do {
            try indexWriter.write(currentIndexSnapshot, revision: indexRevision)
            indexDirty = false
            return true
        } catch {
            message = Self.snapshotSaveFailure
            return false
        }
    }

    private static let snapshotSaveFailure = "本次进度保存失败，最新选择尚未保存。请暂时不要退出 App，释放存储空间后重试。"

    private var currentCoreSnapshot: AppSnapshot {
        let userLabels = origins.labels.isEmpty ? nil : PhotoOriginIndex(cameras: [:], labels: origins.labels)
        return AppSnapshot(source: source, session: session, removedDemoIDs: removedDemoIDs, groups: nil,
                           pendingQueue: pendingQueue, protection: protection, origins: userLabels, places: nil,
                           demoOptIn: demoOptIn, analysis: nil, automaticAnalysisEnabled: automaticAnalysisEnabled,
                           history: history, localOriginals: nil, contentIndex: nil, indexInSidecar: true)
    }

    private var currentIndexSnapshot: AppIndexSnapshot {
        AppIndexSnapshot(source: source, groups: groups, analysis: analysisSnapshot,
                         cameras: origins.cameras, places: places,
                         localOriginals: localOriginals, contentIndex: contentIndex)
    }

    private func saveAnalysisState() async {
        guard !persistenceBlocked else { return }
        indexRevision += 1
        let revision = indexRevision
        let indexSnapshot = currentIndexSnapshot
        let writer = indexWriter
        let saved = await Task.detached(priority: .utility) {
            (try? writer.write(indexSnapshot, revision: revision)) != nil
        }.value
        if saved {
            if revision == indexRevision { indexDirty = false }
        } else {
            if revision == indexRevision { message = Self.snapshotSaveFailure }
            return
        }
        // Upgrade legacy inline snapshots so the next launch reads the sidecar
        // instead of stale inline fields.
        if !indexPersistedInSidecar {
            snapshotRevision += 1
            let coreRevision = snapshotRevision
            let coreSnapshot = currentCoreSnapshot
            let coreWriter = snapshotWriter
            let coreSaved = await Task.detached(priority: .utility) {
                (try? coreWriter.write(coreSnapshot, revision: coreRevision)) != nil
            }.value
            if coreSaved {
                indexPersistedInSidecar = true
            } else if coreRevision == snapshotRevision {
                message = Self.snapshotSaveFailure
            }
        }
    }

    func loadDemo() {
        analysisSnapshot = nil
        analysisIsCurrent = true
        photos = DemoLibrary.photos.filter { !removedDemoIDs.contains($0.id) }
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
                Task { await self?.refresh() }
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
        let currentByID = Dictionary(currentPhotos.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        localOriginals = localOriginals.filter { id, record in
            guard let item = currentByID[id] else { return false }
            return item.modifiedAt == record.modifiedAt
        }
        history.refreshPhotos(currentPhotos, source: .system)
        let libraryChanged = currentPhotos != photos
        if libraryChanged {
            if !PhotoAnalysisSnapshot.hasSameInputs(photos, currentPhotos) { invalidateAnalysis() }
            photos = currentPhotos
        }
        pickAmbientFeaturedPhotoIfNeeded()
        reconcileAnalysis()
        places.retainOnly(currentPhotos)
        contentIndex.retainOnly(currentPhotos)
        // PhotoKit fetches and per-asset capability checks must not occupy the
        // main actor while the user scrolls or enters a sorting task.
        let library = self.library
        let ids = currentPhotos.map(\.id)
        let undeletable = await Task.detached(priority: .utility) { library.undeletableIDs(ids) }.value
        guard source == .system, sourceGeneration == sourceToken, refreshGeneration == refreshToken else { return }
        undeletableIDs = undeletable
        pendingQueue.reconcile(source: .system, accessible: currentPhotos, undeletable: undeletableIDs)
        if libraryChanged || previousPermission != permission { previewEpoch = UUID() }
        if source == .system {
            for record in pendingReviews where record.reason != .inaccessible { cachePreview(record.photo) }
        }
        save()
        hasLoadedSystemLibrary = accessible
        loading = false
        // Prune on-disk caches asynchronously after releasing `loading` so disk I/O
        // never blocks user actions in ReviewView or Settings.
        let retainedIDs = Set(ids)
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
        guard source == .system, !analyzing, !loading, !deleting,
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

    func applicationDidBecomeActive() {
        applicationInBackground = false
        scheduleAutomaticAnalysis()
    }

    /// Uses the same store, cache, generation guards and privacy policy as the UI.
    /// A background launch never requests Photos permission or cellular consent.
    func performBackgroundAnalysis() async -> Bool {
        guard automaticAnalysisEnabled, source == .system, !analysisPausedByUser,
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

    private var canAutomaticallyAnalyze: Bool {
        guard !applicationInBackground, automaticAnalysisEnabled && source == .system && (permission == .authorized || permission == .limited)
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
        guard source == .system, !analyzing else { return }
        analysisIsCurrent = analysisSnapshot?.matches(protection.excluding(photos, source: source)) == true
        analysisTotalCount = analysisIsCurrent ? analysisSnapshot?.totalCount ?? 0 : 0
        hasAnalyzed = analysisIsCurrent && analysisSnapshot?.isComplete == true
        analyzedCount = analysisIsCurrent ? analysisSnapshot?.analyzedCount ?? 0 : 0
        unavailableCount = analysisIsCurrent ? analysisSnapshot?.unavailableCount ?? 0 : 0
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
        guard source == .system, !readingMetadata, !loading, !deleting else { return }
        var filter = scope
        filter.cameraKeys = nil; filter.sourceTags = nil
        let pending = items(in: filter).filter { $0.camera?.isComplete != true }
        // Unread assets first, so unavailable cloud originals cannot starve later local assets.
        let snapshot = Array(pending.sorted { ($0.camera == nil ? 0 : 1) < ($1.camera == nil ? 0 : 1) }.prefix(200))
        guard !snapshot.isEmpty else { return }
        let token = UUID(), sourceToken = sourceGeneration
        metadataGeneration = token
        readingMetadata = true; metadataReadCount = 0; metadataReadTotal = snapshot.count
        metadataTask = Task { [weak self] in
            guard let self else { return }
            for photo in snapshot {
                guard !Task.isCancelled, self.metadataGeneration == token, self.sourceGeneration == sourceToken else { break }
                let result = await self.library.cameraMetadata(for: photo.id)
                guard !Task.isCancelled, self.metadataGeneration == token, self.sourceGeneration == sourceToken,
                      self.source == .system else { return }
                guard self.library.canAccess(photo.id), self.photo(photo.id)?.modifiedAt == photo.modifiedAt else { continue }
                self.origins.record(result ?? CameraMetadata(status: .failed), for: photo, source: .system)
                self.metadataReadCount += 1
                if self.metadataReadCount % 20 == 0, !self.saveIndex() { self.stopMetadataReading(); return }
            }
            guard self.metadataGeneration == token else { return }
            self.readingMetadata = false; self.metadataTask = nil
            self.saveIndex()
        }
    }

    func stopMetadataReading() {
        metadataGeneration = UUID()
        metadataTask?.cancel(); metadataTask = nil
        if readingMetadata { readingMetadata = false; saveIndex() }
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
            for photo in pending {
                guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                guard self.isOnline else { self.placeStatus = "已暂停识别，联网后可继续。"; break }
                guard !self.isProtected(photo.id), self.library.canAccess(photo.id) else { continue }
                do {
                    let place = try await self.placeResolver.resolve(photo)
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken,
                          self.source == .system else { return }
                    guard self.library.canAccess(photo.id), let current = self.photos.first(where: { $0.id == photo.id }),
                          PhotoPlaceIndex.coordinateKey(current) == PhotoPlaceIndex.coordinateKey(photo) else { continue }
                    self.places.record(place, for: photo)
                    self.placesReadCount += 1
                    if !self.saveIndex() { self.stopPlaceReading(); return }
                } catch PhotoPlaceResolver.Failure.noPlace {
                    guard !Task.isCancelled, self.placeGeneration == token, self.sourceGeneration == sourceToken else { return }
                    self.places.record(PhotoPlace(names: []), for: photo)
                    self.placesReadCount += 1
                    self.placeStatus = "部分坐标未找到地名，已跳过；一天后可重试。"
                    if !self.saveIndex() { self.stopPlaceReading(); return }
                } catch {
                    guard !Task.isCancelled, self.placeGeneration == token else { return }
                    self.placeStatus = "地点服务暂不可用，已保存识别结果，请稍后重试。"
                    break
                }
            }
            guard self.placeGeneration == token else { return }
            self.readingPlaces = false; self.placeTask = nil
        }
    }

    func stopPlaceReading() {
        placeGeneration = UUID()
        placeTask?.cancel(); placeTask = nil
        placeResolver.cancel()
        readingPlaces = false
    }

    var hasCleaningPhotos: Bool {
        let excluded = protection.ids(for: source)
        return photos.contains { !excluded.contains($0.id) }
    }

    var contentCoverage: (recognized: Int, total: Int) {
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
        return (recognized, total)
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
        guard automaticAnalysisEnabled, !contentPausedByUser, !applicationInBackground,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              ProcessInfo.processInfo.thermalState != .serious,
              ProcessInfo.processInfo.thermalState != .critical else { return }
        startContentAnalysis(automatically: true, retryUnavailable: retryUnavailable)
    }

    private func startContentAnalysis(automatically: Bool, retryUnavailable: Bool, allowBackground: Bool = false) {
        guard source == .system, !loading, !deleting, !classifyingContent, !persistenceBlocked,
              !automatically || !contentPausedByUser,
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

    func roundPlan(scope: PhotoScope, preset: RoundPreset, seed: UInt64 = 0, now: Date = Date()) -> RoundPlan {
        let handled = history.ids(for: source).union(pendingReviews.map { $0.photo.id })
        return RoundPlanner.plan(photos: cleaningPhotos, groups: usableGroups, scope: scope,
                                 preset: preset, handled: handled, seed: seed, now: now)
    }

    private func ensureHomeMetricsCache() {
        let rev = scopeRevision
        let src = source
        guard cachedHomeMetricsRevision != rev || cachedHomeMetricsSource != src else { return }
        cachedHomeMetricsRevision = rev
        cachedHomeMetricsSource = src
        let excluded = protection.ids(for: src)
        var active: [PhotoItem] = []
        active.reserveCapacity(photos.count)
        var shots = 0
        for item in photos where !excluded.contains(item.id) {
            active.append(item)
            if item.isScreenshot { shots += 1 }
        }
        let months = history.months(photos: active, source: src)
        let handled = history.ids(for: src).union(pendingReviews.map { $0.photo.id })
        cachedQuickMonths = months
        cachedOverviewStats = PhotoJoyInsights.overview(months: months, history: history, source: src)
        cachedMemoryThrowback = PhotoJoyInsights.throwback(in: active, handled: handled)
        cachedScreenshotCount = shots
    }

    var monthProgress: [MonthProgress] { history.months(photos: cleaningPhotos, source: source) }

    /// Lightweight monthly summary cached by scopeRevision so Home never rescans 17k+ assets per render.
    var quickMonthProgress: [MonthProgress] {
        ensureHomeMetricsCache()
        return cachedQuickMonths
    }

    var overviewStats: OrganizeOverviewStats {
        ensureHomeMetricsCache()
        return cachedOverviewStats
    }

    var memoryThrowback: MemoryThrowback? {
        ensureHomeMetricsCache()
        return cachedMemoryThrowback
    }

    var screenshotCount: Int {
        ensureHomeMetricsCache()
        return cachedScreenshotCount
    }

    var duplicateGroupCount: Int { usableGroups.filter { $0.kind == .duplicate }.count }
    var similarGroupCount: Int { usableGroups.filter { $0.kind == .similar }.count }

    func preheatPreviews(for ids: [String], size: CGSize) {
        guard source == .system, !ids.isEmpty else { return }
        library.preheat(ids: ids, targetSize: size)
    }

    // MARK: - Ambient Photo Backdrop

    private var featuredBackdropCandidates: [PhotoItem] {
        let excluded = protection.ids(for: source)
        return photos.filter { $0.isFavorite && !$0.isVideo && !$0.isScreenshot && !excluded.contains($0.id) }
    }

    var hasFeaturedBackdropCandidates: Bool { !featuredBackdropCandidates.isEmpty }

    var ambientFeaturedPhoto: PhotoItem? {
        guard let id = ambientFeaturedPhotoID, !isProtected(id) else { return nil }
        return photoIndex[id]
    }

    func pickAmbientFeaturedPhotoIfNeeded() {
        let candidates = featuredBackdropCandidates
        guard !candidates.isEmpty else {
            ambientFeaturedPhotoID = nil
            return
        }
        if let current = ambientFeaturedPhotoID, candidates.contains(where: { $0.id == current }) {
            return
        }
        ambientFeaturedPhotoID = candidates.randomElement()?.id
    }

    func shuffleAmbientFeaturedPhoto() {
        let candidates = featuredBackdropCandidates
        guard !candidates.isEmpty else {
            ambientFeaturedPhotoID = nil
            return
        }
        let pool = candidates.count > 1 ? candidates.filter { $0.id != ambientFeaturedPhotoID } : candidates
        ambientFeaturedPhotoID = pool.randomElement()?.id
    }

    @discardableResult func beginCustomBackdropImport() -> UUID {
        backdropImportID = UUID()
        return backdropImportID
    }

    func setCustomBackdrop(imageData: Data) {
        beginCustomBackdropImport()
        guard let prepared = Self.prepareCustomBackdrop(from: imageData) else { return }
        _ = applyPreparedCustomBackdrop(prepared)
    }

    func setCustomBackdropAsync(imageData: Data, importID: UUID) async -> Bool {
        guard importID == backdropImportID else { return false }
        let prepared = await Task.detached(priority: .userInitiated) {
            Self.prepareCustomBackdrop(from: imageData)
        }.value
        guard importID == backdropImportID, let prepared else { return false }
        return applyPreparedCustomBackdrop(prepared)
    }

    func setCustomBackdropAsync(image: UIImage, importID: UUID) async -> Bool {
        guard importID == backdropImportID else { return false }
        let prepared = await Task.detached(priority: .userInitiated) {
            Self.prepareCustomBackdrop(from: image)
        }.value
        guard importID == backdropImportID, let prepared else { return false }
        return applyPreparedCustomBackdrop(prepared)
    }

    private func applyPreparedCustomBackdrop(_ prepared: (image: UIImage, jpeg: Data?)) -> Bool {
        guard let jpeg = prepared.jpeg else { return false }
        var destination = customBackdropURL
        do {
            // Preparation is off-main. Commit the small JPEG before publishing the
            // image so a subsequent clear or relaunch sees the same selection.
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try jpeg.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            notice = "无法更新背景照片，请稍后重试。"
            return false
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? destination.setResourceValues(values)
        customBackdropImage = prepared.image
        customBackdropRevision &+= 1
        photoBackdropEnabled = true
        return true
    }

    nonisolated private static func prepareCustomBackdrop(from imageData: Data) -> (image: UIImage, jpeg: Data?)? {
        let maxSide: CGFloat = 480
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ]
        if let source = CGImageSourceCreateWithData(imageData as CFData, nil),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let resized = UIImage(cgImage: cgImage)
            let displayImage = resized.preparingForDisplay() ?? resized
            return (displayImage, resized.jpegData(compressionQuality: 0.78))
        }
        guard let sourceImage = UIImage(data: imageData) else { return nil }
        return prepareCustomBackdrop(from: sourceImage)
    }

    nonisolated private static func prepareCustomBackdrop(from sourceImage: UIImage) -> (image: UIImage, jpeg: Data?)? {
        let maxSide: CGFloat = 480
        let ratio = min(1, maxSide / max(1, max(sourceImage.size.width, sourceImage.size.height)))
        let target = CGSize(width: max(1, sourceImage.size.width * ratio), height: max(1, sourceImage.size.height * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            sourceImage.draw(in: CGRect(origin: .zero, size: target))
        }
        let displayImage = resized.preparingForDisplay() ?? resized
        return (displayImage, resized.jpegData(compressionQuality: 0.78))
    }

    func clearCustomBackdrop() {
        beginCustomBackdropImport()
        do {
            try FileManager.default.removeItem(at: customBackdropURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // There is already no custom backdrop to restore.
        } catch {
            notice = "无法更新背景照片，请稍后重试。"
            return
        }
        customBackdropImage = nil
        customBackdropRevision &+= 1
        pickAmbientFeaturedPhotoIfNeeded()
    }

    nonisolated private static func loadCustomBackdropImage(at url: URL) -> UIImage? {
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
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

    @discardableResult func startSession(mode: OrganizeMode, scope: PhotoScope, preset: RoundPreset = .custom,
                                        seed: UInt64 = UInt64.random(in: .min ... .max)) -> Bool {
        guard allowTaskMutation() else { return false }
        let plan = roundPlan(scope: scope, preset: preset, seed: seed)
        guard !plan.photoIDs.isEmpty else { notice = "这个范围没有未整理照片，可查看月份进度或稍后清单。"; return false }
        let previousSession = session, previousResult = reviewResult
        reviewResult = nil
        var baseline: [String: PhotoHistoryRecord] = [:]
        for id in plan.photoIDs { baseline[id] = history.record(id, source: source) }
        session = OrganizeSession(source: source, mode: mode, scope: plan.scope, photoIDs: plan.photoIDs,
                                  roundPreset: preset, groupSnapshot: plan.groups, historyBaseline: baseline)
        for id in plan.photoIDs {
            if let item = pendingQueue.record(source: source, id: id) { session?.decisions[id] = item.intent }
            else if preset != .custom, history.record(id, source: source)?.status == .keep { session?.decisions[id] = .keep }
        }
        guard save() else { session = previousSession; reviewResult = previousResult; return false }
        return true
    }

    /// A history reset clears only the app's decision. It never deletes or unlocks an asset.
    @discardableResult func revisitHistory(_ id: String) -> Bool {
        guard allowTaskMutation(), !isProtected(id), photo(id) != nil else { return false }
        // History resets must never discard an unresolved delete/later intention.
        guard pendingQueue.record(source: source, id: id) == nil,
              let status = history.record(id, source: source)?.status,
              status == .keep || status == .deleted else { return false }
        let previousHistory = history, previousSession = session
        history.remove([id], source: source)
        if var current = session {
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
        guard save() else { history = previousHistory; session = previousSession; return false }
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
            var group = original
            group.memberIDs = group.memberIDs.filter(allowed.contains)
            return group.memberIDs.count >= 2 ? group : nil
        }
    }

    func photo(_ id: String) -> PhotoItem? { photoIndex[id].map { places.applying(to: origins.applying(to: $0, source: source), source: source) } }
    func decision(_ id: String) -> PhotoDecision? { session?.decisions[id] }

    func togglePendingDeletion(_ id: String) {
        // A library asset can be selected even when its preview or original is unavailable.
        decide(decision(id) == .delete ? nil : .delete, ids: [id])
    }

    /// Marks every non-recommended photo in a similar group with ✕ (`.delete`)
    /// while leaving the recommended photo clean (kept).
    func markNonSuggestedForDeletion(in group: PhotoGroup) {
        guard group.memberIDs.contains(group.suggestedKeepID) else { return }
        selectOthers(in: group, keeping: group.suggestedKeepID)
    }

    /// Returns all photos explicitly marked with ✕ (`.delete`) across the given similar groups.
    /// Only ✕-marked photos are ever deleted by one-tap cleanup.
    func similarCleanupTargetIDs(in groups: [PhotoGroup]) -> [String] {
        var seen = Set<String>()
        var targets: [String] = []
        for group in groups where group.kind == .similar {
            for id in group.memberIDs where !isProtected(id) && photo(id) != nil && decision(id) == .delete {
                if seen.insert(id).inserted { targets.append(id) }
            }
        }
        return targets
    }

    /// Deletes only photos explicitly marked with ✕ (`.delete`) in similar groups.
    /// Groups resolved down to a single unmarked survivor mark that survivor as kept.
    @discardableResult func quickCleanSimilar(groups: [PhotoGroup]) async -> Bool {
        let targets = similarCleanupTargetIDs(in: groups)
        guard !targets.isEmpty else { return false }
        let targetSet = Set(targets)
        let resolvedKeepIDs: [String] = groups.flatMap { group -> [String] in
            guard group.kind == .similar else { return [] }
            let members = group.memberIDs.filter { !isProtected($0) && photo($0) != nil }
            let remaining = members.filter { !targetSet.contains($0) }
            return members.count != remaining.count && remaining.count == 1 ? remaining : []
        }
        let deleted = await commitDeletion(ids: targetSet)
        if deleted {
            let undecidedKeeps = resolvedKeepIDs.filter { decision($0) == nil && photo($0) != nil }
            if !undecidedKeeps.isEmpty {
                decide(.keep, ids: undecidedKeeps)
            }
            notice = "已清理多余的相似照片"
        }
        return deleted
    }

    func decide(_ decision: PhotoDecision?, ids: [String]) {
        guard allowTaskMutation() else { return }
        let previousSession = session, previousQueue = pendingQueue, previousHistory = history
        let before = session?.decisions ?? [:]
        session?.setDecision(decision, for: ids.filter { !isProtected($0) })
        syncQueue(changedFrom: before)
        if !save() { session = previousSession; pendingQueue = previousQueue; history = previousHistory }
    }

    func undo() {
        guard allowTaskMutation() else { return }
        let previousSession = session, previousQueue = pendingQueue, previousHistory = history
        let before = session?.decisions ?? [:]
        session?.undo()
        protection.enforce(session: &session, queue: &pendingQueue)
        syncQueue(changedFrom: before)
        if !save() { session = previousSession; pendingQueue = previousQueue; history = previousHistory }
    }
    func setMode(_ mode: OrganizeMode) {
        guard allowTaskMutation() else { return }
        session?.mode = mode
        save()
    }

    func selectOthers(in group: PhotoGroup, keeping id: String) {
        guard allowTaskMutation(), var current = session,
              group.memberIDs.contains(id) else { return }
        let allowed = Set(current.photoIDs).subtracting(current.deletedIDs).subtracting(protection.ids(for: source))
        guard allowed.contains(id) else { return }
        var updates: [String: PhotoDecision] = [id: .keep]
        for member in group.memberIDs where allowed.contains(member)
            && member != id && current.decisions[member] != .keep {
            updates[member] = .delete
        }
        let changes = updates.keys.sorted().compactMap { member -> DecisionChange? in
            guard current.decisions[member] != updates[member] else { return nil }
            return DecisionChange(photoID: member, previous: current.decisions[member])
        }
        guard !changes.isEmpty else { return }
        let previousSession = session, previousQueue = pendingQueue, previousHistory = history
        current.undoHistory.append(changes)
        if current.undoHistory.count > 100 { current.undoHistory.removeFirst() }
        for change in changes { current.decisions[change.photoID] = updates[change.photoID] }
        let before = session?.decisions ?? [:]
        session = current
        syncQueue(changedFrom: before)
        if !save() { session = previousSession; pendingQueue = previousQueue; history = previousHistory }
    }

    @discardableResult func commitDeletion(ids selectedIDs: Set<String>? = nil) async -> Bool {
        guard allowTaskMutation() else { return false }
        let targetSource = source
        let selected = protection.allowingDeletion(selectedIDs ?? Set(session?.pendingIDs ?? []), source: source)
        let accessible = Set(photos.map(\.id))
        let ids = pendingQueue.allowedDeletionIDs(source: source, selected: selected,
            accessible: accessible, undeletable: undeletableIDs)
        guard !ids.isEmpty else { message = "没有可提交的已选照片。无法访问或不可删除的项目仍在待复核清单中。"; return false }
        let submittedPhotos = Dictionary(ids.compactMap { id -> (String, PhotoItem)? in
            guard let photo = photo(id) ?? pendingQueue.record(source: source, id: id)?.photo else { return nil }
            return (id, photo)
        }, uniquingKeysWith: { _, last in last })
        let videoCount = submittedPhotos.values.lazy.filter(\.isVideo).count
        let summary = DeletionSummary(photoCount: ids.count - videoCount, videoCount: videoCount,
            estimatedBytes: PhotoStorageEstimator.estimatedBytes(for: submittedPhotos.values),
            libraryCountBeforeDeletion: accessible.count)
        // Persist the transaction boundary before invoking PhotoKit. A process
        // interruption becomes unknown, never a silently retried deletion.
        pendingQueue.setReason(.submitting, source: source, ids: ids, attempt: true)
        guard save() else {
            pendingQueue.setReason(.failed, source: source, ids: ids)
            return false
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
                return false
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
        save()
        if targetSource == .system {
            // Reconcile changes deferred during confirmation, even if the initiating UI task was cancelled.
            await Task { await refresh() }.value
        } else {
            await cleanPreviewCache()
        }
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
        session?.setDecision(decision, for: Array(allowed))
        guard save() else { pendingQueue = previousQueue; session = previousSession; history = previousHistory; return false }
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
        guard save() else { pendingQueue = previousQueue; session = previousSession; history = previousHistory; return }
        cachePreview(photo)
    }

    private func syncQueue(changedFrom previous: [String: PhotoDecision]) {
        protection.enforce(session: &session, queue: &pendingQueue)
        guard let session else { return }
        var queue = pendingQueue
        var previews: [PhotoItem] = []
        for id in session.photoIDs where previous[id] != session.decisions[id] {
            let item = photo(id) ?? queue.record(source: source, id: id)?.photo ?? PhotoItem(id: id)
            if let decision = session.decisions[id] { history.set(PhotoHistoryStatus(decision), photo: item, source: source) }
            else {
                let baseline = session.historyBaseline?[id]
                // Clearing an inherited pending choice cancels that intention.
                // Restoring it only in history would leave a phantom queue item.
                history.restore(baseline?.status == .keep || baseline?.status == .deleted ? baseline : nil,
                                id: id, source: source)
            }
            queue.apply(session.decisions[id], photo: item, source: source, sessionID: session.id,
                        reason: isOnline ? .marked : .offline)
            if queue.record(source: source, id: id) != nil { previews.append(item) }
        }
        pendingQueue = queue
        for item in previews { cachePreview(item) }
        Task { await cleanPreviewCache() }
    }

    func preview(for photo: PhotoItem, size: CGSize, allowNetwork: Bool) async -> UIImage? {
        guard photoIndex[photo.id] != nil else { return nil }
        let revision = previewEpoch
        let loaded = await library.image(for: photo.id, targetSize: size, allowNetwork: allowNetwork, revision: revision)
        guard !Task.isCancelled, previewEpoch == revision, photoIndex[photo.id] != nil else { return nil }
        if let loaded { return loaded }
        let cached = await previewCache.image(for: photo.id)
        guard !Task.isCancelled, previewEpoch == revision, photoIndex[photo.id] != nil else { return nil }
        return cached
    }

    private func cachePreview(_ photo: PhotoItem) {
        guard source == .system, cacheTasks[photo.id] == nil else { return }
        cacheWaiting[photo.id] = photo
        drainPreviewRequests()
    }

    private func drainPreviewRequests() {
        while cacheTasks.count < 4, let photo = cacheWaiting.values.first {
            cacheWaiting[photo.id] = nil
            startCachePreview(photo)
        }
    }

    private func startCachePreview(_ photo: PhotoItem) {
        cacheTasks[photo.id] = Task { [weak self] in
            guard let self else { return }
            defer { self.cacheTasks[photo.id] = nil; self.drainPreviewRequests() }
            guard self.pendingQueue.record(source: .system, id: photo.id) != nil else { return }
            let image = await self.preview(for: photo, size: CGSize(width: 480, height: 480), allowNetwork: false)
            guard !Task.isCancelled,
                  self.pendingQueue.record(source: .system, id: photo.id) != nil,
                  self.library.canAccess(photo.id) else { return }
            if let image {
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                let ratio = min(1, 480 / max(image.size.width, image.size.height))
                let size = CGSize(width: max(1, image.size.width * ratio), height: max(1, image.size.height * ratio))
                let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
                if let data = thumbnail.jpegData(compressionQuality: 0.72) { await self.previewCache.put(data, id: photo.id) }
                if self.pendingQueue.record(source: .system, id: photo.id) == nil || !self.library.canAccess(photo.id) {
                    await self.previewCache.remove(photo.id)
                }
            } else if let record = self.pendingQueue.record(source: .system, id: photo.id),
                      [.marked, .offline].contains(record.reason) {
                self.pendingQueue.setReason(.needsPreview, source: .system, ids: [photo.id]); self.save()
            }
        }
    }

    private func cleanPreviewCache() async {
        let allowed = library.accessibleIDs(pendingQueue.items(for: .system).map { $0.photo.id })
        await previewCache.retainOnly(allowed)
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
        reconcileAnalysis()
        scheduleAutomaticAnalysis()
        pickAmbientFeaturedPhotoIfNeeded()
        notice = "已保护，可在首页查看"
        Task { await cleanPreviewCache() }
        return true
    }

    @discardableResult func unprotectFromCollection(_ id: String) -> Bool {
        guard allowTaskMutation(), isProtected(id) else { return false }
        let previous = protection
        protection.unprotect(id, source: source)
        guard save() else { protection = previous; return false }
        invalidateAnalysis()
        reconcileAnalysis()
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
        sourceGeneration = UUID()
        refreshGeneration = UUID()
        stopMetadataReading()
        stopPlaceReading()
        loading = false
        hasLoadedSystemLibrary = false
        invalidateAnalysis()
    }
}

/// Background analysis and synchronous user actions save the same file. Each
/// encodes independently; a slower older write cannot replace a newer commit.
struct AppSnapshotWriter: Sendable {
    let url: URL
    private let committedRevision = OSAllocatedUnfairLock(initialState: UInt64(0))

    func write(_ snapshot: AppSnapshot, revision: UInt64) throws {
        let data = try JSONEncoder().encode(snapshot)
        try committedRevision.withLock { committed in
            guard revision > committed else { return }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            committed = revision
        }
    }
}

/// Separate binary-plist writer for rebuildable indexes so analysis checkpoints
/// never contend with or bloat synchronous decision writes.
struct AppIndexSnapshotWriter: Sendable {
    let url: URL
    private let committedRevision = OSAllocatedUnfairLock(initialState: UInt64(0))

    static func sidecarURL(for snapshotURL: URL) -> URL {
        snapshotURL.deletingPathExtension().appendingPathExtension("analysis-index.plist")
    }

    func write(_ snapshot: AppIndexSnapshot, revision: UInt64) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(snapshot)
        try committedRevision.withLock { committed in
            guard revision > committed else { return }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var fileURL = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? fileURL.setResourceValues(values)
            committed = revision
        }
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
