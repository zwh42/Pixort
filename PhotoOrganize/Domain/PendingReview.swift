import Foundation

enum PendingReason: String, Codable, Sendable {
    case marked, offline, needsPreview, needsMedia, cancelled, failed
    case inaccessible, notDeletable, submitting, outcomeUnknown

    var title: String {
        switch self {
        case .marked: L("等待你确认")
        case .offline: L("离线时保存的选择")
        case .needsPreview: L("看清照片后再决定")
        case .needsMedia: L("动态内容尚未查看")
        case .cancelled: L("上次取消了系统删除")
        case .failed: L("上次处理未完成")
        case .inaccessible: L("当前无法访问，未认定已删除")
        case .notDeletable: L("系统暂不允许删除")
        case .submitting: L("等待系统处理结果")
        case .outcomeUnknown: L("上次结果待核实，请重新复核")
        }
    }
}

struct PendingReview: Identifiable, Codable, Equatable, Sendable {
    var source: LibrarySource
    var photo: PhotoItem
    var intent: PhotoDecision
    var reason: PendingReason
    var originalSessionID: UUID?
    var createdAt = Date()
    var updatedAt = Date()
    var lastAttempt: Date?
    var id: String { "\(source.rawValue):\(photo.id)" }
}

/// Independent of the active session. Reading, connectivity changes and
/// reconciliation can never turn a review-later intention into a deletion.
struct PendingReviewQueue: Codable, Equatable, Sendable {
    private(set) var records: [PendingReview] = [] {
        didSet { rebuildIndex() }
    }
    private var indexByID: [String: Int] = [:]

    private enum CodingKeys: String, CodingKey { case records }

    init(records: [PendingReview] = []) {
        self.records = records
        rebuildIndex()
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        records = try container.decodeIfPresent([PendingReview].self, forKey: .records) ?? []
        rebuildIndex()
    }

    static func == (lhs: PendingReviewQueue, rhs: PendingReviewQueue) -> Bool {
        lhs.records == rhs.records
    }

    private mutating func rebuildIndex() {
        var map: [String: Int] = [:]
        map.reserveCapacity(records.count)
        for (i, record) in records.enumerated() where map[record.id] == nil {
            map[record.id] = i
        }
        indexByID = map
    }

    func items(for source: LibrarySource) -> [PendingReview] {
        records.filter { $0.source == source }.sorted { $0.createdAt < $1.createdAt }
    }

    func record(source: LibrarySource, id: String) -> PendingReview? {
        guard let i = indexByID["\(source.rawValue):\(id)"] else { return nil }
        return records[i]
    }

    mutating func apply(_ decision: PhotoDecision?, photo: PhotoItem, source: LibrarySource,
                        sessionID: UUID?, reason: PendingReason = .marked) {
        guard decision == .delete || decision == .later else {
            remove(source: source, ids: [photo.id]); return
        }
        if let i = indexByID["\(source.rawValue):\(photo.id)"] {
            records[i].photo = photo
            if records[i].intent != decision {
                records[i].intent = decision!
                records[i].reason = decision == .later ? .needsPreview : reason
                records[i].updatedAt = Date()
            }
        } else {
            records.append(PendingReview(source: source, photo: photo, intent: decision!,
                reason: decision == .later ? .needsPreview : reason, originalSessionID: sessionID))
        }
    }

    mutating func resolve(_ ids: Set<String>, source: LibrarySource, decision: PhotoDecision,
                          reason: PendingReason = .marked) {
        if decision == .keep {
            records.removeAll { $0.source == source && ids.contains($0.photo.id) }
        } else {
            let now = Date()
            for i in records.indices where records[i].source == source && ids.contains(records[i].photo.id) {
                guard records[i].intent != decision else { continue }
                records[i].intent = decision
                records[i].reason = decision == .later ? .needsPreview : reason
                records[i].updatedAt = now
            }
        }
    }

    mutating func remove(source: LibrarySource, ids: [String]) {
        let set = Set(ids)
        records.removeAll { $0.source == source && set.contains($0.photo.id) }
    }

    mutating func setReason(_ reason: PendingReason, source: LibrarySource, ids: [String], attempt: Bool = false) {
        let set = Set(ids)
        for i in records.indices where records[i].source == source && set.contains(records[i].photo.id) {
            records[i].reason = reason
            records[i].updatedAt = Date()
            if attempt { records[i].lastAttempt = Date() }
        }
    }

    mutating func migrate(_ session: OrganizeSession?, photos: [PhotoItem] = []) {
        guard let session else { return }
        let lookup = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })
        for id in session.pendingIDs + session.laterIDs where record(source: session.source, id: id) == nil {
            apply(session.decisions[id], photo: lookup[id] ?? PhotoItem(id: id),
                  source: session.source, sessionID: session.id)
        }
    }

    mutating func recoverInterruptedTransactions() {
        for i in records.indices where records[i].reason == .submitting {
            records[i].reason = .outcomeUnknown
        }
    }

    mutating func reconcile(source: LibrarySource, accessible: [PhotoItem], undeletable: Set<String>) {
        let lookup = Dictionary(uniqueKeysWithValues: accessible.map { ($0.id, $0) })
        for i in records.indices where records[i].source == source {
            let id = records[i].photo.id
            guard let photo = lookup[id] else {
                records[i].reason = .inaccessible
                continue // Absence never proves that our deletion succeeded.
            }
            records[i].photo = photo
            if undeletable.contains(id) { records[i].reason = .notDeletable }
            else if [.inaccessible, .notDeletable].contains(records[i].reason) {
                records[i].reason = records[i].intent == .later ? .needsPreview : .outcomeUnknown
            }
        }
    }

    func allowedDeletionIDs(source: LibrarySource, selected: Set<String>, accessible: Set<String>,
                            undeletable: Set<String>) -> [String] {
        items(for: source).filter {
            selected.contains($0.photo.id) && $0.intent == .delete && accessible.contains($0.photo.id)
                && !undeletable.contains($0.photo.id) && $0.reason != .submitting
        }.map { $0.photo.id }
    }
}

/// In-memory only. Offline launches do not consume the next online reminder;
/// a new process can remind again, while network flaps cannot repeat a batch.
struct RecoveryPromptGate {
    private var offeredIDs: Set<String> = []

    mutating func shouldPresent(records: [PendingReview], online: Bool, atEntry: Bool) -> Bool {
        guard online, atEntry, !records.isEmpty else { return false }
        let ids = Set(records.map(\.id))
        guard !ids.isSubset(of: offeredIDs) else { return false }
        offeredIDs.formUnion(ids)
        return true
    }

    mutating func markReviewed(_ records: [PendingReview]) {
        offeredIDs.formUnion(records.map(\.id))
    }
}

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

/// Bulk selection never promotes a “later” intention or includes an unavailable asset.
enum ReviewSelection {
    /// Only the pending removal list is in scope. Inaccessible items stay on it.
    static func remainingCount(_ records: [PendingReview], submitting ids: Set<String>) -> Int {
        records.reduce(into: 0) { count, record in
            if record.intent == .delete && !ids.contains(record.photo.id) { count += 1 }
        }
    }

    static func eligibleIDs(_ records: [PendingReview], accessible: Set<String>, undeletable: Set<String>) -> Set<String> {
        Set(records.filter {
            $0.intent == .delete && accessible.contains($0.photo.id)
                && !undeletable.contains($0.photo.id) && $0.reason != .submitting
        }.map { $0.photo.id })
    }
}
