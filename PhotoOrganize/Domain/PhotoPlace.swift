import Foundation

struct PlaceName: Codable, Hashable, Sendable {
    enum Level: String, Codable, Sendable { case country, region, city, district }
    var level: Level
    var name: String
    var englishName: String?
    var title: String { AppLanguage.shared.code == "en" ? englishName ?? name : name }
    var aliases: [String] { [name, englishName].compactMap { $0 } }
    // Identity is rebuilt for every photo on every scope pass.
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    // The bundled and Apple names commonly differ only by an administrative suffix.
    private static let regionNames = ["内蒙古自治区": "内蒙古", "广西壮族自治区": "广西", "宁夏回族自治区": "宁夏",
                                      "新疆维吾尔自治区": "新疆", "西藏自治区": "西藏", "香港特别行政区": "香港", "澳门特别行政区": "澳门"]
    fileprivate static func folded(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: posixLocale)
    }
    var identity: String {
        var value = Self.folded(name)
        if level == .region {
            value = Self.regionNames[value] ?? value
            if value.hasSuffix("省") || value.hasSuffix("市") { value.removeLast() }
        } else if level == .city, value.hasSuffix("市") { value.removeLast() }
        return value
    }
}

struct PhotoPlace: Codable, Hashable, Sendable {
    /// Broadest to narrowest. These are returned place names, never inferred from a filename.
    var names: [PlaceName]
    var offlineVersion: String? = nil
    var isIdentified: Bool { !names.isEmpty }
    var searchValues: [String] {
        names.flatMap(\.aliases) + [names.map(\.name).joined(), names.map { $0.englishName ?? $0.name }.joined()]
    }
    var paths: [(id: String, name: PlaceName, context: String)] {
        var parent: [String] = []
        return names.enumerated().map { index, name in
            // Parent hierarchy keeps identically named districts in different cities separate.
            parent.append(name.level.rawValue + ":" + name.identity)
            return (parent.joined(separator: "|"), name, names.prefix(index).map(\.title).joined(separator: " · "))
        }
    }
    /// Checked for every photo of a location-filtered scope. It walks the parent
    /// chain itself and stops at the first match, so the display titles and
    /// contexts of `paths` are never built here.
    func matchesSelection(_ id: String) -> Bool {
        var current: [String] = []
        var legacy: [String] = []
        for name in names {
            current.append(name.level.rawValue + ":" + name.identity)
            if current.joined(separator: "|") == id { return true }
            // Existing snapshots used the full returned names in selection IDs.
            legacy.append(name.level.rawValue + ":" + PlaceName.folded(name.name))
            if legacy.joined(separator: "|") == id { return true }
        }
        return false
    }
}

enum PlaceSearch {
    private static let cache: NSCache<NSString, NSString> = { let cache = NSCache<NSString, NSString>(); cache.countLimit = 4096; return cache }()
    static func normalize(_ value: String) -> String {
        if let cached = cache.object(forKey: value as NSString) { return cached as String }
        let latin = value.applyingTransform(.toLatin, reverse: false) ?? value
        let result = latin.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        cache.setObject(result as NSString, forKey: value as NSString)
        return result
    }
    static func matches(_ query: String, values: [String]) -> Bool {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        let terms = query.split(whereSeparator: \.isWhitespace).map { word -> String in
            var value = String(word)
            if value.count > 2, value.hasSuffix("省") || value.hasSuffix("市") || value.hasSuffix("区") { value.removeLast() }
            return normalize(value)
        }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return false }
        let candidates = values.map(normalize).filter { !$0.isEmpty }
        return terms.allSatisfy { term in
            candidates.contains { candidate in
                if candidate.contains(term) { return true }
                // Conservative typo tolerance for full words; short fragments stay literal.
                guard term.count >= 4, term.count <= 80, candidate.count <= 80 else { return false }
                let limit = term.count >= 8 ? 2 : 1
                guard abs(term.count - candidate.count) <= limit else { return false }
                return distance(term, candidate) <= limit
            }
        }
    }
    private static func distance(_ lhs: String, _ rhs: String) -> Int {
        let right = Array(rhs)
        var previous = Array(0...right.count)
        for (i, letter) in lhs.enumerated() {
            var row = [i + 1]
            for (j, other) in right.enumerated() {
                row.append(min(row[j] + 1, previous[j + 1] + 1, previous[j] + (letter == other ? 0 : 1)))
            }
            previous = row
        }
        return previous.last ?? 0
    }
}

