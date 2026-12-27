#if canImport(UIKit) && !SWIFT_PACKAGE
import UIKit
import XCTest
@testable import PhotoOrganize

final class AppIconTests: XCTestCase {
    func testEveryPickerEntryResolvesToAnInstalledIcon() throws {
        let icons = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])
        let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
        let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: [String: Any]])
        XCTAssertEqual(primary["CFBundleIconName"] as? String, PixortIcon.beacon.rawValue)
        XCTAssertEqual(Set(alternates.keys), Set(PixortIcon.allCases.compactMap(\.alternateName)))
        XCTAssertEqual(alternates.count, 4)
        for entry in PixortIcon.allCases {
            XCTAssertEqual(PixortIcon(alternateName: entry.alternateName), entry)
            if let name = entry.alternateName {
                XCTAssertEqual(alternates[name]?["CFBundleIconName"] as? String, entry.id)
            }
        }
        XCTAssertNil(PixortIcon.beacon.alternateName)
        XCTAssertEqual(PixortIcon(alternateName: "RetiredIcon"), .beacon)
    }

    @MainActor func testEachIconHasDistinctLightAndDarkPreviews() throws {
        for icon in PixortIcon.allCases {
            let appearances = try [UIUserInterfaceStyle.light, .dark].map { style -> Data in
                let traits = UITraitCollection(userInterfaceStyle: style)
                let image = try XCTUnwrap(UIImage(named: icon.sample, in: .main, compatibleWith: traits))
                XCTAssertEqual(image.size.width, image.size.height)
                XCTAssertGreaterThanOrEqual(image.size.width * image.scale, 252 * 3)
                return try XCTUnwrap(image.pngData())
            }
            XCTAssertNotEqual(appearances[0], appearances[1], icon.id)
        }
    }

    @MainActor func testRefreshingSelectionReadsFromUIKitWithoutChangingTheInstalledIcon() {
        let original = UIApplication.shared.alternateIconName
        let icons = AppIconSelection()
        icons.refresh()
        XCTAssertEqual(icons.current, PixortIcon(alternateName: original))
        XCTAssertEqual(icons.supported, UIApplication.shared.supportsAlternateIcons)
        XCTAssertFalse(icons.changing)
        XCTAssertEqual(UIApplication.shared.alternateIconName, original)
    }
}
#endif
