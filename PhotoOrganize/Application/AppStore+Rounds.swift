import Photos

extension AppStore {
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
        // A pin can outlive the permission under which it was saved.
        if hasLimitedPhotoAccess && task.scope.unfiledOnly == true {
            notice = "仅能访问部分照片，无法确定哪些照片未归入相册。"
            return false
        }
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

    func favoriteIDs(in ids: some Sequence<String>) -> Set<String> {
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
        guard let current = session else { finishedKeeps = []; return true }
        finishedKeeps = keptIDs(current).filter { hasPhoto($0) && !isProtected($0) }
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
        let previousResult = reviewResult
        reviewResult = nil
        var edit = reviewTransaction
        var baseline: [String: PhotoHistoryRecord] = [:]
        for id in plan.photoIDs { baseline[id] = history.record(id, source: source) }
        edit.session = OrganizeSession(source: source, mode: .swipe, scope: plan.scope, photoIDs: plan.photoIDs,
                                  decisions: prefilled, roundPreset: preset, roundSize: preset == .randomTwenty ? roundSize : nil,
                                  anniversaryDate: anniversaryDate, startedFromSwipeHome: firstDecision == nil ? nil : true,
                                  isFeatured: isFeatured ? true : nil, initialSwipeCount: swipeCount,
                                  groupSnapshot: plan.groups, historyBaseline: baseline,
                                  inheritedPendingIDs: Set(prefilled.keys.filter { prefilled[$0] != .keep }))
        if firstDecision != nil, let previousSession = session, previousSession.startedFromSwipeHome == true,
           previousSession.source == source {
            edit.session?.swipeRunID = previousSession.swipeRunID ?? previousSession.id
            edit.session?.recentKeptIDs = Array(keptIDs(previousSession).suffix(100))
        }
        if let firstDecision, let id = plan.photoIDs.first {
            edit.edit(changedID: id, protection: protection, isOnline: isOnline, photo: photo) {
                $0.setDecision(firstDecision, for: [id])
            }
        }
        guard commitReview(edit) else { reviewResult = previousResult; return false }
        return true
    }
}
