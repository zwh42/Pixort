import XCTest
import Observation
@testable import PhotoOrganize

final class PhotoAnalysisTests: XCTestCase {
    func testZeroMatchesStillPersistsCompletedCoverage() throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let analysis = PhotoAnalysisSnapshot(photos: photos,
            result: AnalysisResult(groups: [], analyzedCount: 2, unavailableCount: 1), completed: true)
        let snapshot = AppSnapshot(source: .system, removedDemoIDs: [], groups: [], analysis: analysis)
        let restored = try JSONDecoder().decode(AppSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(restored.analysis, analysis)
        XCTAssertTrue(try XCTUnwrap(restored.analysis).matches(photos.reversed()))
        XCTAssertTrue(restored.analysis?.isComplete == true)
        XCTAssertEqual(restored.analysis?.unavailableCount, 1)
    }

    func testLegacySnapshotDoesNotInventCompletedAnalysis() throws {
        let json = Data(#"{"source":"system","removedDemoIDs":[],"groups":[]}"#.utf8)
        let snapshot = try JSONDecoder().decode(AppSnapshot.self, from: json)
        XCTAssertNil(snapshot.analysis)
        XCTAssertNil(snapshot.automaticAnalysisEnabled)
    }

    func testSignatureInvalidatesForLibraryAndAnalyzerInputs() {
        let photo = PhotoItem(id: "a", createdAt: Date(timeIntervalSince1970: 100), pixelWidth: 100, pixelHeight: 200)
        let analysis = PhotoAnalysisSnapshot(photos: [photo],
            result: AnalysisResult(groups: [], analyzedCount: 1, unavailableCount: 0), completed: true)
        var variants: [PhotoItem] = []
        var edited = photo; edited.modifiedAt = Date(timeIntervalSince1970: 101); variants.append(edited)
        var replaced = photo; replaced.id = "b"; variants.append(replaced)
        var favorite = photo; favorite.isFavorite = true; variants.append(favorite)
        var resized = photo; resized.pixelWidth = 200; variants.append(resized)
        var live = photo; live.isLive = true; variants.append(live)
        var screenshot = photo; screenshot.isScreenshot = true; variants.append(screenshot)
        var video = photo; video.isVideo = true; variants.append(video)
        var dated = photo; dated.createdAt = nil; variants.append(dated)
        for variant in variants {
            XCTAssertFalse(analysis.matches([variant]))
            XCTAssertFalse(PhotoAnalysisSnapshot.hasSameInputs([photo], [variant]))
        }
        XCTAssertFalse(PhotoAnalysisSnapshot.hasSameInputs([photo], []))
        XCTAssertFalse(PhotoAnalysisSnapshot.hasSameInputs([photo], [photo, PhotoItem(id: "new")]))
        XCTAssertFalse(analysis.matches([]))
        XCTAssertFalse(analysis.matches([photo, PhotoItem(id: "b")]))
        var enriched = photo
        enriched.latitude = 31; enriched.longitude = 121
        enriched.sourceTags = [.wechat]
        enriched.albums = [PhotoAlbum(id: "album", name: "Updated album")]
        enriched.isOriginalAvailableLocally = true
        XCTAssertTrue(PhotoAnalysisSnapshot.hasSameInputs([photo], [enriched]))
        XCTAssertTrue(PhotoAnalysisSnapshot.hasSameInputs([photo, PhotoItem(id: "b")], [PhotoItem(id: "b"), enriched]))
        XCTAssertTrue(analysis.matches([enriched]), "Unrelated metadata must not force another scan")
    }

    func testPausedOrPartialScanNeverRestoresAsComplete() {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let partial = AnalysisResult(groups: [], analyzedCount: 1, unavailableCount: 0)
        XCTAssertFalse(PhotoAnalysisSnapshot(photos: photos, result: partial, completed: true).isComplete)
        let full = AnalysisResult(groups: [], analyzedCount: 2, unavailableCount: 0)
        XCTAssertFalse(PhotoAnalysisSnapshot(photos: photos, result: full, completed: false).isComplete)
    }
}

#if canImport(UIKit)
@MainActor
final class PhotoAnalysisStoreTests: XCTestCase {
    func testOlderAnalysisWriteCannotOverwriteNewerUserSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let writer = AppSnapshotWriter(url: url)
        var session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ["a"])
        session.setDecision(.keep, for: ["a"])
        let new = AppSnapshot(source: .system, session: session, removedDemoIDs: [])
        let old = AppSnapshot(source: .system, removedDemoIDs: [])
        try writer.write(new, revision: 2)
        try writer.write(old, revision: 1)
        let saved = try JSONDecoder().decode(AppSnapshot.self, from: Data(contentsOf: url))
        XCTAssertEqual(saved.session?.decisions["a"], .keep)
    }

    func testAsyncLaunchRestoresWithoutRewritingSnapshotAndPreservesCorruptFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("state.json")
        var session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(), photoIDs: ["a", "b"])
        session.setDecision(.keep, for: ["a"])
        let snapshot = AppSnapshot(source: .system, session: session, removedDemoIDs: [],
            localOriginals: ["b": LocalOriginalRecord(modifiedAt: nil, available: true)])
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: url)
        let restored = await AppStore.restoredForLaunch(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.session?.decisions["a"], .keep)
        XCTAssertEqual(restored.localOriginals["b"]?.available, true)
        XCTAssertEqual(try Data(contentsOf: url), data)
        let corrupt = Data("incomplete snapshot".utf8)
        try corrupt.write(to: url)
        let blocked = await AppStore.restoredForLaunch(snapshotURL: url, startServices: false)
        XCTAssertFalse(blocked.save())
        XCTAssertEqual(try Data(contentsOf: url), corrupt)
    }

    private func store(photos: [PhotoItem], analyzed: Int?, complete: Bool = true,
                       groups: [PhotoGroup] = []) throws -> (AppStore, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let analysis = analyzed.map { PhotoAnalysisSnapshot(photos: photos,
            result: AnalysisResult(groups: groups, analyzedCount: $0, unavailableCount: 1), completed: complete) }
        let snapshot = AppSnapshot(source: .system, removedDemoIDs: [], groups: groups, analysis: analysis)
        try JSONEncoder().encode(snapshot).write(to: url)
        let store = AppStore(snapshotURL: url, startServices: false)
        store.photos = photos
        store.reconcileAnalysis()
        return (store, url)
    }

    func testCompletedZeroGroupScanRestoresAfterRelaunch() throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let (store, url) = try store(photos: photos, analyzed: 2)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.hasAnalyzed)
        XCTAssertEqual(store.countLabel(for: .duplicates, scope: PhotoScope()), "0 组")
        XCTAssertTrue(store.save())
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = photos.reversed()
        restored.reconcileAnalysis()
        XCTAssertTrue(restored.hasAnalyzed)
        XCTAssertEqual(restored.unavailableCount, 1)
        XCTAssertEqual(restored.analysisTotalCount, 2)
        XCTAssertEqual(restored.countLabel(for: .similar, scope: PhotoScope()), "0 组")
    }

    func testLibraryChangeRequiresRescanAndKeepsExistingTaskComparison() throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let group = PhotoGroup(id: "g", kind: .duplicate, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "test")
        let (store, url) = try store(photos: photos, analyzed: 2, groups: [group])
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let scope = PhotoScope(category: .duplicates)
        store.startSession(mode: .batch, scope: scope)
        store.photos.append(PhotoItem(id: "new"))
        store.reconcileAnalysis()
        XCTAssertFalse(store.hasAnalyzed)
        XCTAssertEqual(store.countLabel(for: .duplicates, scope: scope), "需重新分析")
        XCTAssertTrue(store.items(in: scope).isEmpty, "New tasks cannot consume stale matches")
        XCTAssertEqual(store.sessionGroups, [group], "The existing task keeps its comparison context")
    }

    func testFreshLegacyAndPausedStatesAreDistinct() throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let (fresh, freshURL) = try store(photos: photos, analyzed: nil)
        defer { try? FileManager.default.removeItem(at: freshURL.deletingLastPathComponent()) }
        XCTAssertEqual(fresh.countLabel(for: .duplicates, scope: PhotoScope()), "待分析")
        let (paused, pausedURL) = try store(photos: photos, analyzed: 1, complete: false)
        defer { try? FileManager.default.removeItem(at: pausedURL.deletingLastPathComponent()) }
        XCTAssertFalse(paused.hasAnalyzed)
        XCTAssertFalse(paused.analysisNeedsUpdate)
        XCTAssertEqual(paused.countLabel(for: .similar, scope: PhotoScope()), "分析未完成")
        let group = PhotoGroup(id: "old", kind: .similar, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "test")
        let (legacy, legacyURL) = try store(photos: photos, analyzed: nil, groups: [group])
        defer { try? FileManager.default.removeItem(at: legacyURL.deletingLastPathComponent()) }
        XCTAssertEqual(legacy.countLabel(for: .similar, scope: PhotoScope()), "需重新分析")
    }

    func testProtectionChangesInvalidateCoverageAcrossRelaunch() async throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let group = PhotoGroup(id: "g", kind: .duplicate, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "test")
        let (store, url) = try store(photos: photos, analyzed: 2, groups: [group])
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.protect(photos[0]))
        XCTAssertFalse(store.hasAnalyzed)
        XCTAssertTrue(store.analysisNeedsUpdate)
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = photos
        restored.reconcileAnalysis()
        XCTAssertTrue(restored.analysisNeedsUpdate)
        XCTAssertTrue(restored.unprotectFromCollection("a"))
        // The library is rehashed away from the main actor; until that lands,
        // coverage whose inputs changed is never presented as current.
        XCTAssertFalse(restored.hasAnalyzed)
        let revalidated = await waitUntil { restored.hasAnalyzed }
        XCTAssertTrue(revalidated, "Restoring the exact previous scope can reuse its completed coverage")
        XCTAssertEqual(restored.items(in: PhotoScope(category: .duplicates)).count, 2)
    }

    func testUnprotectingAMissingPhotoLeavesStaleCoverageStale() async throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        let (store, url) = try store(photos: photos, analyzed: 2)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.protect(photos[0]))
        store.photos = [photos[1]]
        store.reconcileAnalysis()
        XCTAssertTrue(store.analysisNeedsUpdate)
        // "a" is gone from the library: releasing it cannot change the analyzer's input.
        XCTAssertTrue(store.unprotectFromCollection("a"))
        // No rehash is started, so nothing can flip the stale coverage to current.
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(store.analysisNeedsUpdate)
        XCTAssertFalse(store.analysisIsCurrent)
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    func testHistoryFragmentsDecodeExactlyLikePlainJSON() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let writer = AppSnapshotWriter(url: url)
        var history = OrganizeHistory()
        for i in 0..<60 {
            history.set(i % 3 == 0 ? .deleted : .keep, photo: PhotoItem(id: "p-\(i)", createdAt: Date(timeIntervalSince1970: Double(i))),
                        source: .system, now: Date(timeIntervalSince1970: 1_000))
        }
        func assertSameAsPlain(_ snapshot: AppSnapshot, line: UInt = #line) throws {
            let spliced = try JSONSerialization.jsonObject(with: writer.encoded(snapshot)) as? NSDictionary
            let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? NSDictionary
            XCTAssertEqual(spliced, plain, line: line)
        }
        var snapshot = AppSnapshot(source: .system, removedDemoIDs: [], history: history)
        try assertSameAsPlain(snapshot)
        // The next save changes a few records; the rest are spliced from the cache.
        history.set(.keep, photo: PhotoItem(id: "p-4"), source: .system)
        history.set(.later, photo: PhotoItem(id: "new"), source: .system)
        history.remove(["p-7"], source: .system)
        snapshot.history = history
        try assertSameAsPlain(snapshot)
        try writer.write(snapshot, revision: 1)
        guard case .loaded(let restored) = AppPersistence.readSnapshot(url, migrateDefaults: false) else {
            return XCTFail("The spliced snapshot must load")
        }
        XCTAssertEqual(restored.history, history)
    }

    func testInteractiveSavesLeaveADirtyIndexForTheDeferredFlush() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let sidecar = AppIndexSnapshotWriter.sidecarURL(for: url)
        let persistence = AppPersistence(snapshotURL: url)
        let core = AppSnapshot(source: .system, removedDemoIDs: [])
        let index = AppIndexSnapshot(source: .system)
        persistence.markIndexDirty()
        // No sidecar exists yet: the core must not reference a file that was never written.
        XCTAssertTrue(persistence.saveCore(core, index: index, flushIndex: false))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecar.path))
        XCTAssertFalse(persistence.indexDirty)

        persistence.configureAfterRestore(indexInSidecar: true, hasInlineIndexes: false)
        persistence.markIndexDirty()
        XCTAssertTrue(persistence.saveCore(core, index: index, flushIndex: false))
        XCTAssertTrue(persistence.indexDirty, "A swipe defers the multi-megabyte index write")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(persistence.saveCore(core, index: index))
        XCTAssertFalse(persistence.indexDirty)
    }

    func testHomeSummariesIgnoreBackgroundIndexesButFollowDecisions() throws {
        var located = PhotoItem(id: "a", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        located.latitude = 22.5; located.longitude = 113.9
        let (store, url) = try store(photos: [located, PhotoItem(id: "b")], analyzed: 2)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let metrics = store.homeMetrics
        let revision = store.summaryRevision
        store.places.record(PhotoPlace(names: [PlaceName(level: .city, name: "深圳", englishName: "Shenzhen")]), for: located)
        XCTAssertEqual(store.summaryRevision, revision, "A resolved place is not an input of the home summaries")
        XCTAssertEqual(store.homeMetrics, metrics)
        store.history.set(.keep, photo: located, source: .system)
        XCTAssertGreaterThan(store.summaryRevision, revision)
        XCTAssertEqual(store.homeMetrics.overview.decidedCount, metrics.overview.decidedCount + 1)
    }

    func testContentCoverageFollowsLibraryAndClassificationChanges() throws {
        var classified = PhotoItem(id: "a")
        classified.contentClassification = PhotoContentClassification(hasPeople: false, tags: [.nature])
        let (store, url) = try store(photos: [classified, PhotoItem(id: "b")], analyzed: nil)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.source = .demo
        XCTAssertEqual(store.contentCoverage.recognized, 1)
        XCTAssertEqual(store.contentCoverage.total, 2)
        store.photos[1].contentClassification = PhotoContentClassification(hasPeople: true)
        XCTAssertEqual(store.contentCoverage.recognized, 2)
        store.photos = [classified]
        XCTAssertEqual(store.contentCoverage.total, 1)
    }

    func testSidecarPersistenceKeepsCoreSnapshotCompactAndSkipsSidecarOnDecisions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let sidecarURL = AppIndexSnapshotWriter.sidecarURL(for: url)

        let place = PhotoPlace(names: [
            PlaceName(level: .country, name: "中国", englishName: "China"),
            PlaceName(level: .city, name: "深圳", englishName: "Shenzhen"),
            PlaceName(level: .district, name: "南山区", englishName: "Nanshan")
        ])
        let album = PhotoAlbum(id: "album-1", name: "旅行合集")
        let photos = (0..<600).map { i in
            PhotoItem(id: "p-\(i)", createdAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i)),
                      latitude: 22.5 + Double(i) * 0.0001, longitude: 113.9,
                      pixelWidth: 4032, pixelHeight: 3024,
                      camera: CameraMetadata(status: .identified, make: "Apple", model: "iPhone 17 Pro"),
                      albums: [album], place: place)
        }
        var content = PhotoContentIndex()
        var locals: [String: LocalOriginalRecord] = [:]
        var places = PhotoPlaceIndex()
        var origins = PhotoOriginIndex()
        for item in photos {
            content.records[item.id] = PhotoContentRecord(item: item, classification: PhotoContentClassification(hasPeople: true, tags: [.nature]))
            locals[item.id] = LocalOriginalRecord(modifiedAt: item.modifiedAt, available: true)
            places.record(place, for: item)
            origins.record(CameraMetadata(status: .identified, make: "Apple", model: "iPhone 17 Pro"), for: item, source: .system)
        }
        let group = PhotoGroup(id: "g-1", kind: .duplicate, memberIDs: ["p-0", "p-1"], suggestedKeepID: "p-0", reason: "test")
        let analysis = PhotoAnalysisSnapshot(photos: photos, result: AnalysisResult(groups: [group], analyzedCount: photos.count, unavailableCount: 0), completed: true)

        // Seed via a legacy inline snapshot to also test automatic upgrade on first save.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacy = AppSnapshot(source: .system, removedDemoIDs: [], groups: [group], origins: origins,
                                 places: places, analysis: analysis, localOriginals: locals, contentIndex: content)
        let legacyData = try JSONEncoder().encode(legacy)
        try legacyData.write(to: url)

        let store = AppStore(snapshotURL: url, startServices: false)
        store.photos = photos
        store.reconcileAnalysis()
        XCTAssertTrue(store.hasAnalyzed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecarURL.path))

        // Core file must now be much smaller than the legacy combined file.
        let coreSize = try Data(contentsOf: url).count
        let sidecarSize = try Data(contentsOf: sidecarURL).count
        XCTAssertLessThan(coreSize, legacyData.count / 5)
        XCTAssertGreaterThan(sidecarSize, 1024)

        // Decisions and user source tags must NOT rewrite the sidecar file.
        let sidecarModBefore = try FileManager.default.attributesOfItem(atPath: sidecarURL.path)[.modificationDate] as? Date
        let sidecarDataBefore = try Data(contentsOf: sidecarURL)
        XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
        store.decide(.keep, ids: ["p-0"])
        store.decide(.delete, ids: ["p-1"])
        XCTAssertTrue(store.tagPhotos(["p-0"], adding: .wechat))
        let sidecarModAfter = try FileManager.default.attributesOfItem(atPath: sidecarURL.path)[.modificationDate] as? Date
        XCTAssertEqual(sidecarModBefore, sidecarModAfter)
        XCTAssertEqual(try Data(contentsOf: sidecarURL), sidecarDataBefore)

        // History records must strip bulky rebuildable metadata.
        let historyPhoto = try XCTUnwrap(store.history.record("p-0", source: .system)?.photo)
        XCTAssertNil(historyPhoto.albums)
        XCTAssertNil(historyPhoto.place)
        XCTAssertNil(historyPhoto.camera)
        XCTAssertNil(historyPhoto.contentClassification)

        // Relaunch restores both core decisions/labels and sidecar indexes cleanly.
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = photos
        restored.reconcileAnalysis()
        XCTAssertEqual(restored.session?.decisions["p-0"], .keep)
        XCTAssertEqual(restored.session?.decisions["p-1"], .delete)
        XCTAssertEqual(restored.photo("p-0")?.sourceTags, [.wechat])
        XCTAssertEqual(restored.photo("p-0")?.camera?.model, "iPhone 17 Pro")
        XCTAssertEqual(restored.photo("p-0")?.place, place)
        XCTAssertTrue(restored.hasAnalyzed)
        XCTAssertEqual(restored.groups, [group])
        XCTAssertEqual(restored.contentRecognizedCount, photos.count)
        XCTAssertEqual(restored.localOriginals.count, photos.count)
    }

    func testCorruptOrMissingSidecarPreservesCoreDecisionsWithoutBlockingPersistence() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let sidecarURL = AppIndexSnapshotWriter.sidecarURL(for: url)

        let store = AppStore(snapshotURL: url, startServices: false)
        store.photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        store.recordOriginalAvailability(true, id: "a")
        XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
        store.decide(.delete, ids: ["a"])
        XCTAssertTrue(store.tagPhotos(["a"], adding: .feishu))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecarURL.path))

        // Corrupt the rebuildable sidecar; core decisions must remain intact and writable.
        try Data("not a valid plist".utf8).write(to: sidecarURL)
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = store.photos
        XCTAssertEqual(restored.session?.decisions["a"], .delete)
        XCTAssertEqual(restored.photo("a")?.sourceTags, [.feishu])
        XCTAssertTrue(restored.localOriginals.isEmpty)
        XCTAssertTrue(restored.save(), "Corrupt rebuildable sidecar must not block user saves")

        // Missing sidecar behaves identically.
        try? FileManager.default.removeItem(at: sidecarURL)
        let withoutSidecar = AppStore(snapshotURL: url, startServices: false)
        withoutSidecar.photos = store.photos
        XCTAssertEqual(withoutSidecar.session?.decisions["a"], .delete)
        XCTAssertTrue(withoutSidecar.save())
    }

    func testSettingsCoverageIsAccurateAndIsolatedFromLocalOriginalUpdates() throws {
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
            var video = PhotoItem(id: "v"); video.isVideo = true
            store.photos = [PhotoItem(id: "a"), PhotoItem(id: "b"), video]
            XCTAssertTrue(store.hasCleaningPhotos)
            XCTAssertEqual(store.contentCoverage.recognized, 0)
            XCTAssertEqual(store.contentCoverage.total, 2)

            withObservationTracking {
                _ = store.hasCleaningPhotos
                _ = store.contentCoverage
            } onChange: {
                XCTFail("Settings coverage must not re-evaluate on local original or analysis progress updates")
            }
            store.analyzing = true
            store.analyzedCount = 2
            store.recordOriginalAvailability(true, id: "a")
            store.places.record(PhotoPlace(names: [PlaceName(level: .city, name: "深圳")]), for: PhotoItem(id: "a", latitude: 22.5, longitude: 113.9))
            // Keep tracking isolated from real mutations tested on a fresh store below.
        }
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
            var video = PhotoItem(id: "v"); video.isVideo = true
            store.photos = [PhotoItem(id: "a"), PhotoItem(id: "b"), video]
            XCTAssertTrue(store.protect(store.photos[0]))
            XCTAssertTrue(store.protect(store.photos[1]))
            XCTAssertEqual(store.contentCoverage.total, 0)
            XCTAssertTrue(store.hasCleaningPhotos, "Video remains cleanable")
            XCTAssertTrue(store.protect(video))
            XCTAssertFalse(store.hasCleaningPhotos)
        }
    }

    func testProgressivePartialGroupsAreUsableDuringAnalysisAndWhenPaused() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let group = PhotoGroup(id: "dup-1", kind: .duplicate, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "test")
        let emitted = expectation(description: "Partial group emitted mid-scan")
        let analyzer = PartialStreamingAnalyzer(partial: [group], emitted: emitted)
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false, analyzer: analyzer)
        store.permission = .authorized
        store.photos = [PhotoItem(id: "a"), PhotoItem(id: "b"), PhotoItem(id: "c")]
        store.analyze()
        await fulfillment(of: [emitted], timeout: 3)
        let partialVisible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            store.usableGroupCount == 1
        }, object: nil)
        await fulfillment(of: [partialVisible], timeout: 3)
        XCTAssertTrue(store.analyzing)
        XCTAssertEqual(store.countLabel(for: .duplicates, scope: PhotoScope()), "已发现 1 组")
        XCTAssertEqual(store.countLabel(for: .similar, scope: PhotoScope()), "分析中")
        XCTAssertEqual(Set(store.items(in: PhotoScope(category: .duplicates)).map(\.id)), ["a", "b"])
        store.stopAnalysis()
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !store.analyzing }, object: nil)
        await fulfillment(of: [stopped], timeout: 3)
        XCTAssertFalse(store.hasAnalyzed)
        XCTAssertEqual(store.countLabel(for: .duplicates, scope: PhotoScope()), "已发现 1 组")
        XCTAssertEqual(store.countLabel(for: .similar, scope: PhotoScope()), "分析已暂停")
    }

    func testSimilarAssetWithoutLocalOriginalCanBeSelectedAndSubmittedForReview() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
        store.photos = [PhotoItem(id: "local"), PhotoItem(id: "cloud")]
        store.recordOriginalAvailability(false, id: "cloud")
        store.session = OrganizeSession(source: .system, mode: .batch, scope: PhotoScope(category: .similar),
            photoIDs: ["local", "cloud"], groupSnapshot: [
                PhotoGroup(id: "pair", kind: .similar, memberIDs: ["local", "cloud"], suggestedKeepID: "local", reason: "")
            ])

        store.togglePendingDeletion("local")
        store.togglePendingDeletion("cloud")
        XCTAssertEqual(store.session?.pendingIDs, ["local", "cloud"])
        XCTAssertEqual(Set(store.pendingQueue.allowedDeletionIDs(source: .system, selected: ["cloud"],
            accessible: ["local", "cloud"], undeletable: [])), ["cloud"])

        store.togglePendingDeletion("cloud")
        XCTAssertEqual(store.session?.pendingIDs, ["local"])
        store.undo()
        XCTAssertEqual(store.session?.pendingIDs, ["local", "cloud"])
    }

    func testReviewDeletionAndKeepRemainResponsiveWhileBackgroundRefreshIsLoading() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshotURL = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: snapshotURL, startServices: false)
        store.switchToDemo(reset: true)
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .screenshots)))
        let ids = try XCTUnwrap(store.session?.photoIDs)
        XCTAssertEqual(ids.count, 2)
        store.decide(.delete, ids: ids)

        // Simulate a background PhotoKit refresh still running when the user enters ReviewView.
        store.loading = true
        XCTAssertTrue(store.resolveReviews([ids[0]], decision: .keep))
        XCTAssertEqual(store.pendingReviews.count, 1)

        let removedPhoto = try XCTUnwrap(store.photo(ids[1]))
        let countBeforeDeletion = store.photos.count
        let confirmed = await store.commitDeletion(ids: Set(ids))
        XCTAssertTrue(confirmed)
        XCTAssertFalse(store.loading, "Starting deletion supersedes stale background refresh state")
        XCTAssertTrue(store.pendingReviews.isEmpty)
        XCTAssertTrue(store.removedDemoIDs.contains(ids[1]))
        XCTAssertEqual(store.photos.count, countBeforeDeletion - 1)
        let summary = try XCTUnwrap(store.session?.lastDeletionSummary)
        XCTAssertEqual(summary.photoCount, 1)
        XCTAssertEqual(summary.videoCount, 0)
        XCTAssertEqual(summary.estimatedBytes, PhotoStorageEstimator.estimatedBytes(for: removedPhoto))
        XCTAssertEqual(summary.libraryFraction, 1.0 / Double(countBeforeDeletion), accuracy: 0.0001)
        let snapshot = try JSONDecoder().decode(AppSnapshot.self, from: Data(contentsOf: snapshotURL))
        XCTAssertEqual(snapshot.session?.lastDeletionSummary, summary)
    }

    func testForegroundRefreshPreservesSnapshotWhileWaitingForDeletion() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
        store.setAutomaticAnalysisEnabled(false)
        let item = PhotoItem(id: UUID().uuidString)
        store.photos = [item]
        store.deleting = true

        await store.refresh()

        XCTAssertEqual(store.photos, [item])
    }

    func testFailedSystemDeletionReconcilesInterruptedRefreshAndPreservesDecision() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.setAutomaticAnalysisEnabled(false)
        // This identifier is deliberately absent from PhotoKit. Failure occurs before performChanges.
        let id = "missing-" + UUID().uuidString
        store.photos = [PhotoItem(id: id)]
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope()))
        store.decide(.delete, ids: [id])
        store.loading = true

        var outcomes: [Bool] = []
        let confirmed = await store.commitDeletion(ids: [id]) { success in
            outcomes.append(success)
            XCTAssertFalse(store.deleting)
            XCTAssertNotNil(store.photo(id), "Release the review screen before the full refresh")
        }

        XCTAssertEqual(outcomes, [false])
        XCTAssertFalse(confirmed)
        XCTAssertNil(store.photo(id))
        XCTAssertFalse(store.loading)
        XCTAssertFalse(store.deleting)
        let restored = AppStore(snapshotURL: url, startServices: false)
        let record = try XCTUnwrap(restored.pendingQueue.record(source: .system, id: id))
        XCTAssertEqual(record.intent, .delete)
        XCTAssertEqual(record.reason, .inaccessible)
        XCTAssertFalse(restored.session?.deletedIDs.contains(id) == true)
        XCTAssertNil(restored.session?.lastDeletionSummary)
    }
}

