import Foundation
import UIKit
import CryptoKit

/// Only marked assets are retained. File names contain no asset identifiers;
/// cache eviction must never mutate the independent decision queue.
actor PreviewCache {
    private let root: URL
    private let budget = 24 * 1024 * 1024
    /// Bytes on disk once measured. Listing and statting every cached file after
    /// each write cost more than encoding the thumbnail, so the total is carried
    /// forward and only re-measured when it may exceed the budget.
    private var measuredBytes: Int?

    init() {
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PendingPreviews", isDirectory: true)
    }

    private func file(_ id: String) -> URL {
        let name = SHA256.hash(data: Data(id.utf8)).hexEncoded
        return root.appendingPathComponent(name).appendingPathExtension("jpg")
    }

    func data(for id: String) -> Data? { try? Data(contentsOf: file(id)) }
    func image(for id: String) -> UIImage? {
        guard let data = data(for: id), let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    func remove(_ id: String) {
        let url = file(id)
        if let measured = measuredBytes, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            measuredBytes = max(0, measured - size)
        }
        try? FileManager.default.removeItem(at: url)
    }

    func put(_ imageData: Data, id: String) {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var directory = root
            var values = URLResourceValues(); values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try imageData.write(to: file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if let measured = measuredBytes, measured + imageData.count <= budget {
                measuredBytes = measured + imageData.count
            } else {
                trim()
            }
        } catch { /* Best effort preview only; decisions are persisted separately. */ }
    }

    func retainOnly(_ ids: Set<String>) {
        let names = Set(ids.map { file($0).lastPathComponent })
        for url in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            if !names.contains(url.lastPathComponent) { try? FileManager.default.removeItem(at: url) }
        }
        measuredBytes = nil
    }

    private func trim() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        let entries = urls.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var size = entries.reduce(0) { $0 + $1.1 }
        for (url, bytes, _) in entries where size > budget {
            if (try? FileManager.default.removeItem(at: url)) != nil { size -= bytes }
        }
        measuredBytes = size
    }
}
