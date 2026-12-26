import XCTest
#if !SWIFT_PACKAGE
import UIKit
#endif
@testable import PhotoOrganize

final class PhotoInfoTests: XCTestCase {
    #if !SWIFT_PACKAGE
    @MainActor func testEveryFieldUsesADistinctAvailableSystemSymbol() {
        XCTAssertNotNil(UIImage(systemName: PhotoInfoField.pickerSymbol))
        XCTAssertEqual(Set(PhotoInfoField.allCases.map(\.symbol)).count, PhotoInfoField.allCases.count)
        for field in PhotoInfoField.allCases {
            XCTAssertNotNil(UIImage(systemName: field.symbol), "\(field.rawValue) • \(field.symbol)")
        }
    }
    #endif

    private let wide = CameraMetadata(status: .identified, make: "Apple", model: "iPhone",
        details: CameraDetails(format: "HEIC", lens: "Wide", focalLength35mm: 24, iso: 100))
    private let tele = CameraMetadata(status: .identified, make: "Sony", model: "Alpha",
        details: CameraDetails(format: "JPEG", lens: "Tele", focalLength35mm: 85, iso: 800))

    private func input(_ photos: [PhotoItem], groups: [PhotoGroup] = []) -> SourceFiltersPreviewInput {
        SourceFiltersPreviewInput(photos: photos, groups: groups, source: .system, protection: PhotoProtection(),
            origins: PhotoOriginIndex(), places: PhotoPlaceIndex(), contentIndex: PhotoContentIndex())
    }

    /// Check the photos reached by tapping each group, independently of translated labels.
    private func members(_ field: PhotoInfoField, in input: SourceFiltersPreviewInput,
                         eligible: [PhotoItem], scope: PhotoScope = PhotoScope()) throws -> Set<Set<String>> {
        let summary = try XCTUnwrap(input.photoInfoSummary(draft: scope, field: field))
        XCTAssertEqual(summary.matchingCount, scope.filtered(eligible, groups: input.groups).count)
        XCTAssertEqual(Set(summary.options.map(\.id)).count, summary.options.count)
        var result = Set<Set<String>>()
        for option in summary.options {
            var selected = scope
            selected.toggle(option, for: field)
            let ids = Set(selected.filtered(eligible, groups: input.groups).map(\.id))
            XCTAssertEqual(ids.count, option.count, "\(field) • \(option.title)")
            if !ids.isEmpty {
                XCTAssertTrue(ids.contains(try XCTUnwrap(option.coverID)))
                result.insert(ids)
            }
        }
        return result
    }

    func testGroupsUseCachedCameraAndPlaceAndNeverShowProtectedCovers() throws {
        let photos = [
            PhotoItem(id: "protected", latitude: 30, longitude: 120, pixelWidth: 4000, pixelHeight: 3000),
            PhotoItem(id: "a", latitude: 30, longitude: 120, pixelWidth: 4000, pixelHeight: 3000),
            PhotoItem(id: "b", latitude: 31, longitude: 121, pixelWidth: 3000, pixelHeight: 4000),
            PhotoItem(id: "c", latitude: 31, longitude: 121, pixelWidth: 1000, pixelHeight: 1000)
        ]
        var library = input(photos)
        library.protection = PhotoProtection(records: [ProtectedPhoto(source: .system, photo: photos[0])])
        for p in photos {
            library.origins.record(p.id == "c" ? tele : wide, for: p, source: .system)
            let city = PlaceName(level: .city, name: p.latitude == 30 ? "杭州" : "上海")
            library.places.record(PhotoPlace(names: [city]), for: p)
        }
        let eligible = photos.dropFirst().map {
            library.places.applying(to: library.origins.applying(to: $0, source: .system), source: .system)
        }
        for field in PhotoInfoField.allCases {
            let expected: Set<Set<String>>
            switch field {
            case .place: expected = [["a"], ["b", "c"]]
            case .orientation: expected = [["a"], ["b"], ["c"]]
            default: expected = [["a", "b"], ["c"]]
            }
            XCTAssertEqual(try members(field, in: library, eligible: eligible), expected, field.rawValue)
        }
    }

