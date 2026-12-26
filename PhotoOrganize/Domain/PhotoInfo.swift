import Foundation

/// Display names are localized, while a saved selection uses stable keys.
enum PhotoInfoField: String, Codable, CaseIterable, Identifiable, Sendable {
    case place, camera, orientation, pixels, format, lens, focalLength, iso

    var id: String { rawValue }

    var title: String {
        switch self {
        case .place: L("地点")
        case .camera: L("拍摄设备")
        case .orientation: L("画面方向")
        case .pixels: L("像素")
        case .format: L("文件格式")
        case .lens: L("镜头")
        case .focalLength: L("等效焦距")
        case .iso: L("感光度")
        }
    }

    var usesOriginal: Bool {
        switch self {
        case .place, .orientation, .pixels: false
        default: true
        }
    }

    private static let video = "status:video"

    func key(for photo: PhotoItem) -> String {
        switch self {
        case .place:
            return Self.preferredPlace(in: photo.place?.paths ?? [])?.id ?? CameraMetadata.unknownKey
        case .camera:
            return photo.camera?.key ?? CameraMetadata.unreadKey
        case .orientation, .pixels:
            let width = photo.pixelWidth, height = photo.pixelHeight
            guard width > 0, height > 0 else { return CameraMetadata.unknownKey }
            if self == .orientation {
                return width == height ? "square" : width > height ? "landscape" : "portrait"
            }
            switch Double(width) * Double(height) {
            case ..<2_000_000: return "under2"
            case ..<8_000_000: return "2"
            case ..<12_000_000: return "8"
            case ..<24_000_000: return "12"
            default: return "24"
            }
        case .format, .lens, .focalLength, .iso:
            guard !photo.isVideo else { return Self.video }
            guard let details = photo.camera?.details else { return CameraMetadata.unreadKey }
            switch self {
            case .format: if let value = details.format { return "format:" + value.uppercased() }
            case .lens: if let value = details.lens { return "lens:" + value.lowercased() }
            case .focalLength: if let value = details.focalLength35mm { return "\(value) mm" }
            case .iso: if let value = details.iso { return "ISO \(value)" }
            default: break
            }
            return CameraMetadata.unknownKey
        }
    }

    fileprivate typealias Path = (id: String, name: PlaceName, context: String)

    fileprivate static func preferredPlace(in paths: [Path]) -> Path? {
        paths.first { $0.name.level == .city } ?? paths.last
    }

    fileprivate func label(_ key: String, example: PhotoItem? = nil) -> String {
        switch key {
        case CameraMetadata.unknownKey:
            if self == .place { return L("地点未识别") }
            if self == .camera { return L("未找到设备信息") }
            return L("未记录")
        case CameraMetadata.unreadKey: return L("待读取或暂不可用")
        case Self.video: return L("视频不支持此信息")
        case "landscape": return L("横向")
        case "portrait": return L("竖向")
        case "square": return L("正方形")
        case "under2": return L("低于 200 万")
        case "2": return L("200 万至不足 800 万")
        case "8": return L("800 万至不足 1200 万")
        case "12": return L("1200 万至不足 2400 万")
        case "24": return L("2400 万及以上")
        default:
            switch self {
            case .camera: return example?.camera?.title ?? L("已选设备（当前不可用）")
            case .lens: return example?.camera?.details?.lens ?? String(key.dropFirst("lens:".count))
            case .format: return String(key.dropFirst("format:".count))
            default: return key
            }
        }
    }
}

extension PhotoScope {
    func selections(for field: PhotoInfoField) -> Set<String> {
        switch field {
        case .place:
            guard let place else { return [] }
            if place.unknownOnly { return [CameraMetadata.unknownKey] }
            return [place.selectedID ?? "query:" + place.query]
        case .camera: return cameraKeys ?? []
        default: return infoKeys?[field] ?? []
        }
    }

    mutating func clear(_ field: PhotoInfoField) {
        switch field {
        case .place: place = nil; location = nil
        case .camera: cameraKeys = nil
        default:
            infoKeys?[field] = nil
            if infoKeys?.isEmpty == true { infoKeys = nil }
        }
    }

    mutating func clearPhotoInfo() {
        clear(.place)
        cameraKeys = nil
        infoKeys = nil
    }

    mutating func toggle(_ option: PhotoInfoOption, for field: PhotoInfoField) {
        if field == .place {
            location = nil
            place = selections(for: field).contains(option.id) ? nil : option.place
            return
        }
        var keys = selections(for: field)
        if !keys.insert(option.id).inserted { keys.remove(option.id) }
        if keys.isEmpty { clear(field) }
        else if field == .camera { cameraKeys = keys }
        else {
            if infoKeys == nil { infoKeys = [:] }
            infoKeys?[field] = keys
        }
    }

    /// An unread original cannot yet match an EXIF filter. Keep the user's
    /// geographic, size, date, album and media boundaries during the scan.
    var metadataScanScope: PhotoScope {
        var result = self
        for field in PhotoInfoField.allCases where field.usesOriginal { result.clear(field) }
        result.sourceTags = nil
        return result
    }

    var hasPhotoInfo: Bool {
        place != nil || cameraKeys?.isEmpty == false || infoKeys?.isEmpty == false
    }

    func photoInfoSummary(example: PhotoItem? = nil, includingPlace: Bool = true) -> String {
        PhotoInfoField.allCases.compactMap { field -> String? in
            let keys = selections(for: field)
            guard let first = keys.first else { return nil }
            if field == .place { return includingPlace ? place?.title : nil }
            if field == .camera {
                if keys.count == 1, let camera = example?.camera, camera.status == .identified { return camera.title }
                if keys.count == 1, first.hasPrefix("status:") { return field.label(first) }
                return L("设备 %@", String(keys.count))
            }
            if keys.count > 1 { return "\(field.title) × \(keys.count)" }
            let value = field.label(first, example: example)
            return first.hasPrefix("status:") ? "\(field.title) \(value)" : value
        }.formatted(.list(type: .and).locale(AppLanguage.shared.locale))
    }
}

