import XCTest
@testable import PhotoOrganize

final class LayerBoundaryTests: XCTestCase {
    private func session(_ ids: [String]) -> OrganizeSession {
        OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ids)
    }

    func testSingleSwipeOnlyLooksUpTheChangedPhotoAndUndoRestoresState() {
        let base = ReviewTransaction(source: .system, session: session(["a", "b"]),
                                     queue: PendingReviewQueue(), history: OrganizeHistory())
        var swipe = base
        var lookups = [String]()
        swipe.edit(changedID: "a", protection: PhotoProtection(), isOnline: false, photo: {
            lookups.append($0)
            return PhotoItem(id: $0)
        }) { $0.setDecision(.delete, for: ["a"]) }
        XCTAssertEqual(lookups, ["a"])
        XCTAssertTrue(base.queue.records.isEmpty)
        XCTAssertTrue(swipe.queueChanged)
        XCTAssertEqual(swipe.previews.map(\.id), ["a"])
        XCTAssertEqual(swipe.queue.records.first?.reason, .offline)
        XCTAssertEqual(swipe.queue.records.first?.originalSessionID, base.session?.id)

        var undo = ReviewTransaction(source: .system, session: swipe.session, queue: swipe.queue, history: swipe.history)
        undo.edit(changedID: "a", protection: PhotoProtection(), isOnline: true, photo: { _ in nil }) { $0.undo() }
        XCTAssertTrue(undo.removedPreview)
        XCTAssertEqual(undo.queue, base.queue)
        XCTAssertNil(undo.history.record("a", source: .system))
        XCTAssertEqual(undo.session?.decisions, base.session?.decisions)
    }

    func testGlobalReviewDoesNotAdoptAnInheritedDeletionOrTouchAnotherSource() {
        var current = session(["a"])
        current.inheritedPendingIDs = ["a"]
        var queue = PendingReviewQueue()
        for source in [LibrarySource.demo, .system] {
            queue.apply(.later, photo: PhotoItem(id: "a"), source: source, sessionID: UUID())
        }
        var change = ReviewTransaction(source: .system, session: current, queue: queue, history: OrganizeHistory())
        XCTAssertTrue(change.resolve(["a"], decision: .delete, protection: PhotoProtection(),
                                     isOnline: true, photo: { _ in nil }))
        XCTAssertTrue(change.queueChanged)
        XCTAssertEqual(change.session?.inheritedPendingIDs, ["a"])
        XCTAssertEqual(change.queue.record(source: .demo, id: "a")?.intent, .later)
        XCTAssertEqual(change.queue.record(source: .system, id: "a")?.intent, .delete)
    }

    func testDeletionPlanRechecksAccessProtectionAndIntentAndCommitsOnlyConfirmedItems() throws {
        let ids = ["video", "protected", "later", "blocked", "missing", "inFlight", "unselected"]
        var queue = PendingReviewQueue()
        var current: OrganizeSession? = session(ids)
        var history = OrganizeHistory()
        for id in ids {
            queue.apply(id == "later" ? .later : .delete, photo: PhotoItem(id: id),
                        source: .system, sessionID: current?.id)
        }
        queue.setReason(.submitting, source: .system, ids: ["inFlight"])
        let protected = PhotoProtection(records: [ProtectedPhoto(source: .system, photo: PhotoItem(id: "protected"))])
        let plan = try XCTUnwrap(DeletionPlan(source: .system, selected: Set(ids.dropLast()), queue: queue,
                                               protection: protected, undeletable: ["blocked"], libraryCount: 6) {
            $0 == "missing" ? nil : PhotoItem(id: $0, isVideo: $0 == "video")
        })
        XCTAssertEqual(plan.ids, ["video"])
        XCTAssertEqual(plan.summary.videoCount, 1)
        XCTAssertEqual(plan.summary.photoCount, 0)
        XCTAssertEqual(queue.records.count, ids.count)
        plan.applyConfirmed(to: &current, queue: &queue, history: &history)
        XCTAssertEqual(current?.deletedIDs, ["video"])
        XCTAssertEqual(history.record("video", source: .system)?.status, .deleted)
        XCTAssertEqual(Set(queue.records.map(\.photo.id)), Set(ids.dropFirst()))
        XCTAssertNil(DeletionPlan(source: .system, selected: ["video"], queue: queue, protection: protected,
                                  undeletable: [], libraryCount: 5, photo: { PhotoItem(id: $0) }))
    }

    func testLibraryDiffInvalidatesChangedAndMissingOriginalsWithoutPhotoKit() {
        let date = Date(timeIntervalSince1970: 100)
        let photos = [PhotoItem(id: "a", modifiedAt: date), PhotoItem(id: "b")]
        let old = LocalOriginalRecord(modifiedAt: date, available: true)
        let diff = LibraryDiff(previous: [], current: photos, snapshot: nil, protection: PhotoProtection(),
                               history: OrganizeHistory(), origins: PhotoOriginIndex(), places: PhotoPlaceIndex(),
                               contentIndex: PhotoContentIndex(), localOriginals: ["a": old, "b": old, "c": old])
        XCTAssertEqual(diff.retainedOriginals, ["a": old])
        XCTAssertEqual(diff.ids, ["a", "b"])
        XCTAssertTrue(diff.changedImages)
        XCTAssertFalse(diff.analysisCurrent)
    }

    func testGroupingPrefersVerifiedDuplicatesAndCollapsesReorderedClusters() {
        let items = ["a", "b", "c", "d"].map { PhotoItem(id: $0, isFavorite: $0 == "b") }
        let groups = PhotoGrouping.build(hashes: ["hash": ["a", "b"]], clusters: [["b", "c", "d"], ["d", "c"]],
                                         itemByID: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }))
        XCTAssertEqual(groups.map(\.kind), [.duplicate, .similar])
        XCTAssertEqual(groups.first?.suggestedKeepID, "b")
        XCTAssertEqual(groups.last?.memberIDs, ["c", "d"])
    }
}

