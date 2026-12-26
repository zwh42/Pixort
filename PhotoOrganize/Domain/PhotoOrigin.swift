import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PhotoAlbum: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
}

enum FavoriteFilter: String, Codable, CaseIterable, Sendable {
    case any, only, exclude
    var title: String {
        switch self { case .any: L("不限收藏"); case .only: L("仅收藏"); case .exclude: L("排除收藏") }
    }
}

/// User declarations only. Never derived from camera model, filenames or album names.
enum SourceTag: String, Codable, CaseIterable, Identifiable, Sendable {
    case thisDevice, otherPhone, cameraImport, wechat, feishu, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .thisDevice: L("本机拍摄")
        case .otherPhone: L("其他手机")
        case .cameraImport: L("相机导入")
        case .wechat: L("微信保存")
        case .feishu: L("飞书保存")
        case .other: L("其他来源")
        }
    }
}

/// Presence means the original was inspected, even if it has no EXIF tags.
struct CameraDetails: Codable, Hashable, Sendable {
    var format: String?
    var lens: String?
    var focalLength35mm: Int?
    var iso: Int?

    static func read(type: UTType?, properties: [String: Any]) -> CameraDetails {
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let aux = properties[kCGImagePropertyExifAuxDictionary as String] as? [String: Any]
        let lens = CameraMetadata.clean(exif?[kCGImagePropertyExifLensModel as String])
            ?? CameraMetadata.clean(aux?[kCGImagePropertyExifAuxLensModel as String])
        // A physical focal length cannot stand in for a 35 mm equivalent.
        let focal = positiveInteger(exif?[kCGImagePropertyExifFocalLenIn35mmFilm as String], max: Int(UInt16.max))
        let ratings = exif?[kCGImagePropertyExifISOSpeedRatings as String]
        // 65535 in the legacy SHORT field means that the value may be higher.
        let iso = positiveInteger(exif?[kCGImagePropertyExifISOSpeed as String], max: Int(UInt32.max))
            ?? positiveInteger((ratings as? [Any])?.first ?? ratings, max: Int(UInt16.max) - 1)
        let format: String? = switch type {
        case .jpeg: "JPEG"
        case .tiff: "TIFF"
        default: type?.preferredFilenameExtension?.uppercased()
        }
        return CameraDetails(format: format, lens: lens, focalLength35mm: focal, iso: iso)
    }

    private static func positiveInteger(_ value: Any?, max: Int) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let result = Int(exactly: number), (1...max).contains(result) else { return nil }
        return result
    }
}

struct CameraMetadata: Codable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case identified, noMetadata, needsResource, failed, unsupported }
    var status: Status
    var make: String?
    var model: String?
    var details: CameraDetails?
    static let unknownKey = "status:noMetadata"
    static let unreadKey = "status:unread"
    var key: String {
        guard status == .identified, let model, !model.isEmpty else {
            return status == .noMetadata ? Self.unknownKey : Self.unreadKey
        }
        return "camera:" + (make ?? "").lowercased() + "|" + model.lowercased()
    }
    var title: String {
        guard status == .identified, let model else {
            switch status {
            case .noMetadata: return L("未找到设备信息")
            case .needsResource: return L("原图暂不可用")
            case .failed: return L("设备信息读取失败")
            case .unsupported: return L("视频设备信息暂未支持")
            case .identified: return L("设备信息待读取")
            }
        }
        guard let make, !model.lowercased().hasPrefix(make.lowercased()) else { return model }
        return make + " " + model
    }
    var isComplete: Bool { [.identified, .noMetadata, .unsupported].contains(status) }
    var needsDetailsRead: Bool { status != .unsupported && details == nil }
    static func clean(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let result = string.components(separatedBy: .controlCharacters).joined()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return result.isEmpty ? nil : String(result.prefix(160))
    }
    static func read(_ data: Data) -> CameraMetadata {
        guard let image = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(image) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(image, CGImageSourceGetPrimaryImageIndex(image), nil) as? [String: Any] else {
            return CameraMetadata(status: .failed)
        }
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let make = clean(tiff?[kCGImagePropertyTIFFMake as String])
        let model = clean(tiff?[kCGImagePropertyTIFFModel as String])
        let type = CGImageSourceGetType(image).flatMap { UTType($0 as String) }
        return CameraMetadata(status: model == nil ? .noMetadata : .identified, make: make, model: model,
                              details: CameraDetails.read(type: type, properties: properties))
    }
}