struct PhotoInfoOption: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var context = ""
    var place: PhotoPlaceScope?
    var count = 0
    var coverID: String?
}

struct PhotoInfoSummary: Equatable, Sendable {
    var options: [PhotoInfoOption]
    var matchingCount: Int
    var selection: String
    var readCount: Int
    var stillCount: Int
}

extension SourceFiltersPreviewInput {
    /// Compute only the visible dimension. Counts ignore its own selection,
    /// while the total uses exactly the same boundary as the round planner.
    func photoInfoSummary(draft: PhotoScope, field: PhotoInfoField) -> PhotoInfoSummary? {
        let catalog = PhotoCatalog(photos: photos, source: source, protection: protection,
                                   origins: origins, places: places, contentIndex: contentIndex)
        guard let items = catalog.activePhotos(checkCancellation: true) else { return nil }
        var base = draft
        base.clear(field)
        let candidates = base.filtered(items, groups: groups)
        guard !Task.isCancelled else { return nil }
        let matches = draft == base ? candidates : draft.filtered(candidates, groups: groups)
        var buckets: [String: PhotoInfoOption] = [:]
        var preferredPlaces = Set<String>()
        var members: [String: [String]] = [:]
        func add(_ key: String, photo: PhotoItem, path: PhotoInfoField.Path? = nil) {
            if buckets[key] == nil {
                var option = PhotoInfoOption(id: key, title: path?.name.title ?? field.label(key, example: photo),
                                             context: path?.context ?? "", coverID: photo.id)
                if let path {
                    option.place = PhotoPlaceScope(query: path.name.title, selectedID: key, selectedName: path.name.title)
                } else if field == .place {
                    option.place = PhotoPlaceScope(unknownOnly: true)
                }
                buckets[key] = option
            }
            buckets[key]?.count += 1
            if base.category.isGroup { members[key, default: []].append(photo.id) }
        }

        var pathsByPlace: [PhotoPlace: [PhotoInfoField.Path]] = [:]
        for photo in candidates {
            guard !Task.isCancelled else { return nil }
            if field == .place, let place = photo.place, place.isIdentified {
                let paths = pathsByPlace[place] ?? place.paths
                pathsByPlace[place] = paths
                guard let best = PhotoInfoField.preferredPlace(in: paths) else { continue }
                // Prefer a city. If only the region is known, its count must
                // also include photos with a more detailed path in that region.
                preferredPlaces.insert(best.id)
                for path in paths { add(path.id, photo: photo, path: path) }
            } else {
                add(field.key(for: photo), photo: photo)
            }
        }

        let selected = draft.selections(for: field)
        if field == .place {
            buckets = buckets.filter {
                preferredPlaces.contains($0.key) || $0.key == CameraMetadata.unknownKey || selected.contains($0.key)
            }
        } else {
            // An option may disappear as a read completes. It must remain removable.
            for key in selected where buckets[key] == nil {
                buckets[key] = PhotoInfoOption(id: key, title: field.label(key))
            }
        }
        if base.category.isGroup {
            // Count a photo once if it has a partner in any matching group.
            // Indexing memberships avoids scanning all groups for every lens or city.
            let kind: PhotoGroupKind = base.category == .similar ? .similar : .duplicate
            var membership: [String: [Int]] = [:]
            for (index, group) in groups.enumerated() where group.kind == kind {
                for id in Set(group.memberIDs) { membership[id, default: []].append(index) }
            }
            for (key, ids) in members where buckets[key] != nil {
                guard !Task.isCancelled else { return nil }
                var counts: [Int: Int] = [:]
                for id in ids {
                    for index in membership[id] ?? [] { counts[index, default: 0] += 1 }
                }
                let valid = ids.filter { id in
                    membership[id]?.contains { counts[$0, default: 0] > 1 } == true
                }
                buckets[key]?.count = valid.count
                buckets[key]?.coverID = valid.first
            }
        }

        // A typed search or a place that disappeared after combining filters
        // must still be visible and removable without resetting the other fields.
        if field == .place, let key = selected.first, let place = draft.place,
           buckets[key] == nil || place.includesUnknown {
            buckets[key] = PhotoInfoOption(id: key, title: place.title,
                context: place.includesUnknown ? L("同时包含地点未识别的照片") : "",
                place: place, count: matches.count, coverID: matches.first?.id)
        }

        let options = buckets.values.sorted { left, right in
            let lhs = left.id.hasPrefix("status:"), rhs = right.id.hasPrefix("status:")
            if lhs != rhs { return !lhs }
            if left.count != right.count { return left.count > right.count }
            let order = left.title.localizedStandardCompare(right.title)
            return order == .orderedSame ? left.id < right.id : order == .orderedAscending
        }
        var read = 0, stills = 0
        if field.usesOriginal && source == .system {
            let scan = draft.metadataScanScope
            for photo in (scan == base ? candidates : scan.filtered(items, groups: groups)) where !photo.isVideo {
                stills += 1
                if photo.camera?.needsDetailsRead == false { read += 1 }
            }
        }
        return Task.isCancelled ? nil : PhotoInfoSummary(options: options, matchingCount: matches.count,
                                                         selection: draft.photoInfoSummary(example: matches.first),
                                                         readCount: read, stillCount: stills)
    }
}
