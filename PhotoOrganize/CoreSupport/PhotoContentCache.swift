import CryptoKit
import Foundation
import os

/// A per-asset atomic checkpoint survives a kill before the AppStore next saves.
struct PhotoContentCache: Sendable {
    let directory: URL
    // A full classification saves one checkpoint per photo; prepare the directory once.
    private let directoryPrepared = OSAllocatedUnfairLock(initialState: false)
    func record(for item: PhotoItem) -> PhotoContentRecord? {
        guard let data = try? Data(contentsOf: url(item.id)),
              let record = try? PropertyListDecoder().decode(PhotoContentRecord.self, from: data), record.matches(item) else { return nil }
        return record
    }
    func save(_ record: PhotoContentRecord, id: String) {
        do {
            try prepareDirectory()
            let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
            let data = try encoder.encode(record)
            #if os(iOS)
            try data.write(to: url(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url(id), options: .atomic)
            #endif
        } catch { /* An unavailable cache never suppresses this run's result. */ }
    }
    private func prepareDirectory() throws {
        if directoryPrepared.withLock({ $0 }) { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resourceURL = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? resourceURL.setResourceValues(values)
        directoryPrepared.withLock { $0 = true }
    }
    func retainOnly(_ ids: Set<String>) {
        let allowed = Set(ids.map { url($0).lastPathComponent })
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "plist" && !allowed.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
    private func url(_ id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).hexEncoded
        return directory.appendingPathComponent(key + ".plist")
    }
}