struct PhotoPlaceScope: Codable, Equatable, Sendable {
    var query = ""
    var selectedID: String?
    var selectedName: String?
    var unknownOnly = false
    var includesUnknown = false
    var title: String { unknownOnly ? L("地点未识别") : selectedName ?? query }
    func contains(_ photo: PhotoItem) -> Bool {
        guard let place = photo.place, place.isIdentified else { return unknownOnly || includesUnknown }
        if unknownOnly { return false }
        if let selectedID { return place.matchesSelection(selectedID) }
        return PlaceSearch.matches(query, values: place.searchValues)
    }
}

struct PlaceSuggestion: Identifiable, Equatable, Sendable {
    var id: String
    var name: PlaceName
    var context: String
    var count: Int
    var filter: PhotoPlaceScope { PhotoPlaceScope(query: name.title, selectedID: id, selectedName: name.title) }

    static func make(photos: [PhotoItem], query: String, scope: PhotoScope, groups: [PhotoGroup]) -> [PlaceSuggestion] {
        var base = scope
        base.location = nil; base.place = nil
        let candidates = base.filtered(photos, groups: groups)
        return make(candidates: candidates, query: query, scope: base, groups: groups)
    }

    static func make(candidates: [PhotoItem], query: String, scope: PhotoScope, groups: [PhotoGroup]) -> [PlaceSuggestion] {
        var suggestions: [String: PlaceSuggestion] = [:]
        var members: [String: [PhotoItem]] = [:]
        for photo in candidates {
            guard let place = photo.place else { continue }
            for path in place.paths where path.name.level == .region || path.name.level == .city || path.name.level == .district || place.names.count == 1 {
                if suggestions[path.id] == nil {
                    suggestions[path.id] = PlaceSuggestion(id: path.id, name: path.name, context: path.context, count: 0)
                }
                suggestions[path.id]!.count += 1
                if scope.category.isGroup { members[path.id, default: []].append(photo) }
            }
        }
        // Use the production filter so a duplicate/similar group reduced to one photo is not overcounted.
        return suggestions.values.compactMap { suggestion in
            guard PlaceSearch.matches(query, values: suggestion.name.aliases + [suggestion.context]) else { return nil }
            var result = suggestion, filter = scope
            filter.location = nil; filter.place = suggestion.filter
            if scope.category.isGroup { result.count = filter.filtered(members[suggestion.id] ?? [], groups: groups).count }
            return result.count > 0 ? result : nil
        }.sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
    }
}

/// Immutable inputs captured on MainActor for off-main-thread location preview computation.
struct LocationScopePreviewInput: Sendable {
    var photos: [PhotoItem]
    var groups: [PhotoGroup]
    var source: LibrarySource
    var protection: PhotoProtection
    var origins: PhotoOriginIndex
    var places: PhotoPlaceIndex
    var contentIndex: PhotoContentIndex

