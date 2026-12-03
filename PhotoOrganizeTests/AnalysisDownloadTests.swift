import XCTest
@testable import PhotoOrganize

#if canImport(UIKit)
/// Simulates missing originals, without reading or downloading any personal photos.
private actor CloudPolicyAnalyzer: PhotoAnalyzing {
    private(set) var grants: [[Bool]] = []
    let holdFirstDownload: Bool
    let failDownload: Bool
    let needsCloud: Bool

    init(holdFirstDownload: Bool = false, failDownload: Bool = false, needsCloud: Bool = true) {
        self.holdFirstDownload = holdFirstDownload
        self.failDownload = failDownload
        self.needsCloud = needsCloud
    }

    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        await analyze(items, access: PhotoAnalysisAccess(), progress: progress)
    }

    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        let index = grants.count
        grants.append([])
        var processed = 0, missing = 0
        for _ in items {
            if Task.isCancelled { break }
            if needsCloud {
                let allowed = await access.requestDownload()
                grants[index].append(allowed)
                if Task.isCancelled { break }
                if allowed {
                    access.downloadProgress(0.4)
                    if holdFirstDownload && index == 0 {
                        do { try await Task.sleep(for: .seconds(30)) } catch { }
                    }
                    access.downloadProgress(nil)
                    if Task.isCancelled { break }
                }
                if !allowed || failDownload { missing += 1 }
            }
            processed += 1
            progress(processed, items.count)
        }
        return AnalysisResult(groups: [], analyzedCount: processed, unavailableCount: missing,
                              cloudUnavailableCount: missing)
    }
}

@MainActor
final class AnalysisDownloadTests: XCTestCase {
    private func makeStore(_ analyzer: CloudPolicyAnalyzer, network: PhotoAnalysisNetwork) -> (AppStore, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
        let store = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer, automaticAnalysisDelay: .zero)
        store.updateConnectivity(network)
        store.permission = .authorized
        store.photos = [PhotoItem(id: "cloud-a"), PhotoItem(id: "cloud-b")]
        return (store, url)
    }

    private func waitUntil(_ condition: @escaping () -> Bool) async {
        await fulfillment(of: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)], timeout: 4)
    }

    func testWiFiDownloadsWithoutPrompt() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .wifi)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        XCTAssertEqual(store.analysisSnapshot?.networkDownloadsAllowed, true)
        let grants = await analyzer.grants
        XCTAssertEqual(grants, [[true, true]])
    }

    func testCellularWaitsForConsentAndAppliesItToEntireAnalysis() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.analysisCellularConsentRequired }
        let before = await analyzer.grants
        XCTAssertEqual(before, [[]], "No network permission is granted before the user answers")
        store.respondToAnalysisCellularConsent(allow: true)
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        let after = await analyzer.grants
        XCTAssertEqual(after, [[true, true]])
        XCTAssertFalse(store.analysisCellularConsentRequired)
    }

    func testDeclineContinuesLocallyWithoutRepeatedPromptOrRetryLoop() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.analysisCellularConsentRequired }
        store.respondToAnalysisCellularConsent(allow: false)
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertEqual(store.analysisSnapshot?.cloudUnavailableCount, 2)
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
        let grants = await analyzer.grants
        XCTAssertEqual(grants, [[false, false]])
        store.updateConnectivity(.wifi)
        await waitUntil { store.hasAnalyzed && !store.analyzing && store.analysisSnapshot?.cloudUnavailableCount == 0 }
        let upgraded = await analyzer.grants
        XCTAssertEqual(upgraded, [[false, false], [true, true]])
    }

    func testOfflineResultUpgradesOnWiFiAfterRelaunch() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .offline)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        let next = AppStore(snapshotURL: url, startServices: false, analyzer: analyzer, automaticAnalysisDelay: .zero)
        next.permission = .authorized
        next.photos = store.photos
        next.reconcileAnalysis()
        next.updateConnectivity(.wifi)
        await waitUntil { next.hasAnalyzed && !next.analyzing && next.analysisSnapshot?.cloudUnavailableCount == 0 }
        let grants = await analyzer.grants
        XCTAssertEqual(grants, [[false, false], [true, true]])
    }

    func testFailedWiFiDownloadDoesNotContinuouslyRescan() async {
        let analyzer = CloudPolicyAnalyzer(failDownload: true)
        let (store, url) = makeStore(analyzer, network: .wifi)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertEqual(store.analysisSnapshot?.cloudUnavailableCount, 2)
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
    }

    func testWiFiToCellularCancelsDownloadBeforeAsking() async {
        let analyzer = CloudPolicyAnalyzer(holdFirstDownload: true)
        let (store, url) = makeStore(analyzer, network: .wifi)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.analysisDownloadProgress == 0.4 }
        store.updateConnectivity(.cellular)
        await waitUntil { store.analysisCellularConsentRequired }
        let grants = await analyzer.grants
        XCTAssertEqual(grants, [[true], []])
        store.respondToAnalysisCellularConsent(allow: false)
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        let finished = await analyzer.grants
        XCTAssertEqual(finished, [[true], [false, false]])
    }

    func testPauseWhilePromptIsPendingCancelsWaiters() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.analysisCellularConsentRequired }
        store.stopAnalysis()
        await waitUntil { !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        XCTAssertFalse(store.hasAnalyzed)
        store.respondToAnalysisCellularConsent(allow: true)
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
    }

    func testWiFiArrivalDismissesCellularPromptAndContinues() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.analysisCellularConsentRequired }
        store.updateConnectivity(.wifi)
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        XCTAssertEqual(store.analysisSnapshot?.cloudUnavailableCount, 0)
    }

    func testLocalPhotosNeverRequestCellularConsent() async {
        let analyzer = CloudPolicyAnalyzer(needsCloud: false)
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        let grants = await analyzer.grants
        XCTAssertEqual(grants, [[]])
    }

    func testCellularConsentIsNotReusedByNextManualAnalysis() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.analysisCellularConsentRequired }
        store.respondToAnalysisCellularConsent(allow: true)
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        store.analyze()
        await waitUntil { store.analysisCellularConsentRequired }
        store.respondToAnalysisCellularConsent(allow: false)
        await waitUntil { !store.analyzing }
        let grants = await analyzer.grants
        XCTAssertEqual(grants, [[true, true], [false, false]])
    }

    func testUnknownNetworkFailsClosedAndOtherNetworkAsks() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .unknown)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.analyze()
        await waitUntil { store.hasAnalyzed && !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        let local = await analyzer.grants
        XCTAssertEqual(local, [[false, false]])
        store.updateConnectivity(.other)
        await waitUntil { store.analysisCellularConsentRequired }
        store.respondToAnalysisCellularConsent(allow: false)
        await waitUntil { !store.analyzing }
    }

    func testSwitchOffWhileAutomaticConsentPendingStopsWaiting() async {
        let analyzer = CloudPolicyAnalyzer()
        let (store, url) = makeStore(analyzer, network: .cellular)
        defer { store.stopAnalysis(); try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        store.scheduleAutomaticAnalysis()
        await waitUntil { store.analysisCellularConsentRequired }
        XCTAssertTrue(store.setAutomaticAnalysisEnabled(false))
        await waitUntil { !store.analyzing }
        XCTAssertFalse(store.analysisCellularConsentRequired)
        XCTAssertFalse(store.automaticAnalysisEnabled)
        XCTAssertFalse(store.scheduleAutomaticAnalysis())
    }
}
#endif
