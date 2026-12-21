import XCTest
@testable import PhotoOrganize

final class PhotoContentTests: XCTestCase {
    func testUnclassifiedIsNeverConsideredNoPeopleAndVideosAreExcluded() {
        let unknown = PhotoItem(id: "unknown")
        var noPeople = PhotoItem(id: "empty"); noPeople.contentClassification = PhotoContentClassification(hasPeople: false, tags: [.nature])
        var person = PhotoItem(id: "person"); person.contentClassification = PhotoContentClassification(hasPeople: true, tags: [.food])
        var video = person; video.id = "video"; video.isVideo = true
        let photos = [unknown, noPeople, person, video]
        XCTAssertEqual(PhotoScope(category: .people).filtered(photos, groups: []).map(\.id), ["person"])
        XCTAssertEqual(PhotoScope(category: .noPeople).filtered(photos, groups: []).map(\.id), ["empty"])
        XCTAssertEqual(PhotoScope(category: .unclassified).filtered(photos, groups: []).map(\.id), ["unknown"])
        XCTAssertEqual(PhotoScope(category: .food).filtered(photos, groups: []).map(\.id), ["person"])
        XCTAssertEqual(PhotoScope(category: .nature).filtered(photos, groups: []).map(\.id), ["empty"])
    }

    func testScreenshotInverseAndSystemMediaCategoriesUseMetadata() {
        var screenshot = PhotoItem(id: "s"); screenshot.isScreenshot = true
        var portrait = PhotoItem(id: "p"); portrait.isPortrait = true
        var panorama = PhotoItem(id: "wide"); panorama.isPanorama = true
        var video = PhotoItem(id: "v"); video.isVideo = true
        let photos = [screenshot, portrait, panorama, video]
        XCTAssertEqual(PhotoScope(category: .screenshots).filtered(photos, groups: []).map(\.id), ["s"])
        XCTAssertEqual(PhotoScope(category: .nonScreenshots).filtered(photos, groups: []).map(\.id), ["p", "wide"])
        XCTAssertEqual(PhotoScope(category: .portraits).filtered(photos, groups: []).map(\.id), ["p"])
        XCTAssertEqual(PhotoScope(category: .panoramas).filtered(photos, groups: []).map(\.id), ["wide"])
    }

    func testContentCombinesWithTimeAndSourceAndSurvivesScopeEncoding() throws {
        let time = Date(timeIntervalSince1970: 100000)
        var a = PhotoItem(id: "a", createdAt: time); a.contentClassification = PhotoContentClassification(hasPeople: true); a.sourceTags = [.wechat]
        var b = a; b.id = "b"; b.sourceTags = [.feishu]
        let scope = PhotoScope(category: .people, startDate: time, endDate: time, sourceTags: [.wechat])
        let restored = try JSONDecoder().decode(PhotoScope.self, from: JSONEncoder().encode(scope))
        XCTAssertEqual(restored.filtered([a, b], groups: []).map(\.id), ["a"])
    }

    func testRecordInvalidatesEditedInputsButReusesFavoritesAndUserMetadata() throws {
        let item = PhotoItem(id: "a", pixelWidth: 200, pixelHeight: 100, modifiedAt: Date(timeIntervalSince1970: 100))
        let record = PhotoContentRecord(item: item, classification: PhotoContentClassification(hasPeople: true))
        let restored = try JSONDecoder().decode(PhotoContentRecord.self, from: JSONEncoder().encode(record))
        var favorite = item; favorite.isFavorite = true; favorite.sourceTags = [.wechat]
        XCTAssertTrue(restored.matches(favorite))
        var edited = item; edited.modifiedAt = Date(timeIntervalSince1970: 200)
        XCTAssertFalse(restored.matches(edited))
        var resized = item; resized.pixelHeight = 200
        XCTAssertFalse(restored.matches(resized))
        var old = record; old.signature = "content-v0-old"
        XCTAssertFalse(old.matches(item))
        let unavailable = PhotoContentRecord(item: item, classification: nil, checkedAt: Date(timeIntervalSince1970: 100))
        XCTAssertFalse(unavailable.shouldRetry(now: Date(timeIntervalSince1970: 200)))
        XCTAssertTrue(unavailable.shouldRetry(now: Date(timeIntervalSince1970: 4000)))
    }

