import XCTest
@testable import PhotoOrganize

#if canImport(UIKit)
import Photos
import CryptoKit
import PhotosUI
import SwiftUI

/// Explicit opt-in only. Uses real PhotoKit resources and real network monitoring;
/// writes test decisions to a separate state file and never deletes any photo.
@MainActor
final class DeviceICloudValidationTests: XCTestCase {
    /// Synthetic library: exercises the production scope List during analysis
    /// updates without PhotoKit access, networking, or personal photo data.
    func testScopeScrollDuringAnalysisWithLargeSyntheticLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppStore(snapshotURL: root.appendingPathComponent("state.json"), startServices: false)
        store.photos = (0..<20_000).map {
            PhotoItem(id: "scope-load-\($0)", isScreenshot: $0.isMultiple(of: 5))
        }
        store.analyzing = true
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView:
            NavigationStack { ScopeView(onStart: {}) }.environment(store))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(700))
        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { findScroll($0) }.first
        }
        let scroll = try XCTUnwrap(findScroll(window))
        let probe = DisplayFrameProbe()
        probe.start()
        for tick in 0..<120 {
            if tick.isMultiple(of: 5) {
                store.analyzedCount += 64
                for index in 0..<64 {
                    store.recordOriginalAvailability(true, id: "scope-load-\(tick * 64 + index)")
                }
            }
            let range = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let fraction = Double(tick % 60) / 59
            scroll.setContentOffset(CGPoint(x: 0, y: range * (tick < 60 ? fraction : 1 - fraction)), animated: false)
            try await Task.sleep(for: .milliseconds(16))
        }
        probe.stop()
        let intervals = probe.intervals.sorted()
        XCTAssertGreaterThan(intervals.count, 30)
        XCTAssertEqual(store.analyzedCount, 1_536)
        let p95 = intervals[Int(Double(intervals.count - 1) * 0.95)] * 1_000
        let maximum = (intervals.last ?? 0) * 1_000
        let slow = intervals.filter { $0 > 0.0335 }.count
        print("SCOPE_SCROLL_METRICS photos=20000 frames=\(intervals.count) p95_ms=\(p95) max_ms=\(maximum) over_33_5_ms=\(slow)")
    }

    func testScopeScrollThroughLargeAnalysisCompletion() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: file, startServices: false, analyzer: ScopeCompletionAnalyzer())
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        store.photos = (0..<20_000).map { PhotoItem(id: "scope-completion-\($0)") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView:
            NavigationStack { ScopeView(onStart: {}) }.environment(store))
        window.makeKeyAndVisible()
        defer { window.isHidden = true; store.stopAnalysis() }
        try await Task.sleep(for: .milliseconds(700))
        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { findScroll($0) }.first
        }
        let scroll = try XCTUnwrap(findScroll(window))
        let probe = DisplayFrameProbe()
        probe.start()
        defer { probe.stop() }
        store.analyze()
        XCTAssertTrue(store.analyzing)
        var completeWhileScrolling = false
        for step in 1...9 {
            let range = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            scroll.setContentOffset(CGPoint(x: 0, y: step.isMultiple(of: 2) ? 0 : range), animated: true)
            try await Task.sleep(for: .milliseconds(350))
            completeWhileScrolling = completeWhileScrolling || !store.analyzing
        }
        probe.stop()
        XCTAssertTrue(completeWhileScrolling)
        XCTAssertTrue(store.hasAnalyzed)
        let saved = try JSONDecoder().decode(AppSnapshot.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.indexInSidecar, true)
        XCTAssertNil(saved.localOriginals, "Core snapshot stays compact; large indexes live in the sidecar")
        let sidecar = try PropertyListDecoder().decode(AppIndexSnapshot.self,
            from: Data(contentsOf: AppIndexSnapshotWriter.sidecarURL(for: file)))
        XCTAssertEqual(sidecar.analysis?.analyzedCount, store.photos.count)
        XCTAssertEqual(sidecar.localOriginals.count, store.photos.count)
        XCTAssertEqual(sidecar.groups.first?.memberIDs, ["scope-completion-0", "scope-completion-1"])
        let restored = await AppStore.restoredForLaunch(snapshotURL: file, startServices: false)
        restored.photos = store.photos
        restored.reconcileAnalysis()
        XCTAssertTrue(restored.hasAnalyzed)
        XCTAssertEqual(restored.localOriginals.count, store.photos.count)
        XCTAssertEqual(restored.groups.first?.memberIDs, ["scope-completion-0", "scope-completion-1"])
        let intervals = probe.intervals.sorted()
        XCTAssertGreaterThan(intervals.count, 60)
        let p95 = intervals[Int(Double(intervals.count - 1) * 0.95)] * 1_000
        let maximum = (intervals.last ?? 0) * 1_000
        let slow = intervals.filter { $0 > 0.0335 }.count
        print("SCOPE_COMPLETION_SCROLL_METRICS frames=\(intervals.count) p95_ms=\(p95) max_ms=\(maximum) over_33_5_ms=\(slow)")
    }

    /// Owner-authorized, local-only real-library coverage of the scope screen.
    /// Only aggregate timing/read counts leave this test's private cache.
    func testRealScopeScrollingAndAnalysisResumeReadOnly() async throws {
        #if !targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["PIXORT_REAL_ICLOUD_VALIDATION"] == "1",
           PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        #endif
        try requireRealDevice()
        let normalState = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoOrganize/state-v2.json")
        func stateDigest() -> String? {
            (try? Data(contentsOf: normalState)).map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        }
        let originalStateDigest = stateDigest()
        defer { XCTAssertEqual(stateDigest(), originalStateDigest, "Normal organizing state must remain byte-for-byte unchanged") }
        print("REAL_SCOPE_STAGE: loading_library")
        let service = PhotoLibraryService()
        let items = await service.loadPhotos()
        XCTAssertGreaterThan(items.count, 0)
        print("REAL_SCOPE_STAGE: loaded \(items.count) photos")
        let root = directory.appendingPathComponent("scope-scroll-\(UUID().uuidString)")
        let file = root.appendingPathComponent("state.json")
        let cacheURL = file.deletingPathExtension().appendingPathExtension("analysis-assets")
        let probe = RealScopeAnalysisResources(items: items)
        let store = AppStore(snapshotURL: file, startServices: false,
                             analyzer: PhotoAnalyzer(cacheURL: cacheURL, resources: probe))
        store.photos = items
        store.permission = service.authorization
        store.updateConnectivity(.offline) // App policy only; does not alter the phone's network.
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView:
            NavigationStack { ScopeView(onStart: {}) }.environment(store))
        window.makeKeyAndVisible()
        defer { window.isHidden = true; store.stopAnalysis() }
        store.analyze()
        let started = await waitUntil({ (store.analysisLocalCheckCount ?? 0) >= 8 }, timeout: 90)
        XCTAssertTrue(started, "Measure after real original reads have begun")
        guard started else { return }
        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
            return view.subviews.lazy.compactMap { findScroll($0) }.first
        }
        let scroll = try XCTUnwrap(findScroll(window))
        print("REAL_SCOPE_STAGE: scrolling_during_original_reads")
        let before = store.analysisLocalCheckCount ?? 0
        let frames = DisplayFrameProbe()
        frames.start()
        for step in 1...24 {
            let range = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let fraction = step % 8 <= 4 ? Double(step % 8) / 4 : Double(8 - step % 8) / 4
            scroll.setContentOffset(CGPoint(x: 0, y: range * fraction), animated: true)
            try await Task.sleep(for: .milliseconds(450))
        }
        frames.stop()
        let after = store.analysisLocalCheckCount ?? store.analysisTotalCount
        XCTAssertGreaterThan(after, before, "Real analysis must advance while scrolling")
        store.stopAnalysis()
        let stopped = await waitUntil({ !store.analyzing }, timeout: 30)
        XCTAssertTrue(stopped)
        guard stopped else { return }
        let successful = await probe.completedOriginalIDs
        let cache = PhotoAnalysisCache(directory: cacheURL)
        let completed = await Task.detached(priority: .utility) {
            Set(items.filter { successful.contains($0.id) && cache.record(for: $0).digest != nil }.map(\.id))
        }.value
        XCTAssertGreaterThan(completed.count, 0, "Need actual local originals to validate durable reuse")
        let intervals = frames.intervals.sorted()
        XCTAssertGreaterThan(intervals.count, 100)
        let p95 = intervals[min(intervals.count - 1, Int(Double(intervals.count) * 0.95))]
        XCTAssertLessThan(p95, 0.05)
        try stage("real_scope_scroll_completed", ["photoCount": items.count, "localCheckedBefore": before,
            "localCheckedAfter": after, "successfulLocalOriginals": completed.count,
            "frameCount": intervals.count, "p95Milliseconds": p95 * 1_000,
            "maxMilliseconds": (intervals.last ?? 0) * 1_000,
            "framesOver33_5Milliseconds": intervals.filter { $0 > 0.0335 }.count,
            "networkDownloadsAllowed": false, "thermalState": ProcessInfo.processInfo.thermalState.rawValue])

        // Recreate both store and analyzer using the on-disk checkpoints.
        print("REAL_SCOPE_STAGE: resuming_saved_originals")
        let resumedProbe = RealScopeAnalysisResources(items: items)
        let restored = AppStore(snapshotURL: file, startServices: false,
                                analyzer: PhotoAnalyzer(cacheURL: cacheURL, resources: resumedProbe))
        restored.photos = items
        restored.permission = service.authorization
        restored.updateConnectivity(.offline)
        restored.reconcileAnalysis()
        restored.analyze()
        defer { restored.stopAnalysis() }
        let recovered = await waitUntil({ !restored.analysisRestoringCache && restored.analysisRestoredCount > 0 }, timeout: 90)
        XCTAssertTrue(recovered)
        let restoredCount = restored.analysisRestoredCount
        try await Task.sleep(for: .seconds(2))
        restored.stopAnalysis()
        let resumedStopped = await waitUntil({ !restored.analyzing }, timeout: 30)
        XCTAssertTrue(resumedStopped)
        let reread = await resumedProbe.originalIDs.intersection(completed).count
        XCTAssertEqual(reread, 0, "Successfully hashed originals must not be read again after store recreation")

        // Use real local photos from the scan to finish the Vision phase, then
        // recreate the analyzer once more and verify both original/feature reuse.
        print("REAL_SCOPE_STAGE: verifying_real_vision_cache")
        let sample = Array(items.filter { completed.contains($0.id) && !$0.isVideo && $0.createdAt != nil }.prefix(32))
        XCTAssertGreaterThanOrEqual(sample.count, 2)
        let sampleProbe = RealScopeAnalysisResources(items: sample)
        let sampleResult = await PhotoAnalyzer(cacheURL: cacheURL, resources: sampleProbe).analyze(sample) { _, _ in }
        XCTAssertEqual(sampleResult.analyzedCount, sample.count)
        let ready = await Task.detached(priority: .utility) {
            sample.filter { cache.record(for: $0).feature != nil }
        }.value
        XCTAssertGreaterThanOrEqual(ready.count, 2, "Must exercise real Vision features, not just original hashes")
        let warmProbe = RealScopeAnalysisResources(items: ready)
        let warm = await PhotoAnalyzer(cacheURL: cacheURL, resources: warmProbe).analyze(ready) { _, _ in }
        XCTAssertEqual(warm.analyzedCount, ready.count)
        let warmOriginals = await warmProbe.originalIDs.count
        let warmFeatures = await warmProbe.featureIDs.count
        XCTAssertEqual(warmOriginals, 0)
        XCTAssertEqual(warmFeatures, 0)
        try stage("real_scope_resume_completed", ["photoCount": items.count, "restoredRecords": restoredCount,
            "completedOriginalsReread": reread, "visionSampleCount": sample.count,
            "verifiedCachedFeatures": ready.count, "warmOriginalReads": warmOriginals,
            "warmFeatureReads": warmFeatures, "sampleGroupCount": warm.groups.count,
            "networkDownloadsAllowed": false, "normalStateUnchanged": stateDigest() == originalStateDigest])
    }

    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DeviceICloudValidation")
    }

    private struct Sample: Codable { var photo: PhotoItem; var cloud: Bool }
    private struct ReadResult { var bytes: Int; var needsNetwork: Bool; var succeeded: Bool }
    private final class ByteCount: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func append(_ data: Data) { lock.lock(); count += data.count; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    }

    private func requireRealDevice() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Requires a physical phone with real iCloud-only originals")
        #else
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_ICLOUD_VALIDATION"] == "1",
                          "Explicit owner-authorized real iCloud test only")
        let permission = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        try XCTSkipUnless(permission == .authorized || permission == .limited, "Photo access must already be granted")
        executionTimeAllowance = 600
        #endif
    }

    /// Read-only: uses a separate state file, requests no iCloud data, and
    /// records only timing/dimensions, never photo IDs or pixels.
    func testRealStartupAndLocalDisplayQuality() async throws {
        try requireRealDevice()
        let service = PhotoLibraryService()
        let start = Date()
        var initialCount = 0
        var firstListSeconds = 0.0
        let items = await service.loadPhotos { initial in
            initialCount = initial.count
            firstListSeconds = Date().timeIntervalSince(start)
        }
        XCTAssertEqual(initialCount, items.count)
        XCTAssertGreaterThan(items.count, 0)
        let fullListSeconds = Date().timeIntervalSince(start)
        var tested = 0, sharpCount = 0
        var warmSeconds = 0.0
        // Small synthetic fixtures cannot establish 1400-pixel preview quality.
        for item in items.filter({ !$0.isVideo && max($0.pixelWidth, $0.pixelHeight) >= 1400 }).prefix(40) {
            guard let image = await service.image(for: item.id, targetSize: CGSize(width: 1400, height: 1400), allowNetwork: false),
                  let cg = image.cgImage else { continue }
            tested += 1
            let expected = min(1400, max(item.pixelWidth, item.pixelHeight))
            if max(cg.width, cg.height) >= expected - 4 {
                sharpCount += 1
                let warmStart = Date()
                let again = await service.image(for: item.id, targetSize: CGSize(width: 1400, height: 1400), allowNetwork: false)
                warmSeconds = max(warmSeconds, Date().timeIntervalSince(warmStart))
                XCTAssertTrue(image === again, "Warm requests reuse the prepared rendition")
                if sharpCount == 3 { break }
            }
        }
        XCTAssertGreaterThan(sharpCount, 0, "At least one local photo of 1400 pixels or larger must render sharply")
        XCTAssertLessThan(warmSeconds, 0.1)
        let file = directory.appendingPathComponent("performance-state.json")
        let store = AppStore(snapshotURL: file, startServices: false)
        store.source = .system
        store.permission = service.authorization
        store.photos = items
        store.loading = true
        XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope(), preset: .randomTwenty))
        XCTAssertFalse(store.sessionPhotos.isEmpty, "Sorting works while metadata refresh is in flight")
        let order = store.session?.photoIDs
        for item in items.prefix(100) { store.recordOriginalAvailability(true, id: item.id) }
        XCTAssertEqual(store.session?.photoIDs, order)
        store.loading = false
        store.session = OrganizeSession(source: .system, mode: .swipe, scope: PhotoScope(),
            photoIDs: Array(items.prefix(600).map(\.id)))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            ScopeView(onStart: {})
        }.environment(store))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        func scrollViews(_ view: UIView) -> [UIScrollView] {
            (view as? UIScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
        }
        let scroll = try XCTUnwrap(scrollViews(window).first { $0.contentSize.height > $0.bounds.height })
        let cards = store.homeSwipeIDs(limit: 4)
        XCTAssertEqual(cards, Array(items.prefix(4).map(\.id)))
        store.updateConnectivity(.offline)
        store.analyze()
        XCTAssertTrue(store.analyzing)
        defer { store.stopAnalysis() }
        let frames = DisplayFrameProbe()
        frames.start()
        let distance = min(scroll.contentSize.height - scroll.bounds.height, scroll.bounds.height * 5)
        for step in 1...8 {
            let fraction = step <= 4 ? Double(step) / 4 : Double(8 - step) / 4
            scroll.setContentOffset(CGPoint(x: 0, y: distance * fraction), animated: true)
            try await Task.sleep(for: .milliseconds(450))
        }
        frames.stop()
        XCTAssertEqual(store.homeSwipeIDs(limit: 4), cards)
        store.stopAnalysis()
        let stopped = await waitUntil({ !store.analyzing }, timeout: 15)
        XCTAssertTrue(stopped)
        let intervals = frames.intervals.sorted()
        XCTAssertGreaterThan(intervals.count, 30)
        let p95 = intervals.isEmpty ? 0 : intervals[min(intervals.count - 1, Int(Double(intervals.count) * 0.95))]
        XCTAssertLessThan(p95, 0.05, "Sustained scrolling should not stall the main thread")
        try stage("display_performance_completed", ["photoCount": items.count,
            "initialListSeconds": firstListSeconds, "fullIndexSeconds": fullListSeconds,
            "previewsRead": tested, "sharpLocalPreviews": sharpCount, "warmCacheSeconds": warmSeconds,
            "poolSize": store.sessionPhotos.count, "concurrentLocalAnalysis": true, "scrollFrameCount": intervals.count,
            "scrollFrameP95Seconds": p95, "scrollFrameMaxSeconds": intervals.last ?? 0,
            "scrollFramesOver33ms": intervals.filter { $0 > 0.0335 }.count])
    }

    /// Local-only playback through the production loader and Apple's renderer.
    /// No identifiers, thumbnails, or personal pixels are written to test output.
    func testRealLocalLivePhotoPlayback() async throws {
        try requireRealDevice()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_LIVE_VALIDATION"] == "1")
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 200
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        let service = PhotoLibraryService()
        var local: PHLivePhoto?
        var liveCount = 0
        for index in 0..<assets.count {
            let asset = assets.object(at: index)
            guard asset.mediaSubtypes.contains(.photoLive) else { continue }
            liveCount += 1
            if let value = await service.livePhoto(for: asset.localIdentifier, allowNetwork: false) {
                local = value
                break
            }
        }
        try stage("local_live_preflight", ["recentImagesChecked": assets.count, "liveCandidatesChecked": liveCount,
                                           "loadedLocalLivePhoto": local != nil])
        let photo = try XCTUnwrap(local, "A locally available Live Photo is required for real playback")
        XCTAssertGreaterThan(photo.size.width, 0)
        XCTAssertTrue(PHAssetResource.assetResources(for: photo).contains { $0.type == .pairedVideo })
        let started = expectation(description: "Native local Live Photo playback started")
        let delegate = LivePlaybackObserver(started: started)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        let controller = UIViewController()
        let view = PHLivePhotoView(frame: scene.coordinateSpace.bounds)
        view.contentMode = .scaleAspectFit
        view.delegate = delegate
        view.livePhoto = photo
        controller.view = view
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { view.stopPlayback(); view.livePhoto = nil; window.isHidden = true }
        view.startPlayback(with: .full)
        await fulfillment(of: [started], timeout: 15)
        try stage("local_live_playback_completed", ["networkAllowed": false, "nativePlaybackStarted": true])
    }

    func testRealLimitedLibraryScope() async throws {
        try requireRealDevice()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_LIMITED_VALIDATION"] == "1")
        XCTAssertEqual(PHPhotoLibrary.authorizationStatus(for: .readWrite), .limited)
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited else { return }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                       PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        options.includeAllBurstAssets = true
        options.includeHiddenAssets = false
        let visible = PHAsset.fetchAssets(with: options)
        var ids = Set<String>()
        visible.enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        let service = PhotoLibraryService()
        let items = await service.loadPhotos()
        XCTAssertFalse(items.isEmpty)
        XCTAssertEqual(Set(items.map(\.id)), ids)
        XCTAssertEqual(service.authorization, .limited)
        try stage("limited_library_completed", ["visibleCount": items.count, "authorizationLimited": true])
    }

    private func stage(_ name: String, _ details: [String: Any] = [:]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var info = details
        info["stage"] = name
        info["updatedAt"] = ISO8601DateFormatter().string(from: Date())
        try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent("stage.json"), options: .atomic)
        try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
        print("REAL_ICLOUD_STAGE: \(name)")
    }

    private func localRead(_ resource: PHAssetResource) async -> ReadResult {
        let bytes = ByteCount()
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: resource, options: options) { bytes.append($0) } completionHandler: { error in
                let nsError = error as NSError?
                continuation.resume(returning: ReadResult(bytes: bytes.value,
                    needsNetwork: nsError?.domain == PHPhotosErrorDomain && nsError?.code == PHPhotosError.Code.networkAccessRequired.rawValue,
                    succeeded: error == nil && bytes.value > 0))
            }
        }
    }

    private func original(_ photo: PhotoItem) -> PHAssetResource? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [photo.id], options: nil).firstObject else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        return resources.count == 1 && resources[0].type == .photo ? resources[0] : nil
    }

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 180) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
        }
        return condition()
    }

    func testRealICloudPreflight() async throws {
        try requireRealDevice()
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let assets = PHAsset.fetchAssets(with: options)
        var samples: [Sample] = [], checked = 0
        var seen = Set<Int>()
        let indices = Array(0..<min(128, assets.count)) + Array(max(0, assets.count - 128)..<assets.count)
        try stage("probing", ["accessibleImageCount": assets.count])
        for index in indices where seen.insert(index).inserted {
            let asset = assets.object(at: index)
            guard !asset.mediaSubtypes.contains(.photoLive), asset.creationDate != nil,
                  Double(asset.pixelWidth) * Double(asset.pixelHeight) <= 30_000_000 else { continue }
            let resources = PHAssetResource.assetResources(for: asset)
            guard resources.count == 1, resources[0].type == .photo else { continue }
            let read = await localRead(resources[0])
            checked += 1
            if read.needsNetwork || (read.succeeded && !samples.contains(where: { !$0.cloud })) {
                samples.append(Sample(photo: PhotoItem(id: asset.localIdentifier, createdAt: asset.creationDate,
                    pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight,
                    isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot), isFavorite: asset.isFavorite,
                    modifiedAt: asset.modificationDate), cloud: read.needsNetwork))
            }
            if checked % 10 == 0 { try stage("probing", ["checked": checked, "cloudCandidates": samples.filter(\.cloud).count]) }
            if samples.filter(\.cloud).count >= 4 && samples.contains(where: { !$0.cloud }) { break }
        }
        try JSONEncoder().encode(samples).write(to: directory.appendingPathComponent("samples.json"), options: .atomic)
        let cloudCount = samples.filter(\.cloud).count
        try stage("preflight_complete", ["accessibleImageCount": assets.count, "checked": checked,
            "cloudCandidates": cloudCount, "localCandidates": samples.filter { !$0.cloud }.count])
        XCTAssertGreaterThan(cloudCount, 1, "Need two still-cloud originals for separate mobile-data and Wi-Fi tests")
    }

    /// Make exact comparison applicable even when the library has no natural pair.
    /// Both comparison IDs read the same real PhotoKit asset. Only the test index gets a second entry.
    private func comparisonStore(file: URL, cloud: PhotoItem, local: PhotoItem?) -> AppStore {
        var peer = cloud
        peer.id = "test-comparison-peer"
        let real = [cloud] + (local.map { [$0] } ?? [])
        let resources = ComparisonPhotoResources(real: real, cloud: cloud, peerID: peer.id)
        let cache = directory.appendingPathComponent("comparison-cache-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: cache) }
        let store = AppStore(snapshotURL: file, startServices: true,
                             analyzer: PhotoAnalyzer(cacheURL: cache, resources: resources))
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        store.permission = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        store.photos = real + [peer]
        if let local { store.recordOriginalAvailability(true, id: local.id) }
        return store
    }

    func testRealWiFiDownloadAndConcurrentOrganizing() async throws {
        try requireRealDevice()
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: directory.appendingPathComponent("samples.json")))
        var selected: PhotoItem?
        for sample in samples.reversed() where sample.cloud {
            if let resource = original(sample.photo), await localRead(resource).needsNetwork {
                selected = sample.photo
                break
            }
        }
        let cloud = try XCTUnwrap(selected, "A sample must still need its iCloud original")
        let file = directory.appendingPathComponent("scoped-wifi-state.json")
        try? FileManager.default.removeItem(at: file)
        let local = samples.first { !$0.cloud }?.photo
        let store = comparisonStore(file: file, cloud: cloud, local: local)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView: SettingsView().environment(store).environment(SupportInformation()))
        window.makeKeyAndVisible()
        defer { store.stopAnalysis(); window.isHidden = true }
        try stage("wifi_preparing")
        guard await waitUntil({ store.analysisNetwork.downloadsWithoutConsent }, timeout: 30) else {
            try stage("wifi_not_connected"); XCTFail("Real Wi-Fi connection required"); return
        }
        store.analyze()
        XCTAssertTrue(store.analyzing)
        XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
        if let local {
            XCTAssertEqual(store.session?.photoIDs.first, local.id)
            store.decide(.keep, ids: [local.id])
        }
        let order = store.session?.photoIDs
        try stage("wifi_downloading")
        guard await waitUntil({ !store.analyzing }, timeout: 180) else { XCTFail("Actual Wi-Fi analysis did not finish"); return }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        XCTAssertEqual(store.analysisSnapshot?.networkDownloadsAllowed, true)
        XCTAssertEqual(store.session?.photoIDs, order)
        if let local { XCTAssertEqual(store.decision(local.id), .keep) }
        let read = await localRead(try XCTUnwrap(original(cloud)))
        XCTAssertTrue(read.succeeded)
        XCTAssertGreaterThan(read.bytes, 0)
        try stage("wifi_completed", ["originalBytes": read.bytes, "concurrentOrganizing": true,
            "localOriginalPriority": local != nil])
    }

    func testRealOfflineDecisionsSurviveWiFiRecovery() async throws {
        try requireRealDevice()
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: directory.appendingPathComponent("samples.json")))
        var selected: PhotoItem?
        for sample in samples where sample.cloud {
            if let resource = original(sample.photo), await localRead(resource).needsNetwork {
                selected = sample.photo
                break
            }
        }
        let cloud = try XCTUnwrap(selected, "A still-cloud original is required for a real offline test")
        let local = try XCTUnwrap(samples.first { !$0.cloud }?.photo)
        let file = directory.appendingPathComponent("offline-recovery-state.json")
        try? FileManager.default.removeItem(at: file)
        let store = comparisonStore(file: file, cloud: cloud, local: local)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView: SettingsView().environment(store).environment(SupportInformation()))
        window.makeKeyAndVisible()
        defer { store.stopAnalysis(); window.isHidden = true }

        try stage("need_airplane_mode")
        guard await waitUntil({ store.analysisNetwork == .offline }) else {
            XCTFail("Actual offline connectivity is required; turn off Wi-Fi and mobile data")
            return
        }
        XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
        store.decide(.keep, ids: [local.id])
        store.decide(.later, ids: [cloud.id])
        let order = store.session?.photoIDs
        store.analyze()
        guard await waitUntil({ !store.analyzing }, timeout: 45) else { XCTFail("Offline analysis must finish without a network wait"); return }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        XCTAssertEqual(store.analysisSnapshot?.networkDownloadsAllowed, false)
        XCTAssertGreaterThan(store.analysisSnapshot?.cloudUnavailableCount ?? 0, 0)
        let offlineRead = await localRead(try XCTUnwrap(original(cloud)))
        XCTAssertTrue(offlineRead.needsNetwork)
        XCTAssertTrue(store.save())

        let restored = AppStore(snapshotURL: file, startServices: true)
        restored.photos = store.photos
        XCTAssertFalse(restored.automaticAnalysisEnabled)
        XCTAssertEqual(restored.session?.photoIDs, order)
        XCTAssertEqual(restored.decision(local.id), .keep)
        XCTAssertEqual(restored.decision(cloud.id), .later)
        try stage("offline_choices_saved_restore_wifi", ["kept": 1, "later": 1, "automaticDeletion": false])
        guard await waitUntil({ restored.analysisNetwork.downloadsWithoutConsent }) else {
            XCTFail("Reconnect real Wi-Fi to verify recovery")
            return
        }
        XCTAssertEqual(restored.session?.photoIDs, order)
        XCTAssertEqual(restored.decision(local.id), .keep)
        XCTAssertEqual(restored.decision(cloud.id), .later)
        XCTAssertTrue(restored.pendingReviews.contains { $0.photo.id == cloud.id })
        XCTAssertFalse(restored.analyzing)
        XCTAssertEqual(restored.analysisSnapshot, store.analysisSnapshot,
                       "Network arrival must not start a new analysis when automatic analysis is disabled")
        // iCloud Photos can independently fill the system cache on Wi-Fi.
        // Verify our task state above rather than attributing every cache change to this App.
        let recoveredRead = await localRead(try XCTUnwrap(original(cloud)))
        try stage("offline_recovery_completed", ["kept": 1, "later": 1, "stateReloaded": true,
            "realOfflineToWiFi": true, "automaticDeletion": false, "originalStillRequiresNetwork": recoveredRead.needsNetwork])
    }

    func testRealCellularConsentAndDownload() async throws {
        try requireRealDevice()
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: directory.appendingPathComponent("samples.json")))
        var cloud: [PhotoItem] = []
        for sample in samples where sample.cloud {
            if let resource = original(sample.photo), await localRead(resource).needsNetwork { cloud.append(sample.photo) }
        }
        guard !cloud.isEmpty else { try stage("needs_cloud_samples"); XCTFail("An original must still require iCloud access"); return }
        let file = directory.appendingPathComponent("scoped-state.json")
        try? FileManager.default.removeItem(at: file)
        let local = samples.first { !$0.cloud }?.photo
        let store = comparisonStore(file: file, cloud: cloud[0], local: local)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.rootViewController = UIHostingController(rootView:
            SettingsView().environment(store).environment(SupportInformation()))
        window.makeKeyAndVisible()
        defer { store.stopAnalysis(); window.isHidden = true }

        try stage("need_cellular", ["selectedPhotoCount": store.photos.count])
        guard await waitUntil({ store.analysisNetwork == .cellular }) else {
            try stage("cellular_not_connected"); XCTFail("Switch to actual mobile data to test cellular consent"); return
        }
        store.analyze()
        XCTAssertTrue(store.analyzing)
        XCTAssertTrue(store.startSession(mode: .swipe, scope: PhotoScope()))
        if let local {
            XCTAssertEqual(store.session?.photoIDs.first, local.id)
            store.decide(.keep, ids: [local.id])
        }
        let sessionOrder = store.session?.photoIDs
        guard await waitUntil({ store.analysisCellularConsentRequired }) else {
            try stage("cellular_prompt_missing"); XCTFail("A real cloud original must request mobile-data consent"); return
        }
        try stage("choose_local_only")
        guard await waitUntil({ !store.analyzing }) else { XCTFail("Answer the mobile-data prompt"); return }
        XCTAssertEqual(store.analysisSnapshot?.networkDownloadsAllowed, false)
        XCTAssertGreaterThan(store.analysisSnapshot?.cloudUnavailableCount ?? 0, 0)
        if let resource = original(cloud[0]) {
            let stillCloud = await localRead(resource)
            XCTAssertTrue(stillCloud.needsNetwork)
        }
        XCTAssertEqual(store.session?.photoIDs, sessionOrder)
        if let local { XCTAssertEqual(store.decision(local.id), .keep) }

        try await Task.sleep(for: .milliseconds(600))
        store.analyze()
        guard await waitUntil({ store.analysisCellularConsentRequired }) else { XCTFail("Second scan must ask again"); return }
        try stage("choose_allow_mobile")
        guard await waitUntil({ !store.analyzing }, timeout: 240) else { XCTFail("Allow and finish the real iCloud download"); return }
        XCTAssertEqual(store.analysisSnapshot?.networkDownloadsAllowed, true)
        let mobileResource = try XCTUnwrap(original(cloud[0]))
        let mobileRead = await localRead(mobileResource)
        XCTAssertTrue(mobileRead.succeeded)
        XCTAssertGreaterThan(mobileRead.bytes, 0)

        try stage("cellular_completed", ["mobileOriginalBytes": mobileRead.bytes,
            "concurrentOrganizing": true, "localOriginalPriority": local != nil])
    }
}

