import XCTest
@testable import PhotoOrganize

final class PhotoProtectionTests: XCTestCase {
    func testProtectionClearsPendingAndCannotBeUndone() {
        var session: OrganizeSession? = OrganizeSession(source: .demo, mode: .batch, scope: PhotoScope(), photoIDs: ["a", "b"])
        session?.setDecision(.delete, for: ["a", "b"])
        var queue = PendingReviewQueue(); queue.migrate(session)
        var protection = PhotoProtection()
        protection.protect(PhotoItem(id: "a"), source: .demo, session: &session, queue: &queue)
        XCTAssertEqual(session?.photoIDs, ["b"])
        XCTAssertNil(queue.record(source: .demo, id: "a"))
        XCTAssertEqual(queue.record(source: .demo, id: "b")?.intent, .delete)
        session?.undo()
        XCTAssertNil(session?.decisions["a"])
        XCTAssertNil(session?.decisions["b"], "Other photos remain undoable")
        XCTAssertTrue(protection.contains("a", source: .demo))
    }
    func testProtectionExcludesBothScopeAndDeletionEvenWithStaleSelection() {
        var protection = PhotoProtection(), queue = PendingReviewQueue()
        var session: OrganizeSession?
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let group = PhotoGroup(id: "g", kind: .duplicate, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "")
        protection.protect(photos[0], source: .demo, session: &session, queue: &queue)
        let candidates = protection.excluding(photos, source: .demo)
        XCTAssertEqual(candidates.map(\.id), ["b"])
        XCTAssertTrue(PhotoScope(category: .duplicates).filtered(candidates, groups: [group]).isEmpty)
        XCTAssertEqual(protection.allowingDeletion(["a", "b"], source: .demo), ["b"])
    }
    func testRoundTripAndSourceIsolation() throws {
        var protection = PhotoProtection(), queue = PendingReviewQueue()
        var session: OrganizeSession?
        protection.protect(PhotoItem(id: "same"), source: .system, session: &session, queue: &queue)
        let restored = try JSONDecoder().decode(PhotoProtection.self, from: JSONEncoder().encode(protection))
        XCTAssertEqual(restored, protection)
        XCTAssertTrue(restored.contains("same", source: .system))
        XCTAssertFalse(restored.contains("same", source: .demo))
        protection.resetDemoForTesting()
        XCTAssertTrue(protection.contains("same", source: .system))
    }
    func testLegacySnapshotHasEmptyProtection() throws {
        let data = Data(#"{"source":"demo","removedDemoIDs":[]}"#.utf8)
        let snapshot = try JSONDecoder().decode(AppSnapshot.self, from: data)
        XCTAssertNil(snapshot.protection)
    }
    func testRestoredProtectionWinsAgainstStaleQueueAndHistory() {
        var protection = PhotoProtection(), queue = PendingReviewQueue()
        var session: OrganizeSession?
        protection.protect(PhotoItem(id: "a"), source: .demo, session: &session, queue: &queue)
        session = OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(), photoIDs: ["a"])
        session?.setDecision(.delete, for: ["a"]); queue.migrate(session)
        queue.apply(.later, photo: PhotoItem(id: "a"), source: .system, sessionID: nil)
        protection.enforce(session: &session, queue: &queue)
        XCTAssertTrue(session?.photoIDs.isEmpty == true)
        XCTAssertTrue(session?.undoHistory.isEmpty == true)
        XCTAssertNil(queue.record(source: .demo, id: "a"))
        XCTAssertEqual(queue.record(source: .system, id: "a")?.intent, .later)
    }
    func testUnlockAllowsNewScopeWithoutRestoringOldDeletion() {
        var protection = PhotoProtection(), queue = PendingReviewQueue()
        var session: OrganizeSession? = OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(), photoIDs: ["a"])
        session?.setDecision(.delete, for: ["a"]); queue.migrate(session)
        protection.protect(PhotoItem(id: "a"), source: .demo, session: &session, queue: &queue)
        protection.unprotect("a", source: .demo)
        XCTAssertEqual(protection.excluding([PhotoItem(id: "a")], source: .demo).count, 1)
        XCTAssertTrue(session?.photoIDs.isEmpty == true)
        XCTAssertNil(queue.record(source: .demo, id: "a"))
        XCTAssertNil(session?.decisions["a"])
    }
    func testRepeatedProtectionDoesNotDuplicateOrChangeTimestamp() {
        var protection = PhotoProtection(), queue = PendingReviewQueue()
        var session: OrganizeSession?
        protection.protect(PhotoItem(id: "a", isLive: true, isCloudPlaceholder: true), source: .demo, session: &session, queue: &queue)
        let original = protection
        protection.protect(PhotoItem(id: "a"), source: .demo, session: &session, queue: &queue)
        XCTAssertEqual(original, protection)
    }

    #if canImport(UIKit)
    @MainActor func testStoreProtectionPersistsAndResetKeepsIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        let photo = try XCTUnwrap(store.photos.first)
        store.startSession(mode: .swipe, scope: PhotoScope())
        store.decide(.delete, ids: [photo.id])
        XCTAssertTrue(store.protect(photo))
        store.switchToDemo(reset: true)
        XCTAssertTrue(store.isProtected(photo.id))
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertTrue(restored.isProtected(photo.id))
        restored.startSession(mode: .batch, scope: PhotoScope())
        XCTAssertFalse(restored.sessionPhotos.contains { $0.id == photo.id })
        XCTAssertTrue(restored.unprotectFromCollection(photo.id))
        XCTAssertFalse(restored.sessionPhotos.contains { $0.id == photo.id })
        restored.startSession(mode: .swipe, scope: PhotoScope())
        XCTAssertTrue(restored.sessionPhotos.contains { $0.id == photo.id })
        XCTAssertNil(restored.decision(photo.id))
    }
    @MainActor func testStoreWriteFailureRollsBackProtectAndUnlock() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        let photo = try XCTUnwrap(store.photos.first)
        store.startSession(mode: .swipe, scope: PhotoScope()); store.decide(.delete, ids: [photo.id])
        // An existing directory at the snapshot path deterministically makes atomic file writes fail.
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(store.protect(photo))
        XCTAssertFalse(store.isProtected(photo.id))
        XCTAssertEqual(store.decision(photo.id), .delete)
        XCTAssertEqual(store.pendingReviews.count, 1)
        try FileManager.default.removeItem(at: url)
        XCTAssertTrue(store.protect(photo))
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(store.unprotectFromCollection(photo.id))
        XCTAssertTrue(store.isProtected(photo.id))
    }
    @MainActor func testDeletionRechecksProtectionAgainstInjectedStaleQueue() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
        store.switchToDemo()
        let photo = try XCTUnwrap(store.photos.first)
        XCTAssertTrue(store.protect(photo))
        store.pendingQueue.apply(.delete, photo: photo, source: .demo, sessionID: nil)
        await store.commitDeletion(ids: [photo.id])
        XCTAssertFalse(store.removedDemoIDs.contains(photo.id))
        XCTAssertNotNil(store.photo(photo.id))
    }
    #endif
}
