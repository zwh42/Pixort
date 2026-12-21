import Foundation

extension AppStore {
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

    @discardableResult func saveAnalysisState() async -> Bool {
        let ok = await persistence.saveIndexAsync(currentIndexSnapshot, coreIfNeeded: { currentCoreSnapshot })
        if !ok && !persistence.isBlocked { message = AppPersistence.saveFailureMessage }
        return ok
    }

    /// One delayed, off-main write per burst of index changes. It stops on failure:
    /// the next explicit save, or backgrounding, retries with a full synchronous write.
    func scheduleIndexFlush() {
        guard persistence.indexDirty, indexFlushTask == nil else { return }
        indexFlushTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(750)) } catch {}
            guard let self else { return }
            self.indexFlushTask = nil
            guard self.persistence.indexDirty else { return }
            if await self.saveAnalysisState() { self.scheduleIndexFlush() }
        }
    }
}
