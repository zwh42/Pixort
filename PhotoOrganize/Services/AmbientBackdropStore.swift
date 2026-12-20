import Foundation
import ImageIO
import Observation
import UIKit

/// Deep module encapsulating ambient photo backdrop preferences, featured favorite
/// selection, cancellation-safe custom image import, downsampling, and disk storage.
@MainActor @Observable
final class AmbientBackdropStore {
    private static let enabledKey = "kacha.photoBackdropEnabled"

    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }
    private(set) var featuredPhotoID: String?
    private(set) var customImage: UIImage?
    private(set) var customRevision: UInt64 = 0

    @ObservationIgnored private let storageURL: URL
    @ObservationIgnored private var importToken = UUID()

    init(directory: URL) {
        self.storageURL = directory.appendingPathComponent("custom-backdrop.jpg")
        if let saved = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool {
            self.isEnabled = saved
        } else {
            self.isEnabled = true
        }
        self.customImage = Self.loadImage(at: storageURL)
    }

    func featuredCandidates(in photos: [PhotoItem], protectedIDs: Set<String>) -> [PhotoItem] {
        photos.filter { $0.isFavorite && !$0.isVideo && !$0.isScreenshot && !protectedIDs.contains($0.id) }
    }

    func syncFeatured(in photos: [PhotoItem], protectedIDs: Set<String>) {
        let candidates = featuredCandidates(in: photos, protectedIDs: protectedIDs)
        guard !candidates.isEmpty else { featuredPhotoID = nil; return }
        if let current = featuredPhotoID, candidates.contains(where: { $0.id == current }) { return }
        featuredPhotoID = candidates.randomElement()?.id
    }

    func shuffleFeatured(in photos: [PhotoItem], protectedIDs: Set<String>) {
        let candidates = featuredCandidates(in: photos, protectedIDs: protectedIDs)
        guard !candidates.isEmpty else { featuredPhotoID = nil; return }
        let pool = candidates.count > 1 ? candidates.filter { $0.id != featuredPhotoID } : candidates
        featuredPhotoID = pool.randomElement()?.id
    }

    @discardableResult
    func beginImport() -> UUID {
        importToken = UUID()
        return importToken
    }

    func applyCustom(imageData: Data) -> Bool {
        beginImport()
        guard let prepared = Self.prepare(from: imageData) else { return false }
        return commit(prepared)
    }

    func applyCustomAsync(imageData: Data, importID: UUID) async -> Bool {
        guard importID == importToken else { return false }
        let prepared = await Task.detached(priority: .userInitiated) {
            Self.prepare(from: imageData)
        }.value
        guard importID == importToken, let prepared else { return false }
        return commit(prepared)
    }

    func applyCustomAsync(image: UIImage, importID: UUID) async -> Bool {
        guard importID == importToken else { return false }
        let prepared = await Task.detached(priority: .userInitiated) {
            Self.prepare(from: image)
        }.value
        guard importID == importToken, let prepared else { return false }
        return commit(prepared)
    }

    func clearCustom(photos: [PhotoItem], protectedIDs: Set<String>) -> Bool {
        beginImport()
        do {
            try FileManager.default.removeItem(at: storageURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Already cleared on disk.
        } catch {
            return false
        }
        customImage = nil
        customRevision &+= 1
        syncFeatured(in: photos, protectedIDs: protectedIDs)
        return true
    }

    private func commit(_ prepared: (image: UIImage, jpeg: Data?)) -> Bool {
        guard let jpeg = prepared.jpeg else { return false }
        var destination = storageURL
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try jpeg.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            return false
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? destination.setResourceValues(values)
        customImage = prepared.image
        customRevision &+= 1
        isEnabled = true
        return true
    }

    /// Downsample heavily once off-main-thread: an ambient blurred wash only needs
    /// low spatial frequencies, slashing GPU texture memory and real-time blur cost.
    nonisolated private static func prepare(from imageData: Data) -> (image: UIImage, jpeg: Data?)? {
        let maxSide: CGFloat = 480
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ]
        if let source = CGImageSourceCreateWithData(imageData as CFData, nil),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let resized = UIImage(cgImage: cgImage)
            let displayImage = resized.preparingForDisplay() ?? resized
            return (displayImage, resized.jpegData(compressionQuality: 0.78))
        }
        guard let sourceImage = UIImage(data: imageData) else { return nil }
        return prepare(from: sourceImage)
    }

    nonisolated private static func prepare(from sourceImage: UIImage) -> (image: UIImage, jpeg: Data?)? {
        let maxSide: CGFloat = 480
        let ratio = min(1, maxSide / max(1, max(sourceImage.size.width, sourceImage.size.height)))
        let target = CGSize(width: max(1, sourceImage.size.width * ratio), height: max(1, sourceImage.size.height * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            sourceImage.draw(in: CGRect(origin: .zero, size: target))
        }
        let displayImage = resized.preparingForDisplay() ?? resized
        return (displayImage, resized.jpegData(compressionQuality: 0.78))
    }

    nonisolated private static func loadImage(at url: URL) -> UIImage? {
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }
}
