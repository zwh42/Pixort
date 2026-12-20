import Foundation

/// A comparison as the user saw it. A plan fixes the exact outcome shown on the
/// save button, including photos that could not be inspected in this preview epoch.
struct SimilarGroupSelection {
    enum Action: Equatable { case saveChoices, keepAll }
    struct Plan: Equatable {
        let sessionID: UUID
        let groupID: String
        let previewEpoch: UUID
        let action: Action
        let readable: Set<String>
        let unavailable: Set<String>
        let decisions: [String: PhotoDecision]

        var keepCount: Int { decisions.values.filter { $0 == .keep }.count }
        var pendingCount: Int { decisions.values.filter { $0 == .delete }.count }
        var deferredCount: Int { decisions.count - keepCount - pendingCount }

        fileprivate init(sessionID: UUID, groupID: String, previewEpoch: UUID, action: Action,
                         readable: Set<String>, unavailable: Set<String>, decisions: [String: PhotoDecision]) {
            self.sessionID = sessionID
            self.groupID = groupID
            self.previewEpoch = previewEpoch
            self.action = action
            self.readable = readable
            self.unavailable = unavailable
            self.decisions = decisions
        }
    }

    let members: [PhotoItem]
    private let groupID: String
    private let sessionID: UUID
    private let epoch: UUID
    private let readable: Set<String>
    private let unavailable: Set<String>
    private let locked: Set<String>
    private let draft: SimilarGroupDraft?
    private let saved: [String: PhotoDecision]
    private let inheritedPendingIDs: Set<String>
    private let eligible: Set<String>

    init(group: PhotoGroup, members: [PhotoItem], session: OrganizeSession, readable: Set<String>,
         unavailable: Set<String>, undeletable: Set<String>, previewEpoch: UUID) {
        self.members = members
        self.groupID = group.id
        self.sessionID = session.id
        self.epoch = previewEpoch
        let ids = Set(members.map(\.id))
        self.readable = readable.intersection(ids)
        self.unavailable = unavailable.union(members.filter(\.isCloudPlaceholder).map(\.id))
            .intersection(ids).subtracting(self.readable)
        draft = session.similarDrafts?[group.id]
        saved = session.decisions
        inheritedPendingIDs = session.inheritedPendingIDs ?? []
        locked = ids.filter { session.historyBaseline?[$0]?.status == .keep }
        eligible = self.readable.subtracting(undeletable).subtracting(locked)
    }

    func isLocked(_ id: String) -> Bool { locked.contains(id) }
    func canMarkForDeletion(_ id: String) -> Bool { eligible.contains(id) }

    func decision(for id: String) -> PhotoDecision? {
        if isLocked(id) { return .keep }
        if let choice = draft?.decision(for: id) {
            return choice == .delete && !canMarkForDeletion(id) ? .later : choice
        }
        // Leave an earlier round's queue entry alone until the user makes a new choice.
        if inheritedPendingIDs.contains(id) { return nil }
        return saved[id] ?? (unavailable.contains(id) ? .later : .keep)
    }

    func plan(_ action: Action) -> Plan {
        var decisions: [String: PhotoDecision] = [:]
        for photo in members {
            decisions[photo.id] = action == .keepAll ? .keep : decision(for: photo.id)
        }
        return Plan(sessionID: sessionID, groupID: groupID, previewEpoch: epoch, action: action,
                    readable: readable, unavailable: unavailable, decisions: decisions)
    }
}
