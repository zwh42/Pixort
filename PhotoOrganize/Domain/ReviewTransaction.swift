import Foundation

/// A proposed edit to the three records that must be persisted together.
/// Preview work starts only after the caller has committed the edit.
struct ReviewTransaction {
    let source: LibrarySource
    var session: OrganizeSession?
    var queue: PendingReviewQueue
    var history: OrganizeHistory
    private(set) var previews: [PhotoItem] = []
    private(set) var removedPreview = false

    private(set) var queueChanged = false

    mutating func edit(changedID: String?, protection: PhotoProtection, isOnline: Bool,
                       photo: (String) -> PhotoItem?, _ change: (inout OrganizeSession) -> Void) {
        guard var session, session.source == source else { return }
        let previous = session.decisions
        change(&session)
        self.session = session
        // Protection is enforced when protecting/restoring. A single swipe or
        // undo must not walk the full task, re-sort the queue or prune every
        // cached preview just to keep a previously undecided photo.
        let candidates = changedID.map { [$0] } ?? session.photoIDs
        for id in candidates where previous[id] != session.decisions[id] && !protection.contains(id, source: source) {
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
                queueChanged = true
                previews.append(item)
            } else if queue.record(source: source, id: id) != nil {
                queue.remove(source: source, ids: [id])
                queueChanged = true
                removedPreview = true
            }
        }
    }

    mutating func resolve(_ ids: Set<String>, decision: PhotoDecision, protection: PhotoProtection,
                          isOnline: Bool, photo: (String) -> PhotoItem?) -> Bool {
        let allowed = ids.filter { !protection.contains($0, source: source) && queue.record(source: source, id: $0) != nil }
        guard !allowed.isEmpty else { return false }
        for id in allowed {
            if let item = photo(id) ?? queue.record(source: source, id: id)?.photo {
                history.set(PhotoHistoryStatus(decision), photo: item, source: source)
            }
        }
        queue.resolve(allowed, source: source, decision: decision, reason: isOnline ? .marked : .offline)
        if var current = session, current.source == source {
            // Reconsidering a deferred photo in the global list must not
            // silently transfer a prior pool's deletion into this round.
            let inherited = current.inheritedPendingIDs
            current.setDecision(decision, for: Array(allowed))
            if decision == .delete { current.inheritedPendingIDs = inherited }
            session = current
        }
        queueChanged = true
        removedPreview = decision == .keep
        return true
    }

    mutating func deferPhoto(_ photo: PhotoItem, reason: PendingReason) {
        history.set(.later, photo: photo, source: source)
        queue.apply(.later, photo: photo, source: source, sessionID: session?.id)
        queue.setReason(reason, source: source, ids: [photo.id])
        if session?.source == source, session?.photoIDs.contains(photo.id) == true { session?.setDecision(.later, for: [photo.id]) }
        queueChanged = true
        previews.append(photo)
    }

    mutating func returnToUnreviewed(_ id: String) {
        queueChanged = queue.record(source: source, id: id) != nil
        queue.remove(source: source, ids: [id])
        history.remove([id], source: source)
        if var current = session, current.source == source {
            if current.wasPrefilled(id), current.decisions[id] != nil {
                current.initialSwipeCount? += 1
            }
            current.setDecision(nil, for: [id])
            current.undoHistory = current.undoHistory.compactMap { changes in
                let remaining = changes.filter { $0.photoID != id }
                return remaining.isEmpty ? nil : remaining
            }
            current.historyBaseline?[id] = nil
            session = current
        }
        removedPreview = queueChanged
    }
}
