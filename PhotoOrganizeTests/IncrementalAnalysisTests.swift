import XCTest
@testable import PhotoOrganize

final class PhotoAnalysisCacheTests: XCTestCase {
    func testAtomicCheckpointSurvivesNewCacheInstanceAndInvalidatesEditedPhoto() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let item = PhotoItem(id: "a", modifiedAt: Date(timeIntervalSince1970: 100))
        var record = PhotoAnalysisRecord(item: item)
        record.digest = "verified"
        record.originalChecked = true
        let cache = PhotoAnalysisCache(directory: url)
        cache.save(record, for: item)
        let restored = PhotoAnalysisCache(directory: url)
        XCTAssertEqual(restored.record(for: item).digest, "verified")
        var favorite = item; favorite.isFavorite = true
        XCTAssertEqual(restored.record(for: favorite).digest, "verified")
        var edited = item; edited.modifiedAt = Date(timeIntervalSince1970: 101)
        XCTAssertNil(restored.record(for: edited).digest)
        XCTAssertFalse(restored.record(for: edited).originalChecked)
    }

    func testPrunesRemovedAssetsAndRecoversCorruptAndOldVersionRecords() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = PhotoAnalysisCache(directory: url)
        let a = PhotoItem(id: "a"), b = PhotoItem(id: "b")
        var record = PhotoAnalysisRecord(item: a); record.digest = "a"
        cache.save(record, for: a)
        var old = PhotoAnalysisRecord(item: b); old.signature = "obsolete"; old.digest = "b"
        cache.save(old, for: b)
        XCTAssertNil(cache.record(for: b).digest)
        cache.retainOnly([a.id])
        let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        try Data("broken checkpoint".utf8).write(to: files[0])
        XCTAssertNil(cache.record(for: a).digest)
    }
}

#if canImport(UIKit)
import UIKit
import Vision

private actor FixtureAnalysisResources: PhotoAnalysisResources {
    private let observation: VNFeaturePrintObservation
    private let sameDigest: Bool
    private let cloud: Set<String>
    private let holdOriginal: String?
    private let holdFeature: String?
    private let held: XCTestExpectation?
    private(set) var originalReads: [String] = []
    private(set) var featureReads: [String] = []

    init(observation: VNFeaturePrintObservation, sameDigest: Bool = false, cloud: Set<String> = [],
         holdOriginal: String? = nil, holdFeature: String? = nil, held: XCTestExpectation? = nil) {
        self.observation = observation; self.sameDigest = sameDigest; self.cloud = cloud
        self.holdOriginal = holdOriginal; self.holdFeature = holdFeature; self.held = held
    }

    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        originalReads.append(item.id + (allowNetwork ? ":network" : ":local"))
        if item.id == holdOriginal {
            held?.fulfill()
            try? await Task.sleep(for: .seconds(30))
        }
        if cloud.contains(item.id) && !allowNetwork { return PhotoDigestResult(digest: nil, needsNetwork: true) }
        return PhotoDigestResult(digest: sameDigest ? "same-original" : item.id + "-original", needsNetwork: false)
    }

    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        featureReads.append(item.id + (allowNetwork ? ":network" : ":local"))
        if item.id == holdFeature {
            held?.fulfill()
            try? await Task.sleep(for: .seconds(30))
        }
        return PhotoFeatureResult(feature: cloud.contains(item.id) && !allowNetwork ? nil : observation,
                                  needsNetwork: cloud.contains(item.id) && !allowNetwork)
    }
}