private struct PartialStreamingAnalyzer: PhotoAnalyzing {
    let partial: [PhotoGroup]
    let emitted: XCTestExpectation
    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        await analyze(items, access: PhotoAnalysisAccess(), progress: progress)
    }
    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        progress(2, items.count)
        access.partialGroups(partial)
        emitted.fulfill()
        try? await Task.sleep(for: .seconds(30))
        return AnalysisResult(groups: partial, analyzedCount: 2, unavailableCount: 0)
    }
}
#endif

#if canImport(UIKit)
private actor RecordingPhotoAnalyzer: PhotoAnalyzing {
    private(set) var requests: [[String]] = []
    private let starts: [XCTestExpectation]
    private let holdCount: Int

    init(starts: [XCTestExpectation] = [], holdCount: Int = 0) {
        self.starts = starts
        self.holdCount = holdCount
    }

    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        requests.append(items.map(\.id))
        let call = requests.count
        if call <= starts.count { starts[call - 1].fulfill() }
        if call <= holdCount {
            do { try await Task.sleep(for: .seconds(30)) } catch {
                return AnalysisResult(groups: [], analyzedCount: 0, unavailableCount: 0)
            }
        }
        progress(items.count, items.count)
        return AnalysisResult(groups: [], analyzedCount: items.count, unavailableCount: 1)
    }
}

