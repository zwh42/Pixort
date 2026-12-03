import Foundation
import Photos
import UIKit
import AVFoundation
import os

/// Reads only visible assets. Display requests prefer a locally rendered, sharp
/// image; iCloud access is always controlled by the caller.
final class PhotoLibraryService: @unchecked Sendable {
    private let imageManager = PHCachingImageManager()
    private let assetCache = OSAllocatedUnfairLock(initialState: [String: PHAsset]())
    private let cacheRevision = OSAllocatedUnfairLock(initialState: UUID?.none)
    private let displayCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    var authorization: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    private func cachedAsset(for id: String) -> PHAsset? {
        if let hit = assetCache.withLock({ $0[id] }) { return hit }
        guard let fetched = Self.fetchAssets([id]).firstObject else { return nil }
        assetCache.withLock { $0[id] = fetched }
        return fetched
    }

    func invalidateImageCache(for revision: UUID) {
        let changed = cacheRevision.withLock { current -> Bool in
            guard current != revision else { return false }
            current = revision
            return true
        }
        if changed {
            displayCache.removeAllObjects()
            imageManager.stopCachingImagesForAllAssets()
        }
    }

    func preheat(ids: [String], targetSize: CGSize) {
        guard canReadLibrary, !ids.isEmpty,
              targetSize.width.isFinite, targetSize.height.isFinite,
              targetSize.width > 0, targetSize.height > 0 else { return }
        let assets: [PHAsset] = assetCache.withLock { cache in
            ids.compactMap { cache[$0] }
        }
        guard !assets.isEmpty else { return }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        imageManager.startCachingImages(for: assets, targetSize: targetSize, contentMode: .aspectFit, options: options)
    }

    func canAccess(_ id: String) -> Bool {
        canReadLibrary && Self.fetchAssets([id]).firstObject != nil
    }

    func accessibleIDs(_ ids: [String]) -> Set<String> {
        guard canReadLibrary, !ids.isEmpty else { return [] }
        var result: Set<String> = []
        Self.fetchAssets(ids).enumerateObjects { asset, _, _ in result.insert(asset.localIdentifier) }
        return result
    }

    func undeletableIDs(_ ids: [String]) -> Set<String> {
        guard canReadLibrary else { return Set(ids) }
        var result: Set<String> = []
        Self.fetchAssets(ids).enumerateObjects { asset, _, _ in
            if !asset.canPerform(.delete) { result.insert(asset.localIdentifier) }
        }
        return result
    }

