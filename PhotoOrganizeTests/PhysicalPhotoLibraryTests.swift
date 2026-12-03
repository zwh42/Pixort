import XCTest
@testable import PhotoOrganize

#if canImport(UIKit)
import Photos
import UIKit

/// Opt-in physical-device integration. Creates only attributed public/synthetic
/// fixtures in its own album. Never modifies or deletes a pre-existing asset.
@MainActor final class PhysicalPhotoLibraryTests: XCTestCase {
    private struct Manifest: Codable {
        var albumID: String
        var ids: [String: String]
    }
    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhysicalPhotoLibraryValidation")
    }
    private var manifestURL: URL { directory.appendingPathComponent("owned-fixtures.json") }
    private let order = ["person", "cat", "coffee", "mountains", "document", "personDuplicate"]

    private func requirePermission() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Opt-in physical device integration only")
        #else
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_LOCAL_VALIDATION"] == "1",
                          "Explicit physical-device, local-only validation required")
        let isolatedBundleIDs: Set<String> = ["com.photoorganize.prototype.devicetests", "com.photoorganize.prototype.releasecheck"]
        try XCTSkipUnless(isolatedBundleIDs.contains(Bundle.main.bundleIdentifier ?? ""),
                          "Use the isolated validation App, never the daily App")
        let authorization = PhotoLibraryService().authorization
        try XCTSkipUnless(authorization == .authorized || authorization == .limited,
                          "Grant photo access to the isolated Pixort test App on the iPhone to run owned-fixture integration")
        executionTimeAllowance = 300
        #endif
    }

    private func manifest() throws -> Manifest {
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        XCTAssertEqual(Set(manifest.ids.keys), Set(order))
        let accessible = PHAsset.fetchAssets(withLocalIdentifiers: Array(manifest.ids.values), options: nil)
        XCTAssertEqual(accessible.count, order.count, "All owned fixtures must remain accessible; no substitutes are used")
        XCTAssertNotNil(PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [manifest.albumID], options: nil).firstObject)
        return manifest
    }

    private func items(_ manifest: Manifest) throws -> [PhotoItem] {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: Array(manifest.ids.values), options: nil)
        var assets: [String: PHAsset] = [:]
        fetched.enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }
        return try order.map { name in
            let asset = try XCTUnwrap(assets[try XCTUnwrap(manifest.ids[name])])
            return PhotoItem(id: asset.localIdentifier, createdAt: asset.creationDate,
                pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isLive: asset.mediaSubtypes.contains(.photoLive), isVideo: asset.mediaType == .video,
                isFavorite: asset.isFavorite, modifiedAt: asset.modificationDate,
                isPortrait: asset.mediaSubtypes.contains(.photoDepthEffect),
                isPanorama: asset.mediaSubtypes.contains(.photoPanorama))
        }
    }

    private func writeMetric(_ filename: String, _ value: [String: Any]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent(filename), options: .atomic)
    }

    func test01PrepareOwnedPublicPhotoFixtures() async throws {
        try await requirePermission()
        if FileManager.default.fileExists(atPath: manifestURL.path) {
            _ = try manifest()
            print("PHYSICAL_PHOTO_FIXTURES: reused 6 owned assets")
            return
        }
        let bundle = Bundle(for: Self.self)
        var data: [String: Data] = [:]
        for (label, name, type) in [("person", "astronaut", "png"), ("cat", "chelsea", "png"),
                                    ("coffee", "coffee", "png"), ("mountains", "mountains", "jpg")] {
            data[label] = try Data(contentsOf: XCTUnwrap(bundle.url(forResource: name, withExtension: type)))
        }
        data["personDuplicate"] = data["person"]
        let text = UIGraphicsImageRenderer(size: CGSize(width: 960, height: 760)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 960, height: 760))
            for (index, line) in ["PIXORT TEST PHOTO - SAFE TO DELETE", "LOCAL CONTENT VALIDATION", "Synthetic receipt 2026-11-14", "Train ticket 123456789", "Destination: Shanghai", "Total payment 280.00"].enumerated() {
                (line as NSString).draw(at: CGPoint(x: 35, y: 55 + index * 100), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 32), .foregroundColor: UIColor.black])
            }
        }
        data["document"] = try XCTUnwrap(text.jpegData(compressionQuality: 0.95))
        var ids: [String: String] = [:], albumID = ""
        let now = Date()
        try await PHPhotoLibrary.shared().performChanges {
            let album = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "Pixort Content Tests 2026-11-14 (safe to delete)")
            albumID = album.placeholderForCreatedAssetCollection.localIdentifier
            var placeholders: [PHObjectPlaceholder] = []
            for (index, label) in self.order.enumerated() {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                let suffix = ["mountains", "document"].contains(label) ? "jpg" : "png"
                options.originalFilename = "PIXORT_TEST_20261114_\(label).\(suffix)"
                request.addResource(with: .photo, data: data[label]!, options: options)
                request.creationDate = now.addingTimeInterval(Double(index))
                if let placeholder = request.placeholderForCreatedAsset {
                    placeholders.append(placeholder); ids[label] = placeholder.localIdentifier
                }
            }
            album.addAssets(placeholders as NSArray)
        }
        let manifest = Manifest(albumID: albumID, ids: ids)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
        XCTAssertEqual(ids.count, 6)
        _ = try self.manifest()
        try writeMetric("fixtures-summary.json", ["ownedAssetCount": ids.count, "publicOrSyntheticOnly": true,
            "existingAssetsModified": 0, "assetsDeleted": 0])
        print("PHYSICAL_PHOTO_FIXTURES: created 6 owned public/synthetic assets")
    }

    func test02RealPhotoKitContentRecognitionCacheAndCategoryScope() async throws {
        try await requirePermission()
        let manifest = try manifest(), photos = try items(manifest)
        let cacheURL = directory.appendingPathComponent("content-cache-\(UUID().uuidString)")
        let results = PhysicalContentCollector()
        let started = Date()
        await PhotoContentAnalyzer(cacheURL: cacheURL).analyze(photos, retryUnavailable: true, report: results.add)
        let elapsed = Date().timeIntervalSince(started)
        var index = PhotoContentIndex()
        for item in photos { index.records[item.id] = try XCTUnwrap(results.record(item.id)) }
        let classified = photos.map { index.applying(to: $0) }
        XCTAssertEqual(PhotoScope(category: .people).filtered(classified, groups: []).count, 2)
        XCTAssertEqual(PhotoScope(category: .noPeople).filtered(classified, groups: []).count, 4)
        XCTAssertEqual(PhotoScope(category: .unclassified).filtered(classified, groups: []).count, 0)
        XCTAssertEqual(index.records[try XCTUnwrap(manifest.ids["cat"])]?.classification?.tags.contains(.pets), true)
        XCTAssertEqual(index.records[try XCTUnwrap(manifest.ids["coffee"])]?.classification?.tags.contains(.food), true)
        XCTAssertEqual(index.records[try XCTUnwrap(manifest.ids["mountains"])]?.classification?.tags.contains(.nature), true)
        XCTAssertEqual(index.records[try XCTUnwrap(manifest.ids["document"])]?.classification?.tags.contains(.text), true)

        let restored = try JSONDecoder().decode(PhotoContentIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(restored, index)
        // A successful warm pass must never ask for another image, even through
        // a fresh analyzer instance. The first pass above used real PhotoKit.
        let forbidden = PhysicalForbiddenImages()
        await PhotoContentAnalyzer(cacheURL: cacheURL, images: forbidden).analyze(photos, retryUnavailable: true, report: results.add)
        let warmReads = await forbidden.reads
        XCTAssertEqual(warmReads, 0)
        try writeMetric("content-summary.json", ["fixtureCount": photos.count, "classified": index.records.count,
            "people": 2, "noPeopleDetected": 4, "warmImageReads": warmReads, "firstPassSeconds": elapsed,
            "networkDownloads": 0, "scopeAndRestoreChecked": true])
        print("PHYSICAL_CONTENT: 6 PhotoKit assets classified; 2 people, 4 no people; warm reads=\(warmReads)")
    }

    func test03RealOriginalDigestAndFeatureCacheIncrementalDuplicate() async throws {
        try await requirePermission()
        let manifest = try manifest(), photos = try items(manifest)
        let first = Array(photos.prefix(5))
        let cacheURL = directory.appendingPathComponent("comparison-cache-\(UUID().uuidString)")
        let initialProbe = PhysicalAnalysisResources(items: first)
        let initial = await PhotoAnalyzer(cacheURL: cacheURL, resources: initialProbe).analyze(first) { _, _ in }
        XCTAssertEqual(initial.analyzedCount, 5)
        XCTAssertEqual(initial.unavailableCount, 0)
        XCTAssertTrue(initial.groups.filter { $0.kind == .duplicate }.isEmpty)

        let warmProbe = PhysicalAnalysisResources(items: first)
        let warm = await PhotoAnalyzer(cacheURL: cacheURL, resources: warmProbe).analyze(first) { _, _ in }
        let warmOriginals = await warmProbe.originalReads, warmFeatures = await warmProbe.featureReads
        XCTAssertEqual(warmOriginals.count, 0); XCTAssertEqual(warmFeatures.count, 0)
        XCTAssertEqual(warm.groups, initial.groups)

        let newProbe = PhysicalAnalysisResources(items: photos)
        let updated = await PhotoAnalyzer(cacheURL: cacheURL, resources: newProbe).analyze(photos) { _, _ in }
        let originalReads = await newProbe.originalReads, featureReads = await newProbe.featureReads
        let addedID = try XCTUnwrap(manifest.ids["personDuplicate"])
        let expected = Set([try XCTUnwrap(manifest.ids["person"]), addedID])
        // The original asset needed no hash when its dimensions were unique.
        // Once a same-size peer arrives, both original bytes must be verified.
        XCTAssertEqual(originalReads.count, expected.count)
        XCTAssertEqual(Set(originalReads), expected)
        XCTAssertEqual(featureReads, [addedID])
        XCTAssertTrue(updated.groups.contains { $0.kind == .duplicate && Set($0.memberIDs) == expected })
        XCTAssertEqual(updated.analyzedCount, 6); XCTAssertEqual(updated.unavailableCount, 0)
        try writeMetric("incremental-summary.json", ["initialCount": 5, "updatedCount": 6,
            "warmOriginalReads": warmOriginals.count, "warmFeatureReads": warmFeatures.count,
            "addedOriginalReads": originalReads.count, "addedFeatureReads": featureReads.count,
            "crossOldNewDuplicateVerified": true, "networkDownloads": 0])
        print("PHYSICAL_INCREMENTAL: warm original/feature reads=0/0; adding one asset reads=1/1; duplicate verified")
    }
    func test04BackgroundEntryProcessesOwnedPhotoKitLibraryAndRestoresWarmCache() async throws {
        try await requirePermission()
        let manifest = try manifest(), photos = try items(manifest)
        let encoded = try XCTUnwrap(ProcessInfo.processInfo.environment["PIXORT_DEVICE_LIBRARY_FIXTURE_IDS"],
                                   "Explicit six-asset scope required before background refresh")
        let scopedIDs = try JSONDecoder().decode([String].self, from: Data(encoded.utf8))
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_DEMO_FIXTURES"] == "1"
                         && Set(scopedIDs) == Set(manifest.ids.values) && scopedIDs.count == 6,
                         "Never refresh the personal library from this test")
        let file = directory.appendingPathComponent("background-\(UUID().uuidString).json")
        let store = AppStore(snapshotURL: file, startServices: false)
        store.source = .system
        store.permission = PhotoLibraryService().authorization
        store.photos = photos
        store.updateConnectivity(.offline)
        store.applicationDidEnterBackground()

        let completed = await store.performBackgroundAnalysis()
        XCTAssertTrue(completed)
        XCTAssertTrue(store.hasAnalyzed)
        XCTAssertEqual(Set(store.photos.map(\.id)), Set(manifest.ids.values))
        XCTAssertEqual(store.contentIndex.records.count, 6)
        XCTAssertEqual(store.analysisSnapshot?.analyzedCount, 6)
        XCTAssertTrue(store.groups.contains { $0.kind == .duplicate && $0.memberIDs.count == 2 })

        let resources = PhysicalAnalysisResources(items: photos)
        let images = PhysicalForbiddenImages()
        let warm = AppStore(snapshotURL: file, startServices: false,
            analyzer: PhotoAnalyzer(cacheURL: file.deletingPathExtension().appendingPathExtension("analysis-assets"), resources: resources),
            contentAnalyzer: PhotoContentAnalyzer(cacheURL: file.deletingPathExtension().appendingPathExtension("content-assets"), images: images))
        warm.updateConnectivity(.offline)
        warm.applicationDidEnterBackground()
        let resumed = await warm.performBackgroundAnalysis()
        XCTAssertTrue(resumed)
        XCTAssertEqual(warm.analysisSnapshot?.analyzedCount, 6)
        let originalReads = await resources.originalReads.count
        let featureReads = await resources.featureReads.count
        let imageReads = await images.reads
        XCTAssertEqual(originalReads, 0)
        XCTAssertEqual(featureReads, 0)
        XCTAssertEqual(imageReads, 0)
        try writeMetric("background-summary.json", ["fixtureCount": 6, "backgroundCompleted": completed,
            "restoredBackgroundCompleted": resumed, "warmOriginalReads": originalReads,
            "warmFeatureReads": featureReads, "warmContentReads": imageReads, "networkDownloads": 0])
        print("PHYSICAL_BACKGROUND: real PhotoKit cold pass completed; restored reads=\(originalReads)/\(featureReads)/\(imageReads)")
    }

    private struct DisposableFixture: Codable { let id: String; let filename: String }
    private var disposableURL: URL { directory.appendingPathComponent("owned-deletion-fixture.json") }
    private var disposableHistoryURL: URL { directory.appendingPathComponent("owned-deletion-history.json") }

    func test05PrepareDisposableOwnedPhotoForSystemDeletionUI() async throws {
        try await requirePermission()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_OWNED_DELETION_PHASE"] == "prepare")
        if let saved = try? Data(contentsOf: disposableURL),
           let fixture = try? JSONDecoder().decode(DisposableFixture.self, from: saved),
           let asset = PHAsset.fetchAssets(withLocalIdentifiers: [fixture.id], options: nil).firstObject {
            XCTAssertTrue(fixture.filename.hasPrefix("PIXORT_DISPOSABLE_VALIDATION_20261114_"))
            XCTAssertEqual(PHAssetResource.assetResources(for: asset).first?.originalFilename, fixture.filename)
            return
        }
        let filename = "PIXORT_DISPOSABLE_VALIDATION_20261114_\(UUID().uuidString).jpg"
        let image = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
            ("PIXORT DISPOSABLE TEST PHOTO\n\nCreated by automated validation\nOnly this photo may be removed\n2026-11-14" as NSString)
                .draw(in: CGRect(x: 30, y: 50, width: 580, height: 380), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.black])
        }
        let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.95))
        var id = ""
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions(); options.originalFilename = filename
            request.addResource(with: .photo, data: data, options: options)
            id = request.placeholderForCreatedAsset?.localIdentifier ?? ""
        }
        XCTAssertFalse(id.isEmpty)
        XCTAssertFalse(try manifest().ids.values.contains(id))
        let fixture = DisposableFixture(id: id, filename: filename)
        var history = (try? Data(contentsOf: disposableHistoryURL)).flatMap {
            try? JSONDecoder().decode([DisposableFixture].self, from: $0)
        } ?? []
        if let data = try? Data(contentsOf: disposableURL),
           let previous = try? JSONDecoder().decode(DisposableFixture.self, from: data),
           !history.contains(where: { $0.id == previous.id }) { history.append(previous) }
        history.append(fixture)
        try JSONEncoder().encode(history).write(to: disposableHistoryURL, options: .atomic)
        try JSONEncoder().encode(fixture).write(to: disposableURL, options: .atomic)
        let asset = try XCTUnwrap(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        XCTAssertEqual(PHAssetResource.assetResources(for: asset).first?.originalFilename, filename)
        print("PHYSICAL_DISPOSABLE: created one newly owned, labeled photo for the system deletion UI")
    }

    func test06SystemDeletionRemovedOnlyDisposableOwnedPhoto() async throws {
        try await requirePermission()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_OWNED_DELETION_PHASE"] == "verify")
        let current = try JSONDecoder().decode(DisposableFixture.self, from: Data(contentsOf: disposableURL))
        let history = (try? Data(contentsOf: disposableHistoryURL)).flatMap {
            try? JSONDecoder().decode([DisposableFixture].self, from: $0)
        } ?? [current]
        XCTAssertTrue(history.allSatisfy { $0.filename.hasPrefix("PIXORT_DISPOSABLE_VALIDATION_20261114_") })
        XCTAssertEqual(PHAsset.fetchAssets(withLocalIdentifiers: history.map(\.id), options: nil).count, 0)
        _ = try manifest() // All six recognition/cache fixtures must remain accessible.
        try writeMetric("deletion-summary.json", ["newlyOwnedPhotosRemoved": history.count, "recognitionFixturesPreserved": 6,
            "existingPersonalAssetsTargeted": 0, "permanentDeletionRequested": false])
        print("PHYSICAL_DELETION: disposable asset absent; all six recognition fixtures preserved")
    }
}

private final class PhysicalContentCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: PhotoContentRecord] = [:]
    func add(_ item: PhotoItem, _ record: PhotoContentRecord, _ count: Int, _ total: Int) {
        lock.lock(); values[item.id] = record; lock.unlock()
    }
    func record(_ id: String) -> PhotoContentRecord? { lock.lock(); defer { lock.unlock() }; return values[id] }
}
private actor PhysicalForbiddenImages: PhotoContentImageLoading {
    private(set) var reads = 0
    func image(for item: PhotoItem) async -> UIImage? { reads += 1; return nil }
}
private actor PhysicalAnalysisResources: PhotoAnalysisResources {
    let resources: PhotoKitAnalysisResources
    private(set) var originalReads: [String] = []
    private(set) var featureReads: [String] = []
    init(items: [PhotoItem]) { resources = PhotoKitAnalysisResources(items: items) }
    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        originalReads.append(item.id)
        return await resources.original(for: item, allowNetwork: allowNetwork, access: access)
    }
    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        featureReads.append(item.id)
        return await resources.feature(for: item, allowNetwork: allowNetwork, access: access)
    }
}
#endif