@MainActor
final class AutomaticPhotoAnalysisTests: XCTestCase {
    func testOrganizingDuringAnalysisKeepsOrderGroupsAndDecisions() async throws {
        let started = expectation(description: "Analysis running")
        let analyzer = RecordingPhotoAnalyzer(starts: [started], holdCount: 1)
        let (store, url) = makeStore(analyzer)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let photos = store.photos
        let group = PhotoGroup(id: "pair", kind: .similar, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "test")
        let cached = PhotoAnalysisSnapshot(photos: photos,
            result: AnalysisResult(groups: [group], analyzedCount: 2, unavailableCount: 0), completed: true)
        let saved = AppSnapshot(source: .system, removedDemoIDs: [], groups: [group], analysis: cached)
        try JSONEncoder().encode(saved).write(to: url)
        let running = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer, automaticAnalysisDelay: .zero)
        running.photos = photos.reversed()
        running.reconcileAnalysis()
        running.recordOriginalAvailability(true, id: "a")
        running.analyze()
        await fulfillment(of: [started], timeout: 3)
        XCTAssertTrue(running.analyzing)
        XCTAssertTrue(running.startSession(mode: .batch, scope: PhotoScope()))
        XCTAssertEqual(running.session?.photoIDs, ["a", "b"])
        running.decide(.keep, ids: ["a"])
        running.decide(.delete, ids: ["b"])
        running.recordOriginalAvailability(true, id: "b")
        XCTAssertEqual(running.session?.photoIDs, ["a", "b"], "Background discovery cannot reorder the active task")
        running.stopAnalysis()
        await fulfillment(of: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !running.analyzing }, object: nil)], timeout: 3)
        XCTAssertEqual(running.decision("a"), .keep)
        XCTAssertEqual(running.decision("b"), .delete)
        XCTAssertEqual(running.sessionGroups, [group])
    }

    func testLocalOriginalCacheSurvivesRelaunchAndIgnoresModifiedAssets() throws {
        let (store, url) = makeStore(RecordingPhotoAnalyzer())
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.recordOriginalAvailability(true, id: "a")
        XCTAssertTrue(store.save())
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = store.photos
        XCTAssertEqual(restored.cleaningPhotos.first?.isOriginalAvailableLocally, true)
        restored.photos[0].modifiedAt = Date()
        XCTAssertNil(restored.cleaningPhotos.first?.isOriginalAvailableLocally)
    }

    private func makeStore(_ analyzer: any PhotoAnalyzing) -> (AppStore, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer, automaticAnalysisDelay: .zero)
        store.permission = .authorized
        store.photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        return (store, url)
    }

    private func waitForCompletion(_ store: AppStore) async {
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in store.hasAnalyzed && !store.analyzing }, object: nil)
        await fulfillment(of: [finished], timeout: 3)
    }

    func testAutomaticScanRunsOnceAndRestoresCompletedZeroGroups() async throws {
        let analyzer = RecordingPhotoAnalyzer()
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.scheduleAutomaticAnalysis())
        XCTAssertFalse(store.scheduleAutomaticAnalysis(), "Repeated refreshes must not enqueue duplicate scans")
        await waitForCompletion(store)
        let requests = await analyzer.requests
        XCTAssertEqual(requests, [["a", "b"]])
        XCTAssertEqual(store.unavailableCount, 1)
        XCTAssertFalse(store.scheduleAutomaticAnalysis(), "Unavailable resources must not create a retry loop")
        let restored = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer, automaticAnalysisDelay: .zero)
        restored.permission = .authorized
        restored.photos = store.photos
        restored.reconcileAnalysis()
        XCTAssertTrue(restored.hasAnalyzed)
        XCTAssertFalse(restored.scheduleAutomaticAnalysis())
    }

    func testNewPhotoAutomaticallyUpdatesCompletedAnalysis() async {
        let analyzer = RecordingPhotoAnalyzer()
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.scheduleAutomaticAnalysis()
        await waitForCompletion(store)
        store.photos.append(PhotoItem(id: "new"))
        store.reconcileAnalysis()
        XCTAssertTrue(store.scheduleAutomaticAnalysis())
        await waitForCompletion(store)
        XCTAssertEqual(store.analysisTotalCount, 3)
        let requests = await analyzer.requests
        XCTAssertEqual(requests, [["a", "b"], ["a", "b", "new"]])
    }

    func testExplicitPauseSurvivesRefreshAndManualStartResumes() async {
        let first = expectation(description: "First scan started")
        let second = expectation(description: "Manual scan started")
        let analyzer = RecordingPhotoAnalyzer(starts: [first, second], holdCount: 2)
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.scheduleAutomaticAnalysis()
        await fulfillment(of: [first], timeout: 3)
        store.stopAnalysis()
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !store.analyzing }, object: nil)
        await fulfillment(of: [stopped], timeout: 3)
        store.reconcileAnalysis()
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        XCTAssertEqual(store.countLabel(for: .similar, scope: PhotoScope()), "分析已暂停")
        store.analyze()
        await fulfillment(of: [second], timeout: 3)
        XCTAssertFalse(store.analysisPausedByUser)
        store.stopAnalysis()
        let stoppedAgain = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !store.analyzing }, object: nil)
        await fulfillment(of: [stoppedAgain], timeout: 3)
        let nextRunAnalyzer = RecordingPhotoAnalyzer()
        let nextRun = AppStore(snapshotURL: url, startServices: false, analyzer: nextRunAnalyzer, automaticAnalysisDelay: .zero)
        nextRun.permission = .authorized
        nextRun.photos = store.photos
        nextRun.reconcileAnalysis()
        XCTAssertFalse(nextRun.hasAnalyzed)
        XCTAssertTrue(nextRun.scheduleAutomaticAnalysis(), "A fresh launch retries the paused scan automatically")
        await waitForCompletion(nextRun)
    }

    func testProtectionChangeReplacesRunningScanWithoutPublishingCancelledResult() async {
        let first = expectation(description: "First scan started")
        let analyzer = RecordingPhotoAnalyzer(starts: [first], holdCount: 1)
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.scheduleAutomaticAnalysis()
        await fulfillment(of: [first], timeout: 3)
        XCTAssertTrue(store.protect(store.photos[0]))
        await waitForCompletion(store)
        XCTAssertEqual(store.analysisSnapshot?.totalCount, 1)
        XCTAssertTrue(store.analysisIsCurrent)
        let requests = await analyzer.requests
        XCTAssertEqual(requests, [["a", "b"], ["b"]])
    }

    func testAutomaticScanWaitsForPermissionAndIdleLibraryAndHonorsPendingPause() async {
        let analyzer = RecordingPhotoAnalyzer()
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.permission = .denied
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        store.permission = .limited; store.loading = true
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        store.loading = false; store.deleting = true
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        store.deleting = false
        let photos = store.photos
        store.photos = []
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        store.photos = photos
        XCTAssertTrue(store.scheduleAutomaticAnalysis())
        store.stopAnalysis()
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        let requests = await analyzer.requests
        XCTAssertTrue(requests.isEmpty, "Pause must cancel a queued scan before it starts")
    }

    func testSwitchOffPersistsCancelsQueuedScanAndAllowsManualScan() async {
        let analyzer = RecordingPhotoAnalyzer()
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.automaticAnalysisEnabled, "Old snapshots and new installs default to automatic analysis")
        XCTAssertTrue(store.scheduleAutomaticAnalysis())
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        let restored = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer, automaticAnalysisDelay: .zero)
        restored.permission = .authorized
        restored.photos = store.photos
        restored.reconcileAnalysis()
        XCTAssertFalse(restored.automaticAnalysisEnabled)
        XCTAssertFalse(restored.scheduleAutomaticAnalysis())
        let beforeManual = await analyzer.requests
        XCTAssertTrue(beforeManual.isEmpty)
        restored.analyze()
        await waitForCompletion(restored)
        XCTAssertFalse(restored.automaticAnalysisEnabled, "Manual start must not change the saved preference")
        let requests = await analyzer.requests
        XCTAssertEqual(requests, [["a", "b"]])
    }

    func testSwitchOffStopsRunningAutomaticScan() async {
        let started = expectation(description: "Automatic scan started")
        let analyzer = RecordingPhotoAnalyzer(starts: [started], holdCount: 1)
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.scheduleAutomaticAnalysis()
        await fulfillment(of: [started], timeout: 3)
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !store.analyzing }, object: nil)
        await fulfillment(of: [stopped], timeout: 3)
        XCTAssertFalse(store.hasAnalyzed)
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
    }

    func testQuickOffOnRestartsCancelledAutomaticScan() async {
        let started = expectation(description: "Automatic scan started")
        let analyzer = RecordingPhotoAnalyzer(starts: [started], holdCount: 1)
        let (store, url) = makeStore(analyzer)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.scheduleAutomaticAnalysis()
        await fulfillment(of: [started], timeout: 3)
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(true))
        await waitForCompletion(store)
        let requests = await analyzer.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(store.automaticAnalysisEnabled)
    }

    func testSwitchOffDoesNotCancelExplicitManualScan() async {
        let started = expectation(description: "Manual scan started")
        let analyzer = RecordingPhotoAnalyzer(starts: [started], holdCount: 1)
        let (store, url) = makeStore(analyzer)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await fulfillment(of: [started], timeout: 3)
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        XCTAssertTrue(store.analyzing)
        XCTAssertFalse(store.analysisPausedByUser)
        store.stopAnalysis()
        let stopped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !store.analyzing }, object: nil)
        await fulfillment(of: [stopped], timeout: 3)
    }

    func testSwitchSaveFailureKeepsPreviousPreference() throws {
        let (store, url) = makeStore(RecordingPhotoAnalyzer())
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(store.setAutomaticAnalysisEnabled(false))
        XCTAssertTrue(store.automaticAnalysisEnabled)
        XCTAssertFalse(store.analysisPausedByUser)
    }
}
#endif

