import Foundation

enum PhotoDecision: String, Codable, Sendable { case keep, delete, later }

struct DecisionChange: Codable, Sendable {
    var wasInheritedPending: Bool? = nil
    var photoID: String
    var previous: PhotoDecision?
}

struct DeletionSummary: Codable, Equatable, Sendable {
    let photoCount: Int
    let videoCount: Int
    let estimatedBytes: Int64
    let libraryCountBeforeDeletion: Int

    var libraryFraction: Double {
        guard libraryCountBeforeDeletion > 0 else { return 0 }
        return Double(photoCount + videoCount) / Double(libraryCountBeforeDeletion)
    }
}

struct SimilarGroupDraft: Codable, Equatable, Sendable {
    // Older drafts recorded only keep toggles. A false toggle was not an explicit removal.
    var choices: [String: Bool] = [:]
    var decisions: [String: PhotoDecision]? = nil
    var skipped = false

    var hasChoices: Bool { !choices.isEmpty || decisions?.isEmpty == false }

    func decision(for id: String) -> PhotoDecision? {
        decisions?[id] ?? (choices[id] == true ? .keep : nil)
    }

    mutating func setDecision(_ decision: PhotoDecision, for id: String) {
        if decisions == nil { decisions = [:] }
        decisions?[id] = decision
        choices[id] = nil
        skipped = false
    }
}

struct OrganizeSession: Identifiable, Codable, Sendable {
    var id = UUID()
    var source: LibrarySource
    var mode: OrganizeMode
    var scope: PhotoScope
    var photoIDs: [String]
    var decisions: [String: PhotoDecision] = [:]
    var undoHistory: [[DecisionChange]] = []
    var createdAt = Date()
    var deletedIDs: Set<String> = []
    var lastResult: String?
    var lastDeletionSummary: DeletionSummary? = nil
    var roundPreset: RoundPreset? = nil
    var roundSize: Int? = nil
    var anniversaryDate: Date? = nil
    var startedFromSwipeHome: Bool? = nil
    var isFeatured: Bool? = nil
    /// Fixed when a pool starts. Earlier decisions that are retained for
    /// group context must never look like cards swiped during this round.
    var initialSwipeCount: Int? = nil
    /// Automatic 20-photo pages share one review until the user taps Done.
    var swipeRunID: UUID? = nil
    var recentKeptIDs: [String]? = nil
    var groupSnapshot: [PhotoGroup]? = nil
    var historyBaseline: [String: PhotoHistoryRecord]? = nil
    var similarDrafts: [String: SimilarGroupDraft]? = nil
    // An earlier round's queue entry is only submitted here after an explicit choice.
    var inheritedPendingIDs: Set<String>? = nil
    var similarReviewIDs: Set<String> { Set(pendingIDs).subtracting(inheritedPendingIDs ?? []) }

    var pendingIDs: [String] { photoIDs.filter { decisions[$0] == .delete && !deletedIDs.contains($0) } }
    var decidedCount: Int {
        var count = 0
        for id in photoIDs {
            if deletedIDs.contains(id) { count += 1; continue }
            let d = decisions[id]
            if d == .keep || d == .delete { count += 1 }
        }
        return count
    }
    var remainingIDs: [String] { photoIDs.filter { decisions[$0] == nil && !deletedIDs.contains($0) } }
    var firstUndecidedID: String? {
        photoIDs.first { decisions[$0] == nil && !deletedIDs.contains($0) }
    }
    var laterIDs: [String] { photoIDs.filter { decisions[$0] == .later && !deletedIDs.contains($0) } }
    var isComplete: Bool { !photoIDs.isEmpty && decidedCount == photoIDs.count }

    var swipeProgress: (seen: Int, total: Int) {
        // Decisions and confirmed deletions are disjoint subsets of photoIDs.
        // Protecting a card removes it from photoIDs, so it also counts as seen.
        let remaining = max(0, photoIDs.count - decisions.count - deletedIDs.count)
        let total = max(remaining, initialSwipeCount ?? photoIDs.count)
        return (total - remaining, total)
    }

    var swipeKeepCount: Int {
        decisions.count { id, decision in decision == .keep && !wasPrefilled(id) }
    }

    func wasPrefilled(_ id: String) -> Bool {
        if inheritedPendingIDs?.contains(id) == true { return true }
        switch historyBaseline?[id]?.status {
        case .later, .pendingDeletion: return true
        case .keep: return (roundPreset ?? .custom) != .custom || scope.category == .similar
        default: return false
        }
    }

    /// Existing batch snapshots still decode. Only saved decisions advance
    /// the swipe queue, never tentative marks in an old comparison draft.
    mutating func resumeSwiping() {
        mode = .swipe
        guard initialSwipeCount == nil else { return }
        var inherited = inheritedPendingIDs ?? []
        var count = 0
        for id in photoIDs {
            let prior = historyBaseline?[id]?.status
            if prior == .later || (inheritedPendingIDs == nil && prior == .pendingDeletion) {
                inherited.insert(id)
            }
            if !wasPrefilled(id) { count += 1 }
        }
        initialSwipeCount = count
        inheritedPendingIDs = inherited
    }

