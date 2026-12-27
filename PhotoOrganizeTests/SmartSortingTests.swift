import XCTest
@testable import PhotoOrganize

final class SmartSortingTests: XCTestCase {
    func testRenameProtectsLabelsAndOnlyTouchesTheChosenLibrary() throws {
        var index = PhotoOriginIndex()
        let box = CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.4)
        let original = PersonMark(name: "Ann", bounds: box, modifiedAt: Date())
        let other = PersonMark(name: "Jo")
        index.setMarks([original, other], id: "a", source: .demo)
        index.setMarks([original], id: "a", source: .system)
        let edit = PersonRename(source: .demo, original: "Ann", counts: index.personCounts(in: .demo))
        for invalid in [" Ann ", "  ", " Jo ", "jO", "Ｊｏ", String(repeating: "x", count: 51)] {
            XCTAssertFalse(index.renamePerson(edit, to: invalid, source: .demo))
        }
        XCTAssertFalse(index.renamePerson(edit, to: "Annie", source: .system))
        XCTAssertTrue(index.renamePerson(edit, to: " ANN ", source: .demo))
        let result = index.marks(for: "a", source: .demo)
        XCTAssertEqual(result.map(\.name), ["ANN", "Jo"])
        XCTAssertEqual(result.first?.id, original.id)
        XCTAssertEqual(result.first?.bounds, box)
        XCTAssertEqual(result.first?.modifiedAt, original.modifiedAt)
        XCTAssertEqual(index.people(in: .system), ["Ann"])
        XCTAssertFalse(index.renamePerson(edit, to: "Annie", source: .demo))
    }

    func testPartialReviewCountsOnlyRemainingRemovalRequests() {
        let rows = [
            PendingReview(source: .demo, photo: PhotoItem(id: "a"), intent: .delete, reason: .offline),
            PendingReview(source: .demo, photo: PhotoItem(id: "b"), intent: .delete, reason: .inaccessible),
            PendingReview(source: .demo, photo: PhotoItem(id: "c"), intent: .later, reason: .marked)
        ]
        XCTAssertEqual(ReviewSelection.remainingCount(rows, submitting: ["a"]), 1)
        XCTAssertEqual(ReviewSelection.remainingCount(rows, submitting: ["a", "b"]), 0)
        XCTAssertEqual(ReviewSelection.remainingCount(rows, submitting: []), 2)
    }

    func testEditsAndMembershipInvalidateCorrectionsButFavoritesDoNot() throws {
        let group = PhotoGroup(id: "g", kind: .similar, memberIDs: ["a","b"], suggestedKeepID: "a", reason: "")
        var items = ["a": PhotoItem(id: "a"), "b": PhotoItem(id: "b")]
        var index = SimilarityCorrections()
        index.dismiss(group, source: .system, items: items)
        items["a"]?.isFavorite = true
        XCTAssertTrue(index.hides(group, source: .system, items: items))
        XCTAssertFalse(index.hides(group, source: .demo, items: items))
        var changed = group
        changed.kind = .duplicate
        XCTAssertFalse(index.hides(changed, source: .system, items: items))
        changed = group; changed.memberIDs.append("c")
        XCTAssertFalse(index.hides(changed, source: .system, items: items))
        items["a"]?.modifiedAt = Date()
        XCTAssertFalse(index.hides(group, source: .system, items: items))
    }

    func testCorrectionsAcceptCachedSignaturesAndBatchSignaturesMatchIndividualOnes() {
        let group = PhotoGroup(id: "g", kind: .similar, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "")
        var items = ["a": PhotoItem(id: "a", createdAt: Date(timeIntervalSince1970: 10)), "b": PhotoItem(id: "b")]
        var corrections = SimilarityCorrections()
        corrections.dismiss(group, source: .system, items: items)
        var cache = PhotoSignatureCache()
        func isHidden() -> Bool {
            corrections.hides(group, source: .system) { id in items[id].map { cache.signature(for: $0) } }
        }
        XCTAssertTrue(isHidden())
        items["a"]?.isFavorite = true
        XCTAssertTrue(isHidden(), "A favorite change is not an edit")
        items["a"]?.modifiedAt = Date(timeIntervalSince1970: 20)
        XCTAssertFalse(isHidden(), "An edited member makes the comparison useful again")
        items["b"] = nil
        XCTAssertFalse(isHidden(), "A removed member is never hidden")

        let edited = items["a"]!
        XCTAssertEqual(cache.signature(for: edited), PhotoAnalysisRecord.signature(for: edited))
        var detached = PhotoSignatureCache()
        _ = detached.signature(for: PhotoItem(id: "c"))
        cache.merge(detached)
        XCTAssertEqual(cache.signature(for: edited), PhotoAnalysisRecord.signature(for: edited),
                       "A merged pass must not replace a newer entry")

        let library = [edited, PhotoItem(id: "b", pixelWidth: 100), PhotoItem(id: "c", isLive: true)]
        let batch = PhotoAnalysisRecord.signatures(for: library)
        XCTAssertEqual(Set(batch.keys), Set(library.map(\.id)))
        for item in library { XCTAssertEqual(batch[item.id], PhotoAnalysisRecord.signature(for: item), item.id) }

        let bytes: [UInt8] = [0x00, 0x0f, 0x10, 0xa5, 0xff]
        XCTAssertEqual(bytes.hexEncoded, bytes.map { String(format: "%02x", $0) }.joined())
    }
}

