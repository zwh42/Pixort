import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import PhotoOrganize

final class CameraDetailsTests: XCTestCase {
    func testOriginalFormatAndEXIFWithoutCameraModel() throws {
        let exif: [String: Any] = [
            kCGImagePropertyExifLensModel as String: "  FE  24-70mm F2.8 GM ",
            kCGImagePropertyExifFocalLenIn35mmFilm as String: 50,
            kCGImagePropertyExifFocalLength as String: 33.3,
            kCGImagePropertyExifISOSpeedRatings as String: [640]
        ]
        for (type, format) in [(UTType.jpeg, "JPEG"), (.heic, "HEIC")] {
            let camera = try readImage(type: type, exif: exif)
            XCTAssertEqual(camera.key, CameraMetadata.unknownKey)
            XCTAssertEqual(camera.details, CameraDetails(format: format, lens: "FE 24-70mm F2.8 GM", focalLength35mm: 50, iso: 640))
            XCTAssertFalse(camera.needsDetailsRead)
        }
        let png = try readImage(type: .png, exif: [:])
        XCTAssertEqual(png.details, CameraDetails(format: "PNG"))
        XCTAssertFalse(png.needsDetailsRead)
        let failed = CameraMetadata.read(Data("bad".utf8))
        XCTAssertNil(failed.details)
        XCTAssertTrue(failed.needsDetailsRead)
    }

    func testUnsupportedOrInvalidTagsAreNeverGuessed() {
        let exif: [String: Any] = [
            kCGImagePropertyExifFocalLength as String: 12,
            kCGImagePropertyExifISOSpeedRatings as String: [65535],
            kCGImagePropertyExifLensModel as String: " \u{00} "
        ]
        func read(_ extra: [String: Any]) -> CameraDetails {
            CameraDetails.read(type: .tiff, properties: [
                kCGImagePropertyExifDictionary as String: exif.merging(extra) { $1 },
                kCGImagePropertyExifAuxDictionary as String: [kCGImagePropertyExifAuxLensModel as String: "Auxiliary lens"]
            ])
        }
        let expected = CameraDetails(format: "TIFF", lens: "Auxiliary lens")
        XCTAssertEqual(read([:]), expected)
        for invalid: Any in [0, -1, 2.5, "123", true, Double.nan, Double.infinity, UInt64.max] {
            XCTAssertEqual(read([kCGImagePropertyExifISOSpeed as String: invalid,
                                 kCGImagePropertyExifFocalLenIn35mmFilm as String: invalid]), expected)
        }
        XCTAssertEqual(read([kCGImagePropertyExifISOSpeed as String: 102400]).iso, 102400)
        XCTAssertEqual(read([kCGImagePropertyExifISOSpeedRatings as String: 250]).iso, 250)
    }

    func testLegacyModelSurvivesFailedUpgradeThenReusesNewDetails() throws {
        let legacy = #"{"cameras":{"system:p":{"version":1,"metadata":{"status":"identified","make":"Apple","model":"Phone"}}},"labels":{}}"#
        var index = try JSONDecoder().decode(PhotoOriginIndex.self, from: Data(legacy.utf8))
        var photo = PhotoItem(id: "p")
        XCTAssertEqual(index.camera(for: photo, source: .system)?.needsDetailsRead, true)
        index.record(CameraMetadata(status: .needsResource), for: photo, source: .system)
        XCTAssertEqual(index.camera(for: photo, source: .system)?.key, "camera:apple|phone")
        let camera = CameraMetadata(status: .identified, make: "Apple", model: "Phone",
                                    details: CameraDetails(format: "HEIC", lens: "Wide", focalLength35mm: 24, iso: 50))
        index.record(camera, for: photo, source: .system)
        index = try PropertyListDecoder().decode(PhotoOriginIndex.self, from: PropertyListEncoder().encode(index))
        XCTAssertEqual(index.camera(for: photo, source: .system), camera)
        XCTAssertNil(index.camera(for: photo, source: .demo))
        photo.modifiedAt = Date()
        XCTAssertNil(index.camera(for: photo, source: .system))
    }

    func testReadOrderExcludesVideosAndRotatesUnavailableOriginals() {
        let complete = PhotoItem(id: "complete", camera: CameraMetadata(status: .noMetadata, details: CameraDetails(format: "PNG")))
        let legacy = PhotoItem(id: "legacy", camera: CameraMetadata(status: .identified, model: "Example"))
        let local = PhotoItem(id: "local", isOriginalAvailableLocally: true)
        let remote = PhotoItem(id: "remote", isOriginalAvailableLocally: false)
        let video = PhotoItem(id: "video", isVideo: true)
        var index = PhotoOriginIndex()
        let failures = (0..<201).map { PhotoItem(id: "retry-\($0)") }
        for photo in failures { index.record(CameraMetadata(status: .needsResource), for: photo, source: .system) }
        let photos = failures.map { index.applying(to: $0, source: .system) }
        let batch = index.pendingCameraReads(in: photos + [video, complete, remote, legacy, local], source: .system)
        XCTAssertEqual(batch.count, 200)
        XCTAssertEqual(batch.prefix(3).map(\.id), ["local", "legacy", "remote"])
        XCTAssertTrue(batch.dropFirst(3).allSatisfy { $0.id.hasPrefix("retry-") })
        let retries = index.pendingCameraReads(in: photos, source: .system)
        for photo in retries { index.record(CameraMetadata(status: .failed), for: photo, source: .system) }
        let next = index.pendingCameraReads(in: photos, source: .system)
        XCTAssertEqual(next.first?.id, "retry-200")
    }

    private func readImage(type: UTType, exif: [String: Any]) throws -> CameraMetadata {
        let data = NSMutableData()
        let context = try XCTUnwrap(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), [kCGImagePropertyExifDictionary: exif] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return CameraMetadata.read(data as Data)
    }
}
