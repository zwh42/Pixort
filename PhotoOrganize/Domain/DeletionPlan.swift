import Foundation

/// Freeze the exact selection and its summary before the system confirmation.
/// Accessible photos alone are insufficient: a pending delete intent is required.
struct DeletionPlan: Sendable {
    let source: LibrarySource
    let ids: [String]
    let photos: [PhotoItem]
    let summary: DeletionSummary

    init?(source: LibrarySource, selected: Set<String>, queue: PendingReviewQueue,
          protection: PhotoProtection, undeletable: Set<String>, libraryCount: Int,
          photo: (String) -> PhotoItem?) {
        let candidates = protection.allowingDeletion(selected, source: source)
        let available = Dictionary(uniqueKeysWithValues: candidates.compactMap { id in
            photo(id).map { (id, $0) }
        })
        let ids = queue.allowedDeletionIDs(source: source, selected: candidates,
                                           accessible: Set(available.keys), undeletable: undeletable)
        guard !ids.isEmpty else { return nil }
        self.source = source
        self.ids = ids
        photos = ids.compactMap { available[$0] }
        let videos = photos.lazy.filter(\.isVideo).count
        summary = DeletionSummary(photoCount: ids.count - videos, videoCount: videos,
                                  estimatedBytes: PhotoStorageEstimator.estimatedBytes(for: photos),
                                  libraryCountBeforeDeletion: libraryCount)
    }

    func applyConfirmed(to session: inout OrganizeSession?, queue: inout PendingReviewQueue,
                        history: inout OrganizeHistory) {
        for photo in photos { history.set(.deleted, photo: photo, source: source) }
        queue.remove(source: source, ids: ids)
        guard session?.source == source else { return }
        session?.recordDeleted(ids)
        session?.excludeDeletedFromOtherTasks(Set(ids))
        session?.lastDeletionSummary = summary
    }
}