@MainActor
final class IncrementalPhotoAnalyzerTests: XCTestCase {
    private func observation() throws -> VNFeaturePrintObservation {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128)).image { context in
            UIColor.blue.setFill(); context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            UIColor.yellow.setFill(); context.fill(CGRect(x: 15, y: 20, width: 60, height: 75))
        }
        return try XCTUnwrap(PhotoKitAnalysisResources.makeFeature(from: image))
    }
    private func photos(_ ids: [String]) -> [PhotoItem] {
        ids.enumerated().map { index, id in
            PhotoItem(id: id, createdAt: Date(timeIntervalSince1970: 100 + Double(index)), pixelWidth: 128, pixelHeight: 128)
        }
    }
    private func url() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testNewPhotosCompareAgainstCachedDuplicatesAfterRelaunchWithoutRereadingOriginals() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation()
        let first = FixtureAnalysisResources(observation: feature, sameDigest: true)
        let ab = photos(["a", "b"])
        let initial = await PhotoAnalyzer(cacheURL: url, resources: first).analyze(ab) { _, _ in }
        XCTAssertEqual(initial.groups.first?.kind, .duplicate)
        let second = FixtureAnalysisResources(observation: feature, sameDigest: true)
        let restored = expectation(description: "Only the two existing photos have saved records")
        let result = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(photos(["a", "b", "c"]),
            access: PhotoAnalysisAccess(cacheRestored: { count in
                XCTAssertEqual(count, 2)
                restored.fulfill()
            })) { _, _ in }
        await fulfillment(of: [restored], timeout: 3)
        let reads = await second.originalReads, features = await second.featureReads
        XCTAssertEqual(reads, ["c:local"])
        XCTAssertEqual(features, ["c:local"])
        XCTAssertEqual(Set(try XCTUnwrap(result.groups.first).memberIDs), ["a", "b", "c"])
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.unavailableCount, 0)
    }

    func testCachedVisionFeaturesMatchNewPhotosAndEditingOnlyRecomputesEditedAsset() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation()
        let first = FixtureAnalysisResources(observation: feature)
        let items = photos(["a", "b", "c"])
        _ = await PhotoAnalyzer(cacheURL: url, resources: first).analyze(Array(items.prefix(2))) { _, _ in }
        let second = FixtureAnalysisResources(observation: feature)
        let result = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(items) { _, _ in }
        let reads = await second.originalReads, features = await second.featureReads
        XCTAssertEqual(reads, ["c:local"]); XCTAssertEqual(features, ["c:local"])
        XCTAssertEqual(result.groups.first?.kind, .similar)
        XCTAssertEqual(Set(try XCTUnwrap(result.groups.first).memberIDs), ["a", "b", "c"])
        var edited = items; edited[1].modifiedAt = Date(); edited[0].isFavorite = true
        let third = FixtureAnalysisResources(observation: feature)
        let updated = await PhotoAnalyzer(cacheURL: url, resources: third).analyze(edited) { _, _ in }
        let editReads = await third.originalReads, editFeatures = await third.featureReads
        XCTAssertEqual(editReads, ["b:local"]); XCTAssertEqual(editFeatures, ["b:local"])
        XCTAssertEqual(updated.groups.first?.suggestedKeepID, "a")
        let fourth = FixtureAnalysisResources(observation: feature)
        let removed = await PhotoAnalyzer(cacheURL: url, resources: fourth).analyze([items[0]]) { _, _ in }
        XCTAssertTrue(removed.groups.isEmpty)
        let removedReads = await fourth.originalReads, removedFeatures = await fourth.featureReads
        XCTAssertTrue(removedReads.isEmpty); XCTAssertTrue(removedFeatures.isEmpty)
    }

    func testKilledLocalCheckResumesFromPerAssetCheckpoint() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation(), items = photos(["a", "b"])
        let held = expectation(description: "Second original started")
        let first = FixtureAnalysisResources(observation: feature, holdOriginal: "b", held: held)
        let task = Task { await PhotoAnalyzer(cacheURL: url, resources: first).analyze(items) { _, _ in } }
        await fulfillment(of: [held], timeout: 10)
        task.cancel(); _ = await task.value
        let second = FixtureAnalysisResources(observation: feature)
        let availability = expectation(description: "Restored original availability checkpoint")
        let resumedCount = expectation(description: "Local progress starts with one reused item")
        let access = PhotoAnalysisAccess(cachedOriginalAvailability: { id, record in
            if id == "a" {
                XCTAssertTrue(record.available)
                XCTAssertTrue(record.isRecent)
                availability.fulfill()
            }
        }, localCheckProgress: { count in
            if count == 1 { resumedCount.fulfill() }
        }, cacheRestored: { count in
            XCTAssertEqual(count, 1, "An interrupted original pass must report the saved partial result")
        })
        _ = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(items, access: access) { _, _ in }
        await fulfillment(of: [availability, resumedCount], timeout: 3)
        let reads = await second.originalReads
        XCTAssertEqual(reads, ["b:local"], "The completed a checkpoint survives without an AppStore save")
    }

    func testCancelledComparisonResumesSavedVisionFeaturesAndCorruptFeatureIsRebuilt() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation(), items = photos(["a", "b"])
        let held = expectation(description: "Second feature started")
        let first = FixtureAnalysisResources(observation: feature, holdFeature: "b", held: held)
        let task = Task { await PhotoAnalyzer(cacheURL: url, resources: first).analyze(items) { _, _ in } }
        await fulfillment(of: [held], timeout: 10)
        task.cancel(); _ = await task.value
        let second = FixtureAnalysisResources(observation: feature)
        let result = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(items) { _, _ in }
        let reads = await second.originalReads, features = await second.featureReads
        XCTAssertTrue(reads.isEmpty); XCTAssertEqual(features, ["b:local"])
        XCTAssertEqual(result.groups.first?.kind, .similar)
        let cache = PhotoAnalysisCache(directory: url)
        var broken = cache.record(for: items[0]); broken.feature = Data("bad feature".utf8)
        cache.save(broken, for: items[0])
        let third = FixtureAnalysisResources(observation: feature)
        let repaired = await PhotoAnalyzer(cacheURL: url, resources: third).analyze(items) { _, _ in }
        let repairReads = await third.originalReads, repairFeatures = await third.featureReads
        XCTAssertTrue(repairReads.isEmpty); XCTAssertEqual(repairFeatures, ["a:local"])
        XCTAssertEqual(repaired.groups.first?.kind, .similar)
    }

    func testCacheWriteFailureDoesNotDiscardSuccessfulOriginalReads() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        // A file in place of the directory simulates an unwritable cache.
        try Data("occupied".utf8).write(to: url)
        let resources = FixtureAnalysisResources(observation: try observation(), sameDigest: true)
        let result = await PhotoAnalyzer(cacheURL: url, resources: resources).analyze(photos(["a", "b"])) { _, _ in }
        XCTAssertEqual(result.groups.first?.kind, .duplicate)
        XCTAssertEqual(result.unavailableCount, 0)
    }

    func testCloudMissUpgradesOnlyMissingAssetsWithoutDiscardingLocalCache() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation(), items = photos(["a", "b"])
        let first = FixtureAnalysisResources(observation: feature, cloud: ["b"])
        let offline = await PhotoAnalyzer(cacheURL: url, resources: first).analyze(items) { _, _ in }
        XCTAssertEqual(offline.cloudUnavailableCount, 1)
        let second = FixtureAnalysisResources(observation: feature, cloud: ["b"])
        let online = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(items,
            access: PhotoAnalysisAccess(requestDownload: { true })) { _, _ in }
        let reads = await second.originalReads, features = await second.featureReads
        XCTAssertEqual(reads, ["b:local", "b:network"])
        XCTAssertEqual(features, ["b:local", "b:network"])
        XCTAssertEqual(online.cloudUnavailableCount, 0)
        XCTAssertEqual(online.groups.first?.kind, .similar)
    }

    func testUniqueDimensionsSkipOriginalHashingAndRehashWhenMatchingSizeArrives() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation()
        let a = PhotoItem(id: "a", createdAt: Date(timeIntervalSince1970: 100), pixelWidth: 1000, pixelHeight: 800)
        let b = PhotoItem(id: "b", createdAt: Date(timeIntervalSince1970: 50_000), pixelWidth: 1200, pixelHeight: 900)
        let first = FixtureAnalysisResources(observation: feature, sameDigest: true)
        let initial = await PhotoAnalyzer(cacheURL: url, resources: first).analyze([a, b]) { _, _ in }
        let firstReads = await first.originalReads
        XCTAssertTrue(firstReads.isEmpty, "Unique-dimension photos must skip expensive full-file hashing")
        XCTAssertEqual(initial.unavailableCount, 0)
        XCTAssertTrue(initial.groups.isEmpty)

        // Adding a photo that shares a's dimensions must automatically hash both a and c, still skipping b.
        let c = PhotoItem(id: "c", createdAt: Date(timeIntervalSince1970: 90_000), pixelWidth: 1000, pixelHeight: 800)
        let second = FixtureAnalysisResources(observation: feature, sameDigest: true)
        let updated = await PhotoAnalyzer(cacheURL: url, resources: second).analyze([a, b, c]) { _, _ in }
        let secondReads = await second.originalReads
        let secondFeatures = await second.featureReads
        XCTAssertEqual(Set(secondReads), ["a:local", "c:local"])
        XCTAssertEqual(secondFeatures, ["c:local"])
        XCTAssertEqual(updated.groups.count, 1)
        XCTAssertEqual(updated.groups.first?.kind, .duplicate)
        XCTAssertEqual(Set(try XCTUnwrap(updated.groups.first).memberIDs), ["a", "c"])
    }

    func testBlockLevelCacheReusesUnchangedTimeBlocksAndCompactsPerAssetFiles() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation()
        let oldA = PhotoItem(id: "old-a", createdAt: Date(timeIntervalSince1970: 100), pixelWidth: 200, pixelHeight: 200)
        let oldB = PhotoItem(id: "old-b", createdAt: Date(timeIntervalSince1970: 105), pixelWidth: 200, pixelHeight: 200)
        let newA = PhotoItem(id: "new-a", createdAt: Date(timeIntervalSince1970: 20_000), pixelWidth: 200, pixelHeight: 200)
        let newB = PhotoItem(id: "new-b", createdAt: Date(timeIntervalSince1970: 20_005), pixelWidth: 200, pixelHeight: 200)

        let first = FixtureAnalysisResources(observation: feature)
        let initial = await PhotoAnalyzer(cacheURL: url, resources: first).analyze([oldA, oldB, newA, newB]) { _, _ in }
        XCTAssertEqual(initial.groups.count, 2)

        // Compact index should replace loose per-asset checkpoint files. The
        // marker records which assets the index covers, to skip decoding it
        // on refreshes where no asset disappeared.
        let files = try FileManager.default.contentsOfDirectory(atPath: url.path)
        XCTAssertEqual(Set(files), ["compact-index.plist", "library-ids.bin"])

        // Adding one photo to the newest block only computes that single photo.
        let newC = PhotoItem(id: "new-c", createdAt: Date(timeIntervalSince1970: 20_010), pixelWidth: 200, pixelHeight: 200)
        let second = FixtureAnalysisResources(observation: feature)
        let progressStart = expectation(description: "Resumed progress starts from cached block instead of 0")
        let progressLock = NSLock()
        var sawNonZeroStart = false
        let updated = await PhotoAnalyzer(cacheURL: url, resources: second).analyze([oldA, oldB, newA, newB, newC]) { done, total in
            progressLock.lock()
            if !sawNonZeroStart && done == 2 && total == 5 {
                sawNonZeroStart = true
                progressStart.fulfill()
            }
            progressLock.unlock()
        }
        await fulfillment(of: [progressStart], timeout: 3)
        let reads = await second.originalReads
        let features = await second.featureReads
        XCTAssertEqual(reads, ["new-c:local"])
        XCTAssertEqual(features, ["new-c:local"])
        XCTAssertEqual(updated.groups.count, 2)
        let memberSets = Set(updated.groups.map { Set($0.memberIDs) })
        XCTAssertEqual(memberSets, [Set(["old-a", "old-b"]), Set(["new-a", "new-b", "new-c"])])
    }

    func testProgressiveBatchesStreamNewestGroupsAndResumeFromCompletedBatch() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation()
        // Two distant time blocks: older block (130 items) and newer block (125 items).
        let older = (0..<130).map { i in
            PhotoItem(id: "old-\(i)", createdAt: Date(timeIntervalSince1970: 1_000 + Double(i)),
                      pixelWidth: 400 + i, pixelHeight: 300) // unique dimensions except old-0/old-1 below
        }
        var olderItems = older
        olderItems[0].pixelWidth = 500; olderItems[1].pixelWidth = 500
        let newer = (0..<125).map { i in
            PhotoItem(id: "new-\(i)", createdAt: Date(timeIntervalSince1970: 500_000 + Double(i)),
                      pixelWidth: i < 2 ? 600 : 700 + i, pixelHeight: 400)
        }
        let all = olderItems + newer

        let heldOld = expectation(description: "Older batch started after newest batch finished")
        let sawPartial = expectation(description: "Newest batch published partial groups before older batch finished")
        let partialLock = NSLock()
        var partialFired = false
        let first = FixtureAnalysisResources(observation: feature, sameDigest: true, holdOriginal: "old-0", held: heldOld)
        let task = Task {
            await PhotoAnalyzer(cacheURL: url, resources: first).analyze(all, access: PhotoAnalysisAccess(partialGroups: { groups in
                partialLock.lock()
                if !partialFired && groups.contains(where: { $0.kind == .duplicate && Set($0.memberIDs) == Set(["new-0", "new-1"]) }) {
                    partialFired = true
                    sawPartial.fulfill()
                }
                partialLock.unlock()
            })) { _, _ in }
        }
        await fulfillment(of: [sawPartial, heldOld], timeout: 10)
        task.cancel()
        let partialResult = await task.value
        XCTAssertEqual(partialResult.analyzedCount, 125)

        // Relaunch resumes directly at 125/255 without re-reading the newest batch.
        let second = FixtureAnalysisResources(observation: feature, sameDigest: true)
        let resumedProgress = expectation(description: "Relaunch resumes directly at 125 analyzed items")
        var resumedFired = false
        let full = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(all) { done, total in
            partialLock.lock()
            if !resumedFired && done == 125 && total == 255 {
                resumedFired = true
                resumedProgress.fulfill()
            }
            partialLock.unlock()
        }
        await fulfillment(of: [resumedProgress], timeout: 3)
        let secondReads = await second.originalReads
        let secondFeatures = await second.featureReads
        XCTAssertFalse(secondReads.contains { $0.hasPrefix("new-") }, "Completed newest batch must not be re-hashed")
        XCTAssertFalse(secondFeatures.contains { $0.hasPrefix("new-") }, "Completed newest batch must not re-run Vision")
        XCTAssertEqual(full.analyzedCount, 255)
    }

    func testCloudCooldownSkipsReprobingKnownCloudAssetsWhenOffline() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let feature = try observation(), items = photos(["a", "b"])
        let first = FixtureAnalysisResources(observation: feature, cloud: ["b"])
        let offline1 = await PhotoAnalyzer(cacheURL: url, resources: first).analyze(items,
            access: PhotoAnalysisAccess(retryCloudAssets: false)) { _, _ in }
        XCTAssertEqual(offline1.cloudUnavailableCount, 1)

        // Second offline launch must NOT re-probe known cloud-only asset "b".
        let second = FixtureAnalysisResources(observation: feature, cloud: ["b"])
        let offline2 = await PhotoAnalyzer(cacheURL: url, resources: second).analyze(items,
            access: PhotoAnalysisAccess(retryCloudAssets: false)) { _, _ in }
        let secondReads = await second.originalReads
        let secondFeatures = await second.featureReads
        XCTAssertTrue(secondReads.isEmpty)
        XCTAssertTrue(secondFeatures.isEmpty)
        XCTAssertEqual(offline2.cloudUnavailableCount, 1)

        // Once Wi-Fi is available (retryCloudAssets: true), "b" upgrades cleanly.
        let third = FixtureAnalysisResources(observation: feature, cloud: ["b"])
        let online = await PhotoAnalyzer(cacheURL: url, resources: third).analyze(items,
            access: PhotoAnalysisAccess(requestDownload: { true }, retryCloudAssets: true)) { _, _ in }
        let thirdReads = await third.originalReads
        let thirdFeatures = await third.featureReads
        XCTAssertEqual(thirdReads, ["b:local", "b:network"])
        XCTAssertEqual(thirdFeatures, ["b:local", "b:network"])
        XCTAssertEqual(online.cloudUnavailableCount, 0)
        XCTAssertEqual(online.groups.first?.kind, .similar)
    }

    func testCloudOnlyDistinctPhotosSkipOriginalDownloadAndStillDetectSimilar() async throws {
        let url = url(); defer { try? FileManager.default.removeItem(at: url) }
        let obs = try observation()

        // Deterministic semantic distance matrix independent of Simulator Vision model quirks:
        // pair-1 <-> pair-2 are near-identical (0.02), distinct-a <-> distinct-a-copy are near-identical (0.01),
        // and all other pairs are visually distinct (0.85 > 0.24 visual gate).
        let distanceMetric: PhotoAnalyzer.VisualDistanceOverride = { lhs, rhs, _, _ in
            let pair = Set([lhs, rhs])
            if pair == Set(["pair-1", "pair-2"]) { return 0.02 }
            if pair == Set(["distinct-a", "distinct-a-copy"]) { return 0.01 }
            return 0.85
        }

        // All 4 photos share identical 4032x3024 dimensions and live in iCloud (only local thumbnails).
        // pair-1 and pair-2 are on different days (cross-block!) with near-identical visual features.
        let items = [
            PhotoItem(id: "distinct-a", createdAt: Date(timeIntervalSince1970: 1_000), pixelWidth: 4032, pixelHeight: 3024),
            PhotoItem(id: "distinct-b", createdAt: Date(timeIntervalSince1970: 1_010), pixelWidth: 4032, pixelHeight: 3024),
            PhotoItem(id: "pair-1", createdAt: Date(timeIntervalSince1970: 1_020), pixelWidth: 4032, pixelHeight: 3024),
            PhotoItem(id: "pair-2", createdAt: Date(timeIntervalSince1970: 100_000), pixelWidth: 4032, pixelHeight: 3024)
        ]
        let featureMap = Dictionary(uniqueKeysWithValues: items.map { ($0.id, obs) })

        // 1. Offline thumbnail-only pass: cross-day near-identical pair still surfaces as similar without downloads.
        let offlineResources = PerAssetFixtureResources(features: featureMap, cloudOriginals: Set(items.map(\.id)),
                                                        digests: ["pair-1": "dup-hash", "pair-2": "dup-hash"])
        let offline = await PhotoAnalyzer(cacheURL: url, resources: offlineResources, visualDistanceOverride: distanceMetric)
            .analyze(items, access: PhotoAnalysisAccess(requestDownload: { false }, retryCloudAssets: false)) { _, _ in }
        XCTAssertEqual(offline.groups.count, 1)
        XCTAssertEqual(offline.groups.first?.kind, .similar)
        XCTAssertEqual(Set(try XCTUnwrap(offline.groups.first).memberIDs), ["pair-1", "pair-2"])

        // 2. Wi-Fi pass: ONLY pair-1 & pair-2 download originals for exact SHA256; distinct-a & distinct-b skip cloud download!
        let wifiResources = PerAssetFixtureResources(features: featureMap, cloudOriginals: Set(items.map(\.id)),
                                                     digests: ["pair-1": "dup-hash", "pair-2": "dup-hash"])
        let online = await PhotoAnalyzer(cacheURL: url, resources: wifiResources, visualDistanceOverride: distanceMetric)
            .analyze(items, access: PhotoAnalysisAccess(requestDownload: { true }, retryCloudAssets: true)) { _, _ in }
        let reads = await wifiResources.originalReads
        XCTAssertFalse(reads.contains("distinct-a:network"), "Visually distinct iCloud photo must never download original")
        XCTAssertFalse(reads.contains("distinct-b:network"), "Visually distinct iCloud photo must never download original")
        XCTAssertTrue(reads.contains("pair-1:network"))
        XCTAssertTrue(reads.contains("pair-2:network"))
        XCTAssertEqual(online.groups.count, 1)
        XCTAssertEqual(online.groups.first?.kind, .duplicate)
        XCTAssertEqual(Set(try XCTUnwrap(online.groups.first).memberIDs), ["pair-1", "pair-2"])
        XCTAssertEqual(online.cloudUnavailableCount, 0)

        // 3. Later, a new photo arrives matching distinct-a visually: visual prefilter re-evaluates and verifies exact duplicate.
        let newMatch = PhotoItem(id: "distinct-a-copy", createdAt: Date(timeIntervalSince1970: 200_000), pixelWidth: 4032, pixelHeight: 3024)
        var expandedFeatures = featureMap
        expandedFeatures["distinct-a-copy"] = obs
        let incrementalResources = PerAssetFixtureResources(
            features: expandedFeatures,
            cloudOriginals: Set(items.map(\.id) + [newMatch.id]),
            digests: ["pair-1": "dup-hash", "pair-2": "dup-hash", "distinct-a": "a-hash", "distinct-a-copy": "a-hash"]
        )
        let incremental = await PhotoAnalyzer(cacheURL: url, resources: incrementalResources, visualDistanceOverride: distanceMetric)
            .analyze(items + [newMatch], access: PhotoAnalysisAccess(requestDownload: { true }, retryCloudAssets: true)) { _, _ in }
        let incReads = await incrementalResources.originalReads
        XCTAssertFalse(incReads.contains("distinct-b:network"), "Unmatched distinct-b still skips cloud download")
        XCTAssertTrue(incReads.contains("distinct-a:network"))
        XCTAssertTrue(incReads.contains("distinct-a-copy:network"))
        XCTAssertEqual(incremental.groups.count, 2)
        XCTAssertTrue(incremental.groups.contains { $0.kind == .duplicate && Set($0.memberIDs) == ["distinct-a", "distinct-a-copy"] })
    }
}