#if canImport(UIKit)
import SwiftUI
import UIKit

final class PhotoViewportTests: XCTestCase {
    @MainActor func testInAppMarkKeepsASmallSquareRasterFallback() throws {
        // The viewBox is deliberately larger than the nominal size. Otherwise
        // the asset catalog also rasterizes 2496px copies of this toolbar mark.
        let size = try XCTUnwrap(UIImage(named: "PrintMark")).size
        XCTAssertEqual(size.width, size.height)
        XCTAssertGreaterThan(size.width, 0)
        XCTAssertLessThanOrEqual(size.width, 256)
    }

    @MainActor func testDemoPhotoDimensionsMatchBundledArt() throws {
        var resources = Set<String>()
        for photo in DemoLibrary.photos where !photo.isScreenshot {
            let resource = try XCTUnwrap(photo.demoResource)
            let pixels = try XCTUnwrap(UIImage(named: resource)?.cgImage)
            XCTAssertEqual(photo.pixelWidth, pixels.width, resource)
            XCTAssertEqual(photo.pixelHeight, pixels.height, resource)
            resources.insert(resource)
        }
        XCTAssertEqual(resources.count, 7)
    }

    func testLetterboxingDoesNotBecomeEmptyScrollableSpace() {
        let pane = PhotoViewport(size: CGSize(width: 400, height: 600), aspect: 2)
        let point = CGSize(width: 2_000, height: -2_000)
        XCTAssertEqual(pane.offset(for: pane.displacement(for: point, at: 2), at: 2),
                       CGSize(width: 200, height: 0))
        XCTAssertEqual(pane.offset(for: pane.displacement(for: point, at: 4), at: 4),
                       CGSize(width: 600, height: -100))
        XCTAssertEqual(pane.offset(for: point, at: 1), .zero)
    }