    func testRulesUseFaceOrBodyAndAllowOverlappingCategoriesWithoutStoringText() {
        let face = PhotoContentRules.classify(faceConfidences: [0.9], humanConfidences: [], petConfidences: [], labels: [:], textRegionAreas: [])
        XCTAssertTrue(face.hasPeople)
        let body = PhotoContentRules.classify(faceConfidences: [], humanConfidences: [0.8], petConfidences: [0.95], labels: ["food": 0.8, "forest": 0.8], textRegionAreas: [0.03, 0.03, 0.03])
        XCTAssertTrue(body.hasPeople)
        XCTAssertEqual(body.tags, [.pets, .food, .nature, .text])
        let weak = PhotoContentRules.classify(faceConfidences: [.nan, 0.2], humanConfidences: [], petConfidences: [0.1], labels: ["food": .nan], textRegionAreas: [.infinity, 0.02])
        XCTAssertFalse(weak.hasPeople); XCTAssertTrue(weak.tags.isEmpty)
    }

    func testIndexAndCacheRestorePruneAndRecoverBadFilesWithoutChangingUserScope() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let a = PhotoItem(id: "a"), b = PhotoItem(id: "b")
        let record = PhotoContentRecord(item: a, classification: PhotoContentClassification(hasPeople: true))
        let cache = PhotoContentCache(directory: directory)
        cache.save(record, id: a.id)
        cache.save(PhotoContentRecord(item: b, classification: nil), id: b.id)
        XCTAssertEqual(PhotoContentCache(directory: directory).record(for: a), record)
        cache.retainOnly([a.id])
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        try Data("broken".utf8).write(to: files[0]); XCTAssertNil(cache.record(for: a))
        var index = PhotoContentIndex(records: [a.id: record])
        XCTAssertEqual(index.applying(to: a).contentClassification?.hasPeople, true)
        index.retainOnly([b]); XCTAssertTrue(index.records.isEmpty)
    }

    func testLegacyPhotoAndSnapshotDecodeAsUnknown() throws {
        let item = try JSONDecoder().decode(PhotoItem.self, from: Data(#"{"id":"old","pixelWidth":0,"pixelHeight":0,"isScreenshot":false,"isLive":false,"isVideo":false,"isScreenRecording":false,"isFavorite":false,"isCloudPlaceholder":false}"#.utf8))
        XCTAssertNil(item.contentClassification); XCTAssertNil(item.isPortrait); XCTAssertNil(item.isPanorama)
        let snapshot = try JSONDecoder().decode(AppSnapshot.self, from: Data(#"{"source":"system","removedDemoIDs":[]}"#.utf8))
        XCTAssertNil(snapshot.contentIndex)
    }
}

#if canImport(UIKit)
import UIKit
import Vision

private actor ContentImagesFixture: PhotoContentImageLoading {
    let image: UIImage
    let unavailable: Set<String>
    let holdID: String?
    let held: XCTestExpectation?
    private(set) var reads: [String] = []
    init(image: UIImage, unavailable: Set<String> = [], holdID: String? = nil, held: XCTestExpectation? = nil) {
        self.image = image; self.unavailable = unavailable; self.holdID = holdID; self.held = held
    }
    func image(for item: PhotoItem) async -> UIImage? {
        reads.append(item.id)
        if item.id == holdID { held?.fulfill(); try? await Task.sleep(for: .seconds(30)) }
        return unavailable.contains(item.id) ? nil : image
    }
}
private struct ContentClassifierFixture: PhotoContentImageClassifying {
    var result: PhotoContentClassification? = PhotoContentClassification(hasPeople: true)
    func classify(_ image: UIImage) async -> PhotoContentClassification? { result }
}
private final class ContentReportCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: PhotoContentRecord] = [:]
    func add(_ item: PhotoItem, _ record: PhotoContentRecord, _ count: Int, _ total: Int) {
        lock.lock(); values[item.id] = record; lock.unlock()
    }
    func record(_ id: String) -> PhotoContentRecord? { lock.lock(); defer { lock.unlock() }; return values[id] }
}

@MainActor final class PhotoContentAnalyzerTests: XCTestCase {
    private func image() -> UIImage { UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { UIColor.blue.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) } }
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testRelaunchReusesCacheAndOnlyNewOrEditedPhotosLoadImages() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let a = PhotoItem(id: "a"), b = PhotoItem(id: "b")
        let first = ContentImagesFixture(image: image())
        let collector = ContentReportCollector()
        await PhotoContentAnalyzer(cacheURL: url, images: first, classifier: ContentClassifierFixture()).analyze([a], retryUnavailable: false, report: collector.add)
        let second = ContentImagesFixture(image: image())
        await PhotoContentAnalyzer(cacheURL: url, images: second, classifier: ContentClassifierFixture()).analyze([a, b], retryUnavailable: false, report: collector.add)
        let reads = await second.reads
        XCTAssertEqual(reads, ["b"])
        XCTAssertTrue(try XCTUnwrap(collector.record("a")?.classification).hasPeople)
        var edited = a; edited.modifiedAt = Date()
        let third = ContentImagesFixture(image: image())
        await PhotoContentAnalyzer(cacheURL: url, images: third, classifier: ContentClassifierFixture()).analyze([edited, b], retryUnavailable: false, report: collector.add)
        let editedReads = await third.reads; XCTAssertEqual(editedReads, ["a"])
    }

    func testUnavailableAndFailedAnalysisStayUnknownAndCanBeRetried() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let a = PhotoItem(id: "a"), collector = ContentReportCollector()
        let missing = ContentImagesFixture(image: image(), unavailable: ["a"])
        await PhotoContentAnalyzer(cacheURL: url, images: missing, classifier: ContentClassifierFixture()).analyze([a], retryUnavailable: false, report: collector.add)
        XCTAssertNil(collector.record("a")?.classification)
        let available = ContentImagesFixture(image: image())
        let engine = PhotoContentAnalyzer(cacheURL: url, images: available, classifier: ContentClassifierFixture())
        await engine.analyze([a], retryUnavailable: false, report: collector.add)
        let skipped = await available.reads; XCTAssertTrue(skipped.isEmpty, "Missing local previews have retry backoff")
        await engine.analyze([a], retryUnavailable: true, report: collector.add)
        XCTAssertEqual(collector.record("a")?.classification?.hasPeople, true)
        var edited = a; edited.modifiedAt = Date()
        await PhotoContentAnalyzer(cacheURL: url, images: available, classifier: ContentClassifierFixture(result: nil)).analyze([edited], retryUnavailable: true, report: collector.add)
        XCTAssertNil(collector.record("a")?.classification, "Vision failure cannot become a negative person result")
    }

    func testCancellationCheckpointsCompletedPhotosAndNeverSavesCancelledPhoto() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let a = PhotoItem(id: "a"), b = PhotoItem(id: "b"), collector = ContentReportCollector()
        let held = expectation(description: "Second image blocked")
        let first = ContentImagesFixture(image: image(), holdID: "b", held: held)
        let analyzer = PhotoContentAnalyzer(cacheURL: url, images: first, classifier: ContentClassifierFixture())
        let task = Task { await analyzer.analyze([a, b], retryUnavailable: false, report: collector.add) }
        await fulfillment(of: [held], timeout: 3)
        task.cancel(); await task.value
        let cache = PhotoContentCache(directory: url)
        XCTAssertNotNil(cache.record(for: a)?.classification); XCTAssertNil(cache.record(for: b))
        let second = ContentImagesFixture(image: image())
        await PhotoContentAnalyzer(cacheURL: url, images: second, classifier: ContentClassifierFixture()).analyze([a, b], retryUnavailable: false, report: collector.add)
        let reads = await second.reads; XCTAssertEqual(reads, ["b"])
    }

    func testCacheFailureStillPublishesResultAndSkipsVideos() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        try Data("occupied".utf8).write(to: url)
        var video = PhotoItem(id: "video"); video.isVideo = true
        let images = ContentImagesFixture(image: image()), collector = ContentReportCollector()
        await PhotoContentAnalyzer(cacheURL: url, images: images, classifier: ContentClassifierFixture()).analyze([PhotoItem(id: "a"), video], retryUnavailable: false, report: collector.add)
        XCTAssertEqual(collector.record("a")?.classification?.hasPeople, true)
        let reads = await images.reads; XCTAssertEqual(reads, ["a"])
    }


}
#endif

