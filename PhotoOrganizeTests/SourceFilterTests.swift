import XCTest
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers
#if canImport(UIKit)
import Photos
import UIKit
#endif
@testable import PhotoOrganize

final class SourceFilterTests: XCTestCase {
    #if canImport(UIKit)
    @MainActor func testSwipePreheatingOnlyRequestsNewCardsAndStopsOldRenditions() {
        let size = PhotoImage.swipePreviewSize
        var window = PhotoPreheatWindow<Int>()
        let first = window.replace(with: ["a": 1, "b": 2, "c": 3], targetSize: size)
        XCTAssertTrue(first.stopping.isEmpty)
        XCTAssertEqual(Set(first.starting), [1, 2, 3])

        let advanced = window.replace(with: ["b": 2, "c": 3, "d": 4], targetSize: size)
        XCTAssertEqual(advanced.stopping, [1])
        XCTAssertEqual(advanced.starting, [4])
        let unchanged = window.replace(with: ["d": 4, "b": 2, "c": 3], targetSize: size)
        XCTAssertTrue(unchanged.stopping.isEmpty && unchanged.starting.isEmpty)

        let small = CGSize(width: 420, height: 420)
        let resized = window.replace(with: ["b": 2], targetSize: small)
        XCTAssertEqual(resized.previousSize, size)
        XCTAssertEqual(Set(resized.stopping), [2, 3, 4])
        XCTAssertEqual(resized.starting, [2])
        let finished = window.replace(with: [:], targetSize: small)
        XCTAssertEqual(finished.previousSize, small)
        XCTAssertEqual(finished.stopping, [2])
        XCTAssertTrue(finished.starting.isEmpty)
    }

