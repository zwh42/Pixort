import Foundation
import XCTest
@testable import PhotoOrganize

final class DomainTests: XCTestCase {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(
        _ day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0,
        calendar: Calendar? = nil
    ) -> Date {
        date(2026, 9, day, hour: hour, minute: minute, second: second, calendar: calendar)
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0,
        calendar: Calendar? = nil
    ) -> Date {
        let calendar = calendar ?? utcCalendar
        return calendar.date(from: DateComponents(
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        ))!
    }

    private func photo(
        _ id: String,
        at date: Date? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil
    ) -> PhotoItem {
        PhotoItem(id: id, createdAt: date, latitude: latitude, longitude: longitude)
    }

    private func session(_ ids: [String] = ["a", "b", "c", "d"]) -> OrganizeSession {
        OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(), photoIDs: ids)
    }

    func testDateRangeIncludesBothCalendarDaysAndExcludesNextMidnight() {
        let scope = PhotoScope(startDate: date(1, hour: 15), endDate: date(3, hour: 9))

        XCTAssertTrue(scope.contains(photo("start", at: date(1)), groups: [], calendar: utcCalendar))
        XCTAssertTrue(scope.contains(photo("end", at: date(3, hour: 23, minute: 59, second: 59)), groups: [], calendar: utcCalendar))
        XCTAssertFalse(scope.contains(photo("before", at: date(2026, 8, 31, hour: 23, minute: 59, second: 59)), groups: [], calendar: utcCalendar))
        XCTAssertFalse(scope.contains(photo("after", at: date(4)), groups: [], calendar: utcCalendar))
        XCTAssertFalse(scope.contains(photo("unknown-date"), groups: [], calendar: utcCalendar))
    }

    func testEndDateUsesCalendarDayAcrossDaylightSavingChange() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let scope = PhotoScope(endDate: date(2026, 11, 1, calendar: calendar))

        XCTAssertTrue(scope.contains(
            photo("last-hour-of-25-hour-day", at: date(2026, 11, 1, hour: 23, minute: 30, calendar: calendar)),
            groups: [], calendar: calendar
        ))
        XCTAssertFalse(scope.contains(
            photo("following-day", at: date(2026, 11, 2, calendar: calendar)),
            groups: [], calendar: calendar
        ))
    }

    func testMissingDateIsAllowedWhenThereIsNoDateFilter() {
        XCTAssertTrue(PhotoScope().contains(photo("unknown-date"), groups: [], calendar: utcCalendar))
    }

    func testRadiusAndUnknownLocationRemainIndependentChoices() {
        var location = GeographicScope(latitude: 0, longitude: 0, radiusKM: 2)
        let center = photo("center", latitude: 0, longitude: 0)
        let nearby = photo("nearby", latitude: 0, longitude: 0.005)
        let outside = photo("outside", latitude: 0, longitude: 1)
        let unknown = photo("unknown")

        XCTAssertTrue(location.contains(center))
        XCTAssertTrue(location.contains(nearby))
        XCTAssertFalse(location.contains(outside))
        XCTAssertFalse(location.contains(unknown))

        location.includesUnknown = true
        XCTAssertTrue(location.contains(unknown))
        XCTAssertFalse(location.contains(outside), "Including unknown positions must not include known positions outside the radius.")
    }

    func testDateLocationAndCategoryAreAnIntersectionIncludingUnknownLocation() {
        let location = GeographicScope(latitude: 0, longitude: 0, radiusKM: 2, includesUnknown: true)
        let scope = PhotoScope(category: .screenshots, startDate: date(1), endDate: date(3), location: location)
        var inside = photo("inside", at: date(2), latitude: 0, longitude: 0)
        inside.isScreenshot = true
        var unknownLocation = photo("unknown-location", at: date(2))
        unknownLocation.isScreenshot = true
        var wrongDate = photo("wrong-date", at: date(4))
        wrongDate.isScreenshot = true
        var wrongLocation = photo("wrong-location", at: date(2), latitude: 0, longitude: 1)
        wrongLocation.isScreenshot = true
        let wrongCategory = photo("wrong-category", at: date(2), latitude: 0, longitude: 0)

        XCTAssertTrue(scope.contains(inside, groups: [], calendar: utcCalendar))
        XCTAssertTrue(scope.contains(unknownLocation, groups: [], calendar: utcCalendar))
        XCTAssertFalse(scope.contains(wrongDate, groups: [], calendar: utcCalendar))
        XCTAssertFalse(scope.contains(wrongLocation, groups: [], calendar: utcCalendar))
        XCTAssertFalse(scope.contains(wrongCategory, groups: [], calendar: utcCalendar))
    }

    func testGroupWithOnlyOneMemberInsideScopeIsNotShown() {
        let items = [
            photo("orphan", latitude: 0, longitude: 0),
            photo("outside", latitude: 0, longitude: 1),
            photo("pair-a", latitude: 0, longitude: 0),
            photo("pair-b", latitude: 0, longitude: 0.005),
            photo("similar-a", latitude: 0, longitude: 0),
            photo("similar-b", latitude: 0, longitude: 0)
        ]
        let groups = [
            PhotoGroup(id: "cross-boundary", kind: .duplicate, memberIDs: ["orphan", "outside"], suggestedKeepID: "outside", reason: "Higher resolution"),
            PhotoGroup(id: "inside-pair", kind: .duplicate, memberIDs: ["pair-a", "pair-b"], suggestedKeepID: "pair-a", reason: "Favorite"),
            PhotoGroup(id: "similar", kind: .similar, memberIDs: ["similar-a", "similar-b"], suggestedKeepID: "similar-a", reason: "Similar composition")
        ]
        let scope = PhotoScope(category: .duplicates, location: GeographicScope(latitude: 0, longitude: 0, radiusKM: 2))

        XCTAssertEqual(scope.filtered(items, groups: groups).map(\.id), ["pair-a", "pair-b"])

        var similarScope = scope
        similarScope.category = .similar
        XCTAssertEqual(similarScope.filtered(items, groups: groups).map(\.id), ["similar-a", "similar-b"])
    }

    func testMediaCategoriesCanOverlapWithoutChangingPhotoIdentity() {
        var live = photo("live")
        live.isLive = true
        let other = photo("other")
        let groups = [PhotoGroup(id: "similar", kind: .similar, memberIDs: ["live", "other"], suggestedKeepID: "live", reason: "Contains motion")]

        XCTAssertEqual(PhotoScope(category: .live).filtered([live, other], groups: groups).map(\.id), ["live"])
        XCTAssertEqual(PhotoScope(category: .similar).filtered([live, other], groups: groups).map(\.id), ["live", "other"])
        XCTAssertEqual(PhotoScope(category: .all).filtered([live, other], groups: groups).count, 2)
    }

    func testDecisionsCannotEscapeSessionScopeOrChangeDeletedAssets() {
        var task = session(["a", "b"])
        task.setDecision(.delete, for: ["a", "outside", "a"])
        XCTAssertEqual(task.pendingIDs, ["a"])
        XCTAssertNil(task.decisions["outside"])

        task.recordDeleted(["a"])
        task.setDecision(.keep, for: ["a", "outside", "b"])
        XCTAssertNil(task.decisions["a"])
        XCTAssertNil(task.decisions["outside"])
        XCTAssertEqual(task.decisions["b"], .keep)
        XCTAssertEqual(task.deletedIDs, Set(["a"]))
    }

    func testUndoRestoresAllPreviousChoicesInOneBatch() {
        var task = session()
        task.setDecision(.keep, for: ["a"])
        task.setDecision(.later, for: ["b"])
        task.setDecision(.delete, for: ["a", "b", "c", "c", "outside"])

        XCTAssertEqual(task.pendingIDs, ["a", "b", "c"])
        task.undo()

        XCTAssertEqual(task.decisions["a"], .keep)
        XCTAssertEqual(task.decisions["b"], .later)
        XCTAssertNil(task.decisions["c"])
        XCTAssertNil(task.decisions["outside"])
        XCTAssertTrue(task.pendingIDs.isEmpty)
        XCTAssertEqual(task.remainingIDs, ["c", "d"])
    }

    func testNoOpSelectionDoesNotConsumeUndoAndDeselectionIsUndoable() {
        var task = session(["a"])
        task.setDecision(.delete, for: ["a"])
        task.setDecision(.delete, for: ["a", "outside"])
        task.undo()
        XCTAssertNil(task.decisions["a"])

        task.setDecision(.delete, for: ["a"])
        task.setDecision(nil, for: ["a"])
        XCTAssertTrue(task.pendingIDs.isEmpty)
        task.undo()
        XCTAssertEqual(task.pendingIDs, ["a"])
    }

    func testDeletedResultsOnlyApplyToPendingAssetsAndDoNotDeleteOtherChoices() {
        var task = session(["pending-a", "pending-b", "keep", "later", "unreviewed"])
        task.setDecision(.delete, for: ["pending-a", "pending-b"])
        task.setDecision(.keep, for: ["keep"])
        task.setDecision(.later, for: ["later"])

        task.recordDeleted(["pending-a", "keep", "later", "unreviewed", "outside"])

        XCTAssertEqual(task.deletedIDs, Set(["pending-a"]))
        XCTAssertEqual(task.pendingIDs, ["pending-b"])
        XCTAssertEqual(task.decisions["keep"], .keep)
        XCTAssertEqual(task.laterIDs, ["later"])
        XCTAssertEqual(task.remainingIDs, ["unreviewed"])
        XCTAssertEqual(task.decidedCount, 3, "Only kept, pending-delete, and successfully deleted items count as decided.")
        task.undo()
        XCTAssertEqual(task.deletedIDs, Set(["pending-a"]), "Undo must never resurrect a successfully deleted item.")
    }

    func testExcludeDeletedFromOtherTasksRemovesCrossTaskDeletedGhostAssets() {
        var task = session(["keep", "later", "unreviewed", "other"])
        task.setDecision(.keep, for: ["keep"])
        task.setDecision(.later, for: ["later"])

        task.excludeDeletedFromOtherTasks(["later", "unreviewed", "outside"])

        XCTAssertEqual(task.deletedIDs, Set(["later", "unreviewed"]))
        XCTAssertNil(task.decisions["later"])
        XCTAssertEqual(task.decisions["keep"], .keep)
        XCTAssertEqual(task.remainingIDs, ["other"])
        XCTAssertTrue(task.laterIDs.isEmpty)
    }

    func testLaterIsNeitherUnreviewedNorACompletedDecision() {
        var task = session(["keep", "pending", "later", "unreviewed"])
        task.setDecision(.keep, for: ["keep"])
        task.setDecision(.delete, for: ["pending"])
        task.setDecision(.later, for: ["later"])

        XCTAssertEqual(task.decidedCount, 2)
        XCTAssertEqual(task.remainingIDs, ["unreviewed"])
        XCTAssertEqual(task.laterIDs, ["later"])
        XCTAssertEqual(task.pendingIDs, ["pending"])
    }

    func testCodableRoundTripPreservesScopeProgressAndUsableUndo() throws {
        let scope = PhotoScope(
            category: .similar,
            startDate: date(1),
            endDate: date(3),
            location: GeographicScope(latitude: 30.25, longitude: 120.15, radiusKM: 8, name: "西湖", includesUnknown: true)
        )
        var task = OrganizeSession(source: .system, mode: .swipe, scope: scope, photoIDs: ["a", "b", "c", "d", "e"])
        task.createdAt = date(4, hour: 12)
        task.setDecision(.delete, for: ["a"])
        task.recordDeleted(["a"])
        task.setDecision(.keep, for: ["b"])
        task.setDecision(.delete, for: ["c"])
        task.setDecision(.later, for: ["d"])
        task.mode = .batch
        task.lastResult = "有 1 项待重试"

        let data = try JSONEncoder().encode(task)
        var restored = try JSONDecoder().decode(OrganizeSession.self, from: data)

        XCTAssertEqual(restored.id, task.id)
        XCTAssertEqual(restored.source, .system)
        XCTAssertEqual(restored.mode, .batch)
        XCTAssertEqual(restored.scope, scope)
        XCTAssertEqual(restored.photoIDs, task.photoIDs)
        XCTAssertEqual(restored.createdAt, task.createdAt)
        XCTAssertEqual(restored.decisions, task.decisions)
        XCTAssertEqual(restored.deletedIDs, Set(["a"]))
        XCTAssertEqual(restored.lastResult, task.lastResult)
        XCTAssertEqual(restored.pendingIDs, ["c"])
        XCTAssertEqual(restored.laterIDs, ["d"])
        XCTAssertEqual(restored.remainingIDs, ["e"])

        restored.undo()
        XCTAssertNil(restored.decisions["d"])
        XCTAssertEqual(restored.decisions["b"], .keep)
        XCTAssertEqual(restored.pendingIDs, ["c"])
        XCTAssertEqual(restored.remainingIDs, ["d", "e"])
        XCTAssertEqual(restored.deletedIDs, Set(["a"]))
    }

    func testPhotoStorageEstimatorAndMemoryThrowback() {
        var shot = PhotoItem(id: "s", pixelWidth: 1170, pixelHeight: 2532, isScreenshot: true)
        var live = PhotoItem(id: "l", pixelWidth: 4032, pixelHeight: 3024, isLive: true)
        var video = PhotoItem(id: "v", pixelWidth: 1920, pixelHeight: 1080, isVideo: true)
        XCTAssertGreaterThan(PhotoStorageEstimator.estimatedBytes(for: shot), 100_000)
        XCTAssertGreaterThan(PhotoStorageEstimator.estimatedBytes(for: live), PhotoStorageEstimator.estimatedBytes(for: shot))
        XCTAssertGreaterThan(PhotoStorageEstimator.estimatedBytes(for: video), PhotoStorageEstimator.estimatedBytes(for: live))
        XCTAssertTrue(PhotoStorageEstimator.formatted(0) == "0 MB")
        XCTAssertFalse(PhotoStorageEstimator.formatted(52_000_000).isEmpty)

        // Throwback prefers exact calendar month/day from prior years and ignores already handled assets.
        let now = date(2026, 11, 26, hour: 12)
        shot.createdAt = date(2024, 11, 26, hour: 9)
        live.createdAt = date(2024, 11, 26, hour: 14)
        video.createdAt = date(2026, 11, 26, hour: 10) // same year should not qualify
        let throwback = PhotoJoyInsights.throwback(in: [shot, live, video], handled: [], now: now, calendar: utcCalendar)
        XCTAssertEqual(throwback?.yearsAgo, 2)
        XCTAssertEqual(throwback?.photos.map(\.id), ["s", "l"])
        let afterHandled = PhotoJoyInsights.throwback(in: [shot, live, video], handled: ["s", "l"], now: now, calendar: utcCalendar)
        XCTAssertNil(afterHandled)
    }

    func testMemoryThrowbackWindowCrossesMonthAndYearBoundaries() {
        func photo(_ id: String, _ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> PhotoItem {
            var item = PhotoItem(id: id)
            item.createdAt = date(year, month, day, hour: hour)
            return item
        }
        // January 2 reaches back to New Year's Eve, which belongs to the anniversary year after it.
        let newYear = PhotoJoyInsights.throwback(in: [
            photo("eve", 2019, 12, 31, hour: 20), photo("day", 2020, 1, 3, hour: 8),
            photo("too-far", 2019, 12, 27), photo("this-week", 2025, 12, 31)
        ], handled: [], now: date(2026, 1, 2, hour: 9), calendar: utcCalendar)
        XCTAssertEqual(newYear?.isExactDay, false)
        XCTAssertEqual(newYear?.yearsAgo, 6)
        XCTAssertEqual(newYear?.photos.map(\.id), ["eve", "day"])
        XCTAssertEqual(newYear?.scope.startDate, date(2019, 12, 31))
        XCTAssertEqual(newYear?.scope.endDate, date(2020, 1, 3))

        // December 1 reaches back into the last days of November.
        let monthEnd = PhotoJoyInsights.throwback(in: [
            photo("late", 2020, 11, 29, hour: 23), photo("early", 2020, 12, 3, hour: 7),
            photo("too-far", 2020, 11, 26)
        ], handled: [], now: date(2026, 12, 1), calendar: utcCalendar)
        XCTAssertEqual(monthEnd?.yearsAgo, 6)
        XCTAssertEqual(monthEnd?.photos.map(\.id), ["late", "early"])

        // Days just after a year end count for the year that ended, as same-month days do.
        let yearEnd = PhotoJoyInsights.throwback(in: [photo("dec", 2025, 12, 28), photo("jan", 2026, 1, 2)],
                                                 handled: [], now: date(2026, 12, 30), calendar: utcCalendar)
        XCTAssertEqual(yearEnd?.yearsAgo, 1)
        XCTAssertEqual(yearEnd?.photos.map(\.id), ["dec", "jan"])

        // February 26 is three days before March 1 only when February has 28 days.
        let february = PhotoJoyInsights.throwback(in: [photo("feb", 2019, 2, 26), photo("mar", 2019, 3, 3)],
                                                  handled: [], now: date(2026, 3, 1), calendar: utcCalendar)
        XCTAssertEqual(february?.photos.map(\.id), ["feb", "mar"])
        let leapFebruary = PhotoJoyInsights.throwback(in: [photo("feb", 2020, 2, 26), photo("mar", 2020, 3, 3)],
                                                      handled: [], now: date(2026, 3, 1), calendar: utcCalendar)
        XCTAssertNil(leapFebruary, "Four days apart; each photo is alone in its year")
    }

    func testCameraRecordsOfDepartedAssetsAreForgottenWhileLabelsStay() {
        var index = PhotoOriginIndex()
        var a = PhotoItem(id: "a")
        a.modifiedAt = Date(timeIntervalSince1970: 5)
        let b = PhotoItem(id: "b")
        index.record(CameraMetadata(status: .noMetadata), for: a, source: .system)
        index.record(CameraMetadata(status: .noMetadata), for: b, source: .demo)
        index.labels["system:a"] = [.wechat]
        index.retainCameras(for: [b], source: .system)
        XCTAssertNil(index.camera(for: a, source: .system), "A read cache must not outlive its asset")
        XCTAssertNotNil(index.camera(for: b, source: .demo), "Another source is not pruned")
        XCTAssertEqual(index.labels["system:a"], [.wechat], "Labels are the user's, not a cache")
        index.retainCameras(for: [], source: .system)
        XCTAssertNotNil(index.camera(for: b, source: .demo))
    }

    func testSwipeWindowSkipsDecidedPhotosAndStopsAtThreeUpcomingCards() {
        var task = session(["a", "b", "c", "d", "e", "f", "g", "h"])
        task.setDecision(.keep, for: ["a"])
        task.setDecision(.later, for: ["c"])
        task.setDecision(.delete, for: ["d"])
        let progress = task.progressSnapshot()
        XCTAssertEqual(task.firstUndecidedID, "b")
        XCTAssertEqual(progress.firstRemainingID, task.firstUndecidedID)
        XCTAssertEqual(progress.upcomingIDs, ["e", "f", "g"])
        XCTAssertEqual(progress.remainingCount, 5)
        task.recordDeleted(["d"])
        task.setDecision(.keep, for: ["b", "e", "f", "g"])
        XCTAssertEqual(task.firstUndecidedID, "h")
        XCTAssertTrue(task.progressSnapshot().upcomingIDs.isEmpty)
        task.undo()
        XCTAssertEqual(task.progressSnapshot().upcomingIDs, ["e", "f", "g"])
    }

    func testSessionProgressSnapshotAndHomeDispositionHideCompletedRounds() {
        var task = session(["a", "b", "c"])
        var snap = task.progressSnapshot()
        XCTAssertEqual(snap.remainingCount, 3)
        XCTAssertEqual(snap.firstRemainingID, "a")
        XCTAssertEqual(snap.secondRemainingID, "b")
        XCTAssertTrue(snap.hasThirdRemaining)
        XCTAssertEqual(task.homeDisposition, .resumeWorkspace(decided: 0, total: 3, remaining: 3))

        task.setDecision(.keep, for: ["a", "b"])
        task.setDecision(.delete, for: ["c"])
        snap = task.progressSnapshot()
        XCTAssertEqual(snap.decidedCount, 3)
        XCTAssertEqual(snap.keepCount, 2)
        XCTAssertEqual(snap.pendingCount, 1)
        XCTAssertEqual(snap.remainingCount, 0)
        XCTAssertTrue(snap.isComplete)
        XCTAssertEqual(task.homeDisposition, .reviewPending(count: 1, decided: 3, total: 3, groupsSimilar: false))

        task.setDecision(.keep, for: ["c"])
        XCTAssertEqual(task.homeDisposition, .hidden, "A completely kept round should not nag Home to resume")
    }

    func testHomeMetricsSnapshotComputesMonthsThrowbackAndGroupCountsInOnePass() {
        let now = date(2026, 9, 10, hour: 12)
        var shot = photo("shot", at: date(2026, 9, 5))
        shot.isScreenshot = true
        let normal = photo("normal", at: date(2026, 9, 6))
        let protected = photo("protected", at: date(2026, 9, 7))
        var protection = PhotoProtection()
        var session: OrganizeSession? = nil
        var queue = PendingReviewQueue()
        protection.protect(protected, source: .demo, session: &session, queue: &queue)
        XCTAssertTrue(protection.contains("protected", source: .demo))
        XCTAssertFalse(protection.contains("normal", source: .demo))

        let groups = [
            PhotoGroup(id: "d1", kind: .duplicate, memberIDs: ["shot", "normal"], suggestedKeepID: "normal", reason: ""),
            PhotoGroup(id: "s1", kind: .similar, memberIDs: ["shot", "normal"], suggestedKeepID: "normal", reason: "")
        ]
        var history = OrganizeHistory()
        history.set(.keep, photo: normal, source: .demo, now: now)
        let metrics = HomeMetricsSnapshot.compute(
            photos: [shot, normal, protected],
            groups: groups,
            source: .demo,
            protection: protection,
            history: history,
            pendingReviews: []
        )
        XCTAssertEqual(metrics.screenshotCount, 1)
        XCTAssertEqual(metrics.duplicateGroupCount, 1)
        XCTAssertEqual(metrics.similarGroupCount, 1)
        XCTAssertEqual(metrics.overview.totalPhotos, 2)
        XCTAssertEqual(metrics.overview.decidedCount, 1)
        XCTAssertTrue(metrics.featuredPhotos.isEmpty, "Handled photos, screenshots and protected photos belong outside the invitation")
    }
}
