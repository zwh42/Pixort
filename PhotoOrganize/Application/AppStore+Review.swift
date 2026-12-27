import Foundation

extension AppStore {
    var reviewTransaction: ReviewTransaction {
        ReviewTransaction(source: source, session: session, queue: pendingQueue, history: history)
    }

    /// Publish a single edit synchronously on the main actor. A failed write
    /// restores the previous values before any preview requests can start.
    @discardableResult func commitReview(_ edit: ReviewTransaction) -> Bool {
        guard edit.source == source else { return false }
        let previous = reviewTransaction
        session = edit.session
        history = edit.history
        if edit.queueChanged { pendingQueue = edit.queue }
        guard save(deferringIndex: true) else {
            session = previous.session
            history = previous.history
            if edit.queueChanged { pendingQueue = previous.queue }
            return false
        }
        for item in edit.previews { cachePreview(item) }
        if edit.removedPreview && source == .system { Task { await cleanPreviewCache() } }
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
        var edit = reviewTransaction
        edit.returnToUnreviewed(id)
        guard commitReview(edit) else { return false }
        notice = "已放回未整理照片"
        return true
    }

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
        guard allowTaskMutation(), session?.source == source else { return false }
        var transaction = reviewTransaction
        transaction.edit(changedID: changedID, protection: protection, isOnline: isOnline, photo: photo, edit)
        return commitReview(transaction)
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
        var edit = reviewTransaction
        guard edit.resolve(ids, decision: decision, protection: protection, isOnline: isOnline, photo: photo) else { return false }
        return commitReview(edit)
    }

    @discardableResult func deferPhoto(_ photo: PhotoItem, reason: PendingReason) -> Bool {
        guard allowTaskMutation(), hasPhoto(photo.id), !isProtected(photo.id) else { return false }
        var edit = reviewTransaction
        edit.deferPhoto(photo, reason: reason)
        return commitReview(edit)
    }
}