private actor ComparisonPhotoResources: PhotoAnalysisResources {
    private let reader: PhotoKitAnalysisResources
    private let cloud: PhotoItem
    private let peerID: String
    private var downloaded: PhotoDigestResult?

    init(real: [PhotoItem], cloud: PhotoItem, peerID: String) {
        reader = PhotoKitAnalysisResources(items: real)
        self.cloud = cloud
        self.peerID = peerID
    }

    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        let asset = item.id == peerID ? cloud : item
        if asset.id == cloud.id, let downloaded { return downloaded }
        let result = await reader.original(for: asset, allowNetwork: allowNetwork, access: access)
        if asset.id == cloud.id, allowNetwork, result.digest != nil { downloaded = result }
        return result
    }

    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        await reader.feature(for: item.id == peerID ? cloud : item, allowNetwork: allowNetwork, access: access)
    }
}

@MainActor private final class LivePlaybackObserver: NSObject, PHLivePhotoViewDelegate {
    private let started: XCTestExpectation
    init(started: XCTestExpectation) { self.started = started }
    func livePhotoView(_ livePhotoView: PHLivePhotoView, willBeginPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle) {
        started.fulfill()
    }
}

/// Counts real resource calls; identifiers stay in memory and are never logged.
private actor RealScopeAnalysisResources: PhotoAnalysisResources {
    private let items: [PhotoItem]
    private var provider: PhotoKitAnalysisResources?
    private(set) var originalIDs = Set<String>()
    private(set) var completedOriginalIDs = Set<String>()
    private(set) var featureIDs = Set<String>()
    init(items: [PhotoItem]) { self.items = items }
    private func resources() -> PhotoKitAnalysisResources {
        if let provider { return provider }
        let value = PhotoKitAnalysisResources(items: items)
        provider = value
        return value
    }
    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        originalIDs.insert(item.id)
        let result = await resources().original(for: item, allowNetwork: allowNetwork, access: access)
        if result.digest != nil { completedOriginalIDs.insert(item.id) }
        return result
    }
    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        featureIDs.insert(item.id)
        return await resources().feature(for: item, allowNetwork: allowNetwork, access: access)
    }
}

private struct ScopeCompletionAnalyzer: PhotoAnalyzing {
    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        await analyze(items, access: PhotoAnalysisAccess(), progress: progress)
    }

    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        for item in items {
            access.cachedOriginalAvailability(item.id, LocalOriginalRecord(modifiedAt: item.modifiedAt, available: true))
        }
        access.cacheRestored(items.count)
        progress(items.count / 2, items.count)
        try? await Task.sleep(for: .milliseconds(850))
        progress(items.count, items.count)
        let ids = Array(items.prefix(2).map(\.id))
        let group = PhotoGroup(id: "scope-completion-group", kind: .duplicate, memberIDs: ids,
                               suggestedKeepID: ids[0], reason: "test")
        return AnalysisResult(groups: [group], analyzedCount: items.count, unavailableCount: 0)
    }
}

@MainActor private final class DisplayFrameProbe: NSObject {
    private var link: CADisplayLink?
    private var previous: CFTimeInterval?
    private(set) var intervals: [Double] = []
    func start() {
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }
    func stop() { link?.invalidate(); link = nil }
    @objc private func tick(_ link: CADisplayLink) {
        if let previous { intervals.append(link.timestamp - previous) }
        previous = link.timestamp
    }
}
#endif