#if canImport(UIKit)
import UIKit
import SwiftUI
import Vision

private actor BurstFixture: PhotoAnalysisResources {
    let data: [String: PhotoFeatureResult]
    var reads = 0
    init(_ data: [String: PhotoFeatureResult]) { self.data = data }
    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        XCTAssertFalse(allowNetwork)
        return PhotoDigestResult(digest: item.id, needsNetwork: false)
    }
    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        XCTAssertFalse(allowNetwork)
        reads += 1
        return data[item.id]!
    }
}

@MainActor final class SmartDeviceTests: XCTestCase {
    private func sample() throws -> UIImage {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "astronaut", withExtension: "png"))
        return try XCTUnwrap(UIImage(contentsOfFile: url.path))
    }
    private func blurred(_ image: UIImage) throws -> UIImage {
        let input = CIImage(cgImage: try XCTUnwrap(image.cgImage))
        let blurred = input.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 1.5])
        return UIImage(cgImage: try XCTUnwrap(CIContext().createCGImage(blurred, from: input.extent)))
    }

    func testRealVisionFaceAndQuality() async throws {
        let image = try sample(), soft = try blurred(image)
        let faces = await VisionSorting.shared.faces(in: image)
        let first = try XCTUnwrap(faces.first)
        let ref = await VisionSorting.shared.reference(for: first)
        let target = try XCTUnwrap(ref)
        let result = await VisionSorting.shared.closest(to: target, in: image)
        XCTAssertNotNil(result)
        let a = await VisionSorting.shared.assess(image), b = await VisionSorting.shared.assess(soft)
        let clear = try XCTUnwrap(a), blur = try XCTUnwrap(b)
        XCTAssertNotNil(clear.face)
        XCTAssertGreaterThan(clear.sharpness, blur.sharpness)
        XCTAssertEqual(ShotQuality.recommendation(["a":clear,"b":blur])?.id, "a")
        XCTAssertNil(ShotQuality.recommendation(["a":clear,"b":clear]))
        print("SMART_FACE count=\(faces.count) quality=\(clear.face ?? 0) blur=\(blur.face ?? 0) sharp=\(clear.sharpness) soft=\(blur.sharpness)")
    }

    func testBurstRescueAndCache() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let image = try sample(), soft = try blurred(image)
        func result(_ image: UIImage) throws -> PhotoFeatureResult {
            PhotoFeatureResult(feature: try XCTUnwrap(PhotoKitAnalysisResources.makeFeature(from: image)), needsNetwork: false,
                               fingerprint: try XCTUnwrap(BurstFingerprint(try XCTUnwrap(image.cgImage))))
        }
        let a = try result(image), b = try result(soft)
        let inputs = [PhotoItem(id: "a", createdAt: Date(timeIntervalSince1970: 1), pixelWidth: 512, pixelHeight: 512),
                      PhotoItem(id: "b", createdAt: Date(timeIntervalSince1970: 2), pixelWidth: 512, pixelHeight: 512)]
        var distance: Float = 0
        try a.feature!.computeDistance(&distance, to: b.feature!)
        let bits = (a.fingerprint!.gradient ^ b.fingerprint!.gradient).nonzeroBitCount
        print("SMART_BURST distance=\(distance) bits=\(bits)")
        XCTAssertTrue(a.fingerprint!.matches(b.fingerprint!, lhs: inputs[0], rhs: inputs[1], distance: 0.7))
        var screenshot = inputs[1]; screenshot.isScreenshot = true
        XCTAssertFalse(a.fingerprint!.matches(b.fingerprint!, lhs: inputs[0], rhs: screenshot, distance: 0.7))
        var old = inputs[1]; old.createdAt = Date(timeIntervalSince1970: 100)
        XCTAssertFalse(a.fingerprint!.matches(b.fingerprint!, lhs: inputs[0], rhs: old, distance: 0.7))
        let fixture = BurstFixture(["a":a,"b":b])
        for _ in 0..<2 {
            let scan = PhotoAnalyzer(cacheURL: root, resources: fixture)
            let output = await scan.analyze(inputs) { _, _ in }
            XCTAssertEqual(output.groups.map(\.kind), [.similar])
        }
        let reads = await fixture.reads
        XCTAssertEqual(reads, 2)
    }

    func testBoundedPreloadAcrossPageBoundaryAndWarmScan() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let image = try sample()
        let observation = try XCTUnwrap(PhotoKitAnalysisResources.makeFeature(from: image))
        let feature = PhotoFeatureResult(feature: observation, needsNetwork: false,
            fingerprint: BurstFingerprint(try XCTUnwrap(image.cgImage)))
        let items = (0..<120).map { PhotoItem(id: String($0), createdAt: Date(timeIntervalSince1970: Double($0)), pixelWidth: 512, pixelHeight: 512) }
        let fixture = BurstFixture(Dictionary(uniqueKeysWithValues: items.map { ($0.id, feature) }))
        for pass in 1...2 {
            let start = Date()
            let scan = PhotoAnalyzer(cacheURL: root, resources: fixture)
            let output = await scan.analyze(items) { _, _ in }
            let reads = await fixture.reads
            XCTAssertEqual(output.analyzedCount, 120)
            XCTAssertEqual(reads, 120)
            XCTAssertTrue(output.groups.contains { $0.memberIDs.contains("23") && $0.memberIDs.contains("24") })
            XCTAssertTrue(output.groups.allSatisfy { $0.memberIDs.count <= 30 && $0.kind == .similar })
            print("SMART_PAGE pass=\(pass) ms=\(-start.timeIntervalSinceNow * 1000) reads=\(reads)")
        }
    }

    func testPinAndArchiveAreIndependentOfDecisions() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("test.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        XCTAssertTrue(store.startSession(scope: PhotoScope()))
        let ids = store.session?.photoIDs
        let destination = PhotoAlbum(id: "demo-saved", name: "保存样例")
        store.togglePin(destination)
        try await store.addToAlbum(destination, photoID: "demo-2")
        try await store.addToAlbum(destination, photoID: "demo-2")
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.session?.photoIDs, ids)
        XCTAssertEqual(restored.session?.decisions.count, 0)
        XCTAssertEqual(restored.photo("demo-2")?.albums?.filter { $0 == destination }.count, 1)
        XCTAssertEqual(restored.albumShortcuts.sections([destination], source: .demo).pins, [destination])
        restored.togglePin(destination)
        XCTAssertEqual(restored.albumShortcuts.sections([destination], source: .demo).history, [destination])
        XCTAssertEqual(restored.albumShortcuts.sections([destination], source: .system).rest, [destination])
    }

    func testManualNamesCountAsPeopleAndEnergyRecoveryRespectsPause() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("labels.json"), startServices: false)
        store.switchToDemo()
        var a = PhotoItem(id: "a")
        a.contentClassification = PhotoContentClassification(hasPeople: false)
        let b = PhotoItem(id: "b")
        store.photos = [a,b]
        for photo in [a,b] { XCTAssertTrue(store.markPerson("Alex", photo: photo, bounds: nil)) }
        let summary = try XCTUnwrap(store.scopePreviewInput(preset: .custom)
            .summarize(scope: PhotoScope(personName: "Alex"), preset: .custom, seed: 1))
        XCTAssertEqual(summary.categoryCounts[.people], 2)
        XCTAssertEqual(summary.categoryCounts[.noPeople], 0)
        XCTAssertEqual(store.items(in: PhotoScope(category: .people)).count, 2)
        store.stopAnalysis()
        store.energyDidChange(limited: true)
        XCTAssertTrue(store.energyLimited)
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        store.energyDidChange(limited: false)
        XCTAssertTrue(store.analysisPausedByUser)
        XCTAssertFalse(store.analyzing)
        store.switchToDemo(reset: true)
        XCTAssertTrue(store.origins.people(in: .demo).isEmpty)
    }

    func testNativeSortingViewsWithIsolatedDemo() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("views.json"), startServices: false)
        store.switchToDemo()
        XCTAssertTrue(store.startSession(scope: PhotoScope(category: .similar)))
        let group = try XCTUnwrap(store.sessionGroups.first)
        let photo = try XCTUnwrap(store.photo(group.memberIDs[0]))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        defer { window.isHidden = true }
        let views = [
            AnyView(GroupPreviewView(group: group, currentID: photo.id)),
            AnyView(AlbumPickerView(photo: photo)),
            AnyView(NavigationStack { FaceLabelView(photo: photo) }),
            AnyView(SortingPracticeView()), AnyView(HighlightsView(ids: Array(store.photos.prefix(6).map { $0.id }))),
            AnyView(FilingTray(photo: photo, more: {}, close: {}))
        ]
        for (i, view) in views.enumerated() {
            let host = UIHostingController(rootView: view.environment(store))
            window.rootViewController = host
            window.makeKeyAndVisible()
            try await Task.sleep(for: .milliseconds(430))
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                XCTAssertTrue(host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true))
            }
            XCTAssertGreaterThan(image.size.width, 300)
            let attachment = XCTAttachment(image: image)
            attachment.name = "Smart device view \(i)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertEqual(store.session?.decisions.count, 0)
    }

    func testRenamePersistsAcrossPinnedAndActiveScopesWithoutMovingCards() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        for id in ["demo-1", "demo-2"] {
            XCTAssertTrue(store.markPerson("Ann", photo: try XCTUnwrap(store.photo(id)), bounds: nil))
        }
        let scope = PhotoScope(personName: "Ann")
        let pin = SavedRound(source: .demo, title: "Trip", scope: scope, preset: .custom)
        XCTAssertTrue(store.toggleSavedRound(pin))
        XCTAssertTrue(store.startSession(scope: scope))
        store.decide(.later, ids: ["demo-1"])
        let before = try XCTUnwrap(store.session)
        let edit = PersonRename(source: .demo, original: "Ann", counts: store.origins.personCounts(in: .demo))
        XCTAssertEqual(edit.counts["Ann"], 2)
        XCTAssertTrue(store.renamePerson(edit, to: " Annie "))
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.savedRounds.first?.scope.personName, "Annie")
        XCTAssertEqual(restored.savedRounds.first?.title, "Trip")
        XCTAssertEqual(restored.savedRounds.first?.id, pin.id)
        XCTAssertEqual(restored.session?.scope.personName, "Annie")
        XCTAssertEqual(restored.session?.photoIDs, before.photoIDs)
        XCTAssertEqual(restored.session?.decisions, before.decisions)
        XCTAssertEqual(restored.session?.undoHistory.count, before.undoHistory.count)
        XCTAssertEqual(restored.pendingReviews.map { $0.photo.id }, ["demo-1"])
        XCTAssertEqual(restored.items(in: PhotoScope(personName: "Annie")).count, 2)
        XCTAssertTrue(restored.items(in: scope).isEmpty)

        // Inject a failed write to the temporary snapshot, not the real library.
        let secondEdit = PersonRename(source: .demo, original: "Annie", counts: restored.origins.personCounts(in: .demo))
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(restored.renamePerson(secondEdit, to: "Anne"))
        XCTAssertEqual(restored.origins.people(in: .demo), ["Annie"])
        XCTAssertEqual(restored.session?.scope.personName, "Annie")
        XCTAssertEqual(restored.savedRounds.first?.scope.personName, "Annie")
    }

    func testMarkFilterRelaunchAndRestore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        XCTAssertTrue(store.startSession(scope: PhotoScope(category: .similar)))
        let group = try XCTUnwrap(store.sessionGroups.first)
        let photo = try XCTUnwrap(store.photo(group.memberIDs[0]))
        let ids = store.session?.photoIDs
        XCTAssertTrue(store.correctSimilarity(group, restore: false))
        XCTAssertTrue(store.markPerson("A", photo: photo, bounds: CGRect(x: 0.1,y: 0.1,width: 0.2,height: 0.2)))
        XCTAssertTrue(store.markPerson("B", photo: photo, bounds: CGRect(x: 0.6,y: 0.1,width: 0.2,height: 0.2)))
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.session?.photoIDs, ids)
        XCTAssertEqual(restored.session?.decisions.count, 0)
        XCTAssertNil(restored.sessionGroup(containing: photo.id))
        XCTAssertTrue(restored.correctSimilarity(group, restore: true))
        XCTAssertNotNil(restored.sessionGroup(containing: photo.id))
        XCTAssertEqual(restored.items(in: PhotoScope(personName: "A")).map(\.id), [photo.id])
        XCTAssertEqual(restored.origins.people(in: .demo), ["A", "B"])
        XCTAssertTrue(restored.forgetPerson("A"))
        XCTAssertEqual(restored.origins.people(in: .demo), ["B"])
        XCTAssertTrue(restored.forgetPerson(nil))
        XCTAssertNil(restored.origins.peopleMarks)
    }
}
#endif

