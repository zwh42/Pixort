import UIKit

extension AppStore {
    func preheatPreviews(for ids: [String], size: CGSize) {
        guard source == .system else { return }
        library.invalidateImageCache(for: previewEpoch)
        library.preheat(ids: ids, targetSize: size)
    }

    func preview(for photo: PhotoItem, size: CGSize, allowNetwork: Bool) async -> UIImage? {
        if case .image(let image) = await previewFetch(for: photo, size: size, allowNetwork: allowNetwork) { return image }
        return nil
    }

    /// A preview that lost its library revision while loading was never judged.
    private func previewFetch(for photo: PhotoItem, size: CGSize, allowNetwork: Bool) async -> PendingPreviewFetch {
        guard photoIndex[photo.id] != nil else { return .unavailable }
        let revision = previewEpoch
        let loaded = await library.image(for: photo.id, targetSize: size, allowNetwork: allowNetwork, revision: revision)
        guard !Task.isCancelled, previewEpoch == revision else { return .superseded }
        guard photoIndex[photo.id] != nil else { return .unavailable }
        if let loaded { return .image(loaded) }
        let cached = await previewCoordinator.cachedImage(for: photo.id)
        guard !Task.isCancelled, previewEpoch == revision else { return .superseded }
        return cached.map(PendingPreviewFetch.image) ?? .unavailable
    }

    func cachePreview(_ photo: PhotoItem) {
        guard source == .system else { return }
        previewCoordinator.enqueue(
            photo,
            fetchImage: { [weak self] item, size in
                await self?.previewFetch(for: item, size: size, allowNetwork: false) ?? .unavailable
            },
            isStillQueued: { [weak self] id in
                self?.pendingQueue.record(source: .system, id: id) != nil
            },
            isAccessible: { [weak self] id in
                self?.library.canAccess(id) == true
            },
            onPreviewUnavailable: { [weak self] id in
                guard let self,
                      let record = self.pendingQueue.record(source: .system, id: id),
                      [.marked, .offline].contains(record.reason) else { return }
                self.pendingQueue.setReason(.needsPreview, source: .system, ids: [id])
                self.save(deferringIndex: true)
            }
        )
    }

    func cleanPreviewCache() async {
        let allowed = library.accessibleIDs(pendingQueue.items(for: .system).map { $0.photo.id })
        await previewCoordinator.prune(retaining: allowed)
    }
}