private actor PerAssetFixtureResources: PhotoAnalysisResources {
    private let features: [String: VNFeaturePrintObservation]
    private let cloudOriginals: Set<String>
    private let digests: [String: String]
    private(set) var originalReads: [String] = []

    init(features: [String: VNFeaturePrintObservation], cloudOriginals: Set<String>, digests: [String: String]) {
        self.features = features
        self.cloudOriginals = cloudOriginals
        self.digests = digests
    }

    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        originalReads.append(item.id + (allowNetwork ? ":network" : ":local"))
        if cloudOriginals.contains(item.id) && !allowNetwork {
            return PhotoDigestResult(digest: nil, needsNetwork: true)
        }
        return PhotoDigestResult(digest: digests[item.id] ?? item.id + "-unique-digest", needsNetwork: false)
    }

    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        // Simulates Optimize iPhone Storage: thumbnails are locally available without network!
        PhotoFeatureResult(feature: features[item.id], needsNetwork: false)
    }
}

final class BackgroundAnalysisExecutionTests: XCTestCase {
    func testExpirationBeforeInstallCancelsWorkerAndCompletesExactlyOnce() async {
        let completion = expectation(description: "One failure completion")
        completion.assertForOverFulfill = true
        let execution = BackgroundAnalysisExecution { success in XCTAssertFalse(success); completion.fulfill() }
        execution.expire()
        let cancelled = expectation(description: "Worker sees cancellation")
        let worker = Task {
            while !Task.isCancelled { await Task.yield() }
            cancelled.fulfill()
        }
        execution.install(worker)
        execution.expire(); execution.finish(success: true)
        await fulfillment(of: [completion, cancelled], timeout: 3)
    }

