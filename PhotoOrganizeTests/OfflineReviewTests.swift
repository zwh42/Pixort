import Foundation
import XCTest
@testable import PhotoOrganize

final class OfflineReviewTests: XCTestCase {
    private func item(_ id: String) -> PhotoItem { PhotoItem(id: id) }

    func testLegacySnapshotMigratesDeleteAndLaterWithoutMakingLaterDeletable() throws {
        var session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ["a", "b", "c"])
        session.setDecision(.delete, for: ["a"])
        session.setDecision(.later, for: ["b"])
        session.setDecision(.keep, for: ["c"])
        let legacy = AppSnapshot(source: .system, session: session, removedDemoIDs: [], groups: nil, pendingQueue: nil)
        let decoded = try JSONDecoder().decode(AppSnapshot.self, from: JSONEncoder().encode(legacy))
        var queue = decoded.pendingQueue ?? PendingReviewQueue()
        queue.migrate(decoded.session)
        queue.migrate(decoded.session)
        XCTAssertEqual(queue.records.count, 2, "Migration is idempotent")
        XCTAssertEqual(queue.allowedDeletionIDs(source: .system, selected: ["a", "b", "c"], accessible: ["a", "b", "c"], undeletable: []), ["a"])
    }

    func testPendingItemsSurviveReplacingSessionAndPersistenceRoundTrip() throws {
        var queue = PendingReviewQueue()
        queue.apply(.delete, photo: item("old"), source: .system, sessionID: UUID(), reason: .offline)
        queue.apply(.later, photo: item("later"), source: .system, sessionID: UUID())
        let next = OrganizeSession(source: .system, mode: .batch, scope: PhotoScope(category: .screenshots), photoIDs: ["new"])
        let snapshot = AppSnapshot(source: .system, session: next, removedDemoIDs: [], groups: [], pendingQueue: queue)
        let restored = try JSONDecoder().decode(AppSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(restored.pendingQueue, queue)
        XCTAssertEqual(restored.session?.photoIDs, ["new"])
        XCTAssertEqual(restored.pendingQueue?.record(source: .system, id: "old")?.reason, .offline)
    }

    func testExplicitlyEmptyQueueDoesNotRestoreOldSessionChoicesDuringDecoding() throws {
        var session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ["a"])
        session.setDecision(.delete, for: ["a"])
        let snapshot = AppSnapshot(source: .system, session: session, removedDemoIDs: [], pendingQueue: PendingReviewQueue())
        let restored = try JSONDecoder().decode(AppSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertNotNil(restored.pendingQueue)
        XCTAssertEqual(restored.pendingQueue?.records.count, 0)
    }

    func testSourceIsolationAndKeepRemovesOnlyItsOwnRecord() {
        var queue = PendingReviewQueue()
        queue.apply(.delete, photo: item("same"), source: .demo, sessionID: nil)
        queue.apply(.later, photo: item("same"), source: .system, sessionID: nil)
        queue.apply(.keep, photo: item("same"), source: .demo, sessionID: nil)
        XCTAssertEqual(queue.records.count, 1)
        XCTAssertEqual(queue.records.first?.source, .system)
        XCTAssertEqual(queue.records.first?.intent, .later)
    }

    func testRevisitingSameAssetPreservesFailureInsteadOfErasingIt() {
        var queue = PendingReviewQueue()
        queue.apply(.delete, photo: item("a"), source: .system, sessionID: UUID())
        queue.setReason(.failed, source: .system, ids: ["a"], attempt: true)
        queue.apply(.delete, photo: item("a"), source: .system, sessionID: UUID())
        XCTAssertEqual(queue.records.count, 1)
        XCTAssertEqual(queue.records.first?.reason, .failed)
        XCTAssertNotNil(queue.records.first?.lastAttempt)
    }

    func testMissingOrRestrictedAssetStaysPendingAndCannotSubmit() {
        var queue = PendingReviewQueue()
        for id in ["missing", "blocked", "available"] {
            queue.apply(.delete, photo: item(id), source: .system, sessionID: nil)
        }
        queue.reconcile(source: .system, accessible: [item("blocked"), item("available")], undeletable: ["blocked"])
        XCTAssertEqual(queue.records.count, 3)
        XCTAssertEqual(queue.record(source: .system, id: "missing")?.reason, .inaccessible)
        XCTAssertEqual(queue.record(source: .system, id: "blocked")?.reason, .notDeletable)
        XCTAssertEqual(queue.allowedDeletionIDs(source: .system, selected: ["missing", "blocked", "available", "outside"], accessible: ["blocked", "available", "outside"], undeletable: ["blocked"]), ["available"])
    }

    func testRestoringAccessDoesNotConvertLaterIntoDelete() {
        var queue = PendingReviewQueue()
        queue.apply(.later, photo: item("a"), source: .system, sessionID: nil)
        queue.reconcile(source: .system, accessible: [], undeletable: [])
        queue.reconcile(source: .system, accessible: [item("a")], undeletable: [])
        XCTAssertEqual(queue.record(source: .system, id: "a")?.intent, .later)
        XCTAssertEqual(queue.allowedDeletionIDs(source: .system, selected: ["a"], accessible: ["a"], undeletable: []), [])
    }

    func testInterruptedSubmissionBecomesUnknownWithoutRemovingAnything() throws {
        var queue = PendingReviewQueue()
        queue.apply(.delete, photo: item("a"), source: .system, sessionID: nil)
        queue.setReason(.submitting, source: .system, ids: ["a"], attempt: true)
        XCTAssertEqual(queue.allowedDeletionIDs(source: .system, selected: ["a"], accessible: ["a"], undeletable: []), [])
        var restored = try JSONDecoder().decode(PendingReviewQueue.self, from: JSONEncoder().encode(queue))
        restored.recoverInterruptedTransactions()
        XCTAssertEqual(restored.records.count, 1)
        XCTAssertEqual(restored.records.first?.reason, .outcomeUnknown)
        XCTAssertEqual(restored.records.first?.intent, .delete)
    }

    func testOfflineLaunchAndWorkingNetworkRecoveryDoNotConsumeReminder() {
        var queue = PendingReviewQueue()
        queue.apply(.later, photo: item("a"), source: .system, sessionID: nil)
        var gate = RecoveryPromptGate()
        XCTAssertFalse(gate.shouldPresent(records: queue.records, online: false, atEntry: true))
        XCTAssertFalse(gate.shouldPresent(records: queue.records, online: true, atEntry: false))
        XCTAssertTrue(gate.shouldPresent(records: queue.records, online: true, atEntry: true))
        XCTAssertFalse(gate.shouldPresent(records: queue.records, online: false, atEntry: true))
        XCTAssertFalse(gate.shouldPresent(records: queue.records, online: true, atEntry: true))
        var nextLaunch = RecoveryPromptGate()
        XCTAssertTrue(nextLaunch.shouldPresent(records: queue.records, online: true, atEntry: true))
    }

    func testManuallyReviewedBatchDoesNotImmediatelyReopenButNewBatchCan() {
        var queue = PendingReviewQueue()
        queue.apply(.delete, photo: item("a"), source: .demo, sessionID: nil)
        var gate = RecoveryPromptGate()
        gate.markReviewed(queue.records)
        XCTAssertFalse(gate.shouldPresent(records: queue.records, online: true, atEntry: true))
        queue.apply(.delete, photo: item("b"), source: .demo, sessionID: nil)
        XCTAssertTrue(gate.shouldPresent(records: queue.records, online: true, atEntry: true))
    }
    func testOldDemoSnapshotMigratesToSystemButExplicitDemoPersists() throws {
        let old = AppSnapshot(source: .demo, removedDemoIDs: [])
        let restored = try JSONDecoder().decode(AppSnapshot.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(restored.launchSource, .system)
        var explicit = old
        explicit.demoOptIn = true
        XCTAssertEqual(explicit.launchSource, .system)
        XCTAssertEqual(explicit.sourceForLaunch(allowDemoFixtures: true), .demo)
        XCTAssertEqual(AppSnapshot(source: .system, removedDemoIDs: []).launchSource, .system)
    }

    func testBulkSelectionExcludesLaterMissingBlockedAndSubmitting() {
        var queue = PendingReviewQueue()
        for id in ["ready", "failed", "later", "missing", "blocked", "submitting"] {
            queue.apply(id == "later" ? .later : .delete, photo: item(id), source: .system, sessionID: nil)
        }
        queue.setReason(.failed, source: .system, ids: ["failed"])
        queue.setReason(.submitting, source: .system, ids: ["submitting"])
        let ids = ReviewSelection.eligibleIDs(queue.items(for: .system),
            accessible: ["ready", "failed", "later", "blocked", "submitting"], undeletable: ["blocked"])
        XCTAssertEqual(ids, ["ready", "failed"])
        XCTAssertEqual(Set(queue.allowedDeletionIDs(source: .system, selected: ids,
            accessible: ["ready", "failed"], undeletable: [])), ids)
        XCTAssertEqual(queue.record(source: .system, id: "later")?.intent, .later)
    }

    func testBulkKeepRemovesOnlyChosenSourceAndPreservesOthers() {
        var queue = PendingReviewQueue()
        for source in [LibrarySource.system, .demo] {
            for id in ["a", "b", "c"] { queue.apply(.delete, photo: item(id), source: source, sessionID: nil) }
        }
        queue.resolve(["a", "b"], source: .system, decision: .keep)
        XCTAssertEqual(queue.items(for: .system).map { $0.photo.id }, ["c"])
        XCTAssertEqual(queue.items(for: .demo).count, 3)
        queue.resolve(["c"], source: .system, decision: .later)
        XCTAssertEqual(queue.record(source: .system, id: "c")?.reason, .needsPreview)
    }

}

#if canImport(UIKit)
@MainActor
final class LibraryEntryTests: XCTestCase {
    func testFreshStoreStartsWithSystemAndNoSamplePhotos() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(store.source, .system)
        XCTAssertTrue(store.photos.isEmpty)
        XCTAssertTrue(store.groups.isEmpty)
    }

    func testUpgradeClearsDemoWorkspaceButKeepsRealPendingRecords() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var queue = PendingReviewQueue()
        queue.apply(.delete, photo: PhotoItem(id: "real"), source: .system, sessionID: nil)
        let session = OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(), photoIDs: ["sample"])
        try JSONEncoder().encode(AppSnapshot(source: .demo, session: session, removedDemoIDs: [], pendingQueue: queue)).write(to: url)
        let store = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(store.source, .system)
        XCTAssertNil(store.session)
        XCTAssertTrue(store.photos.isEmpty)
        XCTAssertEqual(store.pendingReviews.map { $0.photo.id }, ["real"])
    }

    func testFormerDemoPreferenceIsIgnoredByNormalAppLaunch() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let fixture = AppStore(snapshotURL: url, startServices: false)
        fixture.switchToDemo()
        let normal = AppStore(snapshotURL: url, startServices: true)
        XCTAssertEqual(normal.source, .system)
        XCTAssertTrue(normal.photos.isEmpty)
        XCTAssertNil(normal.session)
    }

    func testBulkKeepSaveFailureRestoresTheEntireQueueAndSession() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        store.startSession(mode: .batch, scope: PhotoScope())
        let ids = Array(store.photos.prefix(2).map(\.id))
        store.decide(.delete, ids: ids)
        let queue = store.pendingQueue, session = store.session
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(store.resolveReviews(Set(ids), decision: .keep))
        XCTAssertEqual(store.pendingQueue, queue)
        XCTAssertEqual(store.pendingReviews.count, 2)
        XCTAssertEqual(store.session?.decisions, session?.decisions)
    }

    func testBulkKeepPersistsAndLookupTracksRemovedPhotos() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        let photos = Array(store.photos.prefix(3))
        for photo in photos { store.pendingQueue.apply(.delete, photo: photo, source: .demo, sessionID: nil) }
        XCTAssertTrue(store.resolveReviews(Set(photos.prefix(2).map(\.id)), decision: .keep))
        XCTAssertEqual(store.pendingReviews.count, 1)
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.source, .demo)
        XCTAssertEqual(restored.pendingReviews.map { $0.photo.id }, [photos[2].id])
        store.photos = [photos[0]]
        XCTAssertNotNil(store.photo(photos[0].id))
        XCTAssertNil(store.photo(photos[1].id))
    }
}
#endif
