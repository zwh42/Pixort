import Foundation

struct AppSnapshot: Codable, Sendable {
    var source: LibrarySource
    var session: OrganizeSession?
    var removedDemoIDs: Set<String>
    var groups: [PhotoGroup]?
    // Missing only in v1.0 snapshots; an explicitly empty queue stays empty.
    var pendingQueue: PendingReviewQueue?
    // Absent in snapshots before v1.3; protection must survive task replacement.
    var protection: PhotoProtection? = nil
    var origins: PhotoOriginIndex? = nil
    var places: PhotoPlaceIndex? = nil
    // Missing in shipped versions that defaulted to demo without user intent.
    var demoOptIn: Bool? = nil
    // Older versions saved groups without remembering a completed scan with zero matches.
    var analysis: PhotoAnalysisSnapshot? = nil
    // Missing in older snapshots; automatic analysis remains enabled by default.
    var automaticAnalysisEnabled: Bool? = nil
    var history: OrganizeHistory? = nil
    var localOriginals: [String: LocalOriginalRecord]? = nil
    var contentIndex: PhotoContentIndex? = nil
    /// When true, bulky rebuildable indexes live in the sibling binary plist sidecar.
    /// Legacy snapshots omit this flag and store all fields inline.
    var indexInSidecar: Bool? = nil
    var corrections: SimilarityCorrections? = nil
    var albumShortcuts: AlbumShortcuts? = nil
    var savedRounds: [SavedRound]? = nil

    var launchSource: LibrarySource { .system }

    func sourceForLaunch(allowDemoFixtures: Bool) -> LibrarySource {
        allowDemoFixtures && source == .demo && demoOptIn == true ? .demo : .system
    }

    /// Merge rebuildable indexes loaded from the sidecar while keeping core user
    /// state and user-declared source labels authoritative from the main file.
    func merging(index: AppIndexSnapshot) -> AppSnapshot {
        var result = self
        if index.source == source {
            result.groups = index.groups
            result.analysis = index.analysis
        }
        var mergedOrigins = origins ?? PhotoOriginIndex()
        mergedOrigins.cameras = index.cameras
        result.origins = mergedOrigins
        result.places = index.places
        result.localOriginals = index.localOriginals
        result.contentIndex = index.contentIndex
        return result
    }
}

/// Bulky, rebuildable analysis and metadata caches persisted separately from user
/// decisions so each swipe/decision writes only the compact core state file.
struct AppIndexSnapshot: Codable, Sendable {
    var source: LibrarySource
    var groups: [PhotoGroup] = []
    var analysis: PhotoAnalysisSnapshot? = nil
    var cameras: [String: PhotoOriginIndex.CameraRecord] = [:]
    var places: PhotoPlaceIndex = PhotoPlaceIndex()
    var localOriginals: [String: LocalOriginalRecord] = [:]
    var contentIndex: PhotoContentIndex = PhotoContentIndex()
}