#if canImport(UIKit)
extension SmartDeviceTests {
    func testFilingNewAlbumBatchAndUndoPreserveEarlierMembership() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        let ids = Array(store.photos.prefix(2).map(\.id))
        XCTAssertEqual(ids.count, 2)
        let first = try await store.filePhotos([ids[0]], target: nil, name: "  Travel  ")
        XCTAssertEqual(first.album.name, "Travel")
        let counts = await store.filingCounts(for: ids + ids)
        XCTAssertEqual(counts?[first.album.id], 1)
        let unknown = await store.filingCounts(for: ids + ["missing"])
        XCTAssertNil(unknown)
        let batch = try await store.filePhotos(ids + ids, target: first.album)
        XCTAssertEqual(batch.ids, [ids[1]])
        do { try await store.undoAlbum(first); XCTFail("stale receipt") } catch {}
        try await store.undoAlbum(batch)
        let restored = AppStore(snapshotURL: url, startServices: false)
        let albums = await restored.filingDestinations()
        XCTAssertTrue(albums.contains(first.album))
        XCTAssertTrue(restored.photo(ids[0])?.albums?.contains(first.album) == true)
        XCTAssertFalse(restored.photo(ids[1])?.albums?.contains(first.album) == true)
        XCTAssertTrue(restored.pendingReviews.isEmpty)
        do { _ = try await store.filePhotos(["missing"], target: nil, name: "X"); XCTFail("unavailable") } catch {}
    }

    func testReviewGroupIsReadOnlyAndExcludesProtectedPhotos() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("state.json"), startServices: false)
        store.switchToDemo()
        XCTAssertTrue(store.startSession(scope: PhotoScope(category: .similar)))
        let group = try XCTUnwrap(store.sessionGroups.first)
        let id = group.memberIDs[0], kept = group.memberIDs[1]
        store.decide(.delete, ids: [id])
        store.decide(.keep, ids: [kept])
        let original = store.session?.decisions
        let initialRevision = store.reviewGroupRevision
        let found = await store.reviewGroups(for: [id])
        XCTAssertTrue(found[id]?.memberIDs.contains(kept) == true)
        store.scopeRevision &+= 1
        XCTAssertEqual(store.reviewGroupRevision, initialRevision, "A filter metadata refresh should leave comparisons in place")
        XCTAssertEqual(original, store.session?.decisions)
        XCTAssertTrue(store.protect(try XCTUnwrap(store.photo(kept))))
        XCTAssertNotEqual(store.reviewGroupRevision, initialRevision, "Protection must invalidate old full-group warnings")
        let revised = await store.reviewGroups(for: [id])
        XCTAssertFalse(revised[id]?.memberIDs.contains(kept) == true)
    }
}
#endif

