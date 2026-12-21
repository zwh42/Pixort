import Foundation
import Vision

protocol PhotoAnalyzing: Sendable {
    func analyze(_ items: [PhotoItem], progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult
    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult
}

struct PhotoAnalysisAccess: Sendable {
    var requestDownload: @Sendable () async -> Bool = { false }
    var downloadProgress: @Sendable (Double?) -> Void = { _ in }
    var originalAvailability: @Sendable (String, Bool) -> Void = { _, _ in }
    var cachedOriginalAvailability: @Sendable (String, LocalOriginalRecord) -> Void = { _, _ in }
    var localCheckProgress: @Sendable (Int?) -> Void = { _ in }
    var cacheRestored: @Sendable (Int) -> Void = { _ in }
    /// When false (e.g. offline or cellular declined), already-known cloud-only assets
    /// skip repeated local probes instead of restarting from scratch on every relaunch.
    var retryCloudAssets: Bool = true
    /// Delivered progressively after cached blocks load and after each analyzed batch
    /// so users can start organizing found duplicate/similar groups before full scan ends.
    var partialGroups: @Sendable ([PhotoGroup]) -> Void = { _ in }
}

extension PhotoAnalyzing {
    func analyze(_ items: [PhotoItem], access: PhotoAnalysisAccess,
                 progress: @escaping @Sendable (Int, Int) -> Void) async -> AnalysisResult {
        await analyze(items, progress: progress)
    }
}

struct PhotoDigestResult: Sendable {
    var digest: String?
    var needsNetwork: Bool
    var supported = true
}
struct PhotoFeatureResult: @unchecked Sendable {
    var feature: VNFeaturePrintObservation?
    var needsNetwork: Bool
    var fingerprint: BurstFingerprint? = nil
}

protocol PhotoAnalysisResources: Sendable {
    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult
    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult
}

/// Optional capability for upgrading stored burst features without network access.
protocol LocalFingerprintLoading: Sendable {
    func localFingerprint(for item: PhotoItem, access: PhotoAnalysisAccess) async -> BurstFingerprint?
}