    func video(for id: String, allowNetwork: Bool) async -> AVAsset? {
        guard canReadLibrary, !Task.isCancelled,
              let asset = Self.fetchAssets([id]).firstObject, asset.mediaType == .video else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = allowNetwork
        let request = PhotoResourceRequest<AVAsset>(manager: imageManager)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let requestID = imageManager.requestAVAsset(forVideo: asset, options: options) { resource, _, _ in
                    request.finish(resource)
                }
                request.setRequestID(requestID)
            }
        } onCancel: { request.cancel() }
    }

    func requestAccess() async -> PHAuthorizationStatus {
        let current = authorization
        guard current == .notDetermined, !Task.isCancelled else { return current }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }

    func loadPhotos(onInitialLoad: (@MainActor @Sendable ([PhotoItem]) -> Void)? = nil) async -> [PhotoItem] {
        guard canReadLibrary, !Task.isCancelled else { return [] }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(
            format: "mediaType == %d OR mediaType == %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        options.includeAllBurstAssets = true
        options.includeHiddenAssets = false
        let assets: PHFetchResult<PHAsset>
        #if DEBUG
        if let encodedIDs = ProcessInfo.processInfo.environment["PIXORT_DEVICE_LIBRARY_FIXTURE_IDS"] {
            // Explicit physical-device test scope. Malformed input must never
            // broaden a validation run to the person's entire photo library.
            guard ProcessInfo.processInfo.environment["PIXORT_DEMO_FIXTURES"] == "1",
                  let data = encodedIDs.data(using: .utf8),
                  let ids = try? JSONDecoder().decode([String].self, from: data),
                  !ids.isEmpty, ids.count <= 50 else { return [] }
            assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
        } else { assets = PHAsset.fetchAssets(with: options) }
        #else
        assets = PHAsset.fetchAssets(with: options)
        #endif
        var items: [PhotoItem] = []
        var fetchedAssets: [String: PHAsset] = [:]
        items.reserveCapacity(assets.count)
        fetchedAssets.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, stop in
            if Task.isCancelled {
                stop.pointee = true
                return
            }
            fetchedAssets[asset.localIdentifier] = asset
            items.append(PhotoItem(
                id: asset.localIdentifier,
                createdAt: asset.creationDate,
                latitude: asset.location?.coordinate.latitude,
                longitude: asset.location?.coordinate.longitude,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isLive: asset.mediaSubtypes.contains(.photoLive),
                isVideo: asset.mediaType == .video,
                isScreenRecording: asset.mediaSubtypes.contains(.videoScreenRecording),
                burstID: asset.burstIdentifier,
                isFavorite: asset.isFavorite,
                modifiedAt: asset.modificationDate,
                isPortrait: asset.mediaSubtypes.contains(.photoDepthEffect),
                isPanorama: asset.mediaSubtypes.contains(.photoPanorama)
            ))
        }
        if !Task.isCancelled {
            assetCache.withLock { $0 = fetchedAssets }
        }
        // Make sorting available before album membership and offline geography
        // indexing finish. These passes can be expensive in a large library.
        if !Task.isCancelled { await onInitialLoad?(items) }
        let visible = Set(items.map(\.id))
        var memberships: [String: [PhotoAlbum]] = [:]
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        albums.enumerateObjects { album, _, stop in
            if Task.isCancelled { stop.pointee = true; return }
            let ref = PhotoAlbum(id: album.localIdentifier, name: album.localizedTitle ?? L("未命名相册"))
            let members = PHAsset.fetchAssets(in: album, options: options)
            members.enumerateObjects { asset, _, memberStop in
                if Task.isCancelled { memberStop.pointee = true; return }
                if visible.contains(asset.localIdentifier) { memberships[asset.localIdentifier, default: []].append(ref) }
            }
        }
        for i in items.indices { items[i].albums = memberships[items[i].id] ?? [] }
        if !Task.isCancelled, let offline = OfflinePlaceLookup.shared { items = offline.applying(to: items) }
        // PHAsset metadata does not establish whether a full resource is local.
        // In particular, do not label every unloaded thumbnail as cloud-only.
        return Task.isCancelled ? [] : items
    }

    /// Original still resource only; never initiates an iCloud download.
    func cameraMetadata(for id: String) async -> CameraMetadata? {
        guard canReadLibrary, !Task.isCancelled, let asset = Self.fetchAssets([id]).firstObject else { return nil }
        guard asset.mediaType == .image else { return CameraMetadata(status: .unsupported) }
        let options = PHImageRequestOptions()
        options.version = .original
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        let request = PhotoResourceRequest<CameraMetadata>(manager: imageManager)
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            request.finish(CameraMetadata(status: .failed), cancelRemainingWork: true)
        }
        defer { timeout.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let requestID = imageManager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                    if Self.flag(PHImageCancelledKey, in: info) { request.cancel(); return }
                    if let data {
                        Task.detached(priority: .utility) { request.finish(CameraMetadata.read(data)) }
                    } else {
                        request.finish(CameraMetadata(status: Self.flag(PHImageResultIsInCloudKey, in: info) ? .needsResource : .failed))
                    }
                }
                request.setRequestID(requestID)
            }
        } onCancel: { request.cancel() }
    }

    func image(for id: String, targetSize: CGSize, allowNetwork: Bool, revision: UUID? = nil) async -> UIImage? {
        guard canReadLibrary, !Task.isCancelled,
              targetSize.width.isFinite, targetSize.height.isFinite,
              targetSize.width > 0, targetSize.height > 0 else { return nil }
        if let revision { invalidateImageCache(for: revision) }
        let key = "\(id)-\(Int(targetSize.width))-\(Int(targetSize.height))-\(allowNetwork)-\(revision?.uuidString ?? "")" as NSString
        if let cached = displayCache.object(forKey: key) { return cached }
        guard let asset = cachedAsset(for: id) else { return nil }

        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.isNetworkAccessAllowed = allowNetwork
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        let request = PhotoResourceRequest<UIImage>(manager: imageManager)
        // PhotoKit normally sends a terminal callback even for cloud-only assets.
        // Keep the remembered thumbnail as a bounded fallback if it does not.
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            request.finish(nil, usePreviewIfNeeded: true, cancelRemainingWork: true)
        }
        defer { timeout.cancel() }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let requestID = imageManager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFit,
                    options: options
                ) { image, info in
                    if Self.flag(PHImageCancelledKey, in: info) {
                        request.finish(nil)
                        return
                    }
                    let isDegraded = Self.flag(PHImageResultIsDegradedKey, in: info)
                    if isDegraded {
                        request.rememberPreview(image)
                        // Do not cancel here: a local original's sharp rendition
                        // follows this callback even with network access disabled.
                        return
                    }
                    Task.detached(priority: .userInitiated) {
                        guard !request.isFinished else { return }
                        let prepared = image?.preparingForDisplay() ?? image
                        if let prepared, let cgImage = prepared.cgImage {
                            self.displayCache.setObject(prepared, forKey: key,
                                cost: cgImage.bytesPerRow * cgImage.height)
                        }
                        request.finish(prepared, usePreviewIfNeeded: true)
                    }
                }
                request.setRequestID(requestID)
            }
        } onCancel: {
            request.cancel()
        }
    }

    func livePhoto(for id: String, allowNetwork: Bool) async -> PHLivePhoto? {
        guard canReadLibrary, !Task.isCancelled,
              let asset = Self.fetchAssets([id]).firstObject,
              asset.mediaSubtypes.contains(.photoLive) else { return nil }

        let options = PHLivePhotoRequestOptions()
        options.isNetworkAccessAllowed = allowNetwork
        options.deliveryMode = .highQualityFormat
        let request = PhotoResourceRequest<PHLivePhoto>(manager: imageManager)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let requestID = imageManager.requestLivePhoto(
                    for: asset,
                    targetSize: CGSize(width: 2048, height: 2048),
                    contentMode: .aspectFit,
                    options: options
                ) { livePhoto, info in
                    if Self.flag(PHImageCancelledKey, in: info) {
                        request.finish(nil)
                    } else if !Self.flag(PHImageResultIsDegradedKey, in: info) {
                        request.finish(livePhoto)
                    }
                }
                request.setRequestID(requestID)
            }
        } onCancel: {
            request.cancel()
        }
    }

    /// Never called while loading, restoring a session, or fetching a preview.
    /// PhotoKit handles its own user confirmation and iCloud synchronization.
    func delete(_ ids: [String]) async throws {
        guard !Task.isCancelled else { throw PhotoLibraryServiceError.cancelled }
        try validateWriteAuthorization()
        let requestedIDs = Array(Set(ids))
        guard !requestedIDs.isEmpty else { return }

        let result = Self.fetchAssets(requestedIDs)
        var assets: [PHAsset] = []
        var visibleIDs = Set<String>()
        var unsupportedCount = 0
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
            visibleIDs.insert(asset.localIdentifier)
            if !asset.canPerform(.delete) { unsupportedCount += 1 }
        }

        let missingCount = Set(requestedIDs).subtracting(visibleIDs).count
        guard missingCount == 0 else {
            throw PhotoLibraryServiceError.inaccessibleAssets(missingCount)
        }
        guard unsupportedCount == 0 else {
            throw PhotoLibraryServiceError.undeletableAssets(unsupportedCount)
        }
        // Reject the whole submission if any selected asset cannot be verified.
        // The system still revalidates changes in case access changes afterward.
        try validateWriteAuthorization()
        guard !Task.isCancelled else { throw PhotoLibraryServiceError.cancelled }
        let assetsToDelete = assets

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assetsToDelete as NSArray)
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: PhotoLibraryServiceError.from(error))
                }
            }
        }
        // Once submitted, PhotoKit offers no transaction cancellation API. Await
        // its actual outcome even if the surrounding Swift task gets cancelled;
        // reporting a cancellation after a successful delete would be misleading.
        assetCache.withLock { cache in
            for id in requestedIDs { cache[id] = nil }
        }
    }

    private var canReadLibrary: Bool {
        authorization == .authorized || authorization == .limited
    }

    private func validateWriteAuthorization() throws {
        switch authorization {
        case .authorized, .limited: return
        case .restricted: throw PhotoLibraryServiceError.restricted
        case .denied, .notDetermined: throw PhotoLibraryServiceError.permissionRequired
        @unknown default: throw PhotoLibraryServiceError.permissionRequired
        }
    }

    private static func fetchAssets(_ ids: [String]) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.includeAllBurstAssets = true
        options.includeHiddenAssets = false
        return PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
    }

    private static func flag(_ key: String, in info: [AnyHashable: Any]?) -> Bool {
        (info?[key] as? NSNumber)?.boolValue ?? false
    }
}

