import Foundation
import CoreGraphics

/// Store only the versions the user actually compared. A new member or an edit
/// can make the comparison useful again, and exact matches are never suppressed.
struct SimilarityCorrections: Codable, Sendable {
    struct Entry: Codable, Sendable {
        let source: LibrarySource
        let members: [String: String]
    }
    private var entries: [String: Entry] = [:]
    var isEmpty: Bool { entries.isEmpty }
    func count(_ source: LibrarySource) -> Int { entries.values.filter { $0.source == source }.count }
    private func key(_ group: PhotoGroup, _ source: LibrarySource) -> String { source.rawValue + "/" + group.id }
    func hides(_ group: PhotoGroup, source: LibrarySource, items: [String: PhotoItem]) -> Bool {
        hides(group, source: source) { items[$0].map(PhotoAnalysisRecord.signature(for:)) }
    }

    /// `signature` returns the current version of an asset, or nil once it is gone.
    /// Every scope pass tests each correction, so callers supply cached signatures:
    /// hashing a photo costs more than the rest of the check.
    func hides(_ group: PhotoGroup, source: LibrarySource, signature: (String) -> String?) -> Bool {
        guard group.kind == .similar, let entry = entries[key(group, source)],
              entry.members.count == group.memberIDs.count else { return false }
        return group.memberIDs.allSatisfy { id in
            guard let version = signature(id) else { return false }
            return version == entry.members[id]
        }
    }
    mutating func dismiss(_ group: PhotoGroup, source: LibrarySource, items: [String: PhotoItem]) {
        guard group.kind == .similar, group.memberIDs.count > 1 else { return }
        var versions: [String: String] = [:]
        for id in group.memberIDs {
            guard let item = items[id] else { return }
            versions[id] = PhotoAnalysisRecord.signature(for: item)
        }
        entries[key(group, source)] = Entry(source: source, members: versions)
    }
    mutating func restore(_ source: LibrarySource, group: PhotoGroup? = nil) {
        if let group { entries.removeValue(forKey: key(group, source)) }
        else { entries = entries.filter { $0.value.source != source } }
    }
}

/// Asset signatures, hashed once per version of a photo. Dismissed groups are
/// rechecked on every scope pass, and a library with corrections would otherwise
/// rehash all of their members each time.
struct PhotoSignatureCache: Sendable {
    private struct Entry: Sendable {
        let photo: PhotoItem
        let signature: String
    }
    private var entries: [String: Entry] = [:]

    mutating func signature(for photo: PhotoItem) -> String {
        if let cached = entries[photo.id], cached.photo == photo { return cached.signature }
        let signature = PhotoAnalysisRecord.signature(for: photo)
        entries[photo.id] = Entry(photo: photo, signature: signature)
        return signature
    }

    /// Keep what a detached pass learned, without replacing newer main-actor entries.
    mutating func merge(_ other: PhotoSignatureCache) {
        for (id, entry) in other.entries where entries[id] == nil { entries[id] = entry }
    }
}

/// Secondary candidate test only. Keep grayscale gradients and coarse color
/// statistics from the same thumbnail used by Vision, never an extra original.
struct BurstFingerprint: Codable, Sendable {
    let gradient: UInt64
    let red: Int
    let green: Int
    let blue: Int
    let contrast: Int

    init?(_ image: CGImage) {
        var pixels = [UInt8](repeating: 0, count: 72 * 4)
        let success = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let bitmap = CGContext(data: raw.baseAddress, width: 9, height: 8, bitsPerComponent: 8,
                    bytesPerRow: 36, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            bitmap.interpolationQuality = .high
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: 9, height: 8))
            return true
        }
        guard success else { return nil }
        var r = 0, g = 0, b = 0, lo = 255, hi = 0, previous = 0
        var bits: UInt64 = 0
        for i in 0..<72 {
            let x = Int(pixels[4*i]), y = Int(pixels[4*i+1]), z = Int(pixels[4*i+2])
            r += x; g += y; b += z
            let luma = (77*x + 150*y + 29*z) >> 8
            lo = min(lo, luma); hi = max(hi, luma)
            if i % 9 != 0 { bits = (bits << 1) | (previous > luma ? 1 : 0) }
            previous = luma
        }
        gradient = bits; red = r/72; green = g/72; blue = b/72; contrast = hi-lo
    }

    func matches(_ other: Self, lhs: PhotoItem, rhs: PhotoItem, distance: Float) -> Bool {
        guard !lhs.isScreenshot, !rhs.isScreenshot, !lhs.isVideo, !rhs.isVideo,
              let a = lhs.createdAt, let b = rhs.createdAt, abs(a.timeIntervalSince(b)) <= 6,
              distance.isFinite, distance <= 1.0, min(contrast, other.contrast) >= 32,
              (gradient ^ other.gradient).nonzeroBitCount <= 5 else { return false }
        return max(abs(red-other.red), abs(green-other.green), abs(blue-other.blue)) <= 16
    }
}

struct PersonMark: Codable, Sendable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var bounds: CGRect?
    var modifiedAt: Date?

    func matches(_ box: CGRect) -> Bool {
        guard let bounds else { return false }
        let overlap = bounds.intersection(box)
        return !overlap.isNull && overlap.width * overlap.height > 0.55 * max(bounds.width * bounds.height, box.width * box.height)
    }
}