extension SmartSortingTests {
    func testRoundSizesMatchPreviewAndProtectGroups() throws {
        let photos = (0..<100).map { PhotoItem(id: "p\($0)") }
        let input = ScopePreviewInput(photos: photos, groups: [], source: .demo, protection: PhotoProtection(),
                                      origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex(),
                                      localOriginals: [:], history: OrganizeHistory(), pendingReviews: [])
        for size in [10, 20, 50] {
            let task = SavedRound(source: .demo, title: "A", scope: PhotoScope(), preset: .randomTwenty, size: size)
            let plan = try XCTUnwrap(input.makeRound(task, seed: 10, now: Date()))
            let summary = input.summarize(scope: task.scope, preset: task.preset, seed: 10, targetCount: size)
            XCTAssertEqual(Set(plan.photoIDs).count, size)
            XCTAssertEqual(summary?.swipeCount, plan.newCount)
        }
        let burst = Array(photos.prefix(12))
        let group = PhotoGroup(id: "g", kind: .similar, memberIDs: burst.map(\.id), suggestedKeepID: "p0", reason: "")
        let plan = RoundPlanner.plan(photos: burst, groups: [group], scope: PhotoScope(), preset: .randomTwenty,
                                     handled: [], seed: 19, targetCount: 10)
        XCTAssertEqual(plan.photoIDs.count, 12)
    }

