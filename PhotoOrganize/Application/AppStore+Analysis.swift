import Photos
import UIKit

extension AppStore {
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
        downloadConsent.begin(preservingChoice: preservingCellularChoice)
        scanProgress.begin()
        analyzing = true
        analyzedCount = 0
        unavailableCount = 0
        analysisTotalCount = snapshot.count
        let sourceToken = sourceGeneration
        let analysisToken = UUID()
        analysisGeneration = analysisToken
        let retryCloudAssets = analysisNetwork.isOnline
            && (analysisNetwork.downloadsWithoutConsent || (!performingBackgroundAnalysis && downloadConsent.choice != false))
        let updates = PhotoAnalysisUIBuffer { [weak self] update in
            guard let self, self.source == .system,
                  self.sourceGeneration == sourceToken,
                  self.analysisGeneration == analysisToken, self.analyzing else { return }
            self.scanProgress.receive(update)
            if let count = update.processed { self.analyzedCount = max(self.analyzedCount, count) }
            if let partial = update.partialGroups, self.groups != partial {
                self.groups = partial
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
                    self.downloadConsent.cancel()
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
                completed: !Task.isCancelled, networkDownloadsAllowed: self.downloadConsent.usedNetwork)
            self.analysisIsCurrent = true
            self.analyzedCount = result.analyzedCount
            self.unavailableCount = result.unavailableCount
            self.hasAnalyzed = self.analysisSnapshot?.isComplete == true
            await self.saveAnalysisState()
            guard self.analysisGeneration == analysisToken else { return }
            self.analyzing = false
            self.scanProgress.finish()
            self.analysisTask = nil
            self.analysisWasAutomatic = false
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
            downloadConsent.cancel()
            analysisTask?.cancel()
            contentTask?.cancel()
        }
        save()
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
        downloadConsent.cancel()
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

    func energyDidChange(limited: Bool = !SortingEnergy.permitsAnalysis) {
        energyLimited = limited
        if energyLimited {
            automaticAnalysisTask?.cancel()
            automaticAnalysisTask = nil
            if analysisWasAutomatic {
                networkAnalysisRestart = nil
                downloadConsent.cancel()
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
        return analysisNetwork.downloadsWithoutConsent || downloadConsent.choice != false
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
            downloadConsent.cancel()
            analysisTask?.cancel()
        } else {
            scheduleAutomaticAnalysis()
        }
    }

    func restartAnalysisAfterNetworkChangeIfNeeded() {
        guard let automatically = networkAnalysisRestart, !analyzing, !loading, !deleting else { return }
        networkAnalysisRestart = nil
        guard !analysisPausedByUser, !automatically || automaticAnalysisEnabled else { return }
        startAnalysis(automatically: automatically, preservingCellularChoice: true)
    }

    private func requestAnalysisDownload(for token: UUID) async -> Bool {
        guard analysisGeneration == token, analyzing, !Task.isCancelled, !analysisPausedByUser else { return false }
        return await downloadConsent.request(on: analysisNetwork,
                                             inBackground: applicationInBackground || performingBackgroundAnalysis)
    }

    func respondToAnalysisCellularConsent(allow: Bool) {
        downloadConsent.respond(allow: allow, on: analysisNetwork)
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

    func reconcileAnalysis(current: Bool) {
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
    func reconcileAnalysisAfterProtectionChange(_ id: String) {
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

    func invalidateAnalysis() {
        scanProgress.reset()
        networkAnalysisRestart = nil
        downloadConsent.cancel()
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
}
