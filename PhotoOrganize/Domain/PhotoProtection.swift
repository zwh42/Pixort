import Foundation

struct ProtectedPhoto: Identifiable, Codable, Equatable, Sendable {
    var source: LibrarySource
    var photo: PhotoItem
    var protectedAt = Date()
    var id: String { "\(source.rawValue):\(photo.id)" }
}

/// Protection is independent from per-session keep/delete decisions and their undo stack.
struct PhotoProtection: Codable, Equatable, Sendable {
    private(set) var records: [ProtectedPhoto] = []

    func items(for source: LibrarySource) -> [ProtectedPhoto] {
        records.filter { $0.source == source }.sorted { $0.protectedAt > $1.protectedAt }
    }
    func ids(for source: LibrarySource) -> Set<String> {
        Set(records.filter { $0.source == source }.map { $0.photo.id })
    }
    func contains(_ id: String, source: LibrarySource) -> Bool { ids(for: source).contains(id) }
    func excluding(_ photos: [PhotoItem], source: LibrarySource) -> [PhotoItem] {
        let excluded = ids(for: source)
        return photos.filter { !excluded.contains($0.id) }
    }
    func allowingDeletion(_ selected: Set<String>, source: LibrarySource) -> Set<String> {
        selected.subtracting(ids(for: source))
    }
    mutating func protect(_ photo: PhotoItem, source: LibrarySource,
                          session: inout OrganizeSession?, queue: inout PendingReviewQueue) {
        if !contains(photo.id, source: source) { records.append(ProtectedPhoto(source: source, photo: photo)) }
        enforce(session: &session, queue: &queue)
    }
    func enforce(session: inout OrganizeSession?, queue: inout PendingReviewQueue) {
        for source in [LibrarySource.demo, .system] {
            let excluded = ids(for: source)
            queue.remove(source: source, ids: Array(excluded))
            if session?.source == source { session?.excludeFromCleaning(excluded) }
        }
    }
    /// Only the protected collection UI invokes this; it never restores old decisions.
    mutating func unprotect(_ id: String, source: LibrarySource) {
        records.removeAll { $0.source == source && $0.photo.id == id }
    }
    mutating func resetDemoForTesting() { records.removeAll { $0.source == .demo } }
}

extension OrganizeSession {
    mutating func excludeFromCleaning(_ ids: Set<String>) {
        photoIDs.removeAll { ids.contains($0) }
        for id in ids { decisions[id] = nil }
        undoHistory = undoHistory.compactMap { changes in
            let remaining = changes.filter { !ids.contains($0.photoID) }
            return remaining.isEmpty ? nil : remaining
        }
    }
}
