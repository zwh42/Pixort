import XCTest
@testable import PhotoOrganize

final class PlaceFilterTests: XCTestCase {
    private func place(city: String = "深圳", english: String = "Shenzhen", district: String = "南山区") -> PhotoPlace {
        PhotoPlace(names: [PlaceName(level: .country, name: "中国", englishName: "China"),
                           PlaceName(level: .city, name: city, englishName: english),
                           PlaceName(level: .district, name: district, englishName: "Nanshan")])
    }
    func testChineseEnglishPinyinPartialAndTypoSearch() {
        let names = place().searchValues
        for query in ["深圳", "南山区", "南山", "shenzhen", "SHENZHEN", "nanshan", "nan shan", "shenzhn", "深圳 南山", "ｓｈｅｎｚｈｅｎ"] {
            XCTAssertTrue(PlaceSearch.matches(query, values: names), query)
        }
        for query in ["北京", "shanghai", "！！！", "zhengzhou"] { XCTAssertFalse(PlaceSearch.matches(query, values: names), query) }
        XCTAssertTrue(PlaceSearch.matches("shanghai", values: ["上海市"]))
        XCTAssertTrue(PlaceSearch.matches("上海", values: ["Shanghai"]))
        XCTAssertTrue(PlaceSearch.matches("beijng", values: ["北京", "Beijing"]))
        XCTAssertTrue(PlaceSearch.matches("paris", values: ["巴黎", "Paris"]))
        XCTAssertTrue(PlaceSearch.matches("munchen", values: ["München"]))
    }
    func testTextAndUnknownFiltersIntersectWithOtherConditions() {
        let known = PhotoItem(id: "known", isFavorite: true, place: place())
        let other = PhotoItem(id: "other", isFavorite: true, place: place(city: "北京", english: "Beijing", district: "海淀区"))
        let unknown = PhotoItem(id: "unknown", latitude: 22.5, longitude: 113.9, isFavorite: true)
        let unfavored = PhotoItem(id: "unfavored", place: place())
        let photos = [known, other, unknown, unfavored]
        var scope = PhotoScope(favoriteFilter: .only, place: PhotoPlaceScope(query: "shenzhen"))
        XCTAssertEqual(scope.filtered(photos, groups: []).map(\.id), ["known"])
        scope.place?.includesUnknown = true
        XCTAssertEqual(scope.filtered(photos, groups: []).map(\.id), ["known", "unknown"])
        scope.place = PhotoPlaceScope(unknownOnly: true)
        XCTAssertEqual(scope.filtered(photos, groups: []).map(\.id), ["unknown"])
    }
    func testSuggestionsAreSortedDeduplicatedAndKeepParentHierarchy() {
        let photos = [PhotoItem(id: "1", place: place()), PhotoItem(id: "2", place: place()),
                      PhotoItem(id: "3", place: place(city: "鹤岗", english: "Hegang"))]
        let suggestions = PlaceSuggestion.make(photos: photos, query: "南山", scope: PhotoScope(), groups: [])
        XCTAssertEqual(suggestions.map(\.count), [2, 1])
        XCTAssertEqual(Set(suggestions.map(\.id)).count, 2)
        XCTAssertEqual(suggestions[0].filter.contains(photos[0]), true)
        XCTAssertFalse(suggestions[0].filter.contains(photos[2]))
    }
    func testSuggestionsRespectGroupsAndScope() {
        let photos = [PhotoItem(id: "1", isFavorite: true, place: place()), PhotoItem(id: "2", place: place(city: "上海", english: "Shanghai"))]
        let groups = [PhotoGroup(id: "g", kind: .duplicate, memberIDs: ["1", "2"], suggestedKeepID: "1", reason: "test")]
        XCTAssertTrue(PlaceSuggestion.make(photos: photos, query: "深圳", scope: PhotoScope(category: .duplicates), groups: groups).isEmpty)
        let favoriteSuggestions = PlaceSuggestion.make(photos: photos, query: "", scope: PhotoScope(favoriteFilter: .only), groups: [])
        XCTAssertTrue(favoriteSuggestions.allSatisfy { $0.count == 1 })
        XCTAssertFalse(favoriteSuggestions.contains { $0.name.name == "上海" })
    }
    func testDifferentChineseNamesWithSamePinyinRemainSeparateSuggestions() {
        let photos = [PhotoItem(id: "1", place: place(city: "苏州", english: "Suzhou")),
                      PhotoItem(id: "2", place: place(city: "宿州", english: "Suzhou"))]
        let suggestions = PlaceSuggestion.make(photos: photos, query: "suzhou", scope: PhotoScope(), groups: [])
            .filter { $0.name.level == .city }
        XCTAssertEqual(suggestions.count, 2)
        XCTAssertTrue(suggestions.allSatisfy { $0.count == 1 })
    }
    func testCacheFollowsCoordinatesAndNeverLeaksToDemo() throws {
        var index = PhotoPlaceIndex()
        var photo = PhotoItem(id: "1", latitude: 22.5, longitude: 113.9)
        index.record(place(), for: photo)
        index = try JSONDecoder().decode(PhotoPlaceIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(index.applying(to: photo, source: .system).place, place())
        XCTAssertNil(index.applying(to: photo, source: .demo).place)
        photo.longitude = 114
        XCTAssertNil(index.applying(to: photo, source: .system).place)
        photo.latitude = nil
        XCTAssertNil(index.applying(to: photo, source: .system).place)
        index.retainOnly([photo])
        XCTAssertTrue(index.records.isEmpty)
    }
    func testQueueDeduplicatesCoordinatesAndPrioritizesFrequentPlaces() {
        let photos = [PhotoItem(id: "1", latitude: 22, longitude: 113), PhotoItem(id: "2", latitude: 31, longitude: 121),
                      PhotoItem(id: "3", latitude: 31, longitude: 121), PhotoItem(id: "none"), PhotoItem(id: "invalid", latitude: 91, longitude: 0)]
        var index = PhotoPlaceIndex()
        XCTAssertEqual(index.pending(in: photos, limit: 1).first?.latitude, 31)
        index.record(place(), for: photos[1])
        XCTAssertEqual(index.pending(in: photos).map(\.id), ["1"])
        XCTAssertEqual(index.applying(to: photos[2], source: .system).place, place())
    }
    func testNoResultDoesNotStarveLaterCoordinatesAndCanRetry() throws {
        let first = PhotoItem(id: "1", latitude: 0, longitude: 0)
        let second = PhotoItem(id: "2", latitude: 31, longitude: 121)
        var index = PhotoPlaceIndex()
        index.record(PhotoPlace(names: []), for: first)
        XCTAssertEqual(index.pending(in: [first, second]).map(\.id), ["2"])
        let key = try XCTUnwrap(PhotoPlaceIndex.coordinateKey(first))
        index.records[key]?.updatedAt = Date().addingTimeInterval(-86401)
        XCTAssertEqual(index.pending(in: [first, second]).count, 2)
        XCTAssertTrue(PhotoPlaceScope(unknownOnly: true).contains(index.applying(to: first, source: .system)))
    }
    func testOldSnapshotsAndNewScopesRoundTrip() throws {
        let old = Data(#"{"source":"system","removedDemoIDs":[],"session":null}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(AppSnapshot.self, from: old).places)
        let scope = PhotoScope(place: PhotoPlaceScope(query: "上海", includesUnknown: true))
        XCTAssertEqual(try JSONDecoder().decode(PhotoScope.self, from: JSONEncoder().encode(scope)), scope)
        XCTAssertNil(try JSONDecoder().decode(PhotoScope.self, from: Data(#"{"category":"all"}"#.utf8)).place)
    }
    func testNewTextFilterTakesPrecedenceOverLegacyRadius() {
        let photo = PhotoItem(id: "1", latitude: 22.5, longitude: 113.9, place: place())
        let scope = PhotoScope(location: GeographicScope(latitude: 0, longitude: 0), place: PhotoPlaceScope(query: "深圳"))
        XCTAssertTrue(scope.contains(photo, groups: []))
    }

    func testLocationScopePreviewMatchesFilteredCountsAndSuggestions() throws {
        let p1 = PhotoItem(id: "1", isFavorite: true, place: place())
        let p2 = PhotoItem(id: "2", isFavorite: true, place: place())
        let p3 = PhotoItem(id: "3", isFavorite: true, place: place(city: "上海", english: "Shanghai", district: "黄浦区"))
        let p4 = PhotoItem(id: "4", latitude: 22.5, longitude: 113.9, isFavorite: true)
        let protectedPhoto = PhotoItem(id: "5", isFavorite: true, place: place())
        var protection = PhotoProtection()
        var session: OrganizeSession? = nil
        var queue = PendingReviewQueue()
        protection.protect(protectedPhoto, source: .system, session: &session, queue: &queue)
        let groups = [
            PhotoGroup(id: "g1", kind: .duplicate, memberIDs: ["1", "2"], suggestedKeepID: "1", reason: "test"),
            PhotoGroup(id: "g2", kind: .duplicate, memberIDs: ["1", "3"], suggestedKeepID: "1", reason: "test")
        ]
        let input = LocationScopePreviewInput(
            photos: [p1, p2, p3, p4, protectedPhoto],
            groups: groups,
            source: .system,
            protection: protection,
            origins: PhotoOriginIndex(),
            places: PhotoPlaceIndex(),
            contentIndex: PhotoContentIndex()
        )
        let unProtected = [p1, p2, p3, p4]

        for category in [PhotoCategory.all, .duplicates] {
            let baseScope = PhotoScope(category: category, favoriteFilter: .only)
            let drafts: [(PhotoPlaceScope, Bool)] = [
                (PhotoPlaceScope(), false),
                (PhotoPlaceScope(query: "深圳"), true),
                (PhotoPlaceScope(query: "深圳", includesUnknown: true), true),
                (PhotoPlaceScope(unknownOnly: true), true),
                (PhotoPlaceScope(query: "上海"), true)
            ]
            for (draft, hasFilter) in drafts {
                let summary = try XCTUnwrap(input.summarize(baseScope: baseScope, draft: draft, hasFilter: hasFilter))
                let expectedCandidates = baseScope.filtered(unProtected, groups: groups)
                let expectedSuggestions = PlaceSuggestion.make(photos: unProtected, query: draft.query, scope: baseScope, groups: groups)
                var resultScope = baseScope
                resultScope.place = hasFilter ? draft : nil
                let expectedMatch = resultScope.filtered(unProtected, groups: groups).count
                XCTAssertEqual(summary.candidateCount, expectedCandidates.count, "\(category)")
                XCTAssertEqual(summary.identifiedCount, expectedCandidates.filter { $0.place?.isIdentified == true }.count)
                XCTAssertEqual(summary.suggestions, Array(expectedSuggestions.prefix(30)))
                XCTAssertEqual(summary.matchingCount, expectedMatch, "\(category) \(draft)")
                XCTAssertEqual(summary.hasPendingPlaces, !PhotoPlaceIndex().pending(in: expectedCandidates, limit: 1).isEmpty)
            }
        }
    }
    #if !SWIFT_PACKAGE
    @MainActor func testOptInApplePlaceService() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["KACHA_GEOCODER_SMOKE"] == "1", "Opt-in network smoke test using public coordinates, no personal photos")
        let resolver = PhotoPlaceResolver()
        for (lat, lon, zh, en) in [(22.5333, 113.9304, "深圳", "shenzhen"), (31.2304, 121.4737, "上海", "shanghai"), (39.9042, 116.4074, "北京", "beijing")] {
            let result = try await resolver.resolve(PhotoItem(id: "fixture", latitude: lat, longitude: lon))
            XCTAssertTrue(PlaceSearch.matches(zh, values: result.searchValues), zh)
            XCTAssertTrue(PlaceSearch.matches(en, values: result.searchValues), en)
            XCTAssertTrue(result.names.contains { $0.englishName != nil })
            if zh == "深圳" { print("PUBLIC_DISTRICT_AVAILABLE: \(result.names.contains { $0.level == .district })") }
            print("PUBLIC_PLACE_FIXTURE: \(result.names.map { $0.name + "/" + ($0.englishName ?? "") }.joined(separator: ", "))")
        }
    }
    #endif

    func testPlaceSelectionMatchesCurrentAndLegacyPathsWithoutBuildingTitles() {
        let place = PhotoPlace(names: [
            PlaceName(level: .country, name: "中国", englishName: "China"),
            PlaceName(level: .region, name: "广西壮族自治区", englishName: "Guangxi Zhuang Autonomous Region"),
            PlaceName(level: .city, name: "南宁市", englishName: "Nanning"),
            PlaceName(level: .district, name: "青秀区", englishName: "Qingxiu")
        ])
        let ids = place.paths.map(\.id)
        XCTAssertEqual(ids, ["country:中国", "country:中国|region:广西", "country:中国|region:广西|city:南宁", "country:中国|region:广西|city:南宁|district:青秀区"])
        for id in ids { XCTAssertTrue(place.matchesSelection(id), id) }
        // Snapshots written before identity folding stored the full returned names.
        let levels = [("country", "中国"), ("region", "广西壮族自治区"), ("city", "南宁市"), ("district", "青秀区")]
        for length in 1...4 {
            let legacy = levels.prefix(length).map { $0.0 + ":" + $0.1 }.joined(separator: "|")
            XCTAssertTrue(place.matchesSelection(legacy), legacy)
        }
        XCTAssertFalse(place.matchesSelection("country:China"))
        XCTAssertFalse(place.matchesSelection("country:日本"))
    }

    func testPendingPlaceCheckAgreesWithTheRankedBatchWithoutRankingEverything() {
        var index = PhotoPlaceIndex()
        let a = PhotoItem(id: "a", latitude: 22.5, longitude: 113.9), c = PhotoItem(id: "c", latitude: 31.2, longitude: 121.4)
        let b = PhotoItem(id: "b")
        XCTAssertTrue(index.hasPending(in: [b, c, a]))
        XCTAssertEqual(index.pending(in: [b, c, a]).map(\.id), ["a", "c"])
        index.record(PhotoPlace(names: []), for: a)
        XCTAssertFalse(index.hasPending(in: [a, b]), "A coordinate with no place is not retried for a day")
        XCTAssertEqual(index.pending(in: [a, b], limit: 1), [])
        index.record(PhotoPlace(names: [PlaceName(level: .city, name: "上海", englishName: "Shanghai")]), for: c)
        XCTAssertFalse(index.hasPending(in: [a, b, c]))
        // A day later the coordinate without a place is offered again; the identified one is not.
        index.records[PhotoPlaceIndex.coordinateKey(a)!]?.updatedAt = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(index.hasPending(in: [a, b, c]))
        XCTAssertEqual(index.pending(in: [a, b, c]).map(\.id), ["a"])
    }
}
