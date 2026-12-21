import Foundation

extension AppStore {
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

    func scheduleContentAnalysis(retryUnavailable: Bool = false) {
        guard !energyLimited, automaticAnalysisEnabled, !contentPausedByUser, !applicationInBackground,
              SortingEnergy.permitsAnalysis else { return }
        startContentAnalysis(automatically: true, retryUnavailable: retryUnavailable)
    }

    func startContentAnalysis(automatically: Bool, retryUnavailable: Bool, allowBackground: Bool = false) {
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
}