/// The result handler may run synchronously, more than once, and concurrently
/// with Swift task cancellation. Keep continuation and request ID under one lock.
private final class PhotoResourceRequest<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private let manager: PHImageManager
    private var continuation: CheckedContinuation<Value?, Never>?
    private var requestID: PHImageRequestID?
    private var preview: Value?
    private var finished = false
    private var shouldCancelRequest = false

    init(manager: PHImageManager) { self.manager = manager }

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    func begin(_ continuation: CheckedContinuation<Value?, Never>) -> Bool {
        lock.lock()
        if finished {
            lock.unlock()
            continuation.resume(returning: nil)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func setRequestID(_ id: PHImageRequestID) {
        lock.lock()
        requestID = id
        let cancel = shouldCancelRequest
        lock.unlock()
        if cancel { manager.cancelImageRequest(id) }
    }

    func rememberPreview(_ value: Value?) {
        lock.lock()
        if !finished, let value { preview = value }
        lock.unlock()
    }

    func finish(_ value: Value?, usePreviewIfNeeded: Bool = false, cancelRemainingWork: Bool = false) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        shouldCancelRequest = cancelRemainingWork
        let result = value ?? (usePreviewIfNeeded ? preview : nil)
        let continuation = continuation
        let id = requestID
        self.continuation = nil
        preview = nil
        lock.unlock()
        continuation?.resume(returning: result)
        if cancelRemainingWork, let id { manager.cancelImageRequest(id) }
    }

    func cancel() { finish(nil, cancelRemainingWork: true) }
}

