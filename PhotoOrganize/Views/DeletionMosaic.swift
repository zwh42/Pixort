import Accelerate
import SwiftUI
import UIKit

/// A small, in-memory texture made while the deletion alert is open.
/// Its contents never determine which assets are submitted to PhotoKit.
enum DeletionMosaic {
    private static let limit = 9

    /// Keep the visible order and sample both ends without copying thousands
    /// of PhotoItems when the user selects a whole album.
    static func sample(records: [PendingReview], selected: Set<String>) -> [PhotoItem] {
        let count = min(selected.count, limit)
        guard count > 0 else { return [] }
        var result: [PhotoItem] = []
        var index = 0
        for record in records where selected.contains(record.photo.id) {
            let target = result.count * (selected.count - 1) / max(count - 1, 1)
            if index == target { result.append(record.photo) }
            if result.count == count { break }
            index += 1
        }
        return result
    }

    private struct Tile: Sendable {
        let image: UIImage
        let screenshot: Bool
    }

    @MainActor static func make(photos: [PhotoItem], store: AppStore) async -> CGImage? {
        guard !photos.isEmpty, !Task.isCancelled else { return nil }
        let samples = photos.prefix(limit)
        let count = samples.count
        let tiles = await withTaskGroup(of: (Int, UIImage?).self) { group in
            for (index, photo) in samples.enumerated() {
                group.addTask { (index, await thumbnail(photo, store: store)) }
            }
            // Prefer a smaller collage to waiting for an unavailable local preview.
            group.addTask {
                try? await Task.sleep(for: .milliseconds(180))
                return (-1, nil)
            }
            var ready = [Tile?](repeating: nil, count: count)
            for _ in 0..<count {
                guard let (index, image) = await group.next(), index >= 0 else { break }
                if let image {
                    ready[index] = Tile(image: image, screenshot: samples[index].isScreenshot)
                }
            }
            group.cancelAll()
            return ready.compactMap { $0 }
        }
        guard !tiles.isEmpty, !Task.isCancelled else { return nil }
        return await compose(tiles)
    }

    @MainActor private static func thumbnail(_ photo: PhotoItem, store: AppStore) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if photo.demoResource != nil {
            let renderer = ImageRenderer(content: PhotoImage(photo: photo)
                .environment(store)
                .frame(width: 320, height: 320))
            renderer.scale = 0.5
            return renderer.uiImage
        }
        // Reuse the same cache key as the review list. Never request an original.
        return await store.preview(for: photo, size: CGSize(width: 160, height: 160), allowNetwork: false)
    }

    @concurrent private static func compose(_ tiles: [Tile]) async -> CGImage? {
        // Redistribute incomplete rows instead of repeating photos or leaving holes.
        let rows: [Int]
        switch tiles.count {
        case 1: rows = [1]
        case 2: rows = tiles[0].image.size.width > tiles[0].image.size.height ? [1, 1] : [2]
        case 3: rows = [1, 2]
        case 4: rows = [2, 2]
        case 5: rows = [2, 3]
        case 6: rows = [3, 3]
        case 7: rows = [2, 3, 2]
        case 8: rows = [3, 2, 3]
        default: rows = [3, 3, 3]
        }
        let side: CGFloat = 384
        guard let canvas = bitmap(Int(side), Int(side)) else { return nil }
        canvas.setFillColor(red: 0.84, green: 0.87, blue: 0.87, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: side, height: side))
        canvas.interpolationQuality = .high
        let gap: CGFloat = 2
        let height = (side + gap) / CGFloat(rows.count) - gap
        let radius: CGFloat = tiles.count > 1 ? 8 : 0
        var index = 0
        for (row, columns) in rows.enumerated() {
            let width = (side + gap) / CGFloat(columns) - gap
            for column in 0..<columns {
                guard !Task.isCancelled else { return nil }
                let rect = CGRect(x: CGFloat(column) * (width + gap),
                                  y: side - CGFloat(row + 1) * (height + gap) + gap,
                                  width: width, height: height)
                guard let image = blurred(tiles[index], size: rect.size) else { return nil }
                canvas.saveGState()
                canvas.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                canvas.clip()
                canvas.draw(image, in: rect)
                canvas.restoreGState()
                index += 1
            }
        }
        return canvas.makeImage()
    }

    private static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Blur each tile at thumbnail scale so that the seams remain crisp.
    private static func blurred(_ tile: Tile, size: CGSize) -> CGImage? {
        let scale = 72 / max(size.width, size.height)
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard let input = bitmap(width, height), let output = bitmap(width, height),
              let source = input.data, let destination = output.data else { return nil }
        let original = tile.image.size
        guard original.width > 0, original.height > 0 else { return nil }
        let fill = max(CGFloat(width) / original.width, CGFloat(height) / original.height)
        let w = original.width * fill, h = original.height * fill
        // UIImage.draw respects EXIF rotation and mirroring.
        input.translateBy(x: 0, y: CGFloat(height))
        input.scaleBy(x: 1, y: -1)
        input.interpolationQuality = .high
        UIGraphicsPushContext(input)
        tile.image.draw(in: CGRect(x: (CGFloat(width) - w) / 2, y: (CGFloat(height) - h) / 2, width: w, height: h))
        UIGraphicsPopContext()

        var src = vImage_Buffer(data: source, height: UInt(height), width: UInt(width), rowBytes: input.bytesPerRow)
        var dst = vImage_Buffer(data: destination, height: UInt(height), width: UInt(width), rowBytes: output.bytesPerRow)
        let kernel: UInt32 = tile.screenshot ? 15 : 7
        let status = withExtendedLifetime(input) {
            vImageTentConvolve_ARGB8888(&src, &dst, nil, 0, 0, kernel, kernel, nil, vImage_Flags(kvImageEdgeExtend))
        }
        return status == kvImageNoError ? output.makeImage() : nil
    }
}