    func testExactAnniversaryAndLargeLibrary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 28800)!
        func day(_ year: Int, _ day: Int = 20) -> Date {
            calendar.date(from: DateComponents(year: year, month: 12, day: day, hour: 1))!
        }
        let now = day(2026)
        var photos = [PhotoItem(id: "last", createdAt: day(2025)), PhotoItem(id: "older", createdAt: day(2023)),
                      PhotoItem(id: "just", createdAt: now), PhotoItem(id: "done", createdAt: day(2024))]
        let other = day(2025, 21)
        for i in 0..<99_996 { photos.append(PhotoItem(id: "other\(i)", createdAt: other)) }
        var history = OrganizeHistory()
        history.set(.keep, photo: photos[3], source: .demo)
        let input = ScopePreviewInput(photos: photos, groups: [], source: .demo, protection: PhotoProtection(),
                                      origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex(),
                                      localOriginals: [:], history: history, pendingReviews: [])
        let task = SavedRound(source: .demo, title: "Today", scope: PhotoScope(), preset: .custom, anniversary: true)
        let start = Date()
        let plan = try XCTUnwrap(input.makeRound(task, seed: 0, now: now, calendar: calendar))
        print("ANNIVERSARY_100K_MS \(Date().timeIntervalSince(start) * 1000)")
        XCTAssertEqual(plan.photoIDs, ["last", "older"])
    }
}