    func testExpirationCancelsInstalledWorkerAndLateCompletionIsIgnored() async {
        let completion = expectation(description: "One completion")
        completion.assertForOverFulfill = true
        let execution = BackgroundAnalysisExecution { success in XCTAssertFalse(success); completion.fulfill() }
        let cancelled = expectation(description: "Installed worker cancelled")
        execution.install(Task {
            while !Task.isCancelled { await Task.yield() }
            cancelled.fulfill()
        })
        execution.expire(); execution.finish(success: true)
        await fulfillment(of: [completion, cancelled], timeout: 3)
    }
}
#endif

#if canImport(UIKit)
import Photos

private actor BackgroundPolicyFixture: PhotoAnalyzing {
    let started: XCTestExpectation
    private(set) var cancelled = false
    private(set) var downloadAllowed = false
    init(started: XCTestExpectation) { self.started = started }
    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        await analyze(items, access: PhotoAnalysisAccess(), progress: progress)
    }
    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        downloadAllowed = await access.requestDownload()
        started.fulfill()
        try? await Task.sleep(for: .seconds(30))
        cancelled = Task.isCancelled
        return AnalysisResult(groups: [], analyzedCount: 0, unavailableCount: 0)
    }
}

@MainActor
final class BackgroundAnalysisStoreTests: XCTestCase {
    /// Exercise system expiration against pre-authorized samples in an isolated store.
    func testBackgroundEntrySuppressesCellularPromptAndExpirationCancelsAnalysis() async throws {
        let auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        try XCTSkipUnless(auth == .authorized || auth == .limited, "Requires pre-granted Photos access")
        #if targetEnvironment(simulator)
        try XCTSkipUnless(PHAsset.fetchAssets(with: .image, options: nil).count > 0, "Requires existing simulator samples")
        #else
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(Bundle.main.bundleIdentifier == "com.photoorganize.prototype.devicetests" &&
                          env["PIXORT_REAL_LOCAL_VALIDATION"] == "1" && env["PIXORT_DEMO_FIXTURES"] == "1",
                          "Run in the isolated physical test app with its owned PhotoKit scope")
        let encoded = try XCTUnwrap(env["PIXORT_DEVICE_LIBRARY_FIXTURE_IDS"])
        let ids = try JSONDecoder().decode([String].self, from: Data(encoded.utf8))
        guard ids.count == 6, PhotoLibraryService().accessibleIDs(ids).count == 6 else {
            XCTFail("Six accessible fixtures are required before the background refresh")
            return
        }
        #endif
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let started = expectation(description: "System background entry reached analyzer")
        let analyzer = BackgroundPolicyFixture(started: started)
        let store = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer)
        store.updateConnectivity(.cellular)
        store.applicationDidEnterBackground()
        let task = Task { await store.performBackgroundAnalysis() }
        await fulfillment(of: [started], timeout: 10)
        XCTAssertTrue(store.analyzing)
        XCTAssertFalse(store.analysisCellularConsentRequired)
        let allowed = await analyzer.downloadAllowed
        XCTAssertFalse(allowed)
        task.cancel()
        let success = await task.value
        XCTAssertFalse(success)
        let cancelled = await analyzer.cancelled
        XCTAssertTrue(cancelled)
        XCTAssertFalse(store.analyzing)
        XCTAssertFalse(store.hasAnalyzed)
        XCTAssertFalse(store.analysisPausedByUser, "System expiration is resumable, not an explicit user pause")
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = store.photos
        restored.reconcileAnalysis()
        XCTAssertFalse(restored.hasAnalyzed)
    }

    func testLocalAvailabilityExpiresWithoutDiscardingDurableContentDigest() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let item = PhotoItem(id: "cached")
        var stale = LocalOriginalRecord(modifiedAt: nil, available: true)
        stale.checkedAt = Date(timeIntervalSinceNow: -25 * 60 * 60)
        let snapshot = AppSnapshot(source: .system, removedDemoIDs: [], localOriginals: [item.id: stale])
        let store = AppStore(snapshotURL: url, startServices: false, preloadedSnapshot: .loaded(snapshot))
        store.photos = [item]
        XCTAssertNil(store.cleaningPhotos.first?.isOriginalAvailableLocally)
        store.recordOriginalAvailability(true, id: item.id)
        XCTAssertEqual(store.cleaningPhotos.first?.isOriginalAvailableLocally, true)
    }
}
#endif
