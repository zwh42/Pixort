import XCTest
@testable import PhotoOrganize

final class OfflinePlaceTests: XCTestCase {
    func testBundledCoverageAndEveryProvincialCapital() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        XCTAssertEqual(lookup.regions.count, 34)
        XCTAssertEqual(lookup.cityCount, 354)
        let fixtures: [(String, Double, Double)] = [
            ("北京",39.9042,116.4074),("天津",39.0842,117.2009),("河北",38.0428,114.5149),
            ("山西",37.8706,112.5489),("内蒙古",40.8426,111.7492),("辽宁",41.8057,123.4315),
            ("吉林",43.8171,125.3235),("黑龙江",45.8038,126.5350),("上海",31.2304,121.4737),
            ("江苏",32.0603,118.7969),("浙江",30.2741,120.1551),("安徽",31.8206,117.2272),
            ("福建",26.0745,119.2965),("江西",28.6820,115.8579),("山东",36.6512,117.1201),
            ("河南",34.7466,113.6254),("湖北",30.5928,114.3055),("湖南",28.2282,112.9388),
            ("广东",23.1291,113.2644),("广西",22.8170,108.3669),("海南",20.0440,110.1983),
            ("重庆",29.5630,106.5516),("四川",30.5728,104.0668),("贵州",26.6470,106.6302),
            ("云南",25.0389,102.7183),("西藏",29.6525,91.1721),("陕西",34.3416,108.9398),
            ("甘肃",36.0611,103.8343),("青海",36.6171,101.7782),("宁夏",38.4872,106.2309),
            ("新疆",43.8256,87.6168),("香港",22.3193,114.1694),("澳门",22.1987,113.5439),
            ("台湾",25.0330,121.5654)
        ]
        for (name, lat, lon) in fixtures {
            let place = lookup.place(latitude: lat, longitude: lon)
            XCTAssertTrue(place?.names.first(where: { $0.level == .region })?.name.contains(name) == true, name)
            XCTAssertEqual(place?.offlineVersion, lookup.version, name)
        }
    }
    func testCitiesAndBilingualSearchWithoutNetworkOrSavedResults() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        for (city, en, lat, lon) in [("深圳", "shenzhen", 22.5333, 113.9304), ("杭州", "hangzhou", 30.2431, 120.15),
                                     ("苏州", "suzhou",31.2989,120.5853), ("成都", "chengdu",30.5728,104.0668)] {
            let result = try XCTUnwrap(lookup.place(latitude: lat, longitude: lon), city)
            XCTAssertTrue(result.names.contains { $0.level == .city && $0.name.contains(city) }, city)
            XCTAssertTrue(PlaceSearch.matches(en, values: result.searchValues), en)
            XCTAssertTrue(PlaceSearch.matches(city, values: result.searchValues), city)
        }
        let photo = PhotoItem(id: "fresh", latitude: 22.5333, longitude: 113.9304)
        let local = lookup.applying(to: [photo])[0]
        let effective = PhotoPlaceIndex().applying(to: local, source: .system)
        XCTAssertTrue(PhotoPlaceScope(query: "广东").contains(effective))
        XCTAssertTrue(PhotoPlaceScope(query: "shenzhen").contains(effective))
    }
    func testProvinceOnlyFallbackForDirectCountyAndNoOverseasGuessing() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        let county = try XCTUnwrap(lookup.place(latitude: 19.699, longitude: 110.359)) // Ding'an, Hainan
        XCTAssertEqual(county.names.last?.name, "海南省")
        XCTAssertNil(lookup.place(latitude: 35.676, longitude: 139.65))
        XCTAssertNil(lookup.place(latitude: 0, longitude: 0))
        XCTAssertNil(lookup.place(latitude: 20, longitude: 120))
        XCTAssertNil(lookup.place(latitude: .nan, longitude: 120))
        XCTAssertNil(lookup.place(latitude: 91, longitude: 120))
    }
    func testPolygonHolesEdgesAndDisjointIslands() throws {
        let data = Data(#"{"bounds":[0,0,10,10],"rings":[[[0,0],[10,0],[10,10],[0,10],[0,0]],[[2,2],[4,2],[4,4],[2,4],[2,2]]]}"#.utf8)
        let polygon = try JSONDecoder().decode(OfflinePlaceLookup.Polygon.self, from: data)
        XCTAssertEqual(polygon.contains(.init(x: 1, y: 1)), .inside)
        XCTAssertEqual(polygon.contains(.init(x: 3, y: 3)), .outside)
        XCTAssertEqual(polygon.contains(.init(x: 2, y: 3)), .boundary)
        XCTAssertEqual(polygon.contains(.init(x: 0, y: 0)), .boundary)
        XCTAssertEqual(polygon.contains(.init(x: 11, y: 1)), .outside)
        let areaData = Data(#"{"id":"a","name":"Test","englishName":"Test","provinceID":"a","bounds":[0,0,3,1],"polygons":[{"bounds":[0,0,1,1],"rings":[[[0,0],[1,0],[1,1],[0,1],[0,0]]]},{"bounds":[2,0,3,1],"rings":[[[2,0],[3,0],[3,1],[2,1],[2,0]]]}]}"#.utf8)
        let area = try JSONDecoder().decode(OfflinePlaceLookup.Area.self, from: areaData)
        XCTAssertEqual(area.contains(.init(x: 0.5, y: 0.5)), .inside)
        XCTAssertEqual(area.contains(.init(x: 2.5, y: 0.5)), .inside)
        XCTAssertEqual(area.contains(.init(x: 1.5, y: 0.5)), .outside)
    }
    func testOfflineResultIsNotMaskedByOnlineFailureAndDetailedCacheIsRetained() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        let photo = lookup.applying(to: [PhotoItem(id: "a", latitude: 22.5333, longitude: 113.9304)])[0]
        var index = PhotoPlaceIndex()
        index.record(PhotoPlace(names: []), for: photo)
        XCTAssertEqual(index.applying(to: photo, source: .system).place, photo.place)
        let online = PhotoPlace(names: [PlaceName(level: .region, name: "广东", englishName: "Guangdong"),
                                       PlaceName(level: .city, name: "深圳", englishName: "Shenzhen"),
                                       PlaceName(level: .district, name: "南山区", englishName: "Nanshan")])
        index.record(online, for: photo)
        XCTAssertEqual(index.applying(to: photo, source: .system).place, online)
        XCTAssertEqual(index.applying(to: photo, source: .demo).place, photo.place)
    }
    func testAmbiguousCityBoundaryFallsBackToProvinceAndProvinceEdgeStaysUnknown() throws {
        func box(_ id: String, _ minX: Double, _ maxX: Double) -> [String: Any] {
            ["id": id, "name": id, "englishName": id, "provinceID": "province",
             "bounds": [minX, 0, maxX, 10], "polygons": [["bounds": [minX, 0, maxX, 10],
             "rings": [[[minX, 0], [maxX, 0], [maxX, 10], [minX, 10], [minX, 0]]]]]]
        }
        let database: [String: Any] = ["schema": 1, "version": "test", "year": 2023,
                                       "regions": [box("province", 0, 10)], "cities": [box("west", 0, 5), box("east", 5, 10)]]
        let lookup = try OfflinePlaceLookup(data: JSONSerialization.data(withJSONObject: database))
        XCTAssertEqual(lookup.place(latitude: 5, longitude: 4)?.names.last?.name, "west")
        XCTAssertEqual(lookup.place(latitude: 5, longitude: 5)?.names.last?.name, "province")
        XCTAssertNil(lookup.place(latitude: 5, longitude: 0))
    }
    func testProvincesAppearInSuggestionsAndCounts() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        let photos = lookup.applying(to: [PhotoItem(id: "a", latitude: 22.5333, longitude: 113.9304),
                                         PhotoItem(id: "b", latitude: 23.1291, longitude: 113.2644)])
        let suggestions = PlaceSuggestion.make(photos: photos, query: "广东", scope: PhotoScope(), groups: [])
        XCTAssertEqual(suggestions.first(where: { $0.name.level == .region })?.count, 2)
    }
    func testOnlineAndOfflineNamesShareProvinceAndCityCounts() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        let local = lookup.applying(to: [PhotoItem(id: "local", latitude: 22.5333, longitude: 113.9304)])[0]
        let online = PhotoItem(id: "online", place: PhotoPlace(names: [PlaceName(level: .country, name: "中国", englishName: "China"),
            PlaceName(level: .region, name: "广东", englishName: "Guangdong"), PlaceName(level: .city, name: "深圳", englishName: "Shenzhen")]))
        let suggestions = PlaceSuggestion.make(photos: [local, online], query: "", scope: PhotoScope(), groups: [])
        XCTAssertEqual(suggestions.count, 2)
        XCTAssertTrue(suggestions.allSatisfy { $0.count == 2 })
        XCTAssertEqual(PhotoScope(place: PhotoPlaceScope(query: "广东省")).filtered([local, online], groups: []).count, 2)
        XCTAssertEqual(PhotoScope(place: PhotoPlaceScope(query: "深圳市")).filtered([local, online], groups: []).count, 2)
        let legacyID = "country:中国|region:广东省|city:深圳市"
        XCTAssertTrue(PhotoPlaceScope(selectedID: legacyID).contains(local))
    }
    func testTenThousandDistinctCoordinates() throws {
        let lookup = try XCTUnwrap(OfflinePlaceLookup.shared)
        let photos = (0..<10000).map { PhotoItem(id: String($0), latitude: 22.55 + Double($0 % 100) * 0.0001,
                                              longitude: 113.95 + Double($0 / 100) * 0.0001) }
        let start = Date()
        let results = lookup.applying(to: photos)
        XCTAssertEqual(results.filter { $0.place?.names.contains(where: { $0.name == "深圳市" }) == true }.count, 10000)
        print("OFFLINE_PLACE_10000_SECONDS: \(Date().timeIntervalSince(start))")
    }
}
