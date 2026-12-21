import Foundation

/// The pure part of a library refresh. It is evaluated away from the main actor
/// and installed only if none of its inputs changed while it was computed.
struct LibraryDiff: Sendable {
    var photosByID: [String: PhotoItem]
    var retainedOriginals: [String: LocalOriginalRecord]
    var history: OrganizeHistory
    var origins: PhotoOriginIndex
    var places: PhotoPlaceIndex
    var contentIndex: PhotoContentIndex
    var ids: [String]
    var libraryChanged: Bool
    var changedImages: Bool
    var analysisCurrent: Bool
    let snapshot: PhotoAnalysisSnapshot?

    init(previous: [PhotoItem], current: [PhotoItem], snapshot: PhotoAnalysisSnapshot?, protection: PhotoProtection,
         history: OrganizeHistory, origins: PhotoOriginIndex, places: PhotoPlaceIndex, contentIndex: PhotoContentIndex,
         localOriginals: [String: LocalOriginalRecord]) {
        self.snapshot = snapshot
        // Locals first: a closure may not touch `self` until every property is set.
        let byID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        retainedOriginals = localOriginals.filter { id, record in
            guard let item = byID[id] else { return false }
            return item.modifiedAt == record.modifiedAt
        }
        photosByID = byID
        var refreshed = history
        refreshed.refreshPhotos(current, source: .system)
        self.history = refreshed
        self.origins = origins
        self.origins.retainCameras(for: current, source: .system)
        self.places = places
        self.places.retainOnly(current)
        self.contentIndex = contentIndex
        self.contentIndex.retainOnly(current)
        libraryChanged = current != previous
        changedImages = libraryChanged && !PhotoAnalysisSnapshot.hasSameInputs(previous, current)
        analysisCurrent = snapshot?.matches(protection.excluding(current, source: .system)) == true
        ids = current.map(\.id)
    }
}
