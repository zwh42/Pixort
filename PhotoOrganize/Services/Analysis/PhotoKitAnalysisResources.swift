import CryptoKit
import ImageIO
import Photos
import UIKit
import Vision

final class PhotoKitAnalysisResources: PhotoAnalysisResources, LocalFingerprintLoading, @unchecked Sendable {
    private let imageManager = PHImageManager()
    private let resourceManager = PHAssetResourceManager.default()
    private var assets: [String: PHAsset] = [:]

    init(items: [PhotoItem]) {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: items.map(\.id), options: nil)
        fetched.enumerateObjects { asset, _, _ in self.assets[asset.localIdentifier] = asset }
    }

    func original(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        guard let asset = assets[item.id], asset.mediaType == .image, !item.isVideo,
              !item.isLive, !asset.mediaSubtypes.contains(.photoLive) else {
            return PhotoDigestResult(digest: nil, needsNetwork: false, supported: false)
        }
        let resources = PHAssetResource.assetResources(for: asset)
        guard resources.count == 1, let resource = resources.first, resource.type == .photo else {
            return PhotoDigestResult(digest: nil, needsNetwork: false, supported: false)
        }
        return await contentDigest(for: resource, allowNetwork: allowNetwork, access: access)
    }

    func feature(for item: PhotoItem, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> PhotoFeatureResult {
        guard let asset = assets[item.id], asset.mediaType == .image, !item.isVideo, item.createdAt != nil else {
            return PhotoFeatureResult(feature: nil, needsNetwork: false)
        }
        let result = await thumbnail(for: asset, allowNetwork: allowNetwork, access: access)
        return PhotoFeatureResult(feature: result.image.flatMap(Self.makeFeature), needsNetwork: result.needsNetwork,
                                  fingerprint: result.image?.cgImage.flatMap(BurstFingerprint.init))
    }
    func localFingerprint(for item: PhotoItem, access: PhotoAnalysisAccess) async -> BurstFingerprint? {
        guard let asset = assets[item.id], !Task.isCancelled else { return nil }
        let result = await thumbnail(for: asset, allowNetwork: false, access: access)
        return result.image?.cgImage.flatMap(BurstFingerprint.init)
    }

    private struct ImageResult { var image: UIImage?; var needsNetwork: Bool }

    private static func needsNetwork(_ error: Error?) -> Bool {
        guard let error = error as NSError? else { return false }
        return error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.Code.networkAccessRequired.rawValue
    }

    private func contentDigest(for resource: PHAssetResource, allowNetwork: Bool,
                               access: PhotoAnalysisAccess) async -> PhotoDigestResult {
        let waiter = PhotoAnalysisRequest<PhotoDigestResult>()
        let stream = PhotoContentDigest()
        if allowNetwork { access.downloadProgress(0) }
        defer { if allowNetwork { access.downloadProgress(nil) } }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiter.install(continuation)
                guard !Task.isCancelled, !waiter.isFinished else {
                    waiter.cancel()
                    return
                }
                let options = PHAssetResourceRequestOptions()
                options.isNetworkAccessAllowed = allowNetwork
                if allowNetwork { options.progressHandler = { access.downloadProgress($0) } }
                let requestID = resourceManager.requestData(for: resource, options: options) { chunk in
                    stream.append(chunk)
                } completionHandler: { error in
                    waiter.finish(PhotoDigestResult(digest: error == nil ? stream.finish() : nil,
                                               needsNetwork: Self.needsNetwork(error)))
                }
                waiter.setCancellation { [resourceManager] in
                    resourceManager.cancelDataRequest(requestID)
                }
            }
        } onCancel: {
            waiter.cancel()
        } ?? PhotoDigestResult(digest: nil, needsNetwork: false)
    }

    /// Prefers locally cached thumbnails (even degraded iCloud previews >= 64px) when
    /// allowNetwork is false, so Optimize iPhone Storage libraries compute Vision feature
    /// prints immediately with zero iCloud downloads.
    private func thumbnail(for asset: PHAsset, allowNetwork: Bool, access: PhotoAnalysisAccess) async -> ImageResult {
        let waiter = PhotoAnalysisRequest<ImageResult>()
        let fallbackLock = NSLock()
        var bestLocalThumbnail: UIImage?
        if allowNetwork { access.downloadProgress(0) }
        defer { if allowNetwork { access.downloadProgress(nil) } }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiter.install(continuation)
                guard !Task.isCancelled, !waiter.isFinished else {
                    waiter.cancel()
                    return
                }
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = allowNetwork
                if allowNetwork {
                    options.progressHandler = { value, _, _, _ in access.downloadProgress(value) }
                }
                options.isSynchronous = false
                options.deliveryMode = allowNetwork ? .highQualityFormat : .opportunistic
                options.resizeMode = .fast
                options.version = .current
                let requestID = imageManager.requestImage(
                    for: asset,
                    targetSize: CGSize(width: 384, height: 384),
                    contentMode: .aspectFit,
                    options: options
                ) { image, info in
                    let isCancelled = (info?[PHImageCancelledKey] as? Bool) == true
                    if isCancelled {
                        waiter.finish(ImageResult(image: nil, needsNetwork: false))
                        return
                    }
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) == true
                    if isDegraded {
                        if let image, Self.isUsableForVision(image) {
                            fallbackLock.lock()
                            if let existing = bestLocalThumbnail {
                                if Self.pixelArea(image) > Self.pixelArea(existing) { bestLocalThumbnail = image }
                            } else {
                                bestLocalThumbnail = image
                            }
                            fallbackLock.unlock()
                        }
                        return
                    }
                    if let image {
                        waiter.finish(ImageResult(image: image, needsNetwork: false))
                        return
                    }
                    fallbackLock.lock()
                    let fallback = bestLocalThumbnail
                    fallbackLock.unlock()
                    if let fallback {
                        // Local thumbnail is sufficient for Vision FeaturePrint; avoid iCloud download.
                        waiter.finish(ImageResult(image: fallback, needsNetwork: false))
                        return
                    }
                    let requiresCloud = Self.needsNetwork(info?[PHImageErrorKey] as? Error)
                        || (info?[PHImageResultIsInCloudKey] as? Bool) == true
                    waiter.finish(ImageResult(image: nil, needsNetwork: requiresCloud))
                }
                waiter.setCancellation { [imageManager] in
                    imageManager.cancelImageRequest(requestID)
                }
            }
        } onCancel: {
            waiter.cancel()
        } ?? ImageResult(image: nil, needsNetwork: false)
    }

    private static func isUsableForVision(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        return min(cg.width, cg.height) >= 64
    }

    private static func pixelArea(_ image: UIImage) -> Int {
        guard let cg = image.cgImage else { return 0 }
        return cg.width * cg.height
    }

    static func makeFeature(from image: UIImage) -> VNFeaturePrintObservation? {
        autoreleasepool {
            guard let cgImage = image.cgImage else { return nil }
            let request = VNGenerateImageFeaturePrintRequest()
            request.revision = VNGenerateImageFeaturePrintRequestRevision2
            request.imageCropAndScaleOption = .scaleFit
            #if targetEnvironment(simulator)
            // Some Simulator runtimes cannot create the Espresso accelerator context.
            // Keep the same model and threshold; only its execution device changes.
            do { try VisionContentDetector.configure([request]) } catch { return nil }
            #endif
            let handler = VNImageRequestHandler(
                cgImage: cgImage, orientation: image.imageOrientation.analysisOrientation, options: [:]
            )
            do {
                try handler.perform([request])
                return request.results?.first
            } catch {
                return nil
            }
        }
    }
}