    func testZoomAnchorStaysUnderFingersAndShrinkClampsBothPanes() {
        let size = CGSize(width: 400, height: 400)
        let pane = PhotoViewport(size: size, aspect: 1)
        let offset = pane.zoom(around: CGPoint(x: 300, y: 80), from: 1, to: 2, displacement: .zero)
        XCTAssertEqual(pane.offset(for: offset, at: 2), CGSize(width: -100, height: 120))
        let linked = PhotoViewport(size: size, aspect: 4)
        XCTAssertEqual(linked.offset(for: offset, at: 2), CGSize(width: -100, height: 0))
        let reduced = pane.zoom(around: CGPoint(x: 1, y: 399), from: 2, to: 1.1, displacement: offset)
        let actual = pane.offset(for: reduced, at: 1.1)
        XCTAssertLessThanOrEqual(abs(actual.height), 20.001)
        XCTAssertLessThanOrEqual(abs(actual.width), 20.001)
        XCTAssertEqual(pane.offset(for: reduced, at: 1), .zero)
    }
}

@MainActor private final class SwipeContinuityFixture: ObservableObject {
    let photos = (0..<3).map { PhotoItem(id: "continuity-\($0)") }
    @Published var index = 0
    @Published var decision: PhotoDecision?
    @Published var controlsLocked = false
    var loads: [String: Int] = [:]
    var ready: Set<String> = []
    var commits: [PhotoDecision] = []