#if canImport(UIKit)
private struct ContentStoreDuplicateFixture: PhotoAnalyzing {
    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        AnalysisResult(groups: [], analyzedCount: items.count, unavailableCount: 0)
    }
}
private actor ContentStoreFixture: PhotoContentAnalyzing {
    var results: [String: PhotoContentClassification]
    let started: XCTestExpectation?
    let hold: Bool
    let ignoreCancellation: Bool
    var released = false
    private(set) var requests: [[String]] = []
    private(set) var cancelled = false
    init(results: [String: PhotoContentClassification] = [:], started: XCTestExpectation? = nil,
         hold: Bool = false, ignoreCancellation: Bool = false) {
        self.results = results; self.started = started; self.hold = hold; self.ignoreCancellation = ignoreCancellation
    }
    func release() { released = true }
    func setResults(_ value: [String: PhotoContentClassification]) { results = value }
    func analyze(_ items: [PhotoItem], retryUnavailable: Bool,
                 report: @escaping @Sendable (PhotoItem, PhotoContentRecord, Int, Int) -> Void) async {
        requests.append(items.map(\.id)); started?.fulfill()
        while hold && !released && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
        if Task.isCancelled {
            cancelled = true
            if !ignoreCancellation { return }
        }
        for (index, item) in items.enumerated() {
            report(item, PhotoContentRecord(item: item, classification: results[item.id] ?? PhotoContentClassification(hasPeople: true)), index + 1, items.count)
        }
    }
}