struct PhotoOriginIndex: Codable, Sendable {
    struct CameraRecord: Codable, Equatable, Sendable {
        var metadata: CameraMetadata
        var modifiedAt: Date?
        var version = 1
        var lastFailure: Date?
    }
    var cameras: [String: CameraRecord] = [:]
    var labels: [String: Set<SourceTag>] = [:]
    var peopleMarks: [String: [PersonMark]]?
    static func key(_ id: String, source: LibrarySource) -> String { source.rawValue + ":" + id }
    func camera(for photo: PhotoItem, source: LibrarySource) -> CameraMetadata? {
        guard let record = cameras[Self.key(photo.id, source: source)], record.version == 1,
              record.modifiedAt == photo.modifiedAt else { return nil }
        return record.metadata
    }
    func applying(to photo: PhotoItem, source: LibrarySource) -> PhotoItem {
        // Nothing to enrich in a fresh index; building the key allocates for every asset.
        guard !cameras.isEmpty || peopleMarks != nil || !labels.isEmpty else { return photo }
        var result = photo
        // Enrichment runs over the whole library on every scope pass: one key, not three.
        let key = Self.key(photo.id, source: source)
        if let record = cameras[key], record.version == 1, record.modifiedAt == photo.modifiedAt {
            result.camera = record.metadata
        }
        if let marks = peopleMarks?[key] { result.personNames = Set(marks.map(\.name)) }
        if !labels.isEmpty { result.sourceTags = labels[key] ?? [] }
        return result
    }
    mutating func record(_ metadata: CameraMetadata, for photo: PhotoItem, source: LibrarySource) {
        var record = CameraRecord(metadata: metadata, modifiedAt: photo.modifiedAt)
        if !metadata.isComplete {
            record.lastFailure = Date()
            // A failed upgrade of a model-only cache entry must not erase the model.
            if let previous = camera(for: photo, source: source), previous.isComplete { record.metadata = previous }
        }
        cameras[Self.key(photo.id, source: source)] = record
    }

    /// Takes enriched, scoped photos. Rotate retries by the last failed attempt
    /// so unavailable originals cannot monopolize subsequent batches.
    func pendingCameraReads(in photos: [PhotoItem], source: LibrarySource, limit: Int = 200) -> [PhotoItem] {
        guard limit > 0 else { return [] }
        var local: [PhotoItem] = [], unknown: [PhotoItem] = [], remote: [PhotoItem] = []
        var retries: [(index: Int, lastFailure: Date)] = []
        for (index, photo) in photos.enumerated() where !photo.isVideo && photo.camera?.needsDetailsRead != false {
            if Task.isCancelled { return [] }
            if let record = cameras[Self.key(photo.id, source: source)], record.modifiedAt == photo.modifiedAt,
               let failure = record.lastFailure {
                retries.append((index, failure))
            } else if photo.camera?.isComplete == false {
                retries.append((index, .distantPast))
            } else {
                switch photo.isOriginalAvailableLocally {
                case true: local.append(photo)
                case false: if remote.count < limit { remote.append(photo) }
                case nil: if unknown.count < limit { unknown.append(photo) }
                }
                if local.count == limit { return local }
            }
        }
        var result = Array((local + unknown + remote).prefix(limit))
        if result.count < limit {
            retries.sort { $0.lastFailure < $1.lastFailure }
            result.append(contentsOf: retries.prefix(limit - result.count).map { photos[$0.index] })
        }
        return result
    }
    mutating func setTags(_ tags: Set<SourceTag>, id: String, source: LibrarySource) {
        labels[Self.key(id, source: source)] = tags.isEmpty ? nil : tags
    }
    /// Camera reads are a cache: forget the ones whose asset left the accessible
    /// library. User labels are kept, as they are the user's and not a cache.
    mutating func retainCameras(for photos: [PhotoItem], source: LibrarySource) {
        let prefix = source.rawValue + ":"
        guard cameras.keys.contains(where: { $0.hasPrefix(prefix) }) else { return }
        let ids = Set(photos.map(\.id))
        cameras = cameras.filter { key, _ in !key.hasPrefix(prefix) || ids.contains(String(key.dropFirst(prefix.count))) }
    }
    mutating func resetDemo() {
        removePerson(nil, source: .demo)
        labels = labels.filter { !$0.key.hasPrefix("demo:") }
        cameras = cameras.filter { !$0.key.hasPrefix("demo:") }
    }
}