#if canImport(UIKit)
extension SmartDeviceTests {
    func testVisionHighlightCacheAndBoundedSample() async throws {
        let ids = (0..<100_000).map(String.init)
        let sampled = HighlightsView.sample(ids)
        XCTAssertEqual(sampled.count, 24)
        XCTAssertEqual(sampled.first, ids.first)
        XCTAssertEqual(sampled.last, ids.last)
        try XCTSkipUnless(SortingEnergy.permitsAnalysis)
        let image = try sample()
        let key = HighlightScorer.Key(id: "fixture", modified: nil, epoch: UUID())
        let scorer = HighlightScorer()
        let score = await scorer.score(image, key: key)
        let value = try XCTUnwrap(score)
        let cached = await scorer.cached(key)
        XCTAssertEqual(cached?.value, value.value)
        let stale = await scorer.cached(.init(id: key.id, modified: Date(), epoch: key.epoch))
        XCTAssertNil(stale)
        print("VISION_HIGHLIGHT score=\(value.value) utility=\(value.utility)")
    }

    func testPinnedFilterRoundTripAndFinishedKeeps() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        let pinned = SavedRound(source: .demo, title: "Tickets", scope: PhotoScope(category: .screenshots), preset: .randomTwenty, size: 10)
        XCTAssertTrue(store.toggleSavedRound(pinned))
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.savedRounds, [pinned])
        let started = await restored.startRound(pinned)
        XCTAssertTrue(started)
        XCTAssertEqual(restored.session?.roundSize, 10)
        XCTAssertEqual(Set(restored.session?.photoIDs ?? []), ["demo-10","demo-11"])
        restored.decide(.keep, ids: ["demo-10"])
        restored.decide(.later, ids: ["demo-11"])
        XCTAssertTrue(restored.finishSwipeRun())
        XCTAssertEqual(restored.finishedKeeps, ["demo-10"])
        XCTAssertTrue(restored.toggleSavedRound(pinned))
        XCTAssertTrue(restored.savedRounds.isEmpty)
    }
}
#endif