    func testCombiningPlaceCameraAndAttributesSurvivesRestoreAndClearPreservesOtherFilters() throws {
        let shanghai = PhotoPlace(names: [PlaceName(level: .city, name: "上海")])
        let photos = [
            PhotoItem(id: "a", isFavorite: true, camera: wide, place: shanghai),
            PhotoItem(id: "b", isFavorite: true, camera: tele, place: shanghai),
            PhotoItem(id: "c", isFavorite: true, camera: wide)
        ]
        let library = input(photos)
        let original = PhotoScope(favoriteFilter: .only)
        var draft = original
        let places = try XCTUnwrap(library.photoInfoSummary(draft: draft, field: .place))
        draft.toggle(try XCTUnwrap(places.options.first { $0.count == 2 }), for: .place)
        XCTAssertEqual(draft.place?.selectedID, shanghai.paths.first?.id)
        let cameras = try XCTUnwrap(library.photoInfoSummary(draft: draft, field: .camera))
        draft.toggle(try XCTUnwrap(cameras.options.first { $0.id == wide.key }), for: .camera)
        XCTAssertEqual(draft.cameraKeys, [wide.key])
        let other = try XCTUnwrap(library.photoInfoSummary(draft: draft, field: .camera))
        XCTAssertEqual(other.matchingCount, 1)
        draft.toggle(try XCTUnwrap(other.options.first { $0.id == tele.key }), for: .camera)
        XCTAssertEqual(draft.filtered(photos, groups: []).map(\.id), ["a", "b"])
        let lenses = try XCTUnwrap(library.photoInfoSummary(draft: draft, field: .lens))
        draft.toggle(try XCTUnwrap(lenses.options.first { $0.coverID == "a" }), for: .lens)
        XCTAssertEqual(library.photoInfoSummary(draft: draft, field: .iso)?.matchingCount, 1)

        let plan = RoundPlanner.plan(photos: photos, groups: [], scope: draft, preset: .custom, handled: [], seed: 0)
        XCTAssertEqual(plan.photoIDs, ["a"])
        let session = OrganizeSession(source: .system, mode: .batch, scope: plan.scope, photoIDs: plan.photoIDs)
        let restored = try JSONDecoder().decode(OrganizeSession.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(restored.scope, draft)
        XCTAssertEqual(restored.photoIDs, ["a"])
        XCTAssertNil(try JSONDecoder().decode(PhotoScope.self, from: Data(#"{"category":"all"}"#.utf8)).infoKeys)
        draft.clearPhotoInfo()
        XCTAssertEqual(draft, original)
    }

    func testFilterSummaryShowsLocationAndCameraOnlyOnce() {
        let photo = PhotoItem(id: "a", camera: wide)
        var draft = PhotoScope(cameraKeys: [wide.key], place: PhotoPlaceScope(query: "上海"))
        XCTAssertEqual(draft.photoInfoSummary(example: photo, includingPlace: false), wide.title)
        XCTAssertTrue(draft.photoInfoSummary(example: photo).contains("上海"))
        XCTAssertNil(draft.sourceSummary)
        draft.favoriteFilter = .only
        XCTAssertEqual(draft.sourceSummary, draft.favoriteFilter?.title)
    }

    func testCustomPlaceQueryCanBeClearedWithoutLosingCamera() throws {
        let photos = [PhotoItem(id: "a", camera: wide, place: PhotoPlace(names: [PlaceName(level: .city, name: "杭州")])),
                      PhotoItem(id: "b", camera: wide)]
        var draft = PhotoScope(cameraKeys: [wide.key], place: PhotoPlaceScope(query: "上海", includesUnknown: true))
        let summary = try XCTUnwrap(input(photos).photoInfoSummary(draft: draft, field: .place))
        let selected = try XCTUnwrap(summary.options.first { $0.place == draft.place })
        XCTAssertEqual(selected.count, 1)
        XCTAssertEqual(selected.coverID, "b")
        XCTAssertTrue(summary.selection.contains("Apple iPhone"))
        draft.toggle(selected, for: .place)
        XCTAssertEqual(draft, PhotoScope(cameraKeys: [wide.key]))
    }

    func testDetailsNotReadAndEXIFMissingAreSeparateGroups() throws {
        let photos = [
            PhotoItem(id: "legacy", camera: CameraMetadata(status: .identified, make: "Apple", model: "iPhone")),
            PhotoItem(id: "offline", camera: CameraMetadata(status: .needsResource)),
            PhotoItem(id: "unread"),
            PhotoItem(id: "png", camera: CameraMetadata(status: .noMetadata, details: CameraDetails(format: "PNG")))
        ]
        let library = input(photos)
        XCTAssertEqual(try members(.camera, in: library, eligible: photos), [["legacy"], ["offline", "unread"], ["png"]])
        for field in [PhotoInfoField.format, .lens, .iso, .focalLength] {
            XCTAssertEqual(try members(field, in: library, eligible: photos), [["legacy", "offline", "unread"], ["png"]])
        }
    }

    func testPixelBucketsRespectExactMegapixelBoundaries() throws {
        let widths = [1999, 2000, 7999, 8000, 11999, 12000, 23999, 24000]
        let photos = widths.map { PhotoItem(id: String($0), pixelWidth: $0, pixelHeight: 1000) }
        XCTAssertEqual(try members(.pixels, in: input(photos), eligible: photos),
                       [["1999"], ["2000", "7999"], ["8000", "11999"], ["12000", "23999"], ["24000"]])
    }

    func testRegionFallbackCountsItsMorePreciselyLocatedPhotosToo() throws {
        let region = PlaceName(level: .region, name: "浙江省")
        let city = PlaceName(level: .city, name: "杭州市")
        let photos = [PhotoItem(id: "a", place: PhotoPlace(names: [region])),
                      PhotoItem(id: "b", place: PhotoPlace(names: [region, city])),
                      PhotoItem(id: "c")]
        XCTAssertEqual(try members(.place, in: input(photos), eligible: photos), [["a", "b"], ["b"], ["c"]])
    }

    func testReadingASelectedUnreadOriginalLeavesAZeroCountOptionToDeselect() throws {
        let photos = [PhotoItem(id: "a"), PhotoItem(id: "video", isVideo: true)]
        var library = input(photos)
        var scope = PhotoScope()
        let before = try XCTUnwrap(library.photoInfoSummary(draft: scope, field: .format))
        XCTAssertEqual(before.stillCount, 1)
        XCTAssertEqual(before.readCount, 0)
        let unread = try XCTUnwrap(before.options.first { $0.coverID == "a" })
        XCTAssertEqual(unread.count, 1)
        scope.toggle(unread, for: .format)
        library.origins.record(wide, for: photos[0], source: .system)
        let after = try XCTUnwrap(library.photoInfoSummary(draft: scope, field: .format))
        XCTAssertEqual(after.readCount, 1)
        XCTAssertEqual(after.matchingCount, 0)
        let remaining = try XCTUnwrap(after.options.first { $0.id == unread.id })
        XCTAssertEqual(remaining.count, 0)
        XCTAssertNil(remaining.coverID)
        scope.toggle(remaining, for: .format)
        XCTAssertEqual(scope, PhotoScope())
    }

    func testOverlappingGroupsCountOnceAndOnlyAfterRestrictions() throws {
        let photos = ["a", "b", "c", "d"].map { PhotoItem(id: $0, camera: $0 == "d" ? tele : wide) }
        let groups = [["a", "b"], ["b", "c"], ["c", "d"]].map {
            PhotoGroup(id: $0.joined(), kind: .similar, memberIDs: $0, suggestedKeepID: $0[0], reason: "test")
        }
        let library = input(photos, groups: groups)
        var draft = PhotoScope(category: .similar)
        XCTAssertEqual(try members(.format, in: library, eligible: photos, scope: draft), [["a", "b", "c"]])
        let formats = try XCTUnwrap(library.photoInfoSummary(draft: PhotoScope(), field: .format))
        for option in formats.options { draft.toggle(option, for: .format) }
        XCTAssertEqual(library.photoInfoSummary(draft: draft, field: .format)?.matchingCount, 4)
        for option in formats.options { draft.toggle(option, for: .format) }
        XCTAssertEqual(draft, PhotoScope(category: .similar))
    }

    func testReadScopeRetainsBoundariesThatDoNotNeedOriginals() throws {
        let photos = [PhotoItem(id: "a", pixelWidth: 4000, pixelHeight: 3000, camera: wide)]
        let library = input(photos)
        var draft = PhotoScope(startDate: Date(), albumIDs: ["album"], sourceTags: [.other],
                               place: PhotoPlaceScope(query: "上海"))
        for field in PhotoInfoField.allCases where field != .place {
            let summary = try XCTUnwrap(library.photoInfoSummary(draft: PhotoScope(), field: field))
            draft.toggle(try XCTUnwrap(summary.options.first), for: field)
        }
        let scan = draft.metadataScanScope
        XCTAssertNil(scan.cameraKeys)
        XCTAssertNil(scan.sourceTags)
        XCTAssertEqual(scan.infoKeys, draft.infoKeys?.filter { $0.key == .orientation || $0.key == .pixels })
        XCTAssertEqual(scan.place, draft.place)
        XCTAssertEqual(scan.startDate, draft.startDate)
        XCTAssertEqual(scan.albumIDs, draft.albumIDs)
    }
}