extension PhotoScope {
    /// Camera selections are already shown in the photo information row.
    var sourceSummary: String? {
        var parts: [String] = []
        if unfiledOnly == true { parts.append(L("未归入相册")) }
        else if let albumIDs, !albumIDs.isEmpty { parts.append(L("相册 %@", String(albumIDs.count))) }
        if let favoriteFilter, favoriteFilter != .any { parts.append(favoriteFilter.title) }
        if let sourceTags, !sourceTags.isEmpty { parts.append(sourceTags.map(\.title).sorted().formatted(.list(type: .or).locale(AppLanguage.shared.locale))) }
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and).locale(AppLanguage.shared.locale))
    }
}

struct SourceCameraOption: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
}

/// Immutable inputs captured on MainActor to compute all camera/album/tag facet
/// counts in a single linear pass on a worker executor.
struct SourceFiltersPreviewInput: Sendable {
    var photos: [PhotoItem]
    var groups: [PhotoGroup]
    var source: LibrarySource
    var protection: PhotoProtection
    var origins: PhotoOriginIndex
    var places: PhotoPlaceIndex
    var contentIndex: PhotoContentIndex

    func summarize(draft: PhotoScope, calendar: Calendar = .current) -> SourceFiltersPreviewSummary? {
        let catalog = PhotoCatalog(
            photos: photos, source: source, protection: protection,
            origins: origins, places: places, contentIndex: contentIndex
        )
        guard let items = catalog.activePhotos(checkCancellation: true) else { return nil }
        var cameraLookup: [String: String] = [:]
        var albumLookup: [String: PhotoAlbum] = [:]
        for item in items {
            if let camera = item.camera, camera.status == .identified {
                cameraLookup[camera.key] = camera.title
            }
            if let albums = item.albums {
                for album in albums { albumLookup[album.id] = album }
            }
        }
        guard !Task.isCancelled else { return nil }
        for key in draft.cameraKeys ?? [] where cameraLookup[key] == nil && !key.hasPrefix("status:") {
            cameraLookup[key] = L("已选设备（当前不可用）")
        }
        for id in draft.albumIDs ?? [] where albumLookup[id] == nil {
            albumLookup[id] = PhotoAlbum(id: id, name: L("已选相册（当前不可用）"))
        }
        let cameras = cameraLookup.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
            .map { SourceCameraOption(id: $0.key, title: $0.value) }
            + [SourceCameraOption(id: CameraMetadata.unknownKey, title: L("未找到设备信息")),
               SourceCameraOption(id: CameraMetadata.unreadKey, title: L("设备信息待读取／暂不可用"))]
        let albums = albumLookup.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        var common = draft
        common.cameraKeys = nil; common.albumIDs = nil; common.unfiledOnly = nil; common.sourceTags = nil
        if common.category.isGroup { common.category = .all }
        let base = items.filter { common.contains($0, groups: [], calendar: calendar) }
        guard !Task.isCancelled else { return nil }

        let selectedCameras = draft.cameraKeys.flatMap { $0.isEmpty ? nil : $0 }
        let selectedTags = draft.sourceTags.flatMap { $0.isEmpty ? nil : $0 }
        func matchesCamera(_ item: PhotoItem) -> Bool {
            guard let selectedCameras else { return true }
            return selectedCameras.contains(item.camera?.key ?? CameraMetadata.unreadKey)
        }
        func matchesTag(_ item: PhotoItem) -> Bool {
            guard let selectedTags else { return true }
            return !selectedTags.isDisjoint(with: item.sourceTags ?? [])
        }

        var cameraCounts: [String: Int] = [:]
        var albumCounts: [String: Int] = [:]
        var tagCounts: [SourceTag: Int] = [:]
        var matchingCount = 0
        var unfiledCount = 0

        if !draft.category.isGroup {
            for item in base {
                let cOK = matchesCamera(item)
                let aOK = draft.matchesAlbum(item)
                let tOK = matchesTag(item)
                if cOK && aOK && tOK { matchingCount += 1 }
                if aOK && tOK {
                    cameraCounts[item.camera?.key ?? CameraMetadata.unreadKey, default: 0] += 1
                }
                if cOK && tOK, let itemAlbums = item.albums {
                    if itemAlbums.isEmpty { unfiledCount += 1 }
                    var seen = Set<String>()
                    for album in itemAlbums where seen.insert(album.id).inserted {
                        albumCounts[album.id, default: 0] += 1
                    }
                }
                if cOK && aOK, let tags = item.sourceTags {
                    for tag in tags { tagCounts[tag, default: 0] += 1 }
                }
            }
        } else {
            let kind: PhotoGroupKind = draft.category == .duplicates ? .duplicate : .similar
            let baseByID = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            var matchedAll = Set<String>()
            var matchedByCamera: [String: Set<String>] = [:]
            var matchedUnfiled = Set<String>()
            var matchedByAlbum: [String: Set<String>] = [:]
            var matchedByTag: [SourceTag: Set<String>] = [:]
            for group in groups where group.kind == kind {
                guard !Task.isCancelled else { return nil }
                var seenMembers = Set<String>()
                var members: [PhotoItem] = []
                for id in group.memberIDs where seenMembers.insert(id).inserted {
                    if let item = baseByID[id] { members.append(item) }
                }
                guard members.count >= 2 else { continue }
                var allIDs: [String] = []
                var byCamera: [String: [String]] = [:]
                var unfiled: [String] = []
                var byAlbum: [String: [String]] = [:]
                var byTag: [SourceTag: [String]] = [:]
                for item in members {
                    let cOK = matchesCamera(item)
                    let aOK = draft.matchesAlbum(item)
                    let tOK = matchesTag(item)
                    if cOK && aOK && tOK { allIDs.append(item.id) }
                    if aOK && tOK {
                        byCamera[item.camera?.key ?? CameraMetadata.unreadKey, default: []].append(item.id)
                    }
                    if cOK && tOK, let itemAlbums = item.albums {
                        if itemAlbums.isEmpty { unfiled.append(item.id) }
                        var seen = Set<String>()
                        for album in itemAlbums where seen.insert(album.id).inserted {
                            byAlbum[album.id, default: []].append(item.id)
                        }
                    }
                    if cOK && aOK, let tags = item.sourceTags {
                        for tag in tags { byTag[tag, default: []].append(item.id) }
                    }
                }
                if unfiled.count >= 2 { matchedUnfiled.formUnion(unfiled) }
                if allIDs.count >= 2 { matchedAll.formUnion(allIDs) }
                for (key, ids) in byCamera where ids.count >= 2 { matchedByCamera[key, default: []].formUnion(ids) }
                for (id, ids) in byAlbum where ids.count >= 2 { matchedByAlbum[id, default: []].formUnion(ids) }
                for (tag, ids) in byTag where ids.count >= 2 { matchedByTag[tag, default: []].formUnion(ids) }
            }
            unfiledCount = matchedUnfiled.count
            matchingCount = matchedAll.count
            cameraCounts = matchedByCamera.mapValues(\.count)
            albumCounts = matchedByAlbum.mapValues(\.count)
            tagCounts = matchedByTag.mapValues(\.count)
        }

        return Task.isCancelled ? nil : SourceFiltersPreviewSummary(
            cameras: cameras,
            albums: albums,
            cameraCounts: cameraCounts,
            albumCounts: albumCounts,
            unfiledCount: unfiledCount,
            tagCounts: tagCounts,
            matchingCount: matchingCount
        )
    }
}

struct SourceFiltersPreviewSummary: Equatable, Sendable {
    var cameras: [SourceCameraOption] = []
    var albums: [PhotoAlbum] = []
    var cameraCounts: [String: Int] = [:]
    var albumCounts: [String: Int] = [:]
    var unfiledCount = 0
    var tagCounts: [SourceTag: Int] = [:]
    var matchingCount = 0
}
