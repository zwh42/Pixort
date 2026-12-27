import Foundation

extension AppStore {
    func isDismissed(_ group: PhotoGroup) -> Bool {
        // Value copy: unchanged passes keep the cached hashes without rehashing any member.
        var signatures = signatureCache
        let items = photoIndex
        let hidden = corrections.hides(group, source: source) { id in items[id].map { signatures.signature(for: $0) } }
        signatureCache = signatures
        return hidden
    }

    @discardableResult func correctSimilarity(_ group: PhotoGroup?, restore: Bool) -> Bool {
        guard allowTaskMutation() else { return false }
        let previous = corrections
        if restore {
            corrections.restore(source, group: group)
        } else {
            guard let group, group.kind == .similar,
                  sessionGroups.contains(where: { $0.id == group.id && $0.memberIDs == group.memberIDs }) else { return false }
            corrections.dismiss(group, source: source, items: photoIndex)
        }
        guard save() else { corrections = previous; return false }
        return true
    }

    var usableGroups: [PhotoGroup] {
        guard source == .demo || analysisIsCurrent || (analyzing && analysisPublishedPartial) else { return [] }
        return corrections.isEmpty ? groups : groups.filter { !isDismissed($0) }
    }
    var usableGroupCount: Int { usableGroups.count }
    var hasUsablePartialGroups: Bool { source == .system && !hasAnalyzed && !usableGroups.isEmpty }

    var sessionPhotos: [PhotoItem] {
        guard let session else { return [] }
        let protected = protection.ids(for: source)
        // Resolve only this task, without enriching/copying the entire library.
        // Availability callbacks must not invalidate a scrolling batch grid.
        return session.photoIDs.filter { !session.deletedIDs.contains($0) && !protected.contains($0) }.compactMap(photo)
    }

    var sessionGroups: [PhotoGroup] {
        guard let session else { return [] }
        let allowed = Set(session.photoIDs).subtracting(session.deletedIDs).subtracting(protection.ids(for: source))
        return (session.groupSnapshot ?? groups).compactMap { original in
            guard !isDismissed(original) else { return nil }
            var group = original
            group.memberIDs = group.memberIDs.filter(allowed.contains)
            return group.memberIDs.count >= 2 && !isDismissed(group) ? group : nil
        }
    }

    struct ReviewGroupRevision: Equatable {
        fileprivate let library: UInt64
        fileprivate let sessionID: UUID?
        fileprivate let partial: Bool
    }

    /// Covers the photo index, corrections, protected IDs, pending items, frozen
    /// session and usable groups. Resolving a location must not restart this scan.
    var reviewGroupRevision: ReviewGroupRevision {
        ReviewGroupRevision(library: summaryRevision, sessionID: session?.id, partial: analysisPublishedPartial)
    }

    /// One pass per review revision. No group scans in individual list cells.
    func reviewGroups(for ids: Set<String>) async -> [String: PhotoGroup] {
        guard !ids.isEmpty else { return [:] }
        let frozen = session?.groupSnapshot ?? []
        let current = source == .demo || analysisIsCurrent || analysisPublishedPartial ? groups : []
        let items = photoIndex, src = source, hidden = corrections, protected = protection.ids(for: source)
        let known = signatureCache
        let work = Task.detached(priority: .utility) {
            // The pass owns a copy of the hash cache; the main actor merges what it learned.
            var signatures = known
            var index = [String: PhotoGroup]()
            func isHidden(_ group: PhotoGroup) -> Bool {
                hidden.hides(group, source: src) { id in items[id].map { signatures.signature(for: $0) } }
            }
            for list in [frozen, current] {
                for group in list {
                    if Task.isCancelled {
                        let discarded: [String: PhotoGroup] = [:]
                        return (discarded, signatures)
                    }
                    guard group.memberIDs.contains(where: ids.contains), !isHidden(group) else { continue }
                    var accessible = group
                    accessible.memberIDs = group.memberIDs.filter { items[$0] != nil && !protected.contains($0) }
                    guard accessible.memberIDs.count > 1, !isHidden(accessible) else { continue }
                    for id in accessible.memberIDs where ids.contains(id) && index[id] == nil { index[id] = accessible }
                }
            }
            return (index, signatures)
        }
        let (index, learned) = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        signatureCache.merge(learned)
        return index
    }

    func sessionGroup(containing photoID: String) -> PhotoGroup? {
        guard let session else { return nil }
        let sourceGroups = session.groupSnapshot ?? groups
        guard !sourceGroups.isEmpty else { return nil }
        let offsets: [Int], allowed: Set<String>
        if session.groupSnapshot != nil {
            if groupLookup?.sessionID != session.id || groupLookup?.count != session.photoIDs.count {
                var index = [String: [Int]]()
                for (offset, group) in sourceGroups.enumerated() {
                    for id in group.memberIDs { index[id, default: []].append(offset) }
                }
                groupLookup = (session.id, session.photoIDs.count, Set(session.photoIDs), index)
            }
            guard let lookup = groupLookup, let matches = lookup.offsets[photoID] else { return nil }
            offsets = matches
            allowed = lookup.allowed
        } else {
            offsets = sourceGroups.indices.filter { sourceGroups[$0].memberIDs.contains(photoID) }
            allowed = Set(session.photoIDs)
        }
        let protected = protection.ids(for: source)
        for index in offsets where sourceGroups.indices.contains(index) {
            var group = sourceGroups[index]
            guard !isDismissed(group) else { continue }
            group.memberIDs = group.memberIDs.filter { allowed.contains($0) && !session.deletedIDs.contains($0) && !protected.contains($0) }
            if group.memberIDs.count > 1 && group.memberIDs.contains(photoID) && !isDismissed(group) { return group }
        }
        return nil
    }
}
