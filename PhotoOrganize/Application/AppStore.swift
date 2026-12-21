import Foundation
import Observation
import Photos
import UIKit

@MainActor @Observable
final class AppStore {
    // MARK: - Catalog and session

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
    @ObservationIgnored var preparedPhotoIndex: [String: PhotoItem]?
    private(set) var photoIndex: [String: PhotoItem] = [:]
    var groups: [PhotoGroup] = [] { didSet { scopeRevision &+= 1; summaryRevision &+= 1; persistence.markIndexDirty() } }
    var session: OrganizeSession? {
        didSet { if session?.id != oldValue?.id { groupLookup = nil } }
    }
    var history = OrganizeHistory() { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    var loading = false

    // MARK: - Analysis

    var analyzing = false
    var analyzedCount = 0
    var unavailableCount = 0
    var hasAnalyzed = false
    var analysisSnapshot: PhotoAnalysisSnapshot? { didSet { persistence.markIndexDirty() } }
    var analysisIsCurrent = false { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    var analysisTotalCount = 0
    var analysisPausedByUser = false
    var automaticAnalysisEnabled = true
    var localOriginals: [String: LocalOriginalRecord] = [:] {
        didSet { originalAvailabilityRevision &+= 1; persistence.markIndexDirty() }
    }
    var analysisNetwork: PhotoAnalysisNetwork = .unknown
    let scanProgress = AnalysisProgress()
    let downloadConsent = AnalysisDownloadConsent()
    var analysisDownloadProgress: Double? { scanProgress.download }
    var analysisLocalCheckCount: Int? { scanProgress.localCheck }
    var analysisUsesLocalCheck: Bool { scanProgress.usesLocalCheck }
    var analysisRestoringCache: Bool { scanProgress.restoring }
    var analysisRestoredCount: Int { scanProgress.restoredCount }
    var analysisPublishedPartial: Bool { scanProgress.publishedPartial }
    var analysisCellularConsentRequired: Bool { downloadConsent.isPrompting }
    var analysisNeedsUpdate: Bool { source == .system && !analysisIsCurrent && (analysisSnapshot != nil || !groups.isEmpty) }

    // MARK: - Filing, review and metadata

    var albumShortcuts = AlbumShortcuts()
    var savedRounds: [SavedRound] = []
    var corrections = SimilarityCorrections() { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }

    @ObservationIgnored var signatureCache = PhotoSignatureCache()
    var message: String?
    var showingSettings = false
    let backdrop: AmbientBackdropStore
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
    var contentIndex = PhotoContentIndex() { didSet { scopeRevision &+= 1; contentRevision &+= 1; persistence.markIndexDirty() } }
    var classifyingContent = false
    var contentProcessedCount = 0
    var contentTotalCount = 0
    var contentPausedByUser = false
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
    // Counts depend on library/filter metadata, not per-photo analysis progress.
    // Only a random round's membership can change with local-original priority.
    var scopeRevision: UInt64 = 0
    private(set) var originalAvailabilityRevision: UInt64 = 0
    // What the derived summaries read (usable groups, monthly progress, content
    // coverage). scopeRevision also moves with every place, camera and content
    // record a background read resolves, none of which those summaries use.
    private(set) var summaryRevision: UInt64 = 0
    private(set) var contentRevision: UInt64 = 0
    var networkAvailable: Bool?
    var simulateOffline = false
    var previewEpoch = UUID()
    var undeletableIDs: Set<String> = []
    enum ReviewResult {
        case deleted(DeletionSummary)
        case message(String)
    }

    var reviewResult: ReviewResult?
    var latestReviewResult: ReviewResult? {
        reviewResult ?? session?.lastDeletionSummary.map(ReviewResult.deleted)
            ?? session?.lastResult.map(ReviewResult.message)
    }
    var isOnline: Bool { source == .demo && simulateOffline ? false : networkAvailable == true }
    private(set) var pendingReviews: [PendingReview] = [] { didSet { scopeRevision &+= 1; summaryRevision &+= 1 } }
    var starting = false
    var hasStarted = false
    var hasLoadedSystemLibrary = false
    @ObservationIgnored var demoOptIn = false

    // MARK: - Dependencies and running work

    @ObservationIgnored let library: any PhotoLibraryAccess
    var media: any PhotoMediaReading { library }
    @ObservationIgnored let vision: VisionSorting
    @ObservationIgnored let previewCoordinator = PendingPreviewCoordinator()
    @ObservationIgnored private var connectivity: ConnectivityMonitor?
    let observesLibraryChanges: Bool
    @ObservationIgnored var libraryObserver: LibraryChangeObserver?
    @ObservationIgnored var promptGate = RecoveryPromptGate()
    @ObservationIgnored let persistence: AppPersistence
    @ObservationIgnored var updatingSourceTagsOnly = false
    @ObservationIgnored var metadataTask: Task<Void, Never>?
    @ObservationIgnored var cameraResults: [(PhotoItem, CameraMetadata)] = []
    @ObservationIgnored let placeResolver: any PhotoPlaceResolving
    @ObservationIgnored var placeTask: Task<Void, Never>?
    @ObservationIgnored var placeGeneration = UUID()
    @ObservationIgnored var metadataGeneration = UUID()
    @ObservationIgnored var applicationInBackground = false
    @ObservationIgnored var performingBackgroundAnalysis = false
    @ObservationIgnored var contentTask: Task<Void, Never>?
    @ObservationIgnored var contentGeneration = UUID()
    @ObservationIgnored var contentWasAutomatic = false
    @ObservationIgnored let contentAnalyzer: any PhotoContentAnalyzing
    @ObservationIgnored var analysisTask: Task<Void, Never>?
    @ObservationIgnored var automaticAnalysisTask: Task<Void, Never>?
    @ObservationIgnored var analysisWasAutomatic = false
    @ObservationIgnored var indexFlushTask: Task<Void, Never>?
    @ObservationIgnored var networkAnalysisRestart: Bool?
    @ObservationIgnored let analyzer: any PhotoAnalyzing
    @ObservationIgnored let automaticAnalysisDelay: Duration
    @ObservationIgnored var sourceGeneration = UUID()
    @ObservationIgnored var refreshGeneration = UUID()
    @ObservationIgnored var analysisGeneration = UUID()

    // MARK: - Derived values and presentation state

    struct HomeMetricsKey: Equatable {
        var summary: UInt64
        var analyzing: Bool
        var publishesPartial: Bool
        var day: Date
    }
    @ObservationIgnored var cachedHomeMetricsKey: HomeMetricsKey?
    @ObservationIgnored var cachedHomeMetrics = HomeMetricsSnapshot()
    var snapshotURL: URL { persistence.snapshotURL }
    var persistenceBlocked: Bool { persistence.isBlocked }
    var libraryDay = Calendar.current.startOfDay(for: Date())
    var energyLimited = !SortingEnergy.permitsAnalysis
    var filing = false
    var lastFiling: AlbumReceipt?
    @ObservationIgnored var albumRefresh: Task<Void, Never>?
    struct CoverageKey: Equatable {
        var summary: UInt64
        var content: UInt64
    }
    @ObservationIgnored var cachedCoverageKey: CoverageKey?
    @ObservationIgnored var cachedCoverage: (recognized: Int, total: Int) = (0, 0)
    var finishedKeeps = [String]()
    // Sessions freeze group membership. Index once and check live protection,
    // deletions and corrections on each lookup without rebuilding the entire set.
    @ObservationIgnored var groupLookup: (sessionID: UUID, count: Int, allowed: Set<String>, offsets: [String: [Int]])?

    // MARK: - Restoration

    init(snapshotURL: URL? = nil, startServices: Bool = true, placeResolver: (any PhotoPlaceResolving)? = nil,
         analyzer: (any PhotoAnalyzing)? = nil, contentAnalyzer: (any PhotoContentAnalyzing)? = nil,
         automaticAnalysisDelay: Duration = .milliseconds(500), preloadedSnapshot: AppSnapshotRead? = nil,
         library: any PhotoLibraryAccess = PhotoLibraryService(), vision: VisionSorting = .shared) {
        self.observesLibraryChanges = startServices
        self.library = library
        self.vision = vision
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

    func allowTaskMutation() -> Bool {
        guard !persistenceBlocked else { message = "保存记录暂时无法读取，修改已暂停，原文件未被覆盖。"; return false }
        guard !deleting else {
            message = "正在等待系统处理结果，请稍后再修改选择、开始新任务或切换照片来源。"
            return false
        }
        return true
    }
}