    func commit(_ decision: PhotoDecision) {
        commits.append(decision)
        index += 1
        self.decision = nil
    }
}

/// Delayed image content exercises the same async lifetime as a PhotoKit
/// rendition, without accessing, downloading, or capturing personal photos.
private struct DelayedContinuityImage: View {
    let photo: PhotoItem
    let fixture: SwipeContinuityFixture
    @State private var loadedID: String?
    var body: some View {
        Group {
            if loadedID == photo.id {
                (photo.id == "continuity-0" ? Color.red : photo.id == "continuity-1" ? Color.blue : Color.green)
            } else { Color.white }
        }.task(id: photo.id) {
            fixture.loads[photo.id, default: 0] += 1
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            loadedID = photo.id
            fixture.ready.insert(photo.id)
        }
    }
}

private struct SwipeContinuityHarness: View {
    @ObservedObject var fixture: SwipeContinuityFixture
    var reducedMotion = false
    var body: some View {
        SwipePhotoCard(photo: fixture.photos[fixture.index],
            next: fixture.photos.indices.contains(fixture.index + 1) ? fixture.photos[fixture.index + 1] : nil,
            decision: fixture.decision, reduceMotion: reducedMotion, choose: { fixture.decision = $0; return true }, detail: {}, commit: fixture.commit) { photo in
                DelayedContinuityImage(photo: photo, fixture: fixture)
            }.frame(width: 280, height: 380)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white)
    }
}