@MainActor final class PhotoContentStoreTests: XCTestCase {
    private func makeStore(_ classifier: ContentStoreFixture) -> (AppStore, URL) {
        print("CONTENT_STORE_TEST_ENV: lowPower=\(ProcessInfo.processInfo.isLowPowerModeEnabled), thermal=\(ProcessInfo.processInfo.thermalState.rawValue)")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false, analyzer: ContentStoreDuplicateFixture(), contentAnalyzer: classifier, automaticAnalysisDelay: .zero)
        store.permission = .authorized; store.photos = [PhotoItem(id: "a"), PhotoItem(id: "b")]
        return (store, url)
    }
    private func finished(_ store: AppStore) async {
        let predicate = NSPredicate { _, _ in !store.classifyingContent }
        await fulfillment(of: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 5)
    }

    func testAutomaticOffStillAllowsManualContentAndRelaunchRestoresCategoryCounts() async throws {
        let analyzer = ContentStoreFixture(results: ["a": PhotoContentClassification(hasPeople: true), "b": PhotoContentClassification(hasPeople: false, tags: [.nature])])
        let (store, url) = makeStore(analyzer); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        XCTAssertFalse(store.classifyingContent)
        store.analyzeContent(); await finished(store)
        XCTAssertEqual(store.items(in: PhotoScope(category: .people)).map(\.id), ["a"])
        XCTAssertEqual(store.items(in: PhotoScope(category: .noPeople)).map(\.id), ["b"])
        XCTAssertTrue(store.items(in: PhotoScope(category: .unclassified)).isEmpty)
        let restored = AppStore(snapshotURL: url, startServices: false)
        restored.photos = store.photos
        XCTAssertFalse(restored.automaticAnalysisEnabled)
        XCTAssertEqual(restored.items(in: PhotoScope(category: .people)).map(\.id), ["a"])
        XCTAssertTrue(restored.protect(restored.photos[0]))
        XCTAssertTrue(restored.items(in: PhotoScope(category: .people)).isEmpty)
    }

    func testActiveCategorySessionKeepsIDsAndDecisionsWhileClassificationChanges() async throws {
        let analyzer = ContentStoreFixture(results: ["a": PhotoContentClassification(hasPeople: true), "b": PhotoContentClassification(hasPeople: false)])
        let (store, url) = makeStore(analyzer); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        store.analyzeContent(); await finished(store)
        XCTAssertTrue(store.startSession(mode: .batch, scope: PhotoScope(category: .people)))
        store.decide(.keep, ids: ["a"])
        await analyzer.setResults(["a": PhotoContentClassification(hasPeople: false), "b": PhotoContentClassification(hasPeople: true)])
        store.photos[0].modifiedAt = Date(); store.photos[1].modifiedAt = Date()
        store.analyzeContent(); await finished(store)
        XCTAssertEqual(store.items(in: PhotoScope(category: .people)).map(\.id), ["b"])
        XCTAssertEqual(store.session?.photoIDs, ["a"])
        XCTAssertEqual(store.decision("a"), .keep)
    }

    func testAutomaticToggleStopsAutomaticClassificationAndIgnoresLateSourceCallbacks() async throws {
        let started = expectation(description: "Classification started")
        let analyzer = ContentStoreFixture(started: started, hold: true, ignoreCancellation: true)
        let (store, url) = makeStore(analyzer); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertTrue(store.scheduleAutomaticAnalysis())
        await fulfillment(of: [started], timeout: 3)
        store.switchToDemo()
        await analyzer.release()
        // A late callback intentionally ignores cancellation. Generation guards
        // must still prevent system results leaking into a different source.
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(store.source, .demo)
        XCTAssertNil(store.contentIndex.records["a"])
        XCTAssertFalse(store.classifyingContent)
    }

    func testTurningOffAutomaticAnalysisCancelsAutomaticButNotManualContent() async throws {
        let autoStarted = expectation(description: "Auto classification running")
        let automatic = ContentStoreFixture(started: autoStarted, hold: true)
        let (store, url) = makeStore(automatic); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        _ = store.scheduleAutomaticAnalysis()
        await fulfillment(of: [autoStarted], timeout: 3)
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false)); await finished(store)
        let wasCancelled = await automatic.cancelled; XCTAssertTrue(wasCancelled)

        let manualStarted = expectation(description: "Manual classification running")
        let manual = ContentStoreFixture(started: manualStarted, hold: true)
        let (manualStore, manualURL) = makeStore(manual); defer { try? FileManager.default.removeItem(at: manualURL.deletingLastPathComponent()) }
        manualStore.analyzeContent(); await fulfillment(of: [manualStarted], timeout: 3)
        XCTAssertTrue(manualStore.setAutomaticAnalysisEnabled(false))
        XCTAssertTrue(manualStore.classifyingContent)
        await manual.release(); await finished(manualStore)
        let manualCancelled = await manual.cancelled; XCTAssertFalse(manualCancelled)
    }

    func testCurrentPowerAndThermalPolicyDefersOnlyAutomaticContent() async throws {
        let classifier = ContentStoreFixture(hold: true)
        let (store, url) = makeStore(classifier)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let process = ProcessInfo.processInfo
        let constrained = process.isLowPowerModeEnabled || process.thermalState == .serious || process.thermalState == .critical
        _ = store.scheduleAutomaticAnalysis()
        XCTAssertEqual(store.classifyingContent, !constrained,
                       "Automatic work must respect the device's current power and thermal limits")
        if constrained {
            store.analyzeContent()
            XCTAssertTrue(store.classifyingContent, "An explicit manual request remains available")
        }
        await classifier.release()
        await finished(store)
        XCTAssertEqual(store.contentRecognizedCount, 2)
    }
}
#endif

