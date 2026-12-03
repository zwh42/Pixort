import Foundation
import ImageIO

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

struct CameraMetadata: Codable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case identified, noMetadata, needsResource, failed, unsupported }
    var status: Status
    var make: String?
    var model: String?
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
        return CameraMetadata(status: model == nil ? .noMetadata : .identified, make: make, model: model)
    }
}

struct PhotoOriginIndex: Codable, Sendable {
    struct CameraRecord: Codable, Sendable {
        var metadata: CameraMetadata
        var modifiedAt: Date?
        var version = 1
    }
    var cameras: [String: CameraRecord] = [:]
    var labels: [String: Set<SourceTag>] = [:]
    static func key(_ id: String, source: LibrarySource) -> String { source.rawValue + ":" + id }
    func camera(for photo: PhotoItem, source: LibrarySource) -> CameraMetadata? {
        guard let record = cameras[Self.key(photo.id, source: source)], record.version == 1,
              record.modifiedAt == photo.modifiedAt else { return nil }
        return record.metadata
    }
    func applying(to photo: PhotoItem, source: LibrarySource) -> PhotoItem {
        var result = photo
        result.camera = camera(for: photo, source: source) ?? photo.camera
        result.sourceTags = labels[Self.key(photo.id, source: source)] ?? []
        return result
    }
    mutating func record(_ metadata: CameraMetadata, for photo: PhotoItem, source: LibrarySource) {
        cameras[Self.key(photo.id, source: source)] = CameraRecord(metadata: metadata, modifiedAt: photo.modifiedAt)
    }
    mutating func setTags(_ tags: Set<SourceTag>, id: String, source: LibrarySource) {
        labels[Self.key(id, source: source)] = tags.isEmpty ? nil : tags
    }
    mutating func resetDemo() {
        labels = labels.filter { !$0.key.hasPrefix("demo:") }
        cameras = cameras.filter { !$0.key.hasPrefix("demo:") }
    }
}

extension PhotoScope {
    var filterSummary: String {
        var parts: [String] = []
        if let cameraKeys, !cameraKeys.isEmpty { parts.append(L("设备 %@", String(cameraKeys.count))) }
        if let albumIDs, !albumIDs.isEmpty { parts.append(L("相册 %@", String(albumIDs.count))) }
        if let favoriteFilter, favoriteFilter != .any { parts.append(favoriteFilter.title) }
        if let sourceTags, !sourceTags.isEmpty { parts.append(sourceTags.map(\.title).sorted().joined(separator: "/")) }
        return parts.isEmpty ? L("不限") : parts.joined(separator: " · ")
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
        let excluded = protection.ids(for: source)
        var items: [PhotoItem] = []
        items.reserveCapacity(photos.count)
        var cameraLookup: [String: String] = [:]
        var albumLookup: [String: PhotoAlbum] = [:]
        for photo in photos where !excluded.contains(photo.id) {
            guard !Task.isCancelled else { return nil }
            var item = places.applying(to: origins.applying(to: photo, source: source), source: source)
            if source == .system { item = contentIndex.applying(to: item) }
            items.append(item)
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
        common.cameraKeys = nil; common.albumIDs = nil; common.sourceTags = nil
        if common.category.isGroup { common.category = .all }
        let base = items.filter { common.contains($0, groups: [], calendar: calendar) }
        guard !Task.isCancelled else { return nil }

        let selectedCameras = draft.cameraKeys.flatMap { $0.isEmpty ? nil : $0 }
        let selectedAlbums = draft.albumIDs.flatMap { $0.isEmpty ? nil : $0 }
        let selectedTags = draft.sourceTags.flatMap { $0.isEmpty ? nil : $0 }
        func matchesCamera(_ item: PhotoItem) -> Bool {
            guard let selectedCameras else { return true }
            return selectedCameras.contains(item.camera?.key ?? CameraMetadata.unreadKey)
        }
        func matchesAlbum(_ item: PhotoItem) -> Bool {
            guard let selectedAlbums else { return true }
            return item.albums?.contains(where: { selectedAlbums.contains($0.id) }) == true
        }
        func matchesTag(_ item: PhotoItem) -> Bool {
            guard let selectedTags else { return true }
            return !selectedTags.isDisjoint(with: item.sourceTags ?? [])
        }

        var cameraCounts: [String: Int] = [:]
        var albumCounts: [String: Int] = [:]
        var tagCounts: [SourceTag: Int] = [:]
        var matchingCount = 0

        if !draft.category.isGroup {
            for item in base {
                let cOK = matchesCamera(item)
                let aOK = matchesAlbum(item)
                let tOK = matchesTag(item)
                if cOK && aOK && tOK { matchingCount += 1 }
                if aOK && tOK {
                    cameraCounts[item.camera?.key ?? CameraMetadata.unreadKey, default: 0] += 1
                }
                if cOK && tOK, let itemAlbums = item.albums, !itemAlbums.isEmpty {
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
                var byAlbum: [String: [String]] = [:]
                var byTag: [SourceTag: [String]] = [:]
                for item in members {
                    let cOK = matchesCamera(item)
                    let aOK = matchesAlbum(item)
                    let tOK = matchesTag(item)
                    if cOK && aOK && tOK { allIDs.append(item.id) }
                    if aOK && tOK {
                        byCamera[item.camera?.key ?? CameraMetadata.unreadKey, default: []].append(item.id)
                    }
                    if cOK && tOK, let itemAlbums = item.albums, !itemAlbums.isEmpty {
                        var seen = Set<String>()
                        for album in itemAlbums where seen.insert(album.id).inserted {
                            byAlbum[album.id, default: []].append(item.id)
                        }
                    }
                    if cOK && aOK, let tags = item.sourceTags {
                        for tag in tags { byTag[tag, default: []].append(item.id) }
                    }
                }
                if allIDs.count >= 2 { matchedAll.formUnion(allIDs) }
                for (key, ids) in byCamera where ids.count >= 2 { matchedByCamera[key, default: []].formUnion(ids) }
                for (id, ids) in byAlbum where ids.count >= 2 { matchedByAlbum[id, default: []].formUnion(ids) }
                for (tag, ids) in byTag where ids.count >= 2 { matchedByTag[tag, default: []].formUnion(ids) }
            }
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
    var tagCounts: [SourceTag: Int] = [:]
    var matchingCount = 0
}
