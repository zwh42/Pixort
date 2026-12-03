import Foundation
import XCTest
import Observation
@testable import PhotoOrganize

final class SmallRoundTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return value
    }
    private func date(_ year: Int = 2026, _ month: Int = 11, _ day: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    private func photos(_ count: Int) -> [PhotoItem] {
        (0..<count).map { PhotoItem(id: "p\($0)", createdAt: date()) }
    }
    private func group(_ id: String, _ ids: [String], kind: PhotoGroupKind = .similar) -> PhotoGroup {
        PhotoGroup(id: id, kind: kind, memberIDs: ids, suggestedKeepID: ids[0], reason: "")
    }

    func testRandomRoundIsStableForPreviewAndContainsTwentyUniquePhotos() {
        let a = RoundPlanner.plan(photos: photos(100), groups: [], scope: PhotoScope(), preset: .randomTwenty,
                                  handled: [], seed: 123)
        let b = RoundPlanner.plan(photos: photos(100), groups: [], scope: PhotoScope(), preset: .randomTwenty,
                                  handled: [], seed: 123)
        let c = RoundPlanner.plan(photos: photos(100), groups: [], scope: PhotoScope(), preset: .randomTwenty,
                                  handled: [], seed: 456)
        XCTAssertEqual(a.photoIDs.count, 20)
        XCTAssertEqual(Set(a.photoIDs).count, 20)
        XCTAssertEqual(a.photoIDs, b.photoIDs)
        XCTAssertNotEqual(a.photoIDs, c.photoIDs)
    }

    func testVerifiedLocalOriginalsLeadCustomAndRandomRounds() {
        var items = photos(50)
        for index in 25..<50 { items[index].isOriginalAvailableLocally = true }
        let custom = RoundPlanner.plan(photos: items, groups: [], scope: PhotoScope(), preset: .custom,
                                       handled: [], seed: 0)
        XCTAssertEqual(Array(custom.photoIDs.prefix(25)), Array(items.suffix(25).map(\.id)))
        let random = RoundPlanner.plan(photos: items, groups: [], scope: PhotoScope(), preset: .randomTwenty,
                                       handled: [], seed: 9)
        XCTAssertEqual(random.newCount, 20)
        XCTAssertTrue(Set(random.photoIDs).isSubset(of: Set(items.suffix(25).map(\.id))))
    }

    func testLocalPriorityKeepsCloudGroupMembersAsComparisonContext() {
        var items = photos(30)
        items[28].isOriginalAvailableLocally = true
        items[29].isOriginalAvailableLocally = false
        let pair = group("pair", ["p28", "p29"])
        let plan = RoundPlanner.plan(photos: items, groups: [pair], scope: PhotoScope(), preset: .randomTwenty,
                                     handled: [], seed: 100)
        XCTAssertEqual(Array(plan.photoIDs.prefix(2)), ["p28", "p29"])
        XCTAssertEqual(plan.groups, [pair])
    }

    func testOverlappingGroupsAreOneComponentAndCanExceedTwenty() {
        let items = photos(26)
        let groups = [group("a", Array(items.prefix(16).map(\.id))),
                      group("b", Array(items.suffix(12).map(\.id)), kind: .duplicate)]
        let plan = RoundPlanner.plan(photos: items, groups: groups, scope: PhotoScope(), preset: .randomTwenty,
                                     handled: [], seed: 0)
        XCTAssertEqual(Set(plan.photoIDs), Set(items.map(\.id)))
        XCTAssertEqual(plan.newCount, 26)
        XCTAssertEqual(plan.groups.count, 2)
    }

    func testPreviousKeepRemainsAsContextButHandledSingletonsAndLaterDoNotRepeat() {
        let items = photos(5)
        let plan = RoundPlanner.plan(photos: items, groups: [group("pair", ["p0", "p1"])], scope: PhotoScope(),
                                     preset: .randomTwenty, handled: ["p0", "p2", "p3", "p4"], seed: 0)
        XCTAssertEqual(Set(plan.photoIDs), ["p0", "p1"])
        XCTAssertEqual(plan.newCount, 1)
        XCTAssertEqual(plan.groups.first?.memberIDs, ["p0", "p1"])
        let done = RoundPlanner.plan(photos: items, groups: [], scope: PhotoScope(), preset: .randomTwenty,
                                     handled: Set(items.map(\.id)), seed: 0)
        XCTAssertTrue(done.photoIDs.isEmpty)
    }

    func testGroupsNeverExpandOutsideSelectedDatesAndOtherFilters() {
        var items = photos(4)
        items[2].createdAt = date(2026, 10, 31)
        items[3].isScreenshot = true
        let groups = [group("all", items.map(\.id))]
        let scope = PhotoScope(category: .similar, startDate: date(2026, 11, 1), endDate: date(2026, 11, 30),
                               favoriteFilter: .exclude)
        items[3].isFavorite = true
        let plan = RoundPlanner.plan(photos: items, groups: groups, scope: scope, preset: .randomTwenty,
                                     handled: [], seed: 0, calendar: calendar)
        XCTAssertEqual(Set(plan.photoIDs), ["p0", "p1"])
        XCTAssertEqual(plan.groups.first?.memberIDs, ["p0", "p1"])
    }

    func testThisMonthIncludesDSTMonthEndButNotNextMonthOrUnknownDate() {
        let items = [PhotoItem(id: "first", createdAt: calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!),
                     PhotoItem(id: "last", createdAt: calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23, minute: 59))!),
                     PhotoItem(id: "next", createdAt: date(2026, 12, 1)), PhotoItem(id: "unknown")]
        let plan = RoundPlanner.plan(photos: items, groups: [], scope: PhotoScope(), preset: .thisMonth,
                                     handled: [], seed: 0, now: date(), calendar: calendar)
        XCTAssertEqual(plan.photoIDs, ["first", "last"])
        let january = RoundPlanner.monthScope(PhotoScope(), now: date(2027, 1, 3), calendar: calendar)
        XCTAssertEqual(calendar.component(.year, from: january.startDate!), 2027)
        XCTAssertEqual(calendar.component(.day, from: january.endDate!), 31)
    }

    func testMonthProgressDistinguishesLaterPendingAndConfirmedDeletion() throws {
        var history = OrganizeHistory()
        let items = photos(5)
        history.set(.keep, photo: items[0], source: .system)
        history.set(.later, photo: items[1], source: .system)
        history.set(.pendingDeletion, photo: items[2], source: .system)
        history.set(.deleted, photo: items[3], source: .system)
        history.set(.keep, photo: items[4], source: .demo)
        history.set(.keep, photo: PhotoItem(id: "inaccessible", createdAt: date()), source: .system)
        let months = history.months(photos: [items[0], items[1], items[2], items[4], PhotoItem(id: "unknown")],
                                    source: .system, calendar: calendar)
        let month = try XCTUnwrap(months.first { $0.start != nil })
        XCTAssertEqual(month.total, 5, "Include confirmed deletion, exclude inaccessible keep and the unknown-date bucket")
        XCTAssertEqual(month.decided, 3)
        XCTAssertEqual(month.later, 1)
        XCTAssertEqual(month.deleted, 1)
        XCTAssertEqual(month.unreviewed, 1)
        XCTAssertEqual(months.last?.total, 1)
        XCTAssertNil(months.last?.start)
    }

    func testAllKeepCompletesRoundButLaterIsStillUnresolved() {
        var session = OrganizeSession(source: .demo, mode: .batch, scope: PhotoScope(), photoIDs: ["a", "b"])
        session.setDecision(.keep, for: ["a", "b"])
        XCTAssertTrue(session.isComplete)
        XCTAssertTrue(session.pendingIDs.isEmpty)
        session.setDecision(.later, for: ["b"])
        XCTAssertFalse(session.isComplete)
        XCTAssertTrue(session.remainingIDs.isEmpty)
        XCTAssertEqual(session.laterIDs, ["b"])
    }

    func testMonthHistoryDoesNotIncludeTheNextMonthsExactMidnight() {
        let start = calendar.dateInterval(of: .month, for: date())!.start
        let next = calendar.dateInterval(of: .month, for: date())!.end
        let month = MonthProgress(id: "month", start: start)
        XCTAssertTrue(month.contains(PhotoItem(id: "first", createdAt: start), calendar: calendar))
        XCTAssertFalse(month.contains(PhotoItem(id: "next", createdAt: next), calendar: calendar))
        XCTAssertFalse(month.contains(PhotoItem(id: "unknown"), calendar: calendar))
    }

    func testHistoryMigrationAndRoundTripPreserveSourceAndOnlyExplicitChoices() throws {
        var session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ["keep", "later", "delete", "new"])
        session.setDecision(.keep, for: ["keep"])
        session.setDecision(.later, for: ["later"])
        session.setDecision(.delete, for: ["delete"])
        var queue = PendingReviewQueue(); queue.migrate(session)
        queue.apply(.keep, photo: PhotoItem(id: "other"), source: .system, sessionID: nil)
        var history = OrganizeHistory()
        history.migrate(session, queue: queue, photos: [])
        let saved = try JSONDecoder().decode(OrganizeHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(saved.record("keep", source: .system)?.status, .keep)
        XCTAssertEqual(saved.record("delete", source: .system)?.status, .pendingDeletion)
        XCTAssertEqual(saved.record("later", source: .system)?.status, .later)
        XCTAssertNil(saved.record("new", source: .system))
        XCTAssertNil(saved.record("keep", source: .demo))
        let legacy = try JSONDecoder().decode(AppSnapshot.self, from: Data(#"{"source":"system","removedDemoIDs":[]}"#.utf8))
        XCTAssertNil(legacy.history)
    }
}

#if canImport(UIKit)
@MainActor
final class SmallRoundStoreTests: XCTestCase {
    func testScopePreviewMatchesExistingCountsAndPlansForEveryCategoryAndPreset() throws {
        try withStore { store, _ in
            store.history.set(.keep, photo: try XCTUnwrap(store.photos.first), source: .demo)
            for category in PhotoCategory.allCases {
                for preset in RoundPreset.allCases {
                    let scope = PhotoScope(category: category)
                    let now = Date()
                    let summary = try XCTUnwrap(store.scopePreviewInput(preset: preset)
                        .summarize(scope: scope, preset: preset, seed: 42, now: now))
                    let expected = store.roundPlan(scope: scope, preset: preset, seed: 42, now: now)
                    XCTAssertEqual(summary.photoCount, expected.photoIDs.count, "\(category), \(preset)")
                    XCTAssertEqual(summary.newCount, expected.newCount)
                    for row in PhotoCategory.allCases {
                        let count = try XCTUnwrap(summary.categoryCounts[row])
                        XCTAssertEqual(store.countLabel(for: row, scope: scope), row.isGroup ? "\(count) 组" : "\(count) 项")
                    }
                }
            }
        }
    }

    func testScopePreviewHonorsCombinedFiltersProtectionAndLocalPriority() throws {
        try withStore { store, _ in
            let protected = try XCTUnwrap(store.photos.first)
            XCTAssertTrue(store.protect(protected))
            var scope = PhotoScope(favoriteFilter: .exclude)
            store.photos[1].sourceTags = [.wechat]
            scope.sourceTags = [.wechat]
            for category in PhotoCategory.allCases {
                scope.category = category
                let summary = try XCTUnwrap(store.scopePreviewInput(preset: .custom)
                    .summarize(scope: scope, preset: .custom, seed: 0))
                XCTAssertEqual(summary.photoCount, store.items(in: scope).count)
                XCTAssertEqual(summary.libraryCount, store.cleaningPhotos.count)
            }
            store.source = .system
            store.photos = (0..<50).map { PhotoItem(id: "preview-\($0)") }
            store.reconcileAnalysis()
            XCTAssertFalse(store.scopePreviewUsesOriginalPriority)
            for item in store.photos.suffix(25) { store.recordOriginalAvailability(true, id: item.id) }
            let input = store.scopePreviewInput(preset: .randomTwenty)
            XCTAssertTrue(input.localOriginals.isEmpty)
            let summary = try XCTUnwrap(input.summarize(scope: PhotoScope(), preset: .randomTwenty, seed: 123))
            let plan = store.roundPlan(scope: PhotoScope(), preset: .randomTwenty, seed: 123)
            XCTAssertEqual(summary.photoCount, plan.photoIDs.count)
            XCTAssertEqual(summary.newCount, plan.newCount)
            XCTAssertTrue(Set(plan.photoIDs).isSubset(of: Set(store.photos.suffix(25).map(\.id))))
        }
    }

    func testAnalysisProgressDoesNotInvalidateScopeCountsButMetadataDoes() throws {
        try withStore { store, _ in
            store.source = .system
            let revision = store.scopeRevision
            let availability = store.originalAvailabilityRevision
            withObservationTracking {
                _ = store.scopeRevision
            } onChange: {
                XCTFail("Analysis progress must not invalidate the entire scope list")
            }
            store.analyzing = true
            for item in store.photos {
                store.analyzedCount += 1
                store.recordOriginalAvailability(true, id: item.id)
            }
            XCTAssertEqual(store.scopeRevision, revision)
            XCTAssertGreaterThan(store.originalAvailabilityRevision, availability)
            // The tracking callback above must expire before testing a real mutation.
        }
        try withStore { store, _ in
            var revision = store.scopeRevision
            store.photos.append(PhotoItem(id: "new-photo"))
            XCTAssertGreaterThan(store.scopeRevision, revision)
            revision = store.scopeRevision
            store.history.set(.keep, photo: store.photos[0], source: store.source)
            XCTAssertGreaterThan(store.scopeRevision, revision)
            revision = store.scopeRevision
            XCTAssertTrue(store.protect(store.photos[0]))
            XCTAssertGreaterThan(store.scopeRevision, revision)
        }
    }

    private func withStore(_ run: (AppStore, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        try run(store, url)
    }

    func testKeepHistorySurvivesReplacementAndUndoRestoresPriorTaskBaseline() throws {
        try withStore { store, url in
            let photo = try XCTUnwrap(store.photos.first { $0.isScreenshot })
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.keep, ids: [photo.id])
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.delete, ids: [photo.id])
            store.undo()
            XCTAssertEqual(store.history.record(photo.id, source: .demo)?.status, .keep)
            XCTAssertNil(store.decision(photo.id))
            XCTAssertTrue(store.pendingReviews.isEmpty)
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertEqual(restored.history.record(photo.id, source: .demo)?.status, .keep)
            XCTAssertFalse(restored.roundPlan(scope: PhotoScope(category: .screenshots), preset: .randomTwenty).photoIDs.contains(photo.id))
        }
    }

    func testRandomRoundKeepsContextAndFixedGroupSnapshotAcrossRelaunch() throws {
        try withStore { store, url in
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.keep, ids: ["demo-3"])
            let scope = PhotoScope(category: .similar)
            let preview = store.roundPlan(scope: scope, preset: .randomTwenty, seed: 10)
            XCTAssertTrue(store.startSession(mode: .swipe, scope: scope, preset: .randomTwenty, seed: 10))
            XCTAssertEqual(store.session?.photoIDs, preview.photoIDs)
            XCTAssertEqual(store.decision("demo-3"), .keep)
            let groups = store.sessionGroups
            store.groups = []
            XCTAssertEqual(store.sessionGroups, groups)
            store.setMode(.batch)
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertEqual(restored.session?.photoIDs, preview.photoIDs)
            XCTAssertEqual(restored.session?.mode, .batch)
            XCTAssertEqual(restored.sessionGroups, groups)
        }
    }

    func testLaterSurvivesNewTaskAndGlobalKeepIsRememberedOutsideTask() throws {
        try withStore { store, url in
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.later, ids: ["demo-1"])
            store.startSession(mode: .batch, scope: PhotoScope(category: .screenshots))
            XCTAssertEqual(store.pendingReviews.first?.photo.id, "demo-1")
            XCTAssertEqual(store.history.record("demo-1", source: .demo)?.status, .later)
            XCTAssertTrue(store.resolveReview("demo-1", decision: .keep))
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertTrue(restored.pendingReviews.isEmpty)
            XCTAssertEqual(restored.history.record("demo-1", source: .demo)?.status, .keep)
        }
    }

    func testClearingInheritedPendingChoiceDoesNotLeavePhantomHistory() throws {
        try withStore { store, _ in
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.delete, ids: ["demo-1"])
            store.startSession(mode: .batch, scope: PhotoScope())
            XCTAssertEqual(store.decision("demo-1"), .delete)
            store.decide(nil, ids: ["demo-1"])
            XCTAssertTrue(store.pendingReviews.isEmpty)
            XCTAssertNil(store.history.record("demo-1", source: .demo))
            store.undo()
            XCTAssertEqual(store.pendingReviews.first?.intent, .delete)
            XCTAssertEqual(store.history.record("demo-1", source: .demo)?.status, .pendingDeletion)
        }
    }

    func testSaveFailureRollsBackNewRoundDecisionUndoAndHistory() throws {
        try withStore { store, url in
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.keep, ids: ["demo-1"])
            let id = store.session?.id, history = store.history, decisions = store.session?.decisions
            try FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            XCTAssertFalse(store.startSession(mode: .batch, scope: PhotoScope(), preset: .randomTwenty))
            XCTAssertEqual(store.session?.id, id)
            store.decide(.later, ids: ["demo-2"])
            XCTAssertEqual(store.history, history)
            XCTAssertEqual(store.session?.decisions, decisions)
            XCTAssertTrue(store.pendingReviews.isEmpty)
            store.undo()
            XCTAssertEqual(store.history, history)
            XCTAssertEqual(store.session?.decisions, decisions)
        }
    }

    func testProtectionAndExplicitRevisitCannotResurrectOldDelete() throws {
        try withStore { store, _ in
            store.startSession(mode: .swipe, scope: PhotoScope())
            store.decide(.delete, ids: ["demo-1"])
            XCTAssertFalse(store.revisitHistory("demo-1"), "History reset must preserve pending intentions")
            XCTAssertEqual(store.pendingReviews.first?.intent, .delete)
            XCTAssertTrue(store.resolveReview("demo-1", decision: .keep))
            XCTAssertTrue(store.revisitHistory("demo-1"))
            XCTAssertNil(store.history.record("demo-1", source: .demo))
            store.undo()
            XCTAssertNil(store.decision("demo-1"))
            XCTAssertTrue(store.pendingReviews.isEmpty)
            store.decide(.keep, ids: ["demo-1"])
            XCTAssertTrue(store.protect(try XCTUnwrap(store.photo("demo-1"))))
            XCTAssertNil(store.history.record("demo-1", source: .demo))
            XCTAssertTrue(store.unprotectFromCollection("demo-1"))
            XCTAssertTrue(store.roundPlan(scope: PhotoScope(), preset: .randomTwenty).photoIDs.contains("demo-1"))
        }
    }

    func testAllKeepCountsAsCompleteAndNextRoundIsEmpty() throws {
        try withStore { store, url in
            store.startSession(mode: .batch, scope: PhotoScope(), preset: .randomTwenty)
            store.decide(.keep, ids: store.session?.remainingIDs ?? [])
            XCTAssertTrue(store.session?.isComplete == true)
            XCTAssertTrue(store.pendingReviews.isEmpty)
            XCTAssertTrue(store.roundPlan(scope: PhotoScope(), preset: .randomTwenty).photoIDs.isEmpty)
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertTrue(restored.session?.isComplete == true)
            XCTAssertEqual(restored.monthProgress.reduce(0) { $0 + $1.decided }, 12)
        }
    }

    func testDeletionOnlyBecomesHistoryAfterSuccessfulCallback() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("state.json"), startServices: false)
        store.switchToDemo()
        store.startSession(mode: .batch, scope: PhotoScope())
        store.decide(.delete, ids: ["demo-1"])
        store.simulateFailure = true
        await store.commitDeletion(ids: ["demo-1"])
        XCTAssertEqual(store.history.record("demo-1", source: .demo)?.status, .pendingDeletion)
        await store.commitDeletion(ids: ["demo-1"])
        XCTAssertEqual(store.history.record("demo-1", source: .demo)?.status, .deleted)
        XCTAssertEqual(store.monthProgress.reduce(0) { $0 + $1.total }, 12)
        XCTAssertEqual(store.monthProgress.first?.deleted, 1)
    }
}
#endif