private struct SwipeBusyButtonHarness: View {
    @ObservedObject var fixture: SwipeContinuityFixture
    var body: some View {
        Button {} label: { Text("Keep").frame(maxWidth: .infinity, minHeight: 24) }
            .buttonStyle(KachaButtonStyle(emphasis: .primary, preservesEnabledAppearance: fixture.controlsLocked))
            .disabled(fixture.controlsLocked)
            .frame(width: 280)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white)
    }
}

@MainActor final class PendingPreviewCoordinatorTests: XCTestCase {
    func testASupersededPreviewIsNeverReportedUnavailable() async {
        let coordinator = PendingPreviewCoordinator()
        var reported: [String] = []
        func enqueue(_ fetch: @escaping @MainActor (PhotoItem, CGSize) async -> PendingPreviewFetch) {
            coordinator.enqueue(PhotoItem(id: "p"), fetchImage: fetch, isStillQueued: { _ in true },
                                isAccessible: { _ in true }, onPreviewUnavailable: { reported.append($0) })
        }
        enqueue { _, _ in .superseded }
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(reported.isEmpty, "A replaced request says nothing about the preview")

        enqueue { _, _ in .unavailable }
        let deadline = Date().addingTimeInterval(3)
        while reported.isEmpty, Date() < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(reported, ["p"])
    }
}

@MainActor final class SwipeCardContinuityTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private func assertContinuity(_ decision: PhotoDecision, reducedMotion: Bool = false) async throws {
        let fixture = SwipeContinuityFixture()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView: SwipeContinuityHarness(fixture: fixture, reducedMotion: reducedMotion)
            .environment(\.colorScheme, .light))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let ready = await waitUntil { fixture.ready.contains("continuity-1") }
        XCTAssertTrue(ready)
        try await Task.sleep(for: .milliseconds(50))
        fixture.decision = decision
        let committed = await waitUntil { fixture.commits.count == 1 }
        XCTAssertTrue(committed)
        // Observe immediately after promotion, before a replacement async load
        // could finish. A loaded next card must stay visible and load only once.
        XCTAssertEqual(fixture.loads["continuity-1"], 1, "Promoting the next card must retain its loaded image view")
        let pixel = centerPixel(window)
        print("SWIPE_CONTINUITY: decision=\(decision.rawValue), reduced=\(reducedMotion), imageLoads=\(fixture.loads["continuity-1"] ?? 0), pixel=\(pixel)")
        XCTAssertLessThan(pixel.0, 40, "No white/canvas flash after promotion")
        XCTAssertLessThan(pixel.1, 200)
        XCTAssertGreaterThan(pixel.2, 210, "The preloaded blue card remains on screen")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(fixture.commits, [decision])
    }

    private func centerPixel(_ window: UIWindow, xOffset: CGFloat = 0) -> (UInt8, UInt8, UInt8) {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            window.drawHierarchy(in: CGRect(x: -window.bounds.midX - xOffset, y: -window.bounds.midY,
                width: window.bounds.width, height: window.bounds.height), afterScreenUpdates: true)
        }
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        if let cg = rendered.cgImage { context?.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
        return (bytes[0], bytes[1], bytes[2])
    }

    func testKeepPromotesLoadedImageWithoutFlash() async throws { try await assertContinuity(.keep) }
    func testDeletePromotesLoadedImageWithoutFlash() async throws { try await assertContinuity(.delete) }
    func testReducedMotionKeepsLoadedImageWithoutFlash() async throws { try await assertContinuity(.keep, reducedMotion: true) }

    func testBusyKeepButtonDoesNotFlashGray() async throws {
        let fixture = SwipeContinuityFixture()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView: SwipeBusyButtonHarness(fixture: fixture)
            .environment(\.colorScheme, .light))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(100))
        let before = centerPixel(window, xOffset: 90)
        fixture.controlsLocked = true
        try await Task.sleep(for: .milliseconds(50))
        let during = centerPixel(window, xOffset: 90)
        XCTAssertEqual(before.0, during.0)
        XCTAssertEqual(before.1, during.1)
        XCTAssertEqual(before.2, during.2)
        XCTAssertGreaterThan(before.1, before.0, "Sample the green primary button, not its backdrop")
    }
}
#endif