#if canImport(UIKit)
import AVFoundation
import Photos
import UIKit

/// Exercises the system path without permissions, network access or real assets.
private struct FixtureLibrary: PhotoLibraryAccess {
    let items: [PhotoItem]
    var authorization: PHAuthorizationStatus = .authorized
    var onEditSelection: @MainActor @Sendable (UIViewController) -> Void = { _ in }
    let onDelete: @Sendable ([String]) throws -> Void
    func requestAccess() async -> PHAuthorizationStatus { authorization }
    @MainActor func presentLimitedPicker(from controller: UIViewController) { onEditSelection(controller) }
    func loadPhotos(onInitialLoad: (@MainActor @Sendable ([PhotoItem]) -> Void)?) async -> [PhotoItem] { items }
    func canAccess(_ id: String) -> Bool { items.contains { $0.id == id } }
    func accessibleIDs(_ ids: [String]) -> Set<String> { Set(ids.filter(canAccess)) }
    func undeletableIDs(_ ids: [String]) -> Set<String> { [] }
    func invalidateImageCache(for revision: UUID) {}
    func preheat(ids: [String], targetSize: CGSize) {}
    func image(for id: String, targetSize: CGSize, allowNetwork: Bool, revision: UUID?) async -> UIImage? { nil }
    func cameraMetadata(for id: String) async -> CameraMetadata? { nil }
    func livePhoto(for id: String, allowNetwork: Bool) async -> PHLivePhoto? { nil }
    func video(for id: String, allowNetwork: Bool) async -> AVAsset? { nil }
    func resourceFormats(_ id: String) async -> String? { nil }
    func writableAlbums() async -> [PhotoAlbum] { [] }
    func file(_ ids: [String], in target: PhotoAlbum?, newName: String) async throws -> AlbumReceipt {
        throw PhotoLibraryServiceError.cancelled
    }
    func undoFiling(_ receipt: AlbumReceipt) async throws { throw PhotoLibraryServiceError.cancelled }
    func delete(_ ids: [String]) async throws { try onDelete(ids) }
}

