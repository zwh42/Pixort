import Photos
import UIKit

extension AppStore {
    var hasLimitedPhotoAccess: Bool { source == .system && permission == .limited }

    func editPhotoAccess(from controller: UIViewController) {
        guard hasLimitedPhotoAccess, !deleting, !filing else { return }
        library.presentLimitedPicker(from: controller)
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

    /// Do not request library access until the user chooses to open Photos.
    /// Returning users can go straight to their last card.
    func start(requestingAccess: Bool = false) async {
        guard !hasStarted, UIApplication.shared.applicationState != .background else { return }
        if source == .system {
            permission = library.authorization
            guard requestingAccess || permission != .notDetermined else { return }
        }
        hasStarted = true
        starting = true
        defer { starting = false }
        if source == .system, permission == .notDetermined { permission = await library.requestAccess() }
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
        if observesLibraryChanges, libraryObserver == nil, permission == .authorized || permission == .limited {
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
        let (diff, undeletable) = await Task.detached(priority: .userInitiated) {
            [library, photos, analysisSnapshot, protection, history, origins, places, contentIndex, localOriginals] in
            let diff = LibraryDiff(previous: photos, current: currentPhotos, snapshot: analysisSnapshot,
                                   protection: protection, history: history, origins: origins, places: places,
                                   contentIndex: contentIndex, localOriginals: localOriginals)
            return (diff, library.undeletableIDs(diff.ids))
        }.value
        guard source == .system, sourceGeneration == sourceToken,
              refreshGeneration == refreshToken, !Task.isCancelled else { return }
        let inputsUnchanged = scopeRevision == revision && originalAvailabilityRevision == originalsRevision
            && analysisSnapshot == diff.snapshot
        if inputsUnchanged {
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
        if inputsUnchanged { reconcileAnalysis(current: diff.analysisCurrent) }
        else { reconcileAnalysis() }
        undeletableIDs = undeletable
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

    func scheduleLibraryRefresh() {
        guard source == .system else { return }
        albumRefresh?.cancel()
        // The picker can revoke a photo that is still on screen. Reconcile
        // promptly, retaining the longer debounce during ongoing library work.
        let delay: Duration = hasLimitedPhotoAccess && !filing && !loading && !deleting
            ? .milliseconds(120) : .milliseconds(1200)
        albumRefresh = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, source == .system else { return }
            if filing || loading || deleting { scheduleLibraryRefresh(); return }
            albumRefresh = nil
            await refresh()
        }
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
