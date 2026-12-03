import XCTest
@testable import PhotoOrganize

final class LocalizationTests: XCTestCase {
    func testBothCatalogsHaveSameKeysAndPlaceholders() {
        XCTAssertGreaterThan(Localization.english.count, 200)
        XCTAssertEqual(Set(Localization.english.keys), Set(Localization.chinese.keys))
        for (key, value) in Localization.english {
            XCTAssertEqual(key.components(separatedBy: "%@").count, value.components(separatedBy: "%@").count, key)
            XCTAssertFalse(value.isEmpty)
        }
    }
    func testSystemFallbackAndExplicitPreference() {
        XCTAssertEqual(AppLanguage.resolved("system", preferred: ["zh-TW", "en"]), "zh-Hans")
        XCTAssertEqual(AppLanguage.resolved("system", preferred: ["fr-FR"]), "en")
        XCTAssertEqual(AppLanguage.resolved("en", preferred: ["zh-CN"]), "en")
        XCTAssertEqual(AppLanguage.resolved("zh-Hans", preferred: ["en"]), "zh-Hans")
    }
    func testInterpolationAndEnglishSingularPlural() {
        XCTAssertEqual(Localization.text("%@ 项照片", arguments: ["1"], language: "en"), "1 photo")
        XCTAssertEqual(Localization.text("处理 %@ 项演示样例", arguments: ["1"], language: "en"), "Remove 1 demo item")
        XCTAssertEqual(Localization.text("%@ 项照片", arguments: ["11"], language: "en"), "11 photos")
        XCTAssertEqual(Localization.text("符合条件 %@ 项", arguments: ["1"], language: "en"), "1 matching photo")
        XCTAssertEqual(Localization.text("%@ 项照片", arguments: ["2"], language: "zh-Hans"), "2 项照片")
        XCTAssertEqual(Localization.text("%@ 张%@照片", arguments: ["2", "similar"], language: "en"), "2 similar photos")
    }
    func testLegacySavedResultsTranslateWithoutMutatingSnapshot() throws {
        let message = "已从演示图库移除 2 项"
        XCTAssertEqual(Localization.stored(message, language: "en"), "Removed 2 items from the demo library")
        XCTAssertEqual(Localization.stored(message, language: "zh-Hans"), message)
        var session = OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(), photoIDs: ["a"])
        session.setDecision(.later, for: ["a"])
        let before = session.decisions
        _ = Localization.stored(message, language: "en")
        XCTAssertEqual(session.decisions, before)
    }
    func testUntrustedErrorTextIsNotTreatedAsAnotherPlaceholder() {
        let text = Localization.text("系统未能完成删除，待删选择已保留。\n%@", arguments: ["Error %@ %n"], language: "en")
        XCTAssertTrue(text.hasSuffix("Error %@ %n"))
    }
    func testCombinedAnalysisReasonAndBrand() {
        XCTAssertEqual(Localization.text("图甄，留下喜欢的。", language: "en"), "Keep what you love.")
        let reason = Localization.stored("已核对原始文件内容一致。建议保留已收藏的照片。", language: "en")
        XCTAssertTrue(reason.contains("Original file contents match."))
        XCTAssertTrue(reason.contains("favorite"))
        XCTAssertNil(reason.range(of: "[\\p{Han}]", options: .regularExpression))
    }

    func testSavedAreaNameCanBePresentedInEitherLanguage() throws {
        let area = GeographicScope(latitude: 30, longitude: 120)
        let restored = try JSONDecoder().decode(GeographicScope.self, from: JSONEncoder().encode(area))
        XCTAssertEqual(restored.name, "地图选定区域")
        XCTAssertEqual(Localization.stored(restored.name, language: "en"), "Selected area")
        XCTAssertEqual(Localization.stored(restored.name, language: "zh-Hans"), "地图选定区域")
    }
}