@MainActor final class LibraryTransactionTests: XCTestCase {
    func testLimitedAccessEditsAreExplicitAndPinnedUnfiledTaskKeepsTheCurrentRound() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let items = [PhotoItem(id: "visible")]
        let presenter = UIViewController()
        var edits = 0
        let library = FixtureLibrary(items: items, authorization: .limited, onEditSelection: { controller in
            XCTAssertTrue(controller === presenter)
            edits += 1
        }, onDelete: { _ in XCTFail("Access changes must not delete anything") })
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"),
                             startServices: false, library: library)
        store.photos = items
        store.session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ["visible"])
        let roundID = store.session?.id
        for status in [PHAuthorizationStatus.authorized, .denied, .notDetermined, .restricted] {
            store.permission = status
            store.editPhotoAccess(from: presenter)
            XCTAssertFalse(store.hasLimitedPhotoAccess)
        }
        store.permission = .limited
        XCTAssertTrue(store.hasLimitedPhotoAccess)
        XCTAssertNotEqual(store.scopeTitle(.all), PhotoCategory.all.title)
        XCTAssertEqual(store.scopeTitle(.screenshots), PhotoCategory.screenshots.title)
        store.deleting = true
        store.editPhotoAccess(from: presenter)
        store.deleting = false
        store.filing = true
        store.editPhotoAccess(from: presenter)
        store.filing = false
        XCTAssertEqual(edits, 0)
        store.editPhotoAccess(from: presenter)
        XCTAssertEqual(edits, 1)
        let pin = SavedRound(source: .system, title: "unfiled", scope: PhotoScope(unfiledOnly: true), preset: .custom)
        let replaced = await store.startRound(pin)
        XCTAssertFalse(replaced)
        XCTAssertEqual(store.notice, "仅能访问部分照片，无法确定哪些照片未归入相册。")
        XCTAssertEqual(store.session?.id, roundID)
        XCTAssertEqual(store.homeSwipeIDs(), ["visible"])
        store.switchToDemo(reset: true)
        store.editPhotoAccess(from: presenter)
        XCTAssertEqual(edits, 1)
        XCTAssertFalse(store.hasLimitedPhotoAccess)
    }

    func testSystemCancellationPreservesTheIntentAndWritesBeforeCallingTheLibrary() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let item = PhotoItem(id: "fixture")
        let library = FixtureLibrary(items: [item], onDelete: { ids in
            XCTAssertEqual(ids, ["fixture"])
            let snapshot = try JSONDecoder().decode(AppSnapshot.self, from: Data(contentsOf: url))
            XCTAssertEqual(snapshot.pendingQueue?.records.first?.reason, .submitting)
            throw PhotoLibraryServiceError.cancelled
        })
        let store = AppStore(snapshotURL: url, startServices: false, library: library)
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        store.photos = [item]
        store.pendingQueue.apply(.delete, photo: item, source: .system, sessionID: nil)
        let confirmed = await store.commitDeletion(ids: [item.id])
        XCTAssertFalse(confirmed)
        XCTAssertEqual(store.pendingReviews.first?.reason, .cancelled)
        XCTAssertNil(store.message, "An intentional cancellation should not open an additional alert")
        guard case .message(let result) = store.latestReviewResult else {
            return XCTFail("The review page must explain what happened to the selection")
        }
        XCTAssertEqual(result, PhotoLibraryServiceError.cancelled.localizedDescription)
        XCTAssertTrue(store.hasPhoto(item.id))
        let saved = try JSONDecoder().decode(AppSnapshot.self, from: Data(contentsOf: url))
        XCTAssertEqual(saved.pendingQueue?.records.first?.reason, .cancelled)
        XCTAssertEqual(saved.pendingQueue?.records.first?.intent, .delete)
    }

    func testFailedFirstSwipeRollsBackAllRecords() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo(reset: true)
        let id = try XCTUnwrap(store.homeSwipeIDs().first)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        store.decideFromHome(.delete, photoID: id, source: .demo, sessionID: nil)
        XCTAssertNil(store.session)
        XCTAssertTrue(store.pendingReviews.isEmpty)
        XCTAssertNil(store.history.record(id, source: .demo))
        XCTAssertEqual(store.homeSwipeIDs().first, id)
        XCTAssertNotNil(store.message)
    }
}
#endif
