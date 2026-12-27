import Foundation
import XCTest
import Observation
@testable import PhotoOrganize

final class SmallRoundTests: XCTestCase {
    func testEntireGroupWarningUsesTheActualSubmissionOnly() {
        let a = PhotoGroup(id: "a", kind: .duplicate, memberIDs: ["1", "2"], suggestedKeepID: "2", reason: "")
        let b = PhotoGroup(id: "b", kind: .similar, memberIDs: ["3", "4"], suggestedKeepID: "3", reason: "")
        let groups = ["1": a, "2": a, "3": b, "4": b]
        XCTAssertEqual(ReviewSelection.entireGroups(in: groups, submitting: ["1", "2", "3", "4"]), ["a", "b"])
        XCTAssertEqual(ReviewSelection.entireGroups(in: groups, submitting: ["3", "4", "1", "other"]), ["b"])
        XCTAssertTrue(ReviewSelection.entireGroups(in: groups, submitting: ["1", "3"]).isEmpty)
    }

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

    func testPhotoDateShortcutsUseCompleteCalendarDays() throws {
        func day(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.startOfDay(for: date(year, month, day)) }
        let dst = date(2026, 3, 10)
        let week = try XCTUnwrap(PhotoDateShortcut.lastWeek.dates(at: dst, calendar: calendar))
        XCTAssertEqual(week, day(2026, 3, 4)...day(2026, 3, 10))
        let bounds = PhotoScope.DateBounds(startDate: week.lowerBound, endDate: week.upperBound, calendar: calendar)
        XCTAssertTrue(bounds.contains(day(2026, 3, 11).addingTimeInterval(-1)))
        XCTAssertFalse(bounds.contains(day(2026, 3, 11)))
        XCTAssertFalse(bounds.contains(nil))
        XCTAssertEqual(PhotoDateShortcut.lastThirtyDays.dates(at: date(2026, 11, 3), calendar: calendar),
                       day(2026, 10, 5)...day(2026, 11, 3))
        XCTAssertEqual(PhotoDateShortcut.lastMonth.dates(at: date(2024, 3, 31), calendar: calendar),
                       day(2024, 2, 1)...day(2024, 2, 29))
        XCTAssertEqual(PhotoDateShortcut.thisMonth.dates(at: date(2026, 12, 15), calendar: calendar),
                       day(2026, 12, 1)...day(2026, 12, 31))
        XCTAssertEqual(PhotoDateShortcut.lastYear.dates(at: date(2025, 1, 1), calendar: calendar),
                       day(2024, 1, 1)...day(2024, 12, 31))
        XCTAssertEqual(PhotoDateShortcut.thisYear.dates(at: date(2024, 2, 29), calendar: calendar),
                       day(2024, 1, 1)...day(2024, 12, 31))
    }

    func testScopeCoverUsesFilteredVisiblePhotosOnly() throws {
        var photos = photos(18)
        photos[0].createdAt = date(2021, 1, 3)
        for index in 0...5 { photos[index].isScreenshot = true }
        let groups = [group("single", ["p0", "p1", "p2"], kind: .duplicate),
                      group("match", ["p0", "p1", "p4", "p5", "p6", "p7"])]
        let input = ScopePreviewInput(photos: photos, groups: groups, source: .demo,
            protection: PhotoProtection(records: [ProtectedPhoto(source: .demo, photo: photos[1])]),
            origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex(),
            localOriginals: [:], history: OrganizeHistory(), pendingReviews: [])
        let scope = PhotoScope(startDate: date(2026, 1, 1))
        let summary = try XCTUnwrap(input.summarize(scope: scope, preset: .custom, seed: 1, calendar: calendar))
        XCTAssertEqual(summary.covers[.screenshots], ["p2", "p3"])
        XCTAssertEqual(summary.covers[.similar], ["p4", "p5", "p6"])
        XCTAssertEqual(summary.covers[.all]?.count, 3)
        XCTAssertEqual(summary.categoryCounts[.similar], 1)
        XCTAssertNil(summary.covers[.duplicates])
        XCTAssertEqual(summary.categoryCounts[.duplicates], 0)
        XCTAssertTrue(Set(summary.covers.values.flatMap { $0 }).isDisjoint(with: ["p0", "p1"]))
        let empty = try XCTUnwrap(input.summarize(scope: PhotoScope(startDate: date(2028, 1, 1)),
                                                   preset: .custom, seed: 1, calendar: calendar))
        XCTAssertTrue(empty.covers.isEmpty)
    }