enum PhotoLibraryServiceError: LocalizedError {
    case permissionRequired
    case restricted
    case inaccessibleAssets(Int)
    case undeletableAssets(Int)
    case cancelled
    case networkUnavailable
    case failed(String?)

    var isCancellation: Bool { if case .cancelled = self { return true }; return false }

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            return "无法访问系统相册。请在设置中允许照片访问，再重新检查待删清单。"
        case .restricted:
            return "系统限制了照片访问权限，暂时无法删除。待删选择已保留。"
        case .inaccessibleAssets(let count):
            return "有 \(count) 张照片暂时无法访问，可能已被移除或不在授权范围内。本次尚未提交删除，请刷新图库后重新检查。"
        case .undeletableAssets(let count):
            return "系统不允许删除其中 \(count) 张照片，可能包含电脑同步的照片。本次尚未提交删除，请调整待删清单。"
        case .cancelled:
            return "删除已取消，待删选择已保留。"
        case .networkUnavailable:
            return "系统相册需要网络才能完成本次操作。请检查网络后重试，待删选择已保留。"
        case .failed(let reason):
            if let reason, !reason.isEmpty {
                return "系统未能完成删除，待删选择已保留。\n\(reason)"
            }
            return "系统未能完成删除，待删选择已保留。请刷新图库后重试。"
        }
    }

    static func from(_ error: Error?) -> PhotoLibraryServiceError {
        guard let error else { return .failed(nil) }
        let value = error as NSError
        if value.domain == PHPhotosErrorDomain {
            switch PHPhotosError.Code(rawValue: value.code) {
            case .userCancelled: return .cancelled
            case .accessRestricted: return .restricted
            case .accessUserDenied: return .permissionRequired
            case .networkAccessRequired, .networkError: return .networkUnavailable
            default: break
            }
        }
        if value.domain == NSCocoaErrorDomain, value.code == NSUserCancelledError {
            return .cancelled
        }
        return .failed(value.localizedDescription)
    }
}