/// Handles completion-before-ID and cancellation-before-continuation races. Photos
/// may call back after cancellation, so completion is idempotent and lock-protected.
private final class PhotoAnalysisRequest<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value?, Never>?
    private var completed = false
    private var cancelled = false
    private var value: Value?
    private var cancellation: (() -> Void)?

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return completed
    }

    func install(_ continuation: CheckedContinuation<Value?, Never>) {
        lock.lock()
        if completed {
            let result = value
            lock.unlock()
            continuation.resume(returning: result)
        } else {
            self.continuation = continuation
            lock.unlock()
        }
    }

    func finish(_ result: Value?) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        value = result
        let continuation = self.continuation
        self.continuation = nil
        cancellation = nil
        lock.unlock()
        continuation?.resume(returning: result)
    }

    func setCancellation(_ cancellation: @escaping () -> Void) {
        lock.lock()
        let shouldCancel = cancelled
        if !completed { self.cancellation = cancellation }
        lock.unlock()
        if shouldCancel { cancellation() }
    }

    func cancel() {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        cancelled = true
        completed = true
        let continuation = self.continuation
        self.continuation = nil
        let cancellation = self.cancellation
        self.cancellation = nil
        lock.unlock()
        cancellation?()
        continuation?.resume(returning: nil)
    }
}

private final class PhotoContentDigest: @unchecked Sendable {
    private let lock = NSLock()
    private var hasher = SHA256()
    private var byteCount = 0

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        hasher.update(data: data)
        byteCount += data.count
    }

    func finish() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard byteCount > 0 else { return nil }
        return hasher.finalize().hexEncoded
    }
}

extension UIImage.Orientation {
    var analysisOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
