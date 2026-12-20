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
    struct BoundingBox: Sendable {
        let minX: Double
        let minY: Double
        let maxX: Double
        let maxY: Double

        init?(_ array: [Double]) {
            guard array.count == 4 else { return nil }
            minX = array[0]; minY = array[1]; maxX = array[2]; maxY = array[3]
        }

        init?(ring: [Point]) {
            guard let first = ring.first else { return nil }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in ring.dropFirst() {
                if p.x < minX { minX = p.x } else if p.x > maxX { maxX = p.x }
                if p.y < minY { minY = p.y } else if p.y > maxY { maxY = p.y }
            }
            self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
        }

        @inline(__always)
        func contains(_ point: Point) -> Bool {
            point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
        }
    }

    enum Containment { case outside, inside, boundary }

    /// Horizontal Y-band edge index for static polygon rings so point-in-polygon queries
    /// only inspect edges whose vertical span can actually cross `point.y`.
    struct IndexedRing: Sendable {
        let points: [Point]
        let box: BoundingBox?
        private let bandCount: Int
        private let invBandHeight: Double
        private let bands: [[Int]]

        init(points: [Point]) {
            self.points = points
            let box = BoundingBox(ring: points)
            self.box = box
            let edgeCount = max(0, points.count - 1)
            guard edgeCount >= 48, let box, box.maxY > box.minY else {
                bandCount = 0
                invBandHeight = 0
                bands = []
                return
            }
            let count = min(64, max(8, edgeCount / 16))
            let span = box.maxY - box.minY
            let inv = Double(count) / span
            var buckets = Array(repeating: [Int](), count: count)
            let eps = 1e-10
            for i in 1..<points.count {
                let a = points[i - 1], b = points[i]
                let minY = a.y < b.y ? a.y : b.y
                let maxY = a.y > b.y ? a.y : b.y
                let low = max(0, min(count - 1, Int(floor((minY - eps - box.minY) * inv))))
                let high = max(0, min(count - 1, Int(floor((maxY + eps - box.minY) * inv))))
                for band in low...high { buckets[band].append(i) }
            }
            bandCount = count
            invBandHeight = inv
            bands = buckets
        }

        func contains(_ point: Point) -> Containment {
            guard points.count >= 4, let box, box.contains(point) else { return .outside }
            guard bandCount > 0 else { return Polygon.contains(point, ring: points) }
            let band = max(0, min(bandCount - 1, Int(floor((point.y - box.minY) * invBandHeight))))
            var inside = false
            let px = point.x, py = point.y
            let epsilon = 1e-10
            for i in bands[band] {
                let a = points[i - 1], b = points[i]
                let minY = a.y < b.y ? a.y : b.y
                let maxY = a.y > b.y ? a.y : b.y
                if py < minY - epsilon || py > maxY + epsilon { continue }
                let minX = a.x < b.x ? a.x : b.x
                let maxX = a.x > b.x ? a.x : b.x
                if px >= minX - epsilon && px <= maxX + epsilon {
                    let dx = b.x - a.x, dy = b.y - a.y
                    let cross = (px - a.x) * dy - (py - a.y) * dx
                    if abs(cross) <= epsilon * max(1, abs(dx) + abs(dy)) {
                        return .boundary
                    }
                }
                if (a.y > py) != (b.y > py) {
                    if px < minX {
                        inside.toggle()
                    } else if px <= maxX, px < (b.x - a.x) * (py - a.y) / (b.y - a.y) + a.x {
                        inside.toggle()
                    }
                }
            }
            return inside ? .inside : .outside
        }
    }

    struct Polygon: Decodable, Sendable {
        let bounds: [Double]
        let rings: [[Point]]
        private let box: BoundingBox?
        private let indexedRings: [IndexedRing]

        private enum CodingKeys: String, CodingKey { case bounds, rings }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            bounds = try container.decode([Double].self, forKey: .bounds)
            rings = try container.decode([[Point]].self, forKey: .rings)
            box = BoundingBox(bounds)
            indexedRings = rings.map(IndexedRing.init)
        }

        func contains(_ point: Point) -> Containment {
            guard let box, box.contains(point), let exterior = indexedRings.first else { return .outside }
            let outer = exterior.contains(point)
            guard outer == .inside else { return outer }
            for i in 1..<indexedRings.count {
                switch indexedRings[i].contains(point) {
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
            let count = ring.count
            guard count >= 4 else { return .outside }
            var inside = false
            let px = point.x
            let py = point.y
            let epsilon = 1e-10
            var a = ring[0]
            for i in 1..<count {
                let b = ring[i]
                // Fast vertical AABB reject eliminates >98% of edges before any division or cross product.
                let minY = a.y < b.y ? a.y : b.y
                let maxY = a.y > b.y ? a.y : b.y
                if py >= minY - epsilon && py <= maxY + epsilon {
                    let minX = a.x < b.x ? a.x : b.x
                    let maxX = a.x > b.x ? a.x : b.x
                    if px >= minX - epsilon && px <= maxX + epsilon {
                        let dx = b.x - a.x, dy = b.y - a.y
                        let cross = (px - a.x) * dy - (py - a.y) * dx
                        if abs(cross) <= epsilon * max(1, abs(dx) + abs(dy)) {
                            return .boundary
                        }
                    }
                    if (a.y > py) != (b.y > py) {
                        if px < minX {
                            inside.toggle()
                        } else if px <= maxX, px < (b.x - a.x) * (py - a.y) / (b.y - a.y) + a.x {
                            inside.toggle()
                        }
                    }
                }
                a = b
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
        private let box: BoundingBox?

        private enum CodingKeys: String, CodingKey { case id, name, englishName, provinceID, bounds, polygons }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            name = try container.decode(String.self, forKey: .name)
            englishName = try container.decode(String.self, forKey: .englishName)
            provinceID = try container.decode(String.self, forKey: .provinceID)
            bounds = try container.decode([Double].self, forKey: .bounds)
            polygons = try container.decode([Polygon].self, forKey: .polygons)
            box = BoundingBox(bounds)
        }

        func contains(_ point: Point) -> Containment {
            guard let box, box.contains(point) else { return .outside }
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
    /// 0.5° grid cells (~55 km) prune candidate polygons sharply while keeping index build instant.
    private static let gridCellDegrees: Double = 0.5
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

    @inline(__always)
    private static func cellKey(lon: Double, lat: Double) -> Int {
        let gx = Int(floor(lon / gridCellDegrees)) + 720
        let gy = Int(floor(lat / gridCellDegrees)) + 360
        return (gx << 16) | (gy & 0xFFFF)
    }

    private static func buildGrid(for areas: [Area]) -> [Int: [Int]] {
        var grid: [Int: [Int]] = [:]
        for (index, area) in areas.enumerated() {
            var seenCells = Set<Int>()
            let boxes = area.polygons.compactMap { BoundingBox($0.bounds) }
            let effectiveBoxes = boxes.isEmpty ? [BoundingBox(area.bounds)].compactMap { $0 } : boxes
            for box in effectiveBoxes {
                let minX = Int(floor(box.minX / gridCellDegrees)) + 720
                let minY = Int(floor(box.minY / gridCellDegrees)) + 360
                let maxX = Int(floor(box.maxX / gridCellDegrees)) + 720
                let maxY = Int(floor(box.maxY / gridCellDegrees)) + 360
                guard minX <= maxX, minY <= maxY else { continue }
                for gx in minX...maxX {
                    for gy in minY...maxY {
                        let key = (gx << 16) | (gy & 0xFFFF)
                        if seenCells.insert(key).inserted {
                            grid[key, default: []].append(index)
                        }
                    }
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
        var matchedRegion: Area?
        var matchedContainment: Containment = .outside
        for index in candidateRegions {
            let region = regions[index]
            let match = region.contains(point)
            guard match != .outside else { continue }
            // Ambiguous provincial borders are left unidentified. No nearest-city or bounding-box guessing.
            if matchedRegion != nil || match != .inside { return nil }
            matchedRegion = region
            matchedContainment = match
        }
        guard let region = matchedRegion, matchedContainment == .inside else { return nil }
        var names = [PlaceName(level: .country, name: "中国", englishName: "China"), region.placeName(.region)]
        if let cityIndices = cityGridByRegion[region.id]?[key], let regionCities = citiesByRegion[region.id] {
            var matchedCity: Area?
            var ambiguous = false
            for index in cityIndices {
                let city = regionCities[index]
                let match = city.contains(point)
                guard match != .outside else { continue }
                if matchedCity != nil || match != .inside { ambiguous = true; break }
                matchedCity = city
            }
            // A shared city boundary or incomplete city coverage safely falls back to the province.
            if !ambiguous, let city = matchedCity { names.append(city.placeName(.city)) }
        }
        return PhotoPlace(names: names, offlineVersion: version)
    }

    private struct CoordinateKey: Hashable {
        let latBits: UInt64
        let lonBits: UInt64
        @inline(__always)
        init(lat: Double, lon: Double) {
            latBits = (lat == 0 ? 0.0 : lat).bitPattern
            lonBits = (lon == 0 ? 0.0 : lon).bitPattern
        }
    }

    func applying(to photos: [PhotoItem]) -> [PhotoItem] {
        var results = photos
        var identified: [CoordinateKey: PhotoPlace] = [:]
        var unknown = Set<CoordinateKey>()
        for i in results.indices {
            if Task.isCancelled { break }
            let photo = results[i]
            guard let lat = photo.latitude, let lon = photo.longitude,
                  lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 else { continue }
            let key = CoordinateKey(lat: lat, lon: lon)
            if unknown.contains(key) { continue }
            if let cached = identified[key] { results[i].place = cached; continue }
            if let place = place(latitude: lat, longitude: lon) {
                identified[key] = place; results[i].place = place
            } else { unknown.insert(key) }
        }
        return results
    }
}