#if targetEnvironment(simulator)
import Photos
import os

extension SmartDeviceTests {
    /// Only a dedicated throwaway simulator should opt into fixture creation.
    func testDisposableSimulatorAlbumEdits() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_DISPOSABLE_SIM"] == "1")
        let library = PhotoLibraryService()
        XCTAssertEqual(library.authorization, .authorized)
        let photo = try sample()
        let created = OSAllocatedUnfairLock(initialState: [String]())
        try await PHPhotoLibrary.shared().performChanges {
            for _ in 0..<2 {
                let request = PHAssetChangeRequest.creationRequestForAsset(from: photo)
                if let id = request.placeholderForCreatedAsset?.localIdentifier { created.withLock { $0.append(id) } }
            }
        }
        let ids = created.withLock { $0 }
        XCTAssertEqual(ids.count, 2)
        let first = try await library.file([ids[0]], in: nil, newName: "Travel QA")
        let batch = try await library.file(ids, in: first.album)
        XCTAssertEqual(batch.ids, [ids[1]])
        let duplicate = try await library.file(ids, in: first.album)
        XCTAssertTrue(duplicate.ids.isEmpty)
        try await library.undoFiling(batch)
        let album = try XCTUnwrap(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [first.album.id], options: nil).firstObject)
        let members = PHAsset.fetchAssets(in: album, options: nil)
        XCTAssertEqual(members.count, 1)
        XCTAssertEqual(members.firstObject?.localIdentifier, ids[0])
        XCTAssertEqual(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).count, 2)
        let format = await library.resourceFormats(ids[0])
        XCTAssertNotNil(format)
    }
}
#endif