#if canImport(UIKit)
@MainActor
final class DeviceBackdropValidationTests: XCTestCase {
    func testFavoriteBackdropFiltersShufflesAndRespectsProtection() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
        store.source = .system
        let first = PhotoItem(id: "first", isFavorite: true)
        let second = PhotoItem(id: "second", isFavorite: true)
        store.photos = [
            first, second,
            PhotoItem(id: "screenshot", isScreenshot: true, isFavorite: true),
            PhotoItem(id: "video", isVideo: true, isFavorite: true),
            PhotoItem(id: "plain"),
        ]
        store.pickAmbientFeaturedPhotoIfNeeded()
        let initial = try XCTUnwrap(store.ambientFeaturedPhoto?.id)
        XCTAssertTrue(["first", "second"].contains(initial))
        store.pickAmbientFeaturedPhotoIfNeeded()
        XCTAssertEqual(store.ambientFeaturedPhoto?.id, initial)
        store.shuffleAmbientFeaturedPhoto()
        let shuffled = try XCTUnwrap(store.ambientFeaturedPhoto)
        XCTAssertNotEqual(shuffled.id, initial)
        XCTAssertTrue(store.protect(shuffled))
        XCTAssertEqual(store.ambientFeaturedPhoto?.id, initial)
        XCTAssertTrue(store.protect(try XCTUnwrap(store.ambientFeaturedPhoto)))
        XCTAssertFalse(store.hasFeaturedBackdropCandidates)
        XCTAssertNil(store.ambientFeaturedPhoto)
    }

    func testInvalidImageAndCustomBackdropResizePersistenceAndClear() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let snapshot = directory.appendingPathComponent("state.json")
        let file = directory.appendingPathComponent("custom-backdrop.jpg")
        let preferenceKey = "kacha.photoBackdropEnabled"
        let previous = UserDefaults.standard.object(forKey: preferenceKey)
        defer {
            UserDefaults.standard.set(previous, forKey: preferenceKey)
            try? FileManager.default.removeItem(at: directory)
        }
        let store = AppStore(snapshotURL: snapshot, startServices: false)
        store.photoBackdropEnabled = false
        XCTAssertFalse(AppStore(snapshotURL: snapshot, startServices: false).photoBackdropEnabled)
        store.setCustomBackdrop(imageData: Data("invalid".utf8))
        XCTAssertNil(store.customBackdropImage)
        XCTAssertFalse(store.photoBackdropEnabled)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 900), format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 900))
        }
        store.setCustomBackdrop(imageData: data)
        XCTAssertTrue(store.photoBackdropEnabled)
        XCTAssertEqual(store.customBackdropImage?.size, CGSize(width: 480, height: 270))
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: file.path) {
            try await Task.sleep(for: .milliseconds(25))
        }
        let restored = AppStore(snapshotURL: snapshot, startServices: false)
        XCTAssertEqual(restored.customBackdropImage?.size, CGSize(width: 480, height: 270))
        XCTAssertTrue(restored.photoBackdropEnabled)
        restored.clearCustomBackdrop()
        XCTAssertNil(restored.customBackdropImage)
        for _ in 0..<100 where FileManager.default.fileExists(atPath: file.path) {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNil(AppStore(snapshotURL: snapshot, startServices: false).customBackdropImage)
    }

    func testRapidCustomBackdropSetThenClearKeepsLastChoiceOnDisk() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let preferenceKey = "kacha.photoBackdropEnabled"
        let previous = UserDefaults.standard.object(forKey: preferenceKey)
        defer {
            UserDefaults.standard.set(previous, forKey: preferenceKey)
            try? FileManager.default.removeItem(at: root)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 270), format: format).pngData { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 270))
        }
        let snapshots = (0..<24).map { index in
            root.appendingPathComponent(String(index)).appendingPathComponent("state.json")
        }
        for snapshot in snapshots {
            let store = AppStore(snapshotURL: snapshot, startServices: false)
            store.setCustomBackdrop(imageData: data)
            store.clearCustomBackdrop()
            XCTAssertNil(store.customBackdropImage)
        }
        try await Task.sleep(for: .seconds(1))
        let stale = snapshots.filter { FileManager.default.fileExists(atPath: $0.deletingLastPathComponent().appendingPathComponent("custom-backdrop.jpg").path) }
        XCTAssertEqual(stale.count, 0, "A cleared wallpaper must not reappear on next launch")
    }
    func testLatePickerResultCannotRestoreClearedOrReplacedBackdrop() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let preferenceKey = "kacha.photoBackdropEnabled"
        let previous = UserDefaults.standard.object(forKey: preferenceKey)
        defer {
            UserDefaults.standard.set(previous, forKey: preferenceKey)
            try? FileManager.default.removeItem(at: directory)
        }
        let snapshot = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: snapshot, startServices: false)
        let data = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let cleared = store.beginCustomBackdropImport()
        store.clearCustomBackdrop()
        let restoredAfterClear = await store.setCustomBackdropAsync(imageData: data, importID: cleared)
        XCTAssertFalse(restoredAfterClear)
        XCTAssertNil(AppStore(snapshotURL: snapshot, startServices: false).customBackdropImage)

        let replaced = store.beginCustomBackdropImport()
        let latest = store.beginCustomBackdropImport()
        let appliedLatest = await store.setCustomBackdropAsync(imageData: data, importID: latest)
        let appliedOlder = await store.setCustomBackdropAsync(imageData: data, importID: replaced)
        XCTAssertTrue(appliedLatest)
        XCTAssertFalse(appliedOlder)
        XCTAssertNotNil(AppStore(snapshotURL: snapshot, startServices: false).customBackdropImage)
    }

    func testPreviousRoundPendingRequiresRemarkingAndUndoRestoresItsScope() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppStore(snapshotURL: directory.appendingPathComponent("state.json"), startServices: false)
        store.switchToDemo(reset: true)
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .similar)))
        let group = try XCTUnwrap(store.sessionGroups.first { $0.memberIDs.count == 3 })
        let target = try XCTUnwrap(group.memberIDs.first)
        store.decide(.delete, ids: [target])
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .similar)))
        let session = try XCTUnwrap(store.session)
        XCTAssertTrue(session.similarReviewIDs.isEmpty)
        XCTAssertEqual(store.pendingReviews.map { $0.photo.id }, [target])
        let readable = Set(group.memberIDs)
        let unmarked = try XCTUnwrap(store.similarSelection(for: group, readable: readable)).plan(.saveChoices)
        XCTAssertTrue(store.saveSimilarSelection(unmarked))
        XCTAssertTrue(store.session?.similarReviewIDs.isEmpty == true)
        XCTAssertEqual(store.pendingReviews.map { $0.photo.id }, [target])
        var draft = SimilarGroupDraft()
        draft.setDecision(.delete, for: target)
        XCTAssertTrue(store.updateSimilarDraft(draft, groupID: group.id))
        let plan = try XCTUnwrap(store.similarSelection(for: group, readable: readable)).plan(.saveChoices)
        XCTAssertTrue(store.saveSimilarSelection(plan))
        XCTAssertEqual(store.session?.similarReviewIDs, [target])
        store.undo()
        XCTAssertTrue(store.session?.similarReviewIDs.isEmpty == true)
        XCTAssertEqual(store.pendingReviews.map { $0.photo.id }, [target])
    }

    func testSimilarGroupDraftPersistsAndSavingExplicitMarkIsAtomic() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo(reset: true)
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .similar)))
        let group = try XCTUnwrap(store.sessionGroups.first { $0.memberIDs.count == 3 })
        let ids = group.memberIDs
        let keep = Set(ids.prefix(2)), pending = Set(ids.suffix(1))
        XCTAssertTrue(store.updateSimilarDraft(SimilarGroupDraft(choices: [ids[0]: true], skipped: true), groupID: group.id))
        XCTAssertTrue(store.pendingReviews.isEmpty)
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.session?.similarDrafts?[group.id]?.choices, [ids[0]: true])
        let stale = try XCTUnwrap(store.similarSelection(for: group, readable: Set(ids))).plan(.saveChoices)
        var draft = SimilarGroupDraft()
        draft.setDecision(.delete, for: ids[2])
        XCTAssertTrue(store.updateSimilarDraft(draft, groupID: group.id))
        XCTAssertFalse(store.saveSimilarSelection(stale))
        let plan = try XCTUnwrap(store.similarSelection(for: group, readable: Set(ids))).plan(.saveChoices)
        XCTAssertTrue(store.saveSimilarSelection(plan))
        XCTAssertEqual(store.session?.undoHistory.count, 1)
        XCTAssertEqual(Set(store.pendingReviews.map { $0.photo.id }), pending)
        for id in keep { XCTAssertEqual(store.history.record(id, source: .demo)?.status, .keep) }
        store.undo()
        XCTAssertTrue(store.pendingReviews.isEmpty)
        XCTAssertTrue(store.session?.decisions.isEmpty == true)
        XCTAssertTrue(store.updateSimilarDraft(draft, groupID: group.id))
        let offline = try XCTUnwrap(store.similarSelection(for: group, readable: keep)).plan(.saveChoices)
        XCTAssertTrue(store.saveSimilarSelection(offline))
        XCTAssertTrue(store.session?.pendingIDs.isEmpty == true)
        XCTAssertEqual(Set(store.session?.laterIDs ?? []), pending)
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .similar)))
        XCTAssertFalse(store.saveSimilarSelection(plan))
        XCTAssertTrue(store.updateSimilarDraft(draft, groupID: group.id))
        let locked = try XCTUnwrap(store.similarSelection(for: group, readable: Set(ids)))
        XCTAssertTrue(locked.isLocked(ids[0]))
        XCTAssertFalse(locked.canMarkForDeletion(ids[0]))
        XCTAssertEqual(locked.plan(.saveChoices).pendingCount, 1)
        XCTAssertEqual(locked.plan(.saveChoices).keepCount, 2)
        XCTAssertTrue(store.session?.pendingIDs.isEmpty == true)
    }

}
#endif
