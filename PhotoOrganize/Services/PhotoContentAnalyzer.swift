import Foundation
import ImageIO
import UIKit

protocol PhotoContentAnalyzing: Sendable {
    func analyze(_ items: [PhotoItem], retryUnavailable: Bool,
                 report: @escaping @Sendable (PhotoItem, PhotoContentRecord, Int, Int) -> Void) async
}
protocol PhotoContentImageLoading: Sendable {
    func image(for item: PhotoItem) async -> UIImage?
}
protocol PhotoContentImageClassifying: Sendable {
    func classify(_ image: UIImage) async -> PhotoContentClassification?
}

private struct LocalContentImages: PhotoContentImageLoading {
    let library = PhotoLibraryService()
    func image(for item: PhotoItem) async -> UIImage? {
        // Classification is local-only. Missing previews stay unknown rather than
        // downloading private photos or raising a cellular consent dialog.
        await library.image(for: item.id, targetSize: CGSize(width: 768, height: 768), allowNetwork: false)
    }
}

final class PhotoContentAnalyzer: PhotoContentAnalyzing, @unchecked Sendable {
    private let cache: PhotoContentCache
    private let images: any PhotoContentImageLoading
    private let classifier: any PhotoContentImageClassifying

    init(cacheURL: URL, images: (any PhotoContentImageLoading)? = nil,
         classifier: (any PhotoContentImageClassifying)? = nil) {
        cache = PhotoContentCache(directory: cacheURL)
        self.images = images ?? LocalContentImages()
        self.classifier = classifier ?? VisionPhotoContentClassifier()
    }

    func analyze(_ items: [PhotoItem], retryUnavailable: Bool,
                 report: @escaping @Sendable (PhotoItem, PhotoContentRecord, Int, Int) -> Void) async {
        let worker = Task.detached(priority: .utility) { [self] in
            var seen = Set<String>()
            let items = items.filter { !$0.isVideo && seen.insert($0.id).inserted }
            for (index, item) in items.enumerated() {
                guard !Task.isCancelled else { return }
                if let cached = cache.record(for: item), cached.classification != nil || (!retryUnavailable && !cached.shouldRetry()) {
                    report(item, cached, index + 1, items.count)
                    continue
                }
                let image = await images.image(for: item)
                guard !Task.isCancelled else { return }
                let classification: PhotoContentClassification?
                if let image { classification = await classifier.classify(image) }
                else { classification = nil }
                guard !Task.isCancelled else { return }
                let record = PhotoContentRecord(item: item, classification: classification)
                cache.save(record, id: item.id)
                report(item, record, index + 1, items.count)
            }
        }
        await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }
}

struct VisionPhotoContentClassifier: PhotoContentImageClassifying {
    func classify(_ image: UIImage) async -> PhotoContentClassification? {
        guard let source = image.cgImage else { return nil }
        return await VisionContentDetector.classify(source, orientation: image.contentOrientation)
    }
}

private extension UIImage {
    var contentOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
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

/// Publish many cached records in one UI update, never one MainActor task per photo.
final class PhotoContentUpdateBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: (PhotoItem, PhotoContentRecord)] = [:]
    private var count = 0
    private var total = 0
    private var scheduled = false
    private let deliver: @MainActor @Sendable ([(PhotoItem, PhotoContentRecord)], Int, Int) -> Void
    init(deliver: @escaping @MainActor @Sendable ([(PhotoItem, PhotoContentRecord)], Int, Int) -> Void) { self.deliver = deliver }
    func update(_ item: PhotoItem, record: PhotoContentRecord, count: Int, total: Int) {
        lock.lock()
        records[item.id] = (item, record)
        self.count = count; self.total = total
        let schedule = !scheduled; scheduled = true
        lock.unlock()
        if schedule {
            Task(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(350))
                await flush()
            }
        }
    }
    private func take() -> ([(PhotoItem, PhotoContentRecord)], Int, Int) {
        lock.lock(); defer { lock.unlock() }
        let result = (Array(records.values), count, total)
        records = [:]; scheduled = false
        return result
    }
    @MainActor func flush() {
        let (records, count, total) = take()
        if !records.isEmpty { deliver(records, count, total) }
    }
}
