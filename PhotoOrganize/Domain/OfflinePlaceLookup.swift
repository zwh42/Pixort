import Foundation

/// A bundled administrative boundary lookup. No network, map framework or current-location access.
struct OfflinePlaceLookup: Sendable {
    struct Point: Decodable, Sendable {
        let x: Double
        let y: Double
        init(x: Double, y: Double) { self.x = x; self.y = y }
        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            x = try pair.decode(Double.self); y = try pair.decode(Double.self)
            guard pair.isAtEnd, x.isFinite, y.isFinite else {
                throw DecodingError.dataCorruptedError(in: pair, debugDescription: "Invalid coordinate")
            }
        }
    }
    enum Containment { case outside, inside, boundary }
    struct Polygon: Decodable, Sendable {
        let bounds: [Double]
        let rings: [[Point]]
        func contains(_ point: Point) -> Containment {
            guard Self.inBounds(point, bounds), let exterior = rings.first else { return .outside }
            let outer = Self.contains(point, ring: exterior)
            guard outer == .inside else { return outer }
            for hole in rings.dropFirst() {
                switch Self.contains(point, ring: hole) {
                case .inside: return .outside
                case .boundary: return .boundary
                case .outside: break
                }
            }
            return .inside
        }
        static func inBounds(_ point: Point, _ bounds: [Double]) -> Bool {
            bounds.count == 4 && point.x >= bounds[0] && point.x <= bounds[2] && point.y >= bounds[1] && point.y <= bounds[3]
        }
        static func contains(_ point: Point, ring: [Point]) -> Containment {
            guard ring.count >= 4 else { return .outside }
            var inside = false
            for i in 1..<ring.count {
                let a = ring[i - 1], b = ring[i]
                let dx = b.x - a.x, dy = b.y - a.y
                let cross = (point.x - a.x) * dy - (point.y - a.y) * dx
                let epsilon = 1e-10
                if abs(cross) <= epsilon * max(1, abs(dx) + abs(dy)),
                   point.x >= min(a.x, b.x) - epsilon, point.x <= max(a.x, b.x) + epsilon,
                   point.y >= min(a.y, b.y) - epsilon, point.y <= max(a.y, b.y) + epsilon { return .boundary }
                if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
                    inside.toggle()
                }
            }
            return inside ? .inside : .outside
        }
    }
    struct Area: Decodable, Sendable {
        let id: String
        let name: String
        let englishName: String
        let provinceID: String
        let bounds: [Double]
        let polygons: [Polygon]
        func contains(_ point: Point) -> Containment {
            guard Polygon.inBounds(point, bounds) else { return .outside }
            var result = Containment.outside
            for polygon in polygons {
                let match = polygon.contains(point)
                if match == .inside { return .inside }
                if match == .boundary { result = .boundary }
            }
            return result
        }
        func placeName(_ level: PlaceName.Level) -> PlaceName {
            PlaceName(level: level, name: name, englishName: englishName)
        }
    }
    private struct Database: Decodable {
        let schema: Int
        let version: String
        let year: Int
        let regions: [Area]
        let cities: [Area]
    }
    let version: String
    let year: Int
    let regions: [Area]
    private let citiesByRegion: [String: [Area]]
    private let regionGrid: [Int: [Int]]
    private let cityGridByRegion: [String: [Int: [Int]]]
    private static let gridCellDegrees: Double = 2.0
    var cityCount: Int { citiesByRegion.values.reduce(0) { $0 + $1.count } }

    static let shared: OfflinePlaceLookup? = {
        guard let url = Localization.resourceBundle.url(forResource: "offline-china-places", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? OfflinePlaceLookup(data: data)
    }()

    init(data: Data) throws {
        let database = try JSONDecoder().decode(Database.self, from: data)
        guard database.schema == 1, !database.regions.isEmpty,
              Set(database.regions.map(\.id)).count == database.regions.count,
              database.cities.allSatisfy({ city in database.regions.contains { $0.id == city.provinceID } }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        version = database.version; year = database.year; regions = database.regions
        let groupedCities = Dictionary(grouping: database.cities, by: \.provinceID)
        citiesByRegion = groupedCities
        regionGrid = Self.buildGrid(for: database.regions)
        cityGridByRegion = groupedCities.mapValues { Self.buildGrid(for: $0) }
    }

    private static func cellKey(lon: Double, lat: Double) -> Int {
        let gx = Int(floor(lon / gridCellDegrees)) + 180
        let gy = Int(floor(lat / gridCellDegrees)) + 90
        return (gx << 16) | (gy & 0xFFFF)
    }

    private static func buildGrid(for areas: [Area]) -> [Int: [Int]] {
        var grid: [Int: [Int]] = [:]
        for (index, area) in areas.enumerated() where area.bounds.count == 4 {
            let minX = Int(floor(area.bounds[0] / gridCellDegrees)) + 180
            let minY = Int(floor(area.bounds[1] / gridCellDegrees)) + 90
            let maxX = Int(floor(area.bounds[2] / gridCellDegrees)) + 180
            let maxY = Int(floor(area.bounds[3] / gridCellDegrees)) + 90
            guard minX <= maxX, minY <= maxY else { continue }
            for gx in minX...maxX {
                for gy in minY...maxY {
                    grid[(gx << 16) | (gy & 0xFFFF), default: []].append(index)
                }
            }
        }
        return grid
    }

    func place(latitude: Double, longitude: Double) -> PhotoPlace? {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        let point = Point(x: longitude, y: latitude)
        let key = Self.cellKey(lon: longitude, lat: latitude)
        guard let candidateRegions = regionGrid[key], !candidateRegions.isEmpty else { return nil }
        let regionMatches = candidateRegions.compactMap { index -> (Area, Containment)? in
            let region = regions[index]
            let match = region.contains(point)
            return match == .outside ? nil : (region, match)
        }
        // Ambiguous provincial borders are left unidentified. No nearest-city or bounding-box guessing.
        guard regionMatches.count == 1, let (region, containment) = regionMatches.first, containment == .inside else { return nil }
        var names = [PlaceName(level: .country, name: "中国", englishName: "China"), region.placeName(.region)]
        if let cityIndices = cityGridByRegion[region.id]?[key], let regionCities = citiesByRegion[region.id] {
            let cities = cityIndices.compactMap { index -> (Area, Containment)? in
                let city = regionCities[index]
                let match = city.contains(point)
                return match == .outside ? nil : (city, match)
            }
            // A shared city boundary or incomplete city coverage safely falls back to the province.
            if cities.count == 1, let (city, match) = cities.first, match == .inside { names.append(city.placeName(.city)) }
        }
        return PhotoPlace(names: names, offlineVersion: version)
    }

    func applying(to photos: [PhotoItem]) -> [PhotoItem] {
        var results = photos
        var identified: [String: PhotoPlace] = [:]
        var unknown: Set<String> = []
        for i in results.indices {
            if Task.isCancelled { break }
            let photo = results[i]
            guard let key = PhotoPlaceIndex.coordinateKey(photo), let lat = photo.latitude, let lon = photo.longitude,
                  !unknown.contains(key) else { continue }
            if let cached = identified[key] { results[i].place = cached; continue }
            if let place = place(latitude: lat, longitude: lon) {
                identified[key] = place; results[i].place = place
            } else { unknown.insert(key) }
        }
        return results
    }
}