struct PersonRename: Identifiable {
    var id: String { original }
    let source: LibrarySource
    let original: String
    let counts: [String: Int]

    func conflicts(with name: String) -> Bool {
        counts.keys.contains {
            $0 != original && $0.compare(name, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
        }
    }
}

extension PhotoOriginIndex {
    func personCounts(in source: LibrarySource) -> [String: Int] {
        var counts: [String: Int] = [:]
        guard let peopleMarks else { return counts }
        let prefix = source.rawValue + ":"
        for (key, marks) in peopleMarks where key.hasPrefix(prefix) {
            for mark in marks { counts[mark.name, default: 0] += 1 }
        }
        return counts
    }

    func people(in source: LibrarySource) -> [String] {
        personCounts(in: source).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Recheck the name and the current library before changing any tags.
    mutating func renamePerson(_ edit: PersonRename, to raw: String, source: LibrarySource) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source == edit.source, !name.isEmpty, name.count <= 50, name != edit.original else { return false }
        let current = PersonRename(source: source, original: edit.original, counts: personCounts(in: source))
        guard let count = current.counts[edit.original], count == edit.counts[edit.original],
              !current.conflicts(with: name), let keys = peopleMarks?.keys else { return false }
        let prefix = source.rawValue + ":"
        for key in keys where key.hasPrefix(prefix) {
            guard var marks = peopleMarks?[key], marks.contains(where: { $0.name == edit.original }) else { continue }
            for i in marks.indices where marks[i].name == edit.original { marks[i].name = name }
            peopleMarks?[key] = marks
        }
        return true
    }

    func marks(for id: String, source: LibrarySource) -> [PersonMark] {
        peopleMarks?[Self.key(id, source: source)] ?? []
    }

    mutating func setMarks(_ marks: [PersonMark], id: String, source: LibrarySource) {
        if peopleMarks == nil { peopleMarks = [:] }
        peopleMarks?[Self.key(id, source: source)] = marks.isEmpty ? nil : marks
        if peopleMarks?.isEmpty == true { peopleMarks = nil }
    }

    mutating func removePerson(_ name: String?, source: LibrarySource) {
        let prefix = source.rawValue + ":"
        guard let keys = peopleMarks?.keys else { return }
        for key in keys where key.hasPrefix(prefix) {
            let remaining = peopleMarks?[key]?.filter { name != nil && $0.name != name } ?? []
            peopleMarks?[key] = remaining.isEmpty ? nil : remaining
        }
        if peopleMarks?.isEmpty == true { peopleMarks = nil }
    }
}

struct AlbumReceipt: Identifiable, Sendable {
    let id = UUID()
    let album: PhotoAlbum
    let ids: [String]
    let source: LibrarySource
}

struct AlbumShortcuts: Codable, Sendable {
    private var pinned: [String: [String]] = [:]
    private var recent: [String: [String]] = [:]
    private(set) var demoAlbums: [PhotoAlbum]?
    mutating func created(_ album: PhotoAlbum) {
        demoAlbums = (demoAlbums ?? []) + [album]
    }
    mutating func removeDemoMembership(_ receipt: AlbumReceipt) {
        for id in receipt.ids {
            demoAssignments[id]?.removeAll { $0.id == receipt.album.id }
            if demoAssignments[id]?.isEmpty == true { demoAssignments[id] = nil }
        }
    }
    private(set) var demoAssignments: [String: [PhotoAlbum]] = [:]

    func isPinned(_ id: String, source: LibrarySource) -> Bool { pinned[source.rawValue]?.contains(id) == true }
    mutating func toggle(_ id: String, source: LibrarySource) {
        if isPinned(id, source: source) { pinned[source.rawValue]?.removeAll { $0 == id } }
        else { pinned[source.rawValue, default: []].insert(id, at: 0) }
    }
    mutating func used(_ album: PhotoAlbum, photoID: String, source: LibrarySource) {
        var list = recent[source.rawValue] ?? []
        list.removeAll { $0 == album.id }
        recent[source.rawValue] = [album.id] + list.prefix(5)
        if source == .demo, demoAssignments[photoID]?.contains(album) != true {
            demoAssignments[photoID, default: []].append(album)
        }
    }
    mutating func clear(_ source: LibrarySource) {
        pinned[source.rawValue] = nil; recent[source.rawValue] = nil
        if source == .demo { demoAssignments = [:]; demoAlbums = nil }
    }
    struct Sections {
        var pins: [PhotoAlbum]
        var history: [PhotoAlbum]
        var rest: [PhotoAlbum]
    }
    func sections(_ albums: [PhotoAlbum], source: LibrarySource) -> Sections {
        var byID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let pins = (pinned[source.rawValue] ?? []).compactMap { byID.removeValue(forKey: $0) }
        let history = (recent[source.rawValue] ?? []).compactMap { byID.removeValue(forKey: $0) }
        return Sections(pins: pins, history: history, rest: albums.filter { byID[$0.id] != nil })
    }
}
