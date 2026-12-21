import Foundation
import UIKit

/// What a preview fetch concluded about one queued asset.
enum PendingPreviewFetch {
    case image(UIImage)
    case unavailable
    /// The library moved on while the preview loaded. It was never judged, so
    /// the review must not be told that its preview is missing.
    case superseded
}

/// Deep module coordinating bounded concurrent offline preview caching for pending-review
/// assets (max 4 in-flight renders), downsampling off-main-thread, and pruning evicted files.
@MainActor
final class PendingPreviewCoordinator {
    private let cache = PreviewCache()
    private let maxConcurrent = 4
    private var inFlight: [String: Task<Void, Never>] = [:]
    private var waiting: [String: PhotoItem] = [:]

    func cachedImage(for id: String) async -> UIImage? {
        await cache.image(for: id)
    }

    func prune(retaining accessibleIDs: Set<String>) async {
        await cache.retainOnly(accessibleIDs)
    }

    func enqueue(
        _ photo: PhotoItem,
        fetchImage: @escaping @MainActor (PhotoItem, CGSize) async -> PendingPreviewFetch,
        isStillQueued: @escaping @MainActor (String) -> Bool,
        isAccessible: @escaping @MainActor (String) -> Bool,
        onPreviewUnavailable: @escaping @MainActor (String) -> Void
    ) {
        guard inFlight[photo.id] == nil else { return }
        waiting[photo.id] = photo
        drain(fetchImage: fetchImage, isStillQueued: isStillQueued,
              isAccessible: isAccessible, onPreviewUnavailable: onPreviewUnavailable)
    }

    private func drain(
        fetchImage: @escaping @MainActor (PhotoItem, CGSize) async -> PendingPreviewFetch,
        isStillQueued: @escaping @MainActor (String) -> Bool,
        isAccessible: @escaping @MainActor (String) -> Bool,
        onPreviewUnavailable: @escaping @MainActor (String) -> Void
    ) {
        while inFlight.count < maxConcurrent, let photo = waiting.values.first {
            waiting[photo.id] = nil
            start(photo, fetchImage: fetchImage, isStillQueued: isStillQueued,
                  isAccessible: isAccessible, onPreviewUnavailable: onPreviewUnavailable)
        }
    }

    private func start(
        _ photo: PhotoItem,
        fetchImage: @escaping @MainActor (PhotoItem, CGSize) async -> PendingPreviewFetch,
        isStillQueued: @escaping @MainActor (String) -> Bool,
        isAccessible: @escaping @MainActor (String) -> Bool,
        onPreviewUnavailable: @escaping @MainActor (String) -> Void
    ) {
        inFlight[photo.id] = Task { [weak self] in
            guard let self else { return }
            defer {
                self.inFlight[photo.id] = nil
                self.drain(fetchImage: fetchImage, isStillQueued: isStillQueued,
                           isAccessible: isAccessible, onPreviewUnavailable: onPreviewUnavailable)
            }
            guard isStillQueued(photo.id) else { return }
            let fetch = await fetchImage(photo, CGSize(width: 480, height: 480))
            guard !Task.isCancelled, isStillQueued(photo.id), isAccessible(photo.id) else { return }
            switch fetch {
            case .image(let image):
                // Downsample & JPEG-encode off MainActor so rapid swipes stay 120fps smooth.
                let encoded = await Task.detached(priority: .utility) {
                    Self.encodeThumbnail(image, maxSide: 480)
                }.value
                guard !Task.isCancelled else { return }
                if let data = encoded { await self.cache.put(data, id: photo.id) }
                if !isStillQueued(photo.id) || !isAccessible(photo.id) {
                    await self.cache.remove(photo.id)
                }
            case .unavailable:
                onPreviewUnavailable(photo.id)
            case .superseded:
                break
            }
        }
    }

    nonisolated private static func encodeThumbnail(_ image: UIImage, maxSide: CGFloat) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let ratio = min(1, maxSide / max(1, max(image.size.width, image.size.height)))
        let size = CGSize(width: max(1, image.size.width * ratio), height: max(1, image.size.height * ratio))
        let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return thumbnail.jpegData(compressionQuality: 0.72)
    }
}