import ImageIO
import CoreText
import Vision

final class VisionContentDetectorTests: XCTestCase {
    #if targetEnvironment(simulator)
    /// Some Simulator runtimes ship a classification model whose output does not
    /// depend on the input (the same leading labels for every photo). Probe that
    /// behaviour instead of hard-coding OS versions.
    private func hasInputIndependentClassifier() throws -> Bool {
        func leadingLabels(_ name: String) throws -> [String] {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "png"))
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let cgImage = try XCTUnwrap(VisionContentDetector.normalized(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
            let request = VNClassifyImageRequest(); request.revision = VNClassifyImageRequestRevision2
            try VisionContentDetector.configure([request])
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
            return (request.results ?? []).prefix(5).map(\.identifier)
        }
        return try leadingLabels("astronaut") == leadingLabels("coffee")
    }
    #endif

    func testProductionDetectorOnPublicPersonCatDrinkAndLandscapeFixtures() async throws {
        #if targetEnvironment(simulator)
        if try hasInputIndependentClassifier() {
            throw XCTSkip("This Simulator runtime's classification model returns the same labels for different images; the production detector is also tested natively on macOS")
        }
        #endif
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        for name in ["astronaut", "chelsea", "coffee", "grass", "mountains"] {
            let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: name == "mountains" ? "jpg" : "png"))
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let result = await VisionContentDetector.classify(image)
            let classified = try XCTUnwrap(result, "All production requests must succeed for \(name)")
            print("CONTENT_FIXTURE \(name): people=\(classified.hasPeople), tags=\(classified.tags.map(\.rawValue).sorted())")
            if name == "astronaut" { XCTAssertTrue(classified.hasPeople) }
            if name == "chelsea" { XCTAssertTrue(classified.tags.contains(.pets)); XCTAssertFalse(classified.hasPeople) }
            if name == "coffee" { XCTAssertTrue(classified.tags.contains(.food)); XCTAssertFalse(classified.hasPeople) }
            if name == "grass" || name == "mountains" { XCTAssertTrue(classified.tags.contains(.nature)); XCTAssertFalse(classified.hasPeople) }
        }
        let context = try XCTUnwrap(CGContext(data: nil, width: 768, height: 768, bitsPerComponent: 8, bytesPerRow: 768 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 768, height: 768))
        let font = CTFontCreateWithName("Helvetica" as CFString, 38, nil)
        for (index, text) in ["TRAVEL RECEIPT", "Date: 2026-11-13", "Train ticket 123456789", "Destination: Shanghai", "Total payment 280.00"].enumerated() {
            let string = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)])
            context.textPosition = CGPoint(x: 50, y: 650 - index * 100)
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        let document = try XCTUnwrap(context.makeImage())
        let documentResult = await VisionContentDetector.classify(document)
        XCTAssertTrue(try XCTUnwrap(documentResult).tags.contains(.text))
        XCTAssertFalse(try XCTUnwrap(documentResult).hasPeople)
    }
}