    func testDayContextHonorsCalendarProtectionAndScopeWithoutExpandingGroups() throws {
        let start = calendar.startOfDay(for: date(2026, 3, 8)) // DST change, 23 hours
        let end = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        let first = PhotoItem(id: "first", createdAt: start, isScreenshot: true)
        let last = PhotoItem(id: "last", createdAt: end.addingTimeInterval(-1), isScreenshot: true)
        let hidden = PhotoItem(id: "hidden", createdAt: start, isScreenshot: true)
        let other = PhotoItem(id: "other", createdAt: start.addingTimeInterval(1))
        let catalog = PhotoCatalog(photos: [last, hidden, first, other, PhotoItem(id: "next", createdAt: end),
                                            PhotoItem(id: "prev", createdAt: start.addingTimeInterval(-1)), PhotoItem(id: "unknown")],
            source: .demo, protection: PhotoProtection(records: [ProtectedPhoto(source: .demo, photo: hidden)]),
            origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex())
        XCTAssertEqual(catalog.dayContext(for: first, session: nil, calendar: calendar).map(\.id), ["first", "other", "last"])
        var session = OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(category: .screenshots), photoIDs: ["first"])
        session.roundPreset = .randomTwenty
        XCTAssertEqual(catalog.dayContext(for: first, session: session, calendar: calendar).map(\.id), ["first", "last"])
        session.scope.category = .similar
        XCTAssertEqual(catalog.dayContext(for: first, session: session, calendar: calendar).map(\.id), ["first"])
        session.deletedIDs.insert(first.id)
        XCTAssertTrue(catalog.dayContext(for: first, session: session, calendar: calendar).isEmpty)
        XCTAssertTrue(catalog.dayContext(for: hidden, session: nil, calendar: calendar).isEmpty)
    }

    func testSimilarSelectionKeepsUnmarkedPhotosAndPreservesEarlierReview() throws {
        let members = photos(5)
        let ids = members.map(\.id)
        let group = group("g", ids)
        var session = OrganizeSession(source: .demo, mode: .batch, scope: PhotoScope(category: .similar), photoIDs: ids)
        // An old keep-only draft, including a deselected keep, must not mark any photos for deletion.
        let oldDraft = Data(#"{"choices":{"p0":true,"p1":false},"skipped":true}"#.utf8)
        var draft = try JSONDecoder().decode(SimilarGroupDraft.self, from: oldDraft)
        session.similarDrafts = [group.id: draft]
        session.decisions["p4"] = .delete
        session.inheritedPendingIDs = ["p4"]
        let epoch = UUID()
        func selection() -> SimilarGroupSelection {
            SimilarGroupSelection(group: group, members: members, session: session,
                                  readable: ["p0", "p1", "p4"], unavailable: ["p3"],
                                  undeletable: [], previewEpoch: epoch)
        }

        XCTAssertEqual(selection().plan(.saveChoices).decisions, ["p0": .keep, "p1": .keep, "p2": .keep, "p3": .later])
        draft.setDecision(.delete, for: "p1")
        draft.setDecision(.delete, for: "p3")
        session.similarDrafts?[group.id] = draft
        let plan = selection().plan(.saveChoices)
        XCTAssertEqual(plan.decisions, ["p0": .keep, "p1": .delete, "p2": .keep, "p3": .later])
        session.setDecisions(plan.decisions.mapValues(Optional.some), adoptingInherited: true)
        XCTAssertEqual(session.similarReviewIDs, ["p1"])
        XCTAssertEqual(selection().plan(.keepAll).keepCount, 5)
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

    func testRecentViewingLowersRandomFrequencyAndShortensSmallRounds() throws {
        let now = Date()
        let items = photos(80)
        let recentIDs = Set(items.prefix(40).map(\.id))
        let viewed = Dictionary(uniqueKeysWithValues: recentIDs.map { ($0, now) })
        let sampled = (0..<80).flatMap { seed in
            RoundPlanner.plan(photos: items, groups: [], scope: PhotoScope(), preset: .randomTwenty,
                              handled: [], seed: UInt64(seed), now: now, viewed: viewed).photoIDs
        }
        let repeats = sampled.filter(recentIDs.contains).count
        XCTAssertGreaterThan(repeats, 0)
        XCTAssertLessThan(repeats, sampled.count / 3)
        let small = Array(items[35..<45])
        let plan = RoundPlanner.plan(photos: small, groups: [], scope: PhotoScope(), preset: .randomTwenty,
                                     handled: [], seed: 4, now: now, viewed: viewed)
        XCTAssertEqual(Set(plan.photoIDs), Set(small.suffix(5).map(\.id)))
        var history = OrganizeHistory()
        history.recordView(items[0].id, source: .system, at: now)
        let restored = try JSONDecoder().decode(OrganizeHistory.self, from: JSONEncoder().encode(history))
        XCTAssertTrue(restored.recentViews(for: .demo).isEmpty)
        XCTAssertEqual(restored.recentViews(for: .system)[items[0].id], now)
        XCTAssertTrue(restored.ids(for: .system).isEmpty)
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

    func testExplicitDateOrderIsStableAndPersistsWithoutChangingRandomSampling() throws {
        let older = Date(timeIntervalSince1970: 5)
        let recent = Date(timeIntervalSince1970: 8)
        var items = [PhotoItem(id: "a"), PhotoItem(id: "b", createdAt: recent),
                     PhotoItem(id: "c", createdAt: older), PhotoItem(id: "d", createdAt: older),
                     PhotoItem(id: "e")]
        items[1].isOriginalAvailableLocally = true
        func plan(_ order: PhotoDateOrder?, preset: RoundPreset = .custom, handled: Set<String> = []) -> RoundPlan {
            RoundPlanner.plan(photos: items, groups: [], scope: PhotoScope(dateOrder: order),
                              preset: preset, handled: handled, seed: 304)
        }
        XCTAssertEqual(plan(nil).photoIDs, ["b", "a", "c", "d", "e"])
        XCTAssertEqual(plan(.oldestFirst).photoIDs, ["c", "d", "b", "a", "e"])
        XCTAssertEqual(plan(.newestFirst).photoIDs, ["b", "c", "d", "a", "e"])
        XCTAssertEqual(plan(.oldestFirst, preset: .unreviewed, handled: ["c"]).photoIDs, ["d", "b", "a", "e"])
        XCTAssertEqual(plan(.oldestFirst, preset: .randomTwenty).photoIDs, plan(nil, preset: .randomTwenty).photoIDs)
        let saved = SavedRound(source: .demo, title: "test", scope: PhotoScope(dateOrder: .oldestFirst), preset: .custom)
        let roundTrip = try JSONDecoder().decode(SavedRound.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(roundTrip.scope.dateOrder, .oldestFirst)
        let legacy = try JSONDecoder().decode(PhotoScope.self, from: Data(#"{"category":"all"}"#.utf8))
        XCTAssertNil(legacy.dateOrder)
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

    func testSwipeCountMatchesAvailableCardsAfterApplyingPlaceCameraAndContentFilters() throws {
        let city = PhotoPlace(names: [PlaceName(level: .city, name: "上海")])
        let camera = CameraMetadata(status: .identified, make: "Apple", model: "iPhone")
        let content = PhotoContentClassification(hasPeople: false, tags: [.food])
        var items = (0..<7).map {
            PhotoItem(id: "p\($0)", camera: camera, place: city, contentClassification: content)
        }
        items[0].place = nil
        items[1].camera = nil
        items[2].contentClassification = nil
        let protection = PhotoProtection(records: [ProtectedPhoto(source: .demo, photo: items[3])])
        let pending = [
            PendingReview(source: .demo, photo: items[4], intent: .later, reason: .needsPreview),
            PendingReview(source: .demo, photo: items[5], intent: .delete, reason: .marked)
        ]
        let input = ScopePreviewInput(photos: items, groups: [], source: .demo, protection: protection,
            origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex(),
            localOriginals: [:], history: OrganizeHistory(), pendingReviews: pending)
        let scope = PhotoScope(category: .food, cameraKeys: [camera.key], place: PhotoPlaceScope(query: "上海"))
        let preview = try XCTUnwrap(input.summarize(scope: scope, preset: .custom, seed: 0))
        XCTAssertEqual(preview.photoCount, 3)
        XCTAssertEqual(preview.swipeCount, 1)
        let plan = RoundPlanner.plan(photos: protection.excluding(items, source: .demo), groups: [], scope: scope,
                                     preset: .custom, handled: [], seed: 0)
        let prefilled = RoundPlanner.initialDecisions(for: plan.photoIDs, category: .food, preset: .custom,
                                                      history: input.history, source: .demo, pendingReviews: pending)
        XCTAssertEqual(plan.photoIDs.filter { prefilled[$0] == nil }, ["p6"])
    }

    func testLegacyBatchSessionUsesOnlySavedDecisionsForSwipeProgress() throws {
        var old = OrganizeSession(source: .demo, mode: .batch, scope: PhotoScope(category: .similar),
                                  photoIDs: ["a", "b", "c", "d"])
        old.similarDrafts = ["group": SimilarGroupDraft(decisions: ["d": .delete], skipped: true)]
        old.decisions = ["a": .delete, "b": .later, "c": .keep]
        old.inheritedPendingIDs = ["a"]
        old.historyBaseline = ["b": PhotoHistoryRecord(source: .demo, photo: PhotoItem(id: "b"),
                                                       status: .later, updatedAt: date())]
        var restored = try JSONDecoder().decode(OrganizeSession.self, from: JSONEncoder().encode(old))
        restored.resumeSwiping()
        XCTAssertEqual(restored.mode, .swipe)
        XCTAssertEqual(restored.swipeProgress.total, 2)
        XCTAssertEqual(restored.swipeProgress.seen, 1)
        XCTAssertEqual(restored.swipeKeepCount, 1)
        XCTAssertEqual(restored.firstUndecidedID, "d")
        restored.setDecision(.keep, for: ["d"])
        XCTAssertEqual(restored.swipeProgress.seen, 2)
        XCTAssertEqual(restored.homeDisposition, .hidden)
        XCTAssertEqual(restored.swipeKeepCount, 2)
        restored.undo()
        XCTAssertEqual(restored.swipeProgress.seen, 1)
        restored.excludeFromCleaning(["d"])
        XCTAssertEqual(restored.swipeProgress.seen, 2)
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
        XCTAssertEqual(month.coverID, items[0].id)
        XCTAssertEqual(months.last?.total, 1)
        XCTAssertNil(months.last?.start)
    }

    func testOnlyUnreviewedHonorsAFixedMonthAndReusesComparisonContext() throws {
        var items = photos(7)
        items[0].createdAt = date(2026, 10, 30)
        items[6].createdAt = date(2026, 12, 1)
        var history = OrganizeHistory()
        history.set(.keep, photo: items[1], source: .demo)
        history.set(.keep, photo: items[2], source: .demo)
        history.set(.later, photo: items[3], source: .demo)
        let pending = PendingReview(source: .demo, photo: items[3], intent: .later, reason: .needsPreview)
        let input = ScopePreviewInput(photos: items, groups: [group("street", ["p0", "p2", "p4"])],
            source: .demo, protection: PhotoProtection(), origins: PhotoOriginIndex(), places: PhotoPlaceIndex(),
            contentIndex: PhotoContentIndex(), localOriginals: [:], history: history, pendingReviews: [pending])
        let scope = RoundPlanner.monthScope(PhotoScope(), now: date(), calendar: calendar)
        let request = SavedRound(source: .demo, title: "", scope: scope, preset: .unreviewed)
        let laterMonth = date(2027, 1, 25)
        let plan = try XCTUnwrap(input.makeRound(request, seed: 0, now: laterMonth, calendar: calendar))
        XCTAssertEqual(plan.photoIDs, ["p2", "p4", "p5"])
        XCTAssertEqual(plan.newCount, 2)
        XCTAssertEqual(plan.groups.first?.memberIDs, ["p2", "p4"])
        let summary = try XCTUnwrap(input.summarize(scope: scope, preset: .unreviewed, seed: 0,
                                                  now: laterMonth, calendar: calendar))
        XCTAssertEqual(summary.swipeCount, 2)
        let initial = RoundPlanner.initialDecisions(for: plan.photoIDs, category: .all, preset: .unreviewed,
                                                   history: history, source: .demo, pendingReviews: [pending])
        XCTAssertEqual(initial, ["p2": .keep])
        let saved = try JSONDecoder().decode(SavedRound.self, from: JSONEncoder().encode(request))
        XCTAssertEqual(request, saved)
    }

    func testMonthCoversExcludeProtectedRemovedAndDeferredItems() {
        let items = photos(5)
        var history = OrganizeHistory()
        history.set(.later, photo: items[0], source: .demo)
        history.set(.pendingDeletion, photo: items[1], source: .demo)
        history.set(.deleted, photo: items[2], source: .demo)
        let protection = PhotoProtection(records: [ProtectedPhoto(source: .demo, photo: items[3])])
        let metrics = HomeMetricsSnapshot.compute(photos: items, groups: [], source: .demo,
                                                  protection: protection, history: history, pendingReviews: [])
        XCTAssertEqual(metrics.months.first?.coverID, "p4")
        history.set(.later, photo: items[4], source: .demo)
        XCTAssertNil(history.months(photos: Array(items.suffix(1)), source: .demo, calendar: calendar).first?.coverID)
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
import Metal

@MainActor
final class SmallRoundStoreTests: XCTestCase {
    func testThrowbackRefreshesAtMidnightWithoutChangingActiveRound() throws {
        try withStore { store, _ in
            let calendar = Calendar.current
            func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
                try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
            }
            store.photos = [PhotoItem(id: "before", createdAt: try day(2024, 12, 31)),
                            PhotoItem(id: "after", createdAt: try day(2025, 1, 1))]
            store.refreshLibraryDay(now: try day(2025, 12, 31))
            XCTAssertEqual(store.memoryThrowback?.photos.map(\.id), ["before"])
            XCTAssertTrue(store.startSession(scope: PhotoScope()))
            let ids = store.session?.photoIDs
            let revision = store.scopeRevision
            store.refreshLibraryDay(now: try day(2025, 12, 31).addingTimeInterval(3600))
            XCTAssertEqual(store.scopeRevision, revision)
            store.refreshLibraryDay(now: try day(2026, 1, 1))
            XCTAssertEqual(store.memoryThrowback?.photos.map(\.id), ["after"])
            XCTAssertEqual(store.session?.photoIDs, ids)
        }
    }

    func testMosaicSamplesOnlyConfirmedIDsInReviewOrder() {
        let records = (0..<40).map {
            PendingReview(source: .demo, photo: PhotoItem(id: String($0)), intent: .delete, reason: .marked)
        }
        XCTAssertTrue(DeletionMosaic.sample(records: records, selected: []).isEmpty)
        XCTAssertEqual(DeletionMosaic.sample(records: records, selected: ["17"]).map(\.id), ["17"])
        let ids = Set(stride(from: 1, to: 40, by: 2).map(String.init))
        let samples = DeletionMosaic.sample(records: records, selected: ids).map(\.id)
        XCTAssertEqual(samples, ["1", "5", "9", "15", "19", "23", "29", "33", "39"])
    }

    func testDeletionTransitionRequiresSuccessAndDoesNotReplayAfterSkip() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("state.json"), startServices: false)
        store.switchToDemo()
        let transition = DeletionTransition()
        let photos = Array(store.photos.prefix(5))
        transition.prepare(photos: photos, store: store)
        await transition.preparation?.value
        XCTAssertEqual(transition.image?.width, 384)
        XCTAssertEqual(transition.phase, .review)
        if MTLCreateSystemDefaultDevice() != nil { XCTAssertNotNil(transition.frame) }
        XCTAssertTrue(transition.begin())
        XCTAssertFalse(transition.begin(), "A second tap cannot start another transaction")
        transition.resolve(success: false)
        XCTAssertEqual(transition.phase, .review)
        XCTAssertNil(transition.image)
        XCTAssertNil(transition.frame)

        transition.prepare(photos: photos, store: store)
        await transition.preparation?.value
        XCTAssertTrue(transition.begin())
        transition.resolve(success: true)
        XCTAssertEqual(transition.phase, .dissolving)
        XCTAssertFalse(transition.begin())
        transition.discardPreview()
        transition.resolve(success: true)
        XCTAssertEqual(transition.phase, .review)
        XCTAssertNil(transition.frame)
        XCTAssertNil(transition.image)
        XCTAssertTrue(store.removedDemoIDs.isEmpty, "Animation must not mutate the library")
    }

    func testDeletionTransitionSkipsWithoutPreviewAndHonorsBackgroundInterruption() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("state.json"), startServices: false)
        store.switchToDemo()
        let transition = DeletionTransition()
        // Reduce Motion bypasses preparation entirely.
        XCTAssertTrue(transition.begin())
        transition.resolve(success: true)
        XCTAssertEqual(transition.phase, .review)
        transition.prepare(photos: store.photos, store: store)
        let lateTask = transition.preparation
        XCTAssertTrue(transition.begin())
        transition.discardPreview()
        await lateTask?.value
        XCTAssertEqual(transition.phase, .submitting)
        XCTAssertNil(transition.image)
        XCTAssertNil(transition.frame)
        transition.resolve(success: true)
        XCTAssertEqual(transition.phase, .review)
    }

    func testUndeletableCardCanOnlyBeKeptOrDeferred() throws {
        try withStore { store, _ in
            XCTAssertTrue(store.startSession(scope: PhotoScope(category: .screenshots)))
            let first = try XCTUnwrap(store.homeSwipeIDs().first)
            store.undeletableIDs = [first]
            store.decideFromHome(.delete, photoID: first, source: .demo, sessionID: store.session?.id)
            XCTAssertTrue(store.swipeReviewIDs.isEmpty)
            XCTAssertEqual(store.homeSwipeIDs().first, first)
            XCTAssertEqual(store.session?.swipeProgress.seen, 0)
            store.decideFromHome(.keep, photoID: first, source: .demo, sessionID: store.session?.id)
            XCTAssertEqual(store.session?.swipeProgress.seen, 1)
            XCTAssertNotEqual(store.homeSwipeIDs().first, first)
        }
    }

    func testSwipeHomeOnlyStartsOnDecisionAndContinuesPastTwenty() throws {
        try withStore { store, url in
            let photos = (0..<23).map { PhotoItem(id: "screenshot-\($0)", isScreenshot: true) }
            store.photos = photos
            XCTAssertTrue(store.protect(photos[0]))
            XCTAssertEqual(store.homeSwipeIDs(), ["screenshot-1", "screenshot-2"])
            XCTAssertNil(store.session)
            for item in photos[1...20] {
                store.decideFromHome(.delete, photoID: item.id, source: .demo, sessionID: store.session?.id)
            }
            let previousRound = store.session?.id
            XCTAssertEqual(store.homeSwipeIDs(), ["screenshot-21", "screenshot-22"])
            store.decideFromHome(.keep, photoID: "screenshot-21", source: .demo, sessionID: previousRound)
            XCTAssertNotEqual(store.session?.id, previousRound)
            store.decideFromHome(.delete, photoID: "screenshot-22", source: .demo, sessionID: previousRound)
            XCTAssertNil(store.decision("screenshot-22"), "An animation from the old round cannot mark a new card")
            let restored = AppStore(snapshotURL: url, startServices: false)
            restored.photos = photos
            XCTAssertEqual(restored.pendingReviews.count, 20)
            XCTAssertEqual(restored.swipeReviewIDs, Set(photos[1...20].map(\.id)))
            XCTAssertFalse(restored.finishSwipeRun(), "A page boundary must never discard unresolved choices")
            XCTAssertEqual(restored.homeSwipeIDs(), ["screenshot-22"])
            restored.undo()
            XCTAssertEqual(restored.homeSwipeIDs(), ["screenshot-21", "screenshot-22"])
        }
    }

    func testDoneExcludesPriorTasksAndPreservesUnseenCards() throws {
        try withStore { store, url in
            let photos = store.photos
            XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
            store.decide(.delete, ids: [photos[0].id])
            store.decide(.later, ids: [photos[1].id])
            XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
            store.decide(.delete, ids: [photos[2].id])
            let advanced = store.session?.id
            XCTAssertEqual(store.swipeReviewIDs, [photos[2].id])
            XCTAssertFalse(store.finishSwipeRun())
            XCTAssertTrue(store.protect(photos[2]))
            XCTAssertTrue(store.swipeReviewIDs.isEmpty)
            XCTAssertTrue(store.finishSwipeRun())
            XCTAssertEqual(store.session?.id, advanced)
            XCTAssertEqual(store.pendingReviews.map(\.photo.id), [photos[0].id, photos[1].id])
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertTrue(restored.isProtected(photos[2].id))
            XCTAssertFalse(restored.roundPlan(scope: PhotoScope(), preset: .randomTwenty).photoIDs.contains(photos[2].id))
            XCTAssertEqual(restored.homeSwipeIDs(), photos[3...4].map(\.id))
            XCTAssertNil(restored.history.record(photos[3].id, source: .demo))
        }
    }

    func testClosingImplicitSwipePreservesKeepsAndRollsBackIfSavingFails() throws {
        try withStore { store, url in
            let first = try XCTUnwrap(store.homeSwipeIDs().first)
            store.decideFromHome(.keep, photoID: first, source: .demo, sessionID: nil)
            let seen = try XCTUnwrap(store.session?.id)
            let unseen = store.homeSwipeIDs()
            try FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            XCTAssertFalse(store.finishSwipeRun())
            XCTAssertEqual(store.session?.id, seen)
            try FileManager.default.removeItem(at: url)
            XCTAssertTrue(store.finishSwipeRun())
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertNil(restored.session)
            XCTAssertEqual(restored.homeSwipeIDs(), unseen)
            XCTAssertEqual(restored.history.record(first, source: .demo)?.status, .keep)
        }
    }

    func testLegacyComparisonDraftDoesNotReserveOrDecideCardsOnRelaunch() throws {
        try withStore { store, url in
            XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .similar)))
            XCTAssertEqual(store.session?.mode, .swipe)
            let group = try XCTUnwrap(store.sessionGroups.first)
            let draft = SimilarGroupDraft(decisions: [group.memberIDs[0]: .delete], skipped: true)
            store.session?.mode = .batch
            store.session?.initialSwipeCount = nil
            store.session?.similarDrafts = [group.id: draft]
            XCTAssertTrue(store.save())
            let sessionID = store.session?.id
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertEqual(restored.session?.id, sessionID)
            XCTAssertEqual(restored.session?.mode, .swipe)
            XCTAssertEqual(restored.homeSwipeIDs(limit: 20), store.session?.photoIDs)
            XCTAssertTrue(restored.pendingReviews.isEmpty)
            for id in restored.homeSwipeIDs(limit: 20) {
                restored.decideFromHome(.keep, photoID: id, source: .demo, sessionID: sessionID)
            }
            XCTAssertEqual(restored.session?.similarDrafts?[group.id], draft)
            XCTAssertTrue(restored.homeSwipeIDs().isEmpty)
            XCTAssertTrue(restored.pendingReviews.isEmpty)
            XCTAssertEqual(restored.session?.homeDisposition, .hidden)
        }
    }

    func testFilteredPoolStopsAfterLastSwipeUntilExplicitFinish() throws {
        try withStore { store, url in
            let scope = PhotoScope(category: .screenshots)
            XCTAssertTrue(store.startSession(scope: scope))
            let ids = store.homeSwipeIDs(limit: 10)
            XCTAssertEqual(ids, store.photos.filter(\.isScreenshot).map(\.id))
            let sessionID = store.session?.id
            let outside = try XCTUnwrap(store.photos.first { !$0.isScreenshot })
            store.decideFromHome(.delete, photoID: outside.id, source: .demo, sessionID: sessionID)
            XCTAssertTrue(store.pendingReviews.isEmpty)
            for id in ids {
                store.decideFromHome(.keep, photoID: id, source: .demo, sessionID: sessionID)
            }
            XCTAssertTrue(store.homeSwipeIDs().isEmpty)
            XCTAssertEqual(store.session?.swipeProgress.seen, ids.count)
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertTrue(restored.homeSwipeIDs().isEmpty)
            restored.undo()
            XCTAssertEqual(restored.homeSwipeIDs(), Array(ids.suffix(1)))
            XCTAssertTrue(restored.finishSwipeRun())
            XCTAssertEqual(restored.session?.id, sessionID)
            restored.decideFromHome(.keep, photoID: try XCTUnwrap(ids.last), source: .demo, sessionID: sessionID)
            XCTAssertTrue(restored.finishSwipeRun())
            XCTAssertNil(restored.session)
            XCTAssertEqual(restored.finishedKeeps, ids)
            XCTAssertEqual(restored.homeSwipeIDs().first, outside.id)
            XCTAssertTrue(restored.finishSwipeRun())
            XCTAssertEqual(restored.finishedKeeps, [], "A new empty round must not show earlier highlights")
        }
    }

    func testNoAvailableCardsDoesNotReplaceCurrentPoolAndPriorDecisionsAreExcluded() throws {
        try withStore { store, url in
            let scope = PhotoScope(category: .screenshots)
            XCTAssertTrue(store.startSession(scope: scope))
            let ids = store.homeSwipeIDs()
            XCTAssertEqual(ids.count, 2)
            store.decideFromHome(.later, photoID: ids[0], source: .demo, sessionID: store.session?.id)
            store.decideFromHome(.delete, photoID: ids[1], source: .demo, sessionID: store.session?.id)
            let original = store.session?.id
            let preview = try XCTUnwrap(store.scopePreviewInput(preset: .custom)
                .summarize(scope: scope, preset: .custom, seed: 0))
            XCTAssertEqual(preview.swipeCount, 0)
            XCTAssertFalse(store.startSession(scope: scope))
            XCTAssertEqual(store.session?.id, original)
            XCTAssertEqual(store.swipeReviewIDs, [ids[1]])
            XCTAssertTrue(store.startSession(scope: PhotoScope()))
            XCTAssertEqual(store.session?.swipeProgress.total, store.photos.count - ids.count)
            XCTAssertEqual(store.session?.swipeProgress.seen, 0)
            XCTAssertTrue(store.resolveReview(ids[0], decision: .delete))
            XCTAssertTrue(store.swipeReviewIDs.isEmpty)
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertTrue(restored.swipeReviewIDs.isEmpty)
            XCTAssertEqual(Set(restored.pendingReviews.map(\.photo.id)), Set(ids))
            XCTAssertTrue(Set(restored.homeSwipeIDs(limit: 30)).isDisjoint(with: ids))
        }
    }

    func testPoolEndsAfterConfirmedDeletionWithoutFallingIntoTheLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        let camera = try XCTUnwrap(store.photo("demo-8")?.camera)
        let scope = PhotoScope(category: .food, cameraKeys: [camera.key], place: PhotoPlaceScope(query: "上海"))
        XCTAssertTrue(store.startSession(scope: scope))
        XCTAssertEqual(store.homeSwipeIDs(), ["demo-8"])
        store.decideFromHome(.delete, photoID: "demo-8", source: .demo, sessionID: store.session?.id)
        XCTAssertFalse(store.finishSwipeRun())
        let confirmed = await store.commitDeletion(ids: store.swipeReviewIDs)
        XCTAssertTrue(confirmed)
        XCTAssertTrue(store.homeSwipeIDs().isEmpty)
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertTrue(restored.homeSwipeIDs().isEmpty)
        XCTAssertEqual(restored.session?.swipeProgress.seen, 1)
        XCTAssertEqual(restored.removedDemoIDs, ["demo-8"])
        XCTAssertTrue(restored.finishSwipeRun())
        XCTAssertFalse(restored.homeSwipeIDs().isEmpty)
    }

    func testFeaturedRoundKeepsCoverOrderAndRechecksEligibility() throws {
        try withStore { store, _ in
            let now = Date()
            let photos = (0..<6).map { PhotoItem(id: "card-\($0)", createdAt: now, isScreenshot: $0 == 5) }
            store.photos = photos
            store.history.set(.keep, photo: photos[1], source: .demo)
            XCTAssertTrue(store.protect(photos[3]))
            let card = store.homeMetrics.featuredPhotos
            XCTAssertEqual(card.map(\.id), ["card-0", "card-2", "card-4"])
            XCTAssertTrue(store.startFeaturedSession(card))
            XCTAssertEqual(store.session?.isFeatured, true)
            XCTAssertEqual(store.session?.photoIDs, card.map(\.id))
            store.decide(.later, ids: ["card-2"])
            XCTAssertFalse(store.startFeaturedSession(card), "A stale cover must not silently open a different set")
            XCTAssertTrue(store.startFeaturedSession(store.homeMetrics.featuredPhotos))
            XCTAssertEqual(store.session?.photoIDs, ["card-0", "card-4"])
            XCTAssertEqual(store.pendingReviews.map { $0.photo.id }, ["card-2"])
        }
    }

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
            let restored = AppStore(snapshotURL: url, startServices: false)
            XCTAssertEqual(restored.session?.photoIDs, preview.photoIDs)
            XCTAssertEqual(restored.session?.mode, .swipe)
            XCTAssertEqual(restored.session?.swipeProgress.total, preview.newCount)
            XCTAssertEqual(restored.session?.swipeProgress.seen, 0)
            XCTAssertEqual(restored.session?.swipeKeepCount, 0)
            XCTAssertTrue(restored.revisitHistory("demo-3"))
            XCTAssertEqual(restored.session?.swipeProgress.total, preview.newCount + 1)
            XCTAssertEqual(restored.session?.swipeProgress.seen, 0)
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

    func testUnavailableDeferredPhotoCanBeUnlistedWithoutMakingADecision() throws {
        try withStore { store, url in
            XCTAssertTrue(store.startSession(scope: PhotoScope()))
            let original = store.photos
            let id = try XCTUnwrap(store.homeSwipeIDs().first)
            store.decide(.later, ids: [id])
            let record = try XCTUnwrap(store.pendingReviews.first)
            XCTAssertFalse(store.cancelUnavailableDeferral(record), "An accessible photo should be swiped")
            store.photos.removeAll { $0.id == id }
            XCTAssertTrue(store.cancelUnavailableDeferral(record))
            XCTAssertFalse(store.cancelUnavailableDeferral(record), "Ignore a stale row")
            XCTAssertNil(store.history.record(id, source: .demo))
            XCTAssertTrue(store.pendingReviews.isEmpty)
            XCTAssertTrue(store.swipeReviewIDs.isEmpty)
            let restored = AppStore(snapshotURL: url, startServices: false)
            restored.photos = original
            XCTAssertNil(restored.decision(id))
            XCTAssertTrue(restored.pendingReviews.isEmpty)
            XCTAssertEqual(restored.homeSwipeIDs().first, id)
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
        var outcomes: [Bool] = []
        await store.commitDeletion(ids: ["demo-1"]) { outcomes.append($0) }
        XCTAssertEqual(outcomes, [false])
        XCTAssertEqual(store.history.record("demo-1", source: .demo)?.status, .pendingDeletion)
        await store.commitDeletion(ids: ["demo-1"]) { success in
            outcomes.append(success)
            XCTAssertEqual(store.session?.lastDeletionSummary?.photoCount, 1)
            XCTAssertTrue(store.pendingReviews.isEmpty)
        }
        XCTAssertEqual(outcomes, [false, true])
        await store.commitDeletion(ids: ["demo-1"]) { outcomes.append($0) }
        XCTAssertEqual(outcomes, [false, true, false], "An already removed item cannot replay the animation")
        XCTAssertEqual(store.history.record("demo-1", source: .demo)?.status, .deleted)
        XCTAssertEqual(store.monthProgress.reduce(0) { $0 + $1.total }, 12)
        XCTAssertEqual(store.monthProgress.first?.deleted, 1)
    }
}
#endif