    /// Single-pass snapshot of session progress so hot SwiftUI views never rescan
    /// large `photoIDs` arrays repeatedly within a single body evaluation.
    struct ProgressSnapshot: Equatable, Sendable {
        var totalCount = 0
        var decidedCount = 0
        var keepCount = 0
        var pendingCount = 0
        var laterCount = 0
        var remainingCount = 0
        var firstRemainingID: String?
        // Collect the next three IDs during the existing progress traversal.
        var upcomingIDs: [String] = []
        var secondRemainingID: String? { upcomingIDs.first }
        var hasThirdRemaining: Bool { upcomingIDs.count >= 2 }
        var pendingIDs: [String] = []
        var isComplete: Bool { totalCount > 0 && decidedCount == totalCount }
    }

    func progressSnapshot() -> ProgressSnapshot {
        var snap = ProgressSnapshot(totalCount: photoIDs.count)
        for id in photoIDs {
            if deletedIDs.contains(id) {
                snap.decidedCount += 1
                continue
            }
            switch decisions[id] {
            case .keep:
                snap.decidedCount += 1
                snap.keepCount += 1
            case .delete:
                snap.decidedCount += 1
                snap.pendingCount += 1
                snap.pendingIDs.append(id)
            case .later:
                snap.laterCount += 1
            case nil:
                snap.remainingCount += 1
                if snap.firstRemainingID == nil { snap.firstRemainingID = id }
                else if snap.upcomingIDs.count < 3 { snap.upcomingIDs.append(id) }
            }
        }
        return snap
    }

    /// Semantic next step for the Home screen so finished rounds do not nag the user to resume.
    enum HomeDisposition: Equatable, Sendable {
        case hidden
        case resumeWorkspace(decided: Int, total: Int, remaining: Int)
        case reviewPending(count: Int, decided: Int, total: Int, groupsSimilar: Bool)
    }

    var homeDisposition: HomeDisposition {
        let snap = progressSnapshot()
        if snap.remainingCount > 0 {
            return .resumeWorkspace(decided: snap.decidedCount, total: snap.totalCount, remaining: snap.remainingCount)
        }
        let currentPending = snap.pendingIDs.filter { inheritedPendingIDs?.contains($0) != true }.count
        if currentPending > 0 {
            return .reviewPending(count: currentPending, decided: snap.decidedCount, total: snap.totalCount, groupsSimilar: false)
        }
        return .hidden
    }

    mutating func setDecision(_ decision: PhotoDecision?, for ids: [String]) {
        setDecisions(Dictionary(uniqueKeysWithValues: Set(ids).map { ($0, decision) }))
    }

    /// One user operation creates one undo step, including adoption of an old pending item.
    mutating func setDecisions(_ updates: [String: PhotoDecision?], adoptingInherited: Bool = false) {
        // A single swipe needs only a membership check, not a copy of the whole album.
        let allowed = updates.count > 1 ? Set(photoIDs) : nil
        var changes: [DecisionChange] = []
        for (id, decision) in updates where !deletedIDs.contains(id) && (allowed?.contains(id) ?? photoIDs.contains(id)) {
            let inherited = inheritedPendingIDs?.contains(id) == true
            guard decisions[id] != decision || (adoptingInherited && inherited) else { continue }
            changes.append(DecisionChange(wasInheritedPending: inherited ? true : nil, photoID: id, previous: decisions[id]))
            inheritedPendingIDs?.remove(id)
            decisions[id] = decision
        }
        guard !changes.isEmpty else { return }
        undoHistory.append(changes)
        if undoHistory.count > 100 { undoHistory.removeFirst() }
    }

    mutating func undo() {
        guard let changes = undoHistory.popLast() else { return }
        for change in changes where !deletedIDs.contains(change.photoID) {
            decisions[change.photoID] = change.previous
            if change.wasInheritedPending == true { inheritedPendingIDs?.insert(change.photoID) }
        }
    }

    mutating func recordDeleted(_ ids: [String]) {
        let valid = Set(ids).intersection(pendingIDs)
        deletedIDs.formUnion(valid)
        for id in valid { decisions[id] = nil }
        undoHistory.removeAll()
    }

    /// Removes assets confirmed deleted via global review even if they weren't marked
    /// pending inside the active session (prevents ghost "inaccessible" cards in swipe/batch).
    mutating func excludeDeletedFromOtherTasks(_ ids: Set<String>) {
        let overlap = ids.intersection(photoIDs).subtracting(deletedIDs)
        guard !overlap.isEmpty else { return }
        deletedIDs.formUnion(overlap)
        for id in overlap { decisions[id] = nil }
        undoHistory = undoHistory.compactMap { changes in
            let remaining = changes.filter { !overlap.contains($0.photoID) }
            return remaining.isEmpty ? nil : remaining
        }
    }
}