    func summarize(baseScope: PhotoScope, draft: PhotoPlaceScope, hasFilter: Bool,
                   calendar: Calendar = .current) -> LocationScopePreviewSummary? {
        let catalog = PhotoCatalog(
            photos: photos, source: source, protection: protection,
            origins: origins, places: places, contentIndex: contentIndex
        )
        guard let items = catalog.activePhotos(checkCancellation: true) else { return nil }
        guard !Task.isCancelled else { return nil }
        var base = baseScope
        base.location = nil; base.place = nil
        let candidates = base.filtered(items, groups: groups, calendar: calendar)
        guard !Task.isCancelled else { return nil }
        let identified = candidates.reduce(0) { $0 + ($1.place?.isIdentified == true ? 1 : 0) }
        let hasPending = source == .system && places.hasPending(in: candidates)
        let suggestions = PlaceSuggestion.make(candidates: candidates, query: draft.query, scope: base, groups: groups)
        guard !Task.isCancelled else { return nil }
        let matchingCount: Int
        if !hasFilter {
            matchingCount = candidates.count
        } else if base.category.isGroup {
            var resultScope = base
            resultScope.place = draft
            matchingCount = resultScope.filtered(candidates, groups: groups, calendar: calendar).count
        } else {
            matchingCount = candidates.reduce(0) { $0 + (draft.contains($1) ? 1 : 0) }
        }
        return Task.isCancelled ? nil : LocationScopePreviewSummary(
            candidateCount: candidates.count,
            identifiedCount: identified,
            hasPendingPlaces: hasPending,
            suggestions: Array(suggestions.prefix(30)),
            matchingCount: matchingCount
        )
    }
}

struct LocationScopePreviewSummary: Equatable, Sendable {
    var candidateCount = 0
    var identifiedCount = 0
    var hasPendingPlaces = false
    var suggestions: [PlaceSuggestion] = []
    var matchingCount = 0
}

struct PhotoPlaceIndex: Codable, Equatable, Sendable {
    struct Record: Codable, Equatable, Sendable {
        var place: PhotoPlace
        var updatedAt: Date
        var version = 1
    }
    var records: [String: Record] = [:]
    /// Exact coordinates: do not silently assign a neighbouring district across an administrative boundary.
    static func coordinateKey(_ photo: PhotoItem) -> String? {
        guard let lat = photo.latitude, let lon = photo.longitude, lat.isFinite, lon.isFinite,
              abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        return String(lat == 0 ? 0 : lat) + "," + String(lon == 0 ? 0 : lon)
    }
    func applying(to photo: PhotoItem, source: LibrarySource) -> PhotoItem {
        // Nothing to enrich before the first lookup: formatting the coordinate
        // key costs more than the lookups below it.
        guard source == .system, !records.isEmpty else { return photo }
        var result = photo
        if let key = Self.coordinateKey(photo), let record = records[key], record.version == 1, record.place.isIdentified {
            // Keep a useful online result (including old selection paths), but don't hide local province/city coverage with an empty or country-only result.
            let onlineIsDetailed = record.place.names.contains { $0.level == .city || $0.level == .district }
            if onlineIsDetailed || photo.place?.isIdentified != true { result.place = record.place }
        }
        return result
    }
    mutating func record(_ place: PhotoPlace, for photo: PhotoItem) {
        guard let key = Self.coordinateKey(photo) else { return }
        records[key] = Record(place: place, updatedAt: Date())
    }
    mutating func retainOnly(_ photos: [PhotoItem]) {
        let keys = Set(photos.compactMap(Self.coordinateKey))
        records = records.filter { keys.contains($0.key) }
    }
    func pending(in photos: [PhotoItem], limit: Int = 20) -> [PhotoItem] {
        let grouped = Dictionary(grouping: photos.filter { Self.coordinateKey($0) != nil }, by: { Self.coordinateKey($0)! })
        return grouped.keys.filter {
            guard let record = records[$0], record.version == 1 else { return true }
            // A coordinate with no returned place must not block every later batch. Retry it after one day.
            return !record.place.isIdentified && Date().timeIntervalSince(record.updatedAt) >= 86400
        }
            .sorted { grouped[$0]!.count == grouped[$1]!.count ? $0 < $1 : grouped[$0]!.count > grouped[$1]!.count }
            .prefix(limit).compactMap { grouped[$0]?.first }
    }
    /// The same pending test as `pending(in:limit:)`, answered at the first
    /// coordinate instead of grouping and ranking the whole library.
    func hasPending(in photos: [PhotoItem]) -> Bool {
        for photo in photos {
            guard let key = Self.coordinateKey(photo) else { continue }
            guard let record = records[key], record.version == 1 else { return true }
            if !record.place.isIdentified && Date().timeIntervalSince(record.updatedAt) >= 86400 { return true }
        }
        return false
    }
}