    /// Opt-in device integration. Only creates/reuses its own two obvious test images;
    /// it never updates or deletes an existing user asset.
    @MainActor func testOptInDevicePhotoKitFixtures() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["KACHA_DEVICE_FIXTURES"] == "1")
        #if targetEnvironment(simulator)
        throw XCTSkip("This integration check is intended for the authorized physical phone")
        #else
        let service = PhotoLibraryService()
        try XCTSkipUnless(service.authorization == .authorized || service.authorization == .limited,
                          "The device owner must authorize photo access first")
        struct Manifest: Codable { let ids: [String]; let albumID: String }
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoOrganize/device-test-fixtures.json")
        let previous = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        let manifest: Manifest
        if let previous, previous.ids.count == 2, service.accessibleIDs(previous.ids).count == 2 {
            manifest = previous
        } else {
            let withCamera = try labeledDeviceFixture(hasCamera: true)
            let withoutCamera = try labeledDeviceFixture(hasCamera: false)
            var ids: [String] = [], albumID = ""
            try await PHPhotoLibrary.shared().performChanges {
                let album = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "Kacha Test Photos (safe to delete)")
                albumID = album.placeholderForCreatedAssetCollection.localIdentifier
                var placeholders: [PHObjectPlaceholder] = []
                for (index, data) in [withCamera, withoutCamera].enumerated() {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = index == 0 ? "KACHA_TEST_CAMERA.jpg" : "KACHA_TEST_NO_METADATA.jpg"
                    request.addResource(with: .photo, data: data, options: options)
                    request.creationDate = Date()
                    if let placeholder = request.placeholderForCreatedAsset {
                        placeholders.append(placeholder); ids.append(placeholder.localIdentifier)
                    }
                }
                album.addAssets(placeholders as NSArray)
            }
            manifest = Manifest(ids: ids, albumID: albumID)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(manifest).write(to: url, options: .atomic)
        }
        XCTAssertEqual(manifest.ids.count, 2)
        guard manifest.ids.count == 2 else { return }
        let known = await service.cameraMetadata(for: manifest.ids[0])
        let absent = await service.cameraMetadata(for: manifest.ids[1])
        XCTAssertEqual(known?.status, .identified)
        XCTAssertEqual(known?.make, "Kacha")
        XCTAssertEqual(known?.model, "Test Camera")
        XCTAssertEqual(absent?.status, .noMetadata)
        let library = await service.loadPhotos()
        let samples = library.filter { manifest.ids.contains($0.id) }
        XCTAssertEqual(samples.count, 2)
        let originals = PHAsset.fetchAssets(withLocalIdentifiers: manifest.ids, options: nil)
        originals.enumerateObjects { asset, _, _ in
            let sample = samples.first { $0.id == asset.localIdentifier }
            XCTAssertEqual(sample?.createdAt, asset.creationDate)
        }
        if service.authorization == .authorized {
            XCTAssertTrue(samples.allSatisfy { $0.albums?.contains(where: { $0.id == manifest.albumID }) == true },
                          "The app must fetch the real album membership, not infer it from the title")
        }
        var index = PhotoOriginIndex()
        for sample in samples {
            if let metadata = sample.id == manifest.ids[0] ? known : absent {
                index.record(metadata, for: sample, source: .system)
            }
        }
        let indexed = samples.map { index.applying(to: $0, source: .system) }
        XCTAssertEqual(PhotoScope(cameraKeys: ["camera:kacha|test camera"]).filtered(indexed, groups: []).map(\.id), [manifest.ids[0]])
        XCTAssertEqual(PhotoScope(cameraKeys: [CameraMetadata.unknownKey]).filtered(indexed, groups: []).map(\.id), [manifest.ids[1]])
        print("KACHA_PHOTOKIT_FIXTURES: 2 local assets, exact camera metadata and no-metadata states verified; authorization=\(service.authorization.rawValue)")
        #endif
    }

    @MainActor private func labeledDeviceFixture(hasCamera: Bool) throws -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480), format: format).image { renderer in
            UIColor.white.setFill(); renderer.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
            let title = "KACHA TEST PHOTO\nSafe to delete\n\n" + (hasCamera ? "Camera metadata fixture" : "No camera metadata fixture")
            (title as NSString).draw(in: CGRect(x: 40, y: 60, width: 560, height: 340),
                                     withAttributes: [.font: UIFont.systemFont(ofSize: 28, weight: .medium), .foregroundColor: UIColor.black])
        }
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let tiff: [String: Any] = hasCamera ? [kCGImagePropertyTIFFMake as String: "Kacha", kCGImagePropertyTIFFModel as String: "Test Camera"] : [:]
        CGImageDestinationAddImage(destination, try XCTUnwrap(image.cgImage), [kCGImagePropertyTIFFDictionary: tiff] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    #endif

    private func photo(_ id: String, model: String? = "iPhone 17 Pro", favorite: Bool = false, albums: [String] = ["a"], tags: Set<SourceTag> = []) -> PhotoItem {
        PhotoItem(id: id, isFavorite: favorite, camera: model.map { CameraMetadata(status: .identified, make: "Apple", model: $0) }, albums: albums.map { PhotoAlbum(id: $0, name: $0) }, sourceTags: tags)
    }
    func testUnfiledExcludesUnknownAlbumsAndCountsOnlyIntactGroups() throws {
        let a = photo("a", favorite: true, albums: [])
        let b = photo("b", albums: [])
        let c = photo("c", albums: ["trip"])
        var unknown = photo("unknown")
        unknown.albums = nil
        let photos = [a, b, c, unknown]
        let groups = [["a", "b"], ["b", "c"], ["a", "unknown"]].enumerated().map { index, ids in
            PhotoGroup(id: String(index), kind: .similar, memberIDs: ids, suggestedKeepID: ids[0], reason: "")
        }
        let input = SourceFiltersPreviewInput(photos: photos, groups: groups, source: .demo,
            protection: PhotoProtection(), origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex())
        var draft = PhotoScope(unfiledOnly: true)
        XCTAssertEqual(draft.filtered(photos, groups: groups).map(\.id), ["a", "b"])
        XCTAssertEqual(input.summarize(draft: draft)?.unfiledCount, 2)
        draft.category = .similar
        let summary = try XCTUnwrap(input.summarize(draft: draft))
        XCTAssertEqual(summary.matchingCount, 2)
        XCTAssertEqual(summary.unfiledCount, 2)
        XCTAssertEqual(summary.albumCounts["trip", default: 0], 0)
        XCTAssertEqual(RoundPlanner.plan(photos: photos, groups: groups, scope: draft, preset: .custom,
                                         handled: [], seed: 0).photoIDs, ["a", "b"])
        draft.favoriteFilter = .only
        XCTAssertEqual(input.summarize(draft: draft)?.unfiledCount, 0)
        XCTAssertTrue(draft.filtered(photos, groups: groups).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(PhotoScope.self, from: JSONEncoder().encode(draft)), draft)
        let oldScope = try JSONDecoder().decode(PhotoScope.self, from: Data(#"{"category":"all"}"#.utf8))
        XCTAssertEqual(oldScope.filtered(photos, groups: []).count, 4)
    }

    func testFiltersIntersectAndWithinAFacetUseUnion() {
        let a = photo("1", favorite: true, tags: [.wechat])
        let b = photo("2", model: "iPhone 13", favorite: true, tags: [.feishu])
        let c = photo("3", favorite: false, tags: [.wechat])
        let d = photo("4", favorite: true, albums: ["b"], tags: [.wechat])
        let e = photo("5", favorite: true, tags: [])
        let scope = PhotoScope(cameraKeys: [a.camera!.key, b.camera!.key], albumIDs: ["a"], favoriteFilter: .only, sourceTags: [.wechat, .feishu])
        XCTAssertEqual(scope.filtered([a,b,c,d,e], groups: []).map(\.id), ["1", "2"])
    }
    func testUnknownAndUnreadNeverImplyAChannel() {
        var noEXIF = photo("none", model: nil)
        noEXIF.camera = CameraMetadata(status: .noMetadata)
        var cloud = photo("cloud", model: nil)
        cloud.camera = CameraMetadata(status: .needsResource)
        let unread = photo("unread", model: nil)
        XCTAssertEqual(PhotoScope(cameraKeys: [CameraMetadata.unknownKey]).filtered([noEXIF, cloud, unread], groups: []).map(\.id), ["none"])
        XCTAssertEqual(PhotoScope(cameraKeys: [CameraMetadata.unreadKey]).filtered([noEXIF, cloud, unread], groups: []).map(\.id), ["cloud", "unread"])
        XCTAssertTrue(PhotoScope(sourceTags: [.wechat]).filtered([noEXIF, cloud, unread], groups: []).isEmpty)
    }
    func testEmptyOptionsAreUnrestrictedAndExcludeFavoritesWorks() {
        let items = [photo("a", favorite: true), photo("b")]
        XCTAssertEqual(PhotoScope(cameraKeys: [], albumIDs: [], sourceTags: []).filtered(items, groups: []).count, 2)
        XCTAssertEqual(PhotoScope(favoriteFilter: .exclude).filtered(items, groups: []).map(\.id), ["b"])
    }
    func testSameCameraDoesNotLabelCurrentPhysicalDevice() {
        let a = photo("phone-one"), b = photo("phone-two")
        XCTAssertEqual(a.camera?.key, b.camera?.key)
        XCTAssertTrue(PhotoScope(sourceTags: [.thisDevice]).filtered([a,b], groups: []).isEmpty)
    }
    func testAlbumIdentityIsIndependentOfItsName() {
        var a = photo("a"), b = photo("b")
        a.albums = [PhotoAlbum(id: "one", name: "微信")]
        b.albums = [PhotoAlbum(id: "two", name: "微信")]
        XCTAssertEqual(PhotoScope(albumIDs: ["one"]).filtered([a,b], groups: []).map(\.id), ["a"])
        XCTAssertTrue(PhotoScope(sourceTags: [.wechat]).filtered([a,b], groups: []).isEmpty)
    }
    func testSingletonGroupAfterAllFiltersIsExcluded() {
        let group = PhotoGroup(id: "g", kind: .duplicate, memberIDs: ["a", "b"], suggestedKeepID: "a", reason: "test")
        XCTAssertTrue(PhotoScope(category: .duplicates, favoriteFilter: .only).filtered([photo("a", favorite: true), photo("b")], groups: [group]).isEmpty)
    }
    func testLegacyScopeAndPhotoDecodeWithoutNewFields() throws {
        let scope = try JSONDecoder().decode(PhotoScope.self, from: Data(#"{"category":"all"}"#.utf8))
        XCTAssertNil(scope.cameraKeys); XCTAssertNil(scope.sourceTags)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(photo("old"))) as? [String: Any])
        for key in ["modifiedAt","camera","albums","sourceTags"] { json.removeValue(forKey: key) }
        let restored = try JSONDecoder().decode(PhotoItem.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(restored.camera); XCTAssertNil(restored.sourceTags)
    }
    func testIndexSurvivesRestartIsolatesSourcesAndInvalidatesModifiedPhoto() throws {
        var index = PhotoOriginIndex(), p = photo("shared-id", model: nil)
        p.modifiedAt = Date(timeIntervalSince1970: 100)
        index.record(CameraMetadata(status: .identified, make: "Sony", model: "ILCE-7M4"), for: p, source: .system)
        index.setTags([.cameraImport, .wechat], id: p.id, source: .system)
        index = try JSONDecoder().decode(PhotoOriginIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(index.applying(to: p, source: .system).camera?.model, "ILCE-7M4")
        XCTAssertEqual(index.applying(to: p, source: .system).sourceTags, [.cameraImport,.wechat])
        XCTAssertNil(index.applying(to: p, source: .demo).camera)
        XCTAssertEqual(index.applying(to: p, source: .demo).sourceTags, [])
        p.modifiedAt = Date(timeIntervalSince1970: 101)
        XCTAssertNil(index.applying(to: p, source: .system).camera)
        XCTAssertEqual(index.applying(to: p, source: .system).sourceTags, [.cameraImport,.wechat])
    }
    func testDemoResetNeverClearsSystemLabels() {
        var index = PhotoOriginIndex()
        index.setTags([.wechat], id: "same", source: .demo)
        index.setTags([.feishu], id: "same", source: .system)
        index.resetDemo()
        XCTAssertEqual(index.applying(to: photo("same"), source: .system).sourceTags, [.feishu])
        XCTAssertEqual(index.applying(to: photo("same"), source: .demo).sourceTags, [])
    }
    func testImageIOReadsActualJPEGAndHEICPropertiesWithoutInferringSources() throws {
        for type in [UTType.jpeg, .heic] {
            let data = try fixture(type: type, tiff: [kCGImagePropertyTIFFMake as String: "  Apple ", kCGImagePropertyTIFFModel as String: "iPhone 17 Pro"])
            let metadata = CameraMetadata.read(data)
            XCTAssertEqual(metadata.status, .identified)
            XCTAssertEqual(metadata.make, "Apple"); XCTAssertEqual(metadata.model, "iPhone 17 Pro")
        }
    }
    func testMissingMetadataAndCorruptImageAreDifferentStates() throws {
        XCTAssertEqual(CameraMetadata.read(try fixture(type: .jpeg, tiff: [:])).status, .noMetadata)
        XCTAssertEqual(CameraMetadata.read(Data("not an image".utf8)).status, .failed)
        XCTAssertEqual(CameraMetadata.read(try fixture(type: .jpeg, tiff: [kCGImagePropertyTIFFMake as String: "Apple"])).status, .noMetadata)
    }

    func testSourceFiltersPreviewMatchesExactFacetCountsForStandardAndGroupCategories() throws {
        var p1 = photo("1", model: "iPhone 17 Pro", favorite: true, albums: ["a1", "a2"], tags: [.wechat])
        p1.albums = [PhotoAlbum(id: "a1", name: "旅行"), PhotoAlbum(id: "a2", name: "工作"), PhotoAlbum(id: "a1", name: "旅行")]
        let p2 = photo("2", model: "iPhone 17 Pro", favorite: true, albums: ["a1"], tags: [.wechat, .feishu])
        let p3 = photo("3", model: "ILCE-7M4", favorite: false, albums: ["a2"], tags: [.cameraImport])
        var p4 = photo("4", model: nil, favorite: true, albums: ["a1"], tags: [])
        p4.camera = CameraMetadata(status: .noMetadata)
        let p5 = photo("5", model: nil, favorite: true, albums: [], tags: [.wechat])
        let protectedPhoto = photo("6", model: "iPhone 17 Pro", favorite: true, albums: ["a1"], tags: [.wechat])

        var origins = PhotoOriginIndex()
        for item in [p1, p2, p3, p4, p5, protectedPhoto] {
            if let camera = item.camera { origins.record(camera, for: item, source: .system) }
            if let tags = item.sourceTags, !tags.isEmpty { origins.setTags(tags, id: item.id, source: .system) }
        }
        var protection = PhotoProtection()
        var session: OrganizeSession? = nil
        var queue = PendingReviewQueue()
        protection.protect(protectedPhoto, source: .system, session: &session, queue: &queue)

        let groups = [
            PhotoGroup(id: "d1", kind: .duplicate, memberIDs: ["1", "2"], suggestedKeepID: "1", reason: "test"),
            PhotoGroup(id: "d2", kind: .duplicate, memberIDs: ["2", "5"], suggestedKeepID: "2", reason: "test"),
            PhotoGroup(id: "s1", kind: .similar, memberIDs: ["1", "3", "4"], suggestedKeepID: "1", reason: "test")
        ]
        let rawPhotos = [p1, p2, p3, p4, p5, protectedPhoto].map { item -> PhotoItem in
            var copy = item; copy.camera = nil; copy.sourceTags = nil; return copy
        }
        let enrichedUnprotected = [p1, p2, p3, p4, p5]
        let input = SourceFiltersPreviewInput(
            photos: rawPhotos,
            groups: groups,
            source: .system,
            protection: protection,
            origins: origins,
            places: PhotoPlaceIndex(),
            contentIndex: PhotoContentIndex()
        )

        let drafts: [PhotoScope] = [
            PhotoScope(),
            PhotoScope(category: .all, favoriteFilter: .only),
            PhotoScope(category: .all, cameraKeys: [p1.camera!.key], albumIDs: ["a1"], favoriteFilter: .only, sourceTags: [.wechat]),
            PhotoScope(category: .all, cameraKeys: ["camera:missing|old"], albumIDs: ["missing-album"]),
            PhotoScope(category: .duplicates),
            PhotoScope(category: .duplicates, albumIDs: ["a1"]),
            PhotoScope(category: .duplicates, sourceTags: [.wechat]),
            PhotoScope(category: .similar, favoriteFilter: .only)
        ]

        for draft in drafts {
            let summary = try XCTUnwrap(input.summarize(draft: draft))
            XCTAssertEqual(summary.matchingCount, draft.filtered(enrichedUnprotected, groups: groups).count, "matching \(draft)")
            for camera in summary.cameras {
                var f = draft; f.cameraKeys = [camera.id]
                XCTAssertEqual(summary.cameraCounts[camera.id, default: 0], f.filtered(enrichedUnprotected, groups: groups).count,
                               "camera \(camera.id) for \(draft)")
            }
            for album in summary.albums {
                var f = draft; f.albumIDs = [album.id]
                XCTAssertEqual(summary.albumCounts[album.id, default: 0], f.filtered(enrichedUnprotected, groups: groups).count,
                               "album \(album.id) for \(draft)")
            }
            for tag in SourceTag.allCases {
                var f = draft; f.sourceTags = [tag]
                XCTAssertEqual(summary.tagCounts[tag, default: 0], f.filtered(enrichedUnprotected, groups: groups).count,
                               "tag \(tag) for \(draft)")
            }
        }
    }
    private func fixture(type: UTType, tiff: [String: Any]) throws -> Data {
        let data = NSMutableData()
        let context = try XCTUnwrap(CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyTIFFDictionary: tiff] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
    #if canImport(UIKit)
    @MainActor func testLabelsPersistWithoutChangingDecisionsOrSessionSnapshot() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(snapshotURL: url, startServices: false)
        store.switchToDemo()
        store.startSession(mode: .batch, scope: PhotoScope())
        let ids = store.session!.photoIDs
        store.decide(.delete, ids: [ids[0]])
        XCTAssertTrue(store.tagPhotos([ids[0]], adding: .wechat))
        XCTAssertTrue(store.tagPhotos([ids[0]], adding: .cameraImport))
        XCTAssertEqual(store.session?.photoIDs, ids)
        XCTAssertEqual(store.session?.pendingIDs, [ids[0]])
        XCTAssertEqual(store.items(in: PhotoScope(sourceTags: [.wechat])).map(\.id), [ids[0]])
        let restored = AppStore(snapshotURL: url, startServices: false)
        XCTAssertEqual(restored.photo(ids[0])?.sourceTags, [.wechat,.cameraImport])
        XCTAssertEqual(restored.session?.photoIDs, ids)
        XCTAssertTrue(restored.tagPhotos([ids[0]], adding: .wechat, removing: true))
        XCTAssertEqual(restored.photo(ids[0])?.sourceTags, [.cameraImport])
        XCTAssertTrue(restored.tagPhotos([ids[0]], adding: nil))
        XCTAssertEqual(restored.session?.pendingIDs, [ids[0]])
    }
    @MainActor func testTagSaveFailureRollsBackAndProtectionStillExcludesTaggedPhotos() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = AppStore(snapshotURL: url, startServices: false), p = DemoLibrary.photos[0]
        store.switchToDemo()
        XCTAssertTrue(store.protect(p))
        XCTAssertTrue(store.tagPhotos([p.id], adding: .wechat))
        XCTAssertTrue(store.items(in: PhotoScope(sourceTags: [.wechat])).isEmpty)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(store.tagPhotos([p.id], adding: .feishu))
        XCTAssertEqual(store.photo(p.id)?.sourceTags, [.wechat])
        XCTAssertTrue(store.isProtected(p.id))
    }
    #endif
}
