import XCTest
import UIKit
import Vision

final class KachaFlowTests: XCTestCase {
    private func validationApplication() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PIXORT_PERFORMANCE_VALIDATION"] = "1"
        app.launchEnvironment["PIXORT_VALIDATION_STATE"] = "ui-\(UUID().uuidString).json"
        return app
    }

    /// Physical system-library UI passes use only the owned fixture manifest.
    /// The ordinary simulator path keeps its dedicated sample library.
    private func configureControlledLibrary(_ app: XCUIApplication) throws {
        #if !targetEnvironment(simulator)
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_PHYSICAL_UI_FIXTURES"] == "1",
                          "Physical system-library UI tests require an explicit owned-fixture scope")
        let raw = try XCTUnwrap(ProcessInfo.processInfo.environment["PIXORT_OWNED_FIXTURE_IDS"])
        let data = try XCTUnwrap(raw.data(using: .utf8))
        let ids = try JSONDecoder().decode([String].self, from: data)
        XCTAssertEqual(ids.count, 6)
        guard ids.count == 6 else { throw XCTSkip("Exactly six owned physical fixtures are required") }
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchEnvironment["PIXORT_DEVICE_LIBRARY_FIXTURE_IDS"] = raw
        #endif
    }

    func testPhotoInfoAndContentBuildSingleSwipePool() {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            let english = language == "en"
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language,
                                   "-kacha.appearance", english ? "dark" : "light"]
            app.launch()
            openSortingTools(app)
            XCTAssertTrue(app.staticTexts[english ? "Choose photos to sort" : "选择整理范围"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["scope.start"].label, english ? "Start sorting" : "开始整理")
            attachDesignScreenshot("Advanced-\(language)")
            press(app.buttons["scope.info"], app: app)
            let count = app.staticTexts["info.count"]
            let place = app.buttons["info.option.place.country:中国|city:上海"]
            XCTAssertTrue(place.waitForExistence(timeout: 5))
            XCTAssertTrue(place.label.contains(english ? "Shanghai" : "上海"))
            attachDesignScreenshot("PhotoInfo-places-\(language)")
            press(place, app: app)
            XCTAssertTrue(count.wait(for: \.label, toEqual: english ? "2 matching photos" : "符合条件 2 项", timeout: 5))
            press(app.buttons["info.field.camera"], app: app)
            let sony = app.buttons["info.option.camera.camera:sony|ilce-7m4"]
            press(sony, app: app)
            XCTAssertTrue(count.wait(for: \.label, toEqual: english ? "1 matching photo" : "符合条件 1 项", timeout: 5))
            XCTAssertTrue(sony.isSelected)
            attachDesignScreenshot("PhotoInfo-camera-\(language)")
            XCTAssertFalse(app.buttons["info.batch"].exists)
            XCTAssertFalse(app.buttons["info.swipe"].exists)
            press(app.buttons["info.apply"], app: app)
            let scopeCount = app.staticTexts["scope.photoCount"]
            XCTAssertTrue(scopeCount.wait(for: \.label, toEqual: english ? "1 photo" : "1 项照片", timeout: 5))
            press(app.buttons["scope.info"], app: app)
            press(app.buttons["info.field.format"], app: app)
            press(app.buttons["info.option.format.format:JPEG"], app: app)
            press(app.buttons["info.apply"], app: app)
            XCTAssertTrue(app.buttons["scope.info"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["scope.info"].label.contains("JPEG"))
            // Only demo-8 is food shot in Shanghai on the Sony. Nature gives no matches.
            press(app.buttons["scope.contentTypes"], app: app)
            press(app.buttons["category.nature"], app: app)
            XCTAssertTrue(scopeCount.wait(for: \.label, toEqual: english ? "0 photos" : "0 项照片", timeout: 5))
            XCTAssertFalse(app.buttons["scope.start"].isEnabled)
            press(app.buttons["category.food"], app: app)
            XCTAssertTrue(scopeCount.wait(for: \.label, toEqual: english ? "1 photo" : "1 项照片", timeout: 5))
            attachDesignScreenshot("PhotoInfo-scope-\(language)")
            press(app.buttons["scope.start"], app: app)
            let progress = app.staticTexts["workspace.progress"]
            XCTAssertTrue(progress.wait(for: \.label, toEqual: english ? "Seen 0 / 1" : "已看 0 / 1", timeout: 5))
            let card = app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["home.tools"].isHittable)
            XCTAssertFalse(app.segmentedControls["workspace.mode"].exists)
            card.swipeRight()
            XCTAssertTrue(app.buttons["workspace.finish"].waitForExistence(timeout: 5))
            XCTAssertFalse(card.exists, "A completed filter must not fall through to the rest of the library")
            press(app.buttons["home.undoLast"], app: app)
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            card.swipeLeft()
            press(app.buttons["workspace.finish"], app: app)
            XCTAssertTrue(app.buttons["review.preview.demo-8"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.preview.")).count, 1)
            app.terminate()
        }
    }

    func testEditingScopeThenGoingBackPreservesOriginalPool() {
        let app = launch()
        XCTAssertFalse(app.buttons["home.batch"].exists)
        XCTAssertFalse(app.buttons["home.swipe"].exists)
        press(app.buttons["category.screenshots"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["home.keep"], app: app)
        let progress = app.staticTexts["workspace.progress"]
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "Seen 1 / 2", timeout: 5))
        openSortingTools(app)
        XCTAssertEqual(app.buttons["scope.start"].label, "Continue swiping")
        XCTAssertEqual(app.staticTexts["scope.photoCount"].label, "1 photo")
        press(app.buttons["category.all"], app: app)
        XCTAssertTrue(app.staticTexts["scope.photoCount"].wait(for: \.label, toEqual: "12 photos", timeout: 5))
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "Seen 1 / 2", timeout: 5))
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["workspace.finish"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-10"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.preview.demo-11"].exists)
        XCTAssertFalse(app.buttons["review.preview.demo-2"].exists)
    }

    func testSwitchingPoolsKeepsPreviousDeletionOutOfNewReview() {
        let app = launch(language: "zh-Hans")
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["home.mark"], app: app) // demo-2
        openSortingTools(app)
        press(app.buttons["category.duplicates"], app: app)
        // Both duplicates match, but demo-2 already awaits review in the earlier pool.
        XCTAssertTrue(app.staticTexts["scope.photoCount"].wait(for: \.label, toEqual: "1 项照片", timeout: 5))
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["开始新一组"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].wait(for: \.label, toEqual: "已看 0 / 1", timeout: 5))
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["workspace.finish"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.preview.demo-2"].exists)
        XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "已选 1 项")
        press(app.buttons["review.keepSelected"], app: app)
        press(app.buttons["review.done"], app: app)
        openSortingTools(app)
        press(app.buttons["home.pending"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.select.demo-2"].isSelected)
        XCTAssertFalse(app.buttons["review.commit"].isEnabled)
    }

    func testPhotoInfoLargeTextAndCancelPreserveScope() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "en", "-kacha.appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        openSortingTools(app)
        press(app.buttons["scope.info"], app: app)
        press(app.buttons["info.fieldMenu"], app: app)
        press(app.buttons["Orientation"], app: app)
        attachDesignScreenshot("PhotoInfo-large")
        press(app.buttons["info.option.orientation.portrait"], app: app)
        XCTAssertTrue(app.staticTexts["info.count"].wait(for: \.label, toEqual: "9 matching photos", timeout: 5))
        press(app.buttons["info.apply"], app: app)
        press(app.buttons["scope.info"], app: app)
        press(app.buttons["info.reset"], app: app)
        press(app.buttons["Cancel"], app: app)
        XCTAssertTrue(app.staticTexts["scope.photoCount"].wait(for: \.label, toEqual: "9 photos", timeout: 5))
        app.terminate()
    }

    func testContentAndScreenshotCategoriesChooseOnlyTheirPhotosInBothLanguages() {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launchArguments = ["--reset-demo", "-kacha.language", language]
            app.launch()
            openSortingTools(app)
            let screenshot = app.buttons["category.screenshots"]
            press(screenshot, app: app)
            XCTAssertTrue(screenshot.isSelected)
            XCTAssertTrue(screenshot.label.contains("2"))
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.staticTexts["workspace.progress"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 2"))
            app.terminate()

            // A fresh isolated fixture exercises the independent content selector.
            app.launchArguments = ["--reset-demo", "-kacha.language", language]
            app.launch()
            openSortingTools(app)
            let content = app.buttons["scope.contentTypes"]
            press(content, app: app)
            let people = app.buttons["category.people"]
            revealInScope(people, app: app)
            XCTAssertTrue(people.waitForExistence(timeout: 5))
            XCTAssertTrue(people.label.contains(language == "en" ? "People detected" : "有人物"))
            press(people, app: app)
            XCTAssertTrue(people.isSelected)
            XCTAssertTrue(people.label.contains("3"))
            attachDesignScreenshot("Content-categories-\(language)")
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.staticTexts["workspace.progress"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 3"))
            app.terminate()
            app.launchArguments = ["-kacha.language", language]
            app.launch()
            openSortingTools(app)
            press(app.buttons["home.resume"], app: app)
            XCTAssertTrue(app.staticTexts["workspace.progress"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 3"))
            app.terminate()
        }
    }

    private func openSortingTools(_ app: XCUIApplication) {
        press(app.buttons["home.tools"], app: app)
    }

    func testSameDayAndContactPrintPreviewsLeaveDecisionsUntouched() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        press(app.buttons["home.day"], app: app)
        press(app.buttons["day.done"], app: app)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
        XCTAssertEqual(app.staticTexts["home.captureDate"].label, "2026年8月15日")
        press(app.buttons["home.taskMenu"], app: app)
        press(app.buttons["排除收藏"], app: app)
        let progress = app.staticTexts["workspace.progress"]
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "已看 0 / 10", timeout: 6))
        press(app.buttons["home.keep"], app: app)
        XCTAssertEqual(progress.label, "已看 1 / 10")
        XCTAssertEqual(app.staticTexts["home.captureDate"].label, "2026年8月13日")
        XCTAssertFalse(app.buttons["home.preview.demo-3"].exists, "The favorite is outside this round")
        if app.frame.height >= 840 {
            press(app.buttons["home.preview.demo-4"], app: app)
            XCTAssertTrue(app.navigationBars["查看照片"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["detail.protect"].exists)
            XCTAssertFalse(app.buttons["detail.defer"].exists)
            press(app.buttons["完成"], app: app)
            XCTAssertEqual(progress.label, "已看 1 / 10")
        }
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertEqual(progress.label, "已看 0 / 10")
        XCTAssertEqual(app.staticTexts["home.captureDate"].label, "2026年8月15日")
    }

    func testContactSheetCanDeselectFavoritesWithoutLosingOtherPicks() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "en", "-kacha.appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        for _ in 0..<3 { press(app.buttons["home.mark"], app: app) }
        press(app.buttons["home.done"], app: app)
        let count = app.staticTexts["review.selectionCount"]
        XCTAssertTrue(count.wait(for: \.label, toEqual: "3 selected items", timeout: 6))
        XCTAssertTrue(app.buttons["review.select.demo-1"].isSelected)
        let entireGroup = app.staticTexts["review.entireGroup.demo-1"]
        XCTAssertTrue(entireGroup.waitForExistence(timeout: 5))
        XCTAssertTrue(entireGroup.label.contains("marked for deletion"))
        XCTAssertEqual(app.buttons["review.related.demo-1"].label, "Compare")
        press(app.buttons["review.related.demo-1"], app: app)
        XCTAssertTrue(app.staticTexts["media.facts.demo-2"].waitForExistence(timeout: 5))
        press(app.buttons["Done"], app: app)
        XCTAssertEqual(count.label, "3 selected items", "Comparison must never change a selection")
        press(app.buttons["review.commit"], app: app)
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Favorites in this selection")).firstMatch.exists)
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "You selected every photo in 1 group.")).firstMatch.exists)
        press(app.alerts.buttons["Cancel"], app: app)
        press(app.buttons["review.deselectFavorites"], app: app)
        XCTAssertTrue(entireGroup.waitForNonExistence(timeout: 4))
        XCTAssertEqual(count.label, "2 selected items")
        XCTAssertEqual(app.buttons["review.related.demo-1"].label, "Compare")
        XCTAssertFalse(app.buttons["review.select.demo-1"].isSelected)
        XCTAssertTrue(app.buttons["review.select.demo-2"].isSelected)
        press(app.buttons["review.layout"], app: app)
        XCTAssertFalse(app.buttons["review.select.demo-1"].isSelected)
        XCTAssertTrue(app.buttons["review.select.demo-2"].isSelected)
        XCTAssertEqual(count.label, "2 selected items")
        press(app.buttons["review.selectAll"], app: app)
        XCTAssertTrue(app.buttons["review.deselectFavorites"].exists)
    }

    func testDateShortcutIsADraftUntilApplied() {
        let app = launch(language: "zh-Hans")
        let count = app.staticTexts["scope.photoCount"]
        press(app.buttons["scope.dates"], app: app)
        let shortcut = app.buttons["dates.lastYear"]
        press(shortcut, app: app)
        XCTAssertTrue(shortcut.isSelected)
        press(app.buttons["dates.cancel"], app: app)
        XCTAssertEqual(count.label, "12 项照片")
        XCTAssertFalse(app.buttons["scope.clear"].exists)
        press(app.buttons["scope.dates"], app: app)
        press(shortcut, app: app)
        press(app.buttons["dates.apply"], app: app)
        XCTAssertTrue(app.buttons["scope.dates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["scope.dates"].label.contains(String(Calendar.current.component(.year, from: Date()) - 1)))
        press(app.buttons["scope.dates"], app: app)
        press(app.buttons["dates.reset"], app: app)
        XCTAssertTrue(count.wait(for: \.label, toEqual: "12 项照片", timeout: 5))
    }

    func testOldestFirstDetailViewerAndBacktrack() {
        let app = launch(language: "zh-Hans")
        press(app.buttons["scope.order"], app: app)
        press(app.buttons["从旧到新"], app: app)
        press(app.buttons["scope.start"], app: app)
        let date = app.staticTexts["home.captureDate"]
        let progress = app.staticTexts["workspace.progress"]
        XCTAssertTrue(date.wait(for: \.label, toEqual: "2026年7月31日", timeout: 5))
        press(app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch, app: app)
        press(app.buttons["detail.fullScreen"], app: app)
        let zoom = app.buttons["detail.fullScreenZoom"]
        XCTAssertTrue(zoom.wait(for: \.label, toEqual: "放大照片", timeout: 5))
        press(zoom, app: app)
        XCTAssertEqual(zoom.label, "还原大小")
        press(zoom, app: app)
        XCTAssertEqual(zoom.label, "放大照片")
        press(app.buttons["detail.closeFullScreen"], app: app)
        press(app.buttons["detail.defer"], app: app)
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "已看 1 / 12", timeout: 5))
        XCTAssertEqual(date.label, "2026年8月5日")
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "已看 0 / 12", timeout: 5))
        XCTAssertEqual(date.label, "2026年7月31日")
    }

    func testMenuOpensOnlyUnfiledPhotosAndSwitchingRoundRequiresConfirmation() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "en"]
        app.launch()
        press(app.buttons["home.taskMenu"], app: app)
        press(app.buttons["Not in an album"], app: app)
        let progress = app.staticTexts["workspace.progress"]
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "Seen 0 / 2", timeout: 5))
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.pool"], app: app)
        press(app.collectionViews.buttons["Screenshots"], app: app)
        press(app.buttons["Cancel"], app: app)
        XCTAssertEqual(progress.label, "Seen 1 / 2")
        press(app.buttons["home.done"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-11"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.preview.demo-10"].exists)
    }

    func testScopedQuickMenuKeepsProgressWhenPracticing() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        openSortingTools(app)
        press(app.buttons["scope.start"], app: app)
        let progress = app.staticTexts["workspace.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        let original = progress.label
        press(app.buttons["home.pool"], app: app)
        press(app.buttons["用样片练习"], app: app)
        for _ in 0..<3 { press(app.buttons["practice.next"], app: app) }
        press(app.buttons["practice.done"], app: app)
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, original)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
    }

    func testPracticeAndRoundHighlights() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        press(app.buttons["home.taskMenu"], app: app)
        press(app.buttons["用样片练习"], app: app)
        for _ in 0..<3 { press(app.buttons["practice.next"], app: app) }
        press(app.buttons["practice.done"], app: app)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
        press(app.buttons["home.keep"], app: app)
        press(app.buttons["home.done"], app: app)
        press(app.buttons["home.highlights"], app: app)
        let onlyKeep = app.buttons["highlights.select.demo-2"]
        XCTAssertTrue(onlyKeep.waitForExistence(timeout: 5))
        XCTAssertTrue(onlyKeep.isSelected)
        XCTAssertTrue(app.buttons["highlights.file"].isEnabled)
        XCTAssertFalse(app.buttons["highlights.suggested"].exists)
        press(onlyKeep, app: app)
        XCTAssertFalse(app.buttons["highlights.file"].isEnabled)
        press(onlyKeep, app: app)
        press(app.buttons["highlights.file"], app: app)
        XCTAssertTrue(app.buttons["album.create"].waitForExistence(timeout: 5))
        attachDesignScreenshot("Highlight album picker")
    }

    func testBatchFilingShowsExistingAndNewItems() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", "light", "-advanceOnFiling", "YES"]
        app.launch()
        press(app.buttons["workspace.albums"], app: app)
        press(app.buttons["album.add.demo-saved"], app: app)
        XCTAssertTrue(app.buttons["tray.undo"].waitForExistence(timeout: 6))
        press(app.buttons["home.keep"], app: app)
        press(app.buttons["home.done"], app: app)
        press(app.buttons["home.highlights"], app: app)
        for id in ["demo-2", "demo-1"] { press(app.buttons["highlights.select." + id], app: app) }
        press(app.buttons["highlights.file"], app: app)
        let album = app.buttons["album.add.demo-saved"]
        XCTAssertTrue(album.waitForExistence(timeout: 6))
        XCTAssertTrue(album.label.contains("已有 1 项，将新增 1 项"))
        XCTAssertFalse(app.buttons["album.add.demo-travel"].isEnabled)
        attachDesignScreenshot("Batch filing preview")
        press(album, app: app)
        XCTAssertTrue(app.buttons["album.undo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["album.success"].label.contains("新增 1 项"))
        attachDesignScreenshot("Batch filing result")
        press(app.buttons["album.undo"], app: app)
        XCTAssertTrue(album.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(album.label.contains("已有 1 项，将新增 1 项"))
    }

    func testQuickTenAndCreateAlbum() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans", "-advanceOnFiling", "NO"]
        app.launch()
        press(app.buttons["home.quick"], app: app)
        let ten = app.buttons["10 张"]
        XCTAssertTrue(ten.wait(for: \.isHittable, toEqual: true, timeout: 5))
        ten.tap()
        XCTAssertTrue(app.staticTexts["workspace.progress"].waitForExistence(timeout: 6))
        press(app.buttons["workspace.albums"], app: app)
        press(app.buttons["album.create"], app: app)
        let title = app.alerts.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        title.tap()
        title.typeText("Holiday")
        let confirm = app.alerts.buttons["新建并加入"]
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["album.success"].waitForExistence(timeout: 5))
        press(app.buttons["album.done"], app: app)
        XCTAssertTrue(app.buttons["tray.undo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
        attachDesignScreenshot("Quick batch and new album")
    }

    func testReadOnlyKeepReference() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        press(app.buttons["home.keep"], app: app)
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.done"], app: app)
        press(app.buttons["review.related.demo-1"], app: app)
        XCTAssertTrue(app.staticTexts["media.facts.demo-2"].waitForExistence(timeout: 6))
        attachDesignScreenshot("Kept and marked comparison")
        press(app.buttons["完成"], app: app)
        XCTAssertTrue(app.buttons["review.related.demo-1"].waitForExistence(timeout: 6))
    }

    func testFilingTrayAdvanceAndUndo() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans", "-advanceOnFiling", "YES"]
        app.launch()
        press(app.buttons["workspace.albums"], app: app)
        press(app.buttons["album.add.demo-saved"], app: app)
        XCTAssertTrue(app.buttons["tray.undo"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["home.undoLast"].isEnabled)
        attachDesignScreenshot("Continuous filing")
        press(app.buttons["tray.undo"], app: app)
        XCTAssertTrue(app.buttons["tray.undo"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.undoLast"].isEnabled)
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
    }

    func testSmartComparisonLinksAndUndoesCorrection() {
        let app = launch(language: "zh-Hans")
        press(app.buttons["category.similar"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["workspace.compare"], app: app)
        press(app.buttons["group.link"], app: app)
        let zoom = app.buttons.matching(NSPredicate(format: "label == %@", "放大照片"))
        XCTAssertTrue(zoom.firstMatch.waitForExistence(timeout: 5))
        zoom.firstMatch.tap()
        let reset = app.buttons.matching(NSPredicate(format: "label == %@", "还原大小"))
        XCTAssertTrue(reset.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(reset.count, 2)
        attachDesignScreenshot("Linked comparison")
        reset.firstMatch.tap()
        press(app.buttons["linked.labels"], app: app)
        XCTAssertTrue(zoom.firstMatch.waitForNonExistence(timeout: 5))
        press(app.buttons["linked.labels"], app: app)
        XCTAssertEqual(zoom.count, 2)
        press(app.buttons["group.link"], app: app)
        press(app.buttons["group.dismiss"], app: app)
        press(app.buttons["group.restore"], app: app)
        press(app.buttons["group.close"], app: app)
        XCTAssertTrue(app.buttons["workspace.compare"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
    }

    func testAlbumAndPeoplePreserveQueue() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        let card = app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        press(app.buttons["workspace.albums"], app: app)
        press(app.buttons["album.pin.demo-saved"], app: app)
        press(app.buttons["album.add.demo-saved"], app: app)
        XCTAssertTrue(app.staticTexts["album.success"].waitForExistence(timeout: 4))
        attachDesignScreenshot("Added to pinned album")
        press(app.buttons["album.done"], app: app)
        card.tap()
        press(app.buttons["detail.people"], app: app)
        press(app.buttons["people.add"], app: app)
        let name = app.textFields["people.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Alex")
        let save = app.buttons["people.save"]
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        save.tap()
        XCTAssertTrue(app.staticTexts["Alex"].waitForExistence(timeout: 5))
        attachDesignScreenshot("Local people")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
        openSortingTools(app)
        press(app.buttons["scope.people"], app: app)
        press(app.buttons["people.rename"], app: app)
        let edit = app.textFields["people.newName"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["people.renameSave"].isEnabled)
        edit.tap()
        edit.typeText("a")
        attachDesignScreenshot("Rename preview")
        let renameSave = app.buttons["people.renameSave"]
        XCTAssertTrue(renameSave.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        renameSave.tap()
        XCTAssertTrue(app.buttons["Alexa"].waitForExistence(timeout: 5))
        attachDesignScreenshot("Renamed person")
        press(app.buttons["Alexa"], app: app)
        XCTAssertTrue(app.staticTexts["scope.photoCount"].wait(for: \.label, toEqual: "1 项照片", timeout: 5))
    }

    func testDayContextKeepsOriginalCard() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        let card = app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        let open = app.buttons["detail.day"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        let first = app.buttons["day.photo.demo-1"]
        let second = app.buttons["day.photo.demo-2"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isSelected)
        first.tap()
        XCTAssertTrue(first.isSelected)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Day context"; shot.lifetime = .keepAlways; add(shot)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        open.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 4))
        XCTAssertTrue(second.isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
    }

    func testFirstScreenSwipesAndRestoresWithoutOpeningTools() throws {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", "light"]
        app.launch()
        let card = app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["home.mark"].isHittable)
        XCTAssertTrue(app.buttons["home.keep"].isHittable)
        XCTAssertFalse(app.buttons["home.batch"].exists)
        XCTAssertTrue(app.buttons["swipe.later"].isHittable)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
        attachDesignScreenshot("Swipe-first-home")
        card.swipeLeft()
        XCTAssertTrue(app.buttons["home.keep"].wait(for: \.isEnabled, toEqual: true, timeout: 3))
        card.swipeRight()
        openSortingTools(app)
        XCTAssertTrue(app.buttons["home.resume"].label.contains("10 张"))
        XCTAssertTrue(app.buttons["home.pending"].label.contains("1 项"))
        attachDesignScreenshot("Swipe-first-tools")
        press(app.buttons["home.resume"], app: app)
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        openSortingTools(app)
        XCTAssertTrue(app.buttons["home.resume"].label.contains("11 张"))
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-kacha.language", "zh-Hans"]
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["recovery.review"].exists)
        openSortingTools(app)
        press(app.buttons["recovery.review"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.commit"].isEnabled)
    }

    func testHomeCaptureDateUndoAndProtectedFavoriteSurviveDone() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        let date = app.staticTexts["home.captureDate"]
        let undo = app.buttons["home.undoLast"]
        XCTAssertTrue(date.waitForExistence(timeout: 10))
        XCTAssertEqual(date.label, "2026年8月15日")
        XCTAssertEqual(app.buttons["home.tools"].label, "筛选与工具")
        press(app.buttons["home.protect"], app: app)
        XCTAssertFalse(undo.isEnabled, "Ordinary undo cannot remove protection")
        press(app.buttons["home.keep"], app: app)
        XCTAssertTrue(date.wait(for: \.label, toEqual: "2026年8月13日", timeout: 5))
        press(undo, app: app)
        XCTAssertEqual(date.label, "2026年8月15日")
        press(app.buttons["home.keep"], app: app)
        XCTAssertTrue(date.wait(for: \.label, toEqual: "2026年8月13日", timeout: 5))
        press(app.buttons["home.done"], app: app)
        XCTAssertTrue(app.buttons["home.continue"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.commit"].exists)
        press(app.buttons["home.continue"], app: app)
        XCTAssertEqual(date.label, "2026年8月13日")

        app.terminate()
        app.launchArguments.removeAll { $0 == "--reset-demo" }
        app.launch()
        XCTAssertTrue(date.waitForExistence(timeout: 10))
        XCTAssertEqual(date.label, "2026年8月13日")
        openSortingTools(app)
        press(app.buttons["home.protected"], app: app)
        XCTAssertTrue(app.buttons["protected.unlock.demo-2"].waitForExistence(timeout: 5))
    }

    func testHomeDoneReviewsOnlyMarkedPhotosAndPreservesUnseenCards() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans"]
        app.launch()
        let done = app.buttons["home.done"]
        let commit = app.buttons["review.commit"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertLessThan(app.buttons["home.mark"].frame.midX, done.frame.midX)
        XCTAssertLessThan(done.frame.midX, app.buttons["home.keep"].frame.midX)
        press(app.buttons["home.mark"], app: app)
        XCTAssertTrue(app.buttons["home.undoLast"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        press(app.buttons["home.keep"], app: app)
        XCTAssertTrue(app.staticTexts["home.captureDate"].wait(for: \.label, toEqual: "2026年8月13日", timeout: 5))
        attachDesignScreenshot("Swipe-first-marked")
        press(done, app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-2"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.preview.demo-1"].exists)
        XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "已选 1 项")
        attachDesignScreenshot("Swipe-first-review")
        press(commit, app: app)
        press(app.buttons["取消"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-2"].exists)
        press(commit, app: app)
        press(app.buttons["确认处理"], app: app)
        XCTAssertTrue(app.staticTexts["review.result.count"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["review.result.count"].label, "1 张照片")
        press(app.buttons["review.done"], app: app)
        press(app.buttons["home.continue"], app: app)
        // The first unseen photo is demo-5. Two other photos share its capture date.
        press(app.buttons["home.mark"], app: app)
        XCTAssertTrue(app.buttons["home.undoLast"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        press(done, app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-5"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.preview.demo-2"].exists)
    }

    func testHomeReviewFivePhotosAndShowDeletionSummary() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans",
                               "-kacha.appearance", "light", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        let done = app.buttons["home.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        // Choose one each from the sunrise, city, mountain, coffee and ticket fixtures.
        for position in 1...10 {
            let action = [1, 3, 7, 8, 10].contains(position) ? "home.mark" : "home.keep"
            press(app.buttons[action], app: app)
            XCTAssertTrue(done.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        }
        press(done, app: app)
        XCTAssertTrue(app.staticTexts["review.selectionCount"].wait(for: \.label, toEqual: "已选 5 项", timeout: 5))
        attachDesignScreenshot("Review-five-before-confirmation")
        press(app.buttons["review.commit"], app: app)
        press(app.alerts.buttons["确认处理"], app: app)

        let count = app.staticTexts["review.result.count"]
        let space = app.staticTexts["review.result.space"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "5 张照片")
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        XCTAssertTrue(space.isHittable)
        XCTAssertTrue(space.label.contains(where: \.isNumber))
        attachDesignScreenshot("Review-five-deletion-summary")
        XCTAssertFalse(count.waitForNonExistence(timeout: 1), "The summary must remain on screen until dismissed")
    }

    func testHomeReviewFailurePreservesSelectionUntilRetry() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en"]
        app.launch()
        press(app.buttons["home.mark"], app: app)
        XCTAssertTrue(app.buttons["home.undoLast"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        press(app.buttons["home.done"], app: app)
        press(app.buttons["review.information"], app: app)
        let failure = app.switches["review.simulateFailure"]
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        failure.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap()
        press(app.buttons["Done"], app: app)
        let commit = app.buttons["review.commit"]
        let count = app.staticTexts["review.result.count"]
        let space = app.staticTexts["review.result.space"]
        press(commit, app: app)
        press(app.alerts.buttons["Confirm"], app: app)
        let notice = app.alerts["Notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        press(notice.buttons["Got it"], app: app)
        XCTAssertFalse(count.exists)
        XCTAssertFalse(space.exists)
        XCTAssertFalse(app.buttons["review.done"].exists)
        XCTAssertTrue(app.buttons["review.select.demo-2"].isSelected)
        XCTAssertTrue(commit.isEnabled)

        press(commit, app: app)
        press(app.alerts.buttons["Confirm"], app: app)
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "1 photo")
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.preview.demo-2"].exists)
    }

    func testAdvancedDoneCanKeepMarkedPhotoAndResumeScopedRound() {
        let app = launch(language: "zh-Hans")
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["home.mark"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].wait(for: \.label, toEqual: "已看 1 / 12", timeout: 5))
        press(app.buttons["home.done"], app: app)
        press(app.buttons["review.keepSelected"], app: app)
        press(app.buttons["review.done"], app: app)
        XCTAssertTrue(app.buttons["home.continue"].waitForExistence(timeout: 5))
        openSortingTools(app)
        XCTAssertTrue(app.buttons["home.resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.resume"].label.contains("11 张"))
        XCTAssertFalse(app.buttons["home.pending"].exists)
        press(app.buttons["home.resume"], app: app)
        XCTAssertEqual(app.staticTexts["workspace.progress"].label, "已看 1 / 12")
    }

    func testSwipeLandingWithLargeTextAndTapAlternatives() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "en", "-kacha.appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let keep = app.buttons["home.keep"]
        let mark = app.buttons["home.mark"]
        XCTAssertTrue(keep.waitForExistence(timeout: 10))
        XCTAssertTrue(keep.isHittable && mark.isHittable)
        attachDesignScreenshot("Swipe-first-accessibility")
        press(keep, app: app)
        press(mark, app: app)
        openSortingTools(app)
        XCTAssertTrue(app.buttons["home.pending"].label.contains("1 item"))
        XCTAssertTrue(app.buttons["home.resume"].label.contains("10 photos"))
    }

    func testFeaturedCardOpensItsCountAndLaterAdvancesProgress() throws {
        let app = launch(language: "zh-Hans")
        let card = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["home.discovery", "home.throwback"])).firstMatch
        revealInScope(card, app: app)
        XCTAssertTrue(card.isHittable)
        let countText = try XCTUnwrap(card.label.range(of: #"(?<=翻看 )\d+(?= 张)"#, options: .regularExpression))
        let count = try XCTUnwrap(Int(card.label[countText]))
        press(card, app: app)
        let progress = app.staticTexts["workspace.progress"]
        XCTAssertEqual(progress.label, "已看 0 / \(count)")
        press(app.buttons["swipe.later"], app: app)
        XCTAssertEqual(progress.label, "已看 1 / \(count)")
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertEqual(progress.label, "已看 0 / \(count)")
        for _ in 0..<count { press(app.buttons["home.keep"], app: app) }
        XCTAssertTrue(app.staticTexts["你留下了 \(count) 张照片。"].exists)
        press(app.buttons["workspace.finish"], app: app)
        XCTAssertTrue(app.buttons["home.continue"].waitForExistence(timeout: 5))
        openSortingTools(app)
        XCTAssertFalse(app.buttons["home.resume"].exists)
    }

    func testSwipeExitCommitsOnceAndUndoRestoresCard() {
        let app = launch()
        press(app.buttons["scope.start"], app: app)
        let card = app.descendants(matching: .any).matching(identifier: "workspace.currentPhoto").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // A short drag springs back without deciding.
        let center = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 28, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 12"))
        card.swipeRight()
        let kept = NSPredicate { _, _ in app.staticTexts["workspace.progress"].label.contains("1 / 12") }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: kept, object: nil)], timeout: 5), .completed)
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 12"))
        press(app.buttons["home.mark"], app: app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: kept, object: nil)], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("1 / 12"))
        XCTAssertTrue((app.buttons["home.done"].value as? String)?.contains("1") == true)
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 12"))
    }

    func testOptInOwnedPhotoSystemDeletionCancelAndConfirm() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_OWNED_DELETION_VALIDATION"] == "1")
        let id = try XCTUnwrap(ProcessInfo.processInfo.environment["PIXORT_OWNED_DISPOSABLE_PHOTO_ID"])
        try XCTSkipUnless(!id.isEmpty && ProcessInfo.processInfo.environment["PIXORT_PHYSICAL_UI_FIXTURES"] == "1")
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchEnvironment["PIXORT_DEVICE_LIBRARY_FIXTURE_IDS"] = String(decoding: try JSONEncoder().encode([id]), as: UTF8.self)
        app.launchEnvironment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] = "1"
        app.launchArguments = ["--reset-system", "-kacha.language", "en"]
        app.launch()
        openSortingTools(app)
        let ready = NSPredicate { _, _ in app.buttons["scope.start"].exists && app.buttons["scope.start"].isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
        press(app.buttons["scope.start"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 1"), "Only the newly owned disposable photo may enter this task")
        guard app.staticTexts["workspace.progress"].label.contains("0 / 1") else { return }
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["workspace.finish"], app: app)
        let preview = app.buttons["review.preview.\(id)"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.preview.")).count, 1)
        guard preview.exists else { return }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        func submitToSystem() {
            press(app.buttons["review.commit"], app: app)
            press(app.buttons["Continue to Photos"], app: app)
        }
        submitToSystem()
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        let cancel = alert.buttons.matching(NSPredicate(format: "label IN %@", ["不允许", "Don’t Allow", "Don't Allow", "取消", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        guard cancel.exists else { return }
        cancel.tap()
        let cancelled = NSPredicate { _, _ in app.staticTexts["review.result"].label == "Deletion cancelled. Your choices are saved." }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: cancelled, object: nil)], timeout: 15), .completed)
        XCTAssertFalse(app.alerts["Notice"].exists)
        XCTAssertTrue(preview.exists, "Cancelling the system dialog must preserve the owned photo and queued choice")
        XCTAssertTrue(app.buttons["review.commit"].isEnabled)

        submitToSystem()
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        let title = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        let isolatedAppNames = ["图甄测试", "Pixort Tests", "图甄发布测试", "Pixort Release Test"]
        let isIsolatedRequest = isolatedAppNames.contains { title.contains($0) }
        XCTAssertTrue(isIsolatedRequest, "Confirm only this isolated test App's request")
        guard isIsolatedRequest else { return }
        let confirm = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "删除", "Delete")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        guard confirm.exists else { return }
        confirm.tap()
        let completed = NSPredicate { _, _ in app.staticTexts["review.result"].label == "Deletion confirmed" }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: completed, object: nil)], timeout: 20), .completed)
        XCTAssertEqual(app.staticTexts["review.result.count"].label, "1 photo")
        XCTAssertFalse(preview.exists)
        app.terminate()
        app.launchArguments = ["-kacha.language", "en"]
        app.launch()
        openSortingTools(app)
        XCTAssertTrue(app.buttons["scope.start"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home.pending"].exists, "Successful system deletion must not reappear as pending after relaunch")
        app.terminate()
    }

    func testAuthorizeRealLibraryForReadOnlyValidation() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_ICLOUD_VALIDATION"] == "1")
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] = "1"
        app.launchArguments = ["-kacha.language", "zh-Hans"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if app.buttons["welcome.library"].waitForExistence(timeout: 3) { press(app.buttons["welcome.library"], app: app) }
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        openSortingTools(app)
        let startButton = app.buttons["scope.start"]
        let ready = NSPredicate { _, _ in startButton.exists && startButton.isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 30), .completed)
        app.terminate()
    }

    func testRealLibraryEntryAndFilterScrollingReadOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_ICLOUD_VALIDATION"] == "1", "Explicit real-device validation only")
        let app = validationApplication()
        app.launchArguments = ["--reset-system", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_PERFORMANCE_VALIDATION"] = "1"
        app.launchEnvironment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] = "1"
        let start = Date()
        app.launch()
        openSortingTools(app)
        let startButton = app.buttons["scope.start"]
        let ready = NSPredicate { _, _ in startButton.exists && startButton.isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 30), .completed)
        print("PERFORMANCE_HOME_ENTRY_SECONDS: \(Date().timeIntervalSince(start))")
        // Measure only the filter list. Never gesture on a personal photo or start a session.
        let options = XCTMeasureOptions()
        options.iterationCount = 2
        let scroll = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 10))
        guard scroll.exists else { return }
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()], options: options) {
            for _ in 0..<3 { scroll.swipeUp() }
            for _ in 0..<3 { scroll.swipeDown() }
        }
        print("PERFORMANCE_FILTER_NAVIGATION: \(app.navigationBars.firstMatch.identifier)")
        XCTAssertTrue(startButton.isHittable)
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
    }

    func testCellularAnalysisConsentOnHomeAndSettings() throws {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            try configureControlledLibrary(app)
            app.launchArguments = ["--reset-system", "--analysis-cellular-ui-fixture", "-kacha.language", language]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if app.buttons["welcome.library"].waitForExistence(timeout: 2) { press(app.buttons["welcome.library"], app: app) }
            let allowPhotos = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            if allowPhotos.waitForExistence(timeout: 3) { allowPhotos.tap() }
            let title = language == "en" ? "Use mobile data to download iCloud originals?" : "使用流量下载 iCloud 原件？"
            let prompt = app.alerts[title]
            XCTAssertTrue(app.buttons["home.tools"].waitForExistence(timeout: 10))
            XCTAssertFalse(prompt.exists, "Analysis options belong on the tools screen")
            openSortingTools(app)
            XCTAssertTrue(prompt.waitForExistence(timeout: 15))
            attachDesignScreenshot("Cellular-consent-\(language)-tools")
            prompt.buttons[language == "en" ? "Analyze local photos only" : "仅分析本地照片"].tap()
            revealInScope(app.staticTexts["home.libraryStatus"], app: app)
            XCTAssertTrue(app.staticTexts["home.analysisComplete"].waitForExistence(timeout: 10))
            press(app.buttons["home.settings"], app: app)
            press(app.buttons["settings.analyze"], app: app)
            XCTAssertTrue(prompt.waitForExistence(timeout: 10), "Consent must also be visible over the Settings sheet")
            attachDesignScreenshot("Cellular-consent-\(language)-settings")
            prompt.buttons[language == "en" ? "Allow for this analysis" : "允许本次使用流量"].tap()
            XCTAssertTrue(app.staticTexts["settings.analysisComplete"].waitForExistence(timeout: 10))
            app.terminate()
        }
    }

    func testSmallRoundAllKeepAndMonthlyHistorySurviveRelaunch() {
        for (language, appearance) in [("zh-Hans", "light"), ("en", "dark")] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language, "-kacha.appearance", appearance]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            openSortingTools(app)
            press(app.buttons["scope.preset.randomTwenty"], app: app)
            attachDesignScreenshot("Small-round-\(language)-scope")
            press(app.buttons["scope.start"], app: app)
            attachDesignScreenshot("Small-round-\(language)-before-keep")
            XCTAssertFalse(app.buttons["workspace.keepRemaining"].exists)
            for _ in 0..<12 { press(app.buttons["home.keep"], app: app) }
            XCTAssertEqual(app.staticTexts["workspace.progress"].label,
                           language == "en" ? "Seen 12 / 12" : "已看 12 / 12")
            let complete = app.staticTexts[language == "en" ? "You’ve seen them all" : "这组看完了"]
            XCTAssertTrue(complete.waitForExistence(timeout: 5))
            XCTAssertTrue(complete.isHittable)
            XCTAssertFalse(app.buttons["workspace.nextRound"].exists, "All 12 fixtures were kept, so none are new")
            attachDesignScreenshot("Small-round-\(language)-all-kept")
            app.terminate()
            app.launchArguments = ["--offline-demo", "-kacha.language", language, "-kacha.appearance", appearance]
            app.launch()
            openSortingTools(app)
            press(app.buttons["home.history"], app: app)
            let month = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history.month.")).firstMatch
            XCTAssertTrue(month.waitForExistence(timeout: 5))
            attachDesignScreenshot("Small-round-\(language)-months")
            press(month, app: app)
            XCTAssertFalse(app.buttons["history.startMonth"].isEnabled)
            let revisit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history.revisit.")).firstMatch
            press(revisit, app: app)
            press(app.alerts.buttons[language == "en" ? "Review again" : "重新整理"], app: app)
            XCTAssertTrue(app.buttons["history.startMonth"].isEnabled)
            attachDesignScreenshot("Small-round-\(language)-history")
            app.terminate()
        }
    }

    func testSmallRoundResumeAndLaterRemainReachableAtAccessibilitySize() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        attachDesignScreenshot("Design-skills-accessibility-home")
        openSortingTools(app)
        revealInScope(app.buttons["scope.preset.randomTwenty"], app: app)
        press(app.buttons["scope.preset.randomTwenty"], app: app)
        capture(app, "Design-skills-accessibility-scope")
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.later"], app: app)
        press(app.buttons["home.keep"], app: app)
        let progress = app.staticTexts["workspace.progress"].label
        openSortingTools(app)
        press(app.buttons["home.resume"], app: app)
        XCTAssertEqual(app.staticTexts["workspace.progress"].label, progress)
        XCTAssertFalse(app.segmentedControls["workspace.mode"].exists)
        app.terminate()
        app.launchArguments = ["--offline-demo", "-kacha.language", "en"]
        app.launch()
        openSortingTools(app)
        press(app.buttons["home.pending"], app: app)
        let later = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.revisit.")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        let commit = app.buttons["review.commit"]
        XCTAssertFalse(commit.exists && commit.isEnabled, "Later was not silently promoted to deletion")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).count, 0)
        attachDesignScreenshot("Small-round-later-restored")
        press(later, app: app)
        XCTAssertTrue(app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["swipe.keep"].isHittable)
        press(app.buttons["swipe.keep"], app: app)
        XCTAssertTrue(later.waitForNonExistence(timeout: 5))
        app.terminate()
    }

    // The analysis controls are at the bottom of the list. SwiftUI may have
    // unloaded the category rows by the time we check their counts.
    private func revealSimilarCategory(_ app: XCUIApplication) -> XCUIElement {
        let category = app.buttons["category.similar"]
        for _ in 0..<6 {
            if category.exists && category.isHittable { break }
            app.swipeDown()
        }
        return category
    }

    /// Uses dedicated simulator samples or the explicitly scoped owned device fixtures.
    func testAnalysisStartsAutomaticallyOnHomeAndSurvivesRelaunch() throws {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            try configureControlledLibrary(app)
            app.launchArguments = ["--reset-system", "-kacha.language", language]
            app.launch()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if app.buttons["welcome.library"].waitForExistence(timeout: 2) { press(app.buttons["welcome.library"], app: app) }
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            openSortingTools(app)
            let ready = NSPredicate { _, _ in app.buttons["scope.start"].exists && app.buttons["scope.start"].isEnabled }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed,
                           "Grant the test app access to the dedicated test photos")
            guard app.buttons["scope.start"].isEnabled else { return }
            // Scroll to the persistent status row and wait for the automatic scan.
            revealInScope(app.staticTexts["home.libraryStatus"], app: app)
            XCTAssertTrue(app.staticTexts["home.analysisComplete"].waitForExistence(timeout: 60))
            attachDesignScreenshot("Auto-analysis-\(language)-home")
            let analyze = app.buttons["scope.analyze"]
            revealInScope(analyze, app: app)
            XCTAssertTrue(analyze.isHittable, "Analysis must be visible beside the categories")
            XCTAssertTrue(app.staticTexts["scope.analysisComplete"].waitForExistence(timeout: 60))
            let completedLabel = revealSimilarCategory(app).label
            XCTAssertFalse(completedLabel.contains(language == "en" ? "Not analyzed" : "待分析"))
            attachDesignScreenshot("Analysis-\(language)-complete")
            app.terminate()
            app.launchArguments = ["-kacha.language", language]
            app.launch()
            openSortingTools(app)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
            revealInScope(app.staticTexts["home.libraryStatus"], app: app)
            XCTAssertTrue(app.staticTexts["home.analysisComplete"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.progressIndicators["home.analysisProgress"].exists)
            revealInScope(analyze, app: app)
            XCTAssertTrue(app.staticTexts["scope.analysisComplete"].waitForExistence(timeout: 10))
            XCTAssertEqual(revealSimilarCategory(app).label, completedLabel)
            attachDesignScreenshot("Analysis-\(language)-restored")
            app.terminate()
        }
    }

    func testAnalysisSwitchPersistsAndManualScanStillWorks() throws {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            try configureControlledLibrary(app)
            app.launchArguments = ["--reset-system", "-kacha.language", language]
            app.launch()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if app.buttons["welcome.library"].waitForExistence(timeout: 2) { press(app.buttons["welcome.library"], app: app) }
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            openSortingTools(app)
            let ready = NSPredicate { _, _ in app.buttons["scope.start"].exists && app.buttons["scope.start"].isEnabled }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
            press(app.buttons["home.settings"], app: app)
            let setting = app.switches["settings.automaticAnalysis"]
            // A partially visible switch can sit under the home indicator.
            for _ in 0..<4 {
                if setting.exists && setting.isHittable && setting.frame.maxY < app.frame.maxY - 40 { break }
                app.swipeUp()
            }
            XCTAssertTrue(setting.waitForExistence(timeout: 5))
            if setting.value as? String == "1" {
                press(setting, app: app, horizontalTapFraction: 0.94)
            }
            XCTAssertEqual(setting.value as? String, "0")
            attachDesignScreenshot("Analysis-switch-\(language)-settings-off")
            app.terminate()
            // Clear only the test analysis results, preserving the saved switch.
            app.launch()
            openSortingTools(app)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
            let scopeSwitch = app.switches["scope.automaticAnalysis"]
            revealInScope(scopeSwitch, app: app)
            XCTAssertTrue(scopeSwitch.waitForExistence(timeout: 5))
            XCTAssertEqual(scopeSwitch.value as? String, "0")
            let category = revealSimilarCategory(app)
            press(category, app: app)
            XCTAssertTrue(category.label.contains(language == "en" ? "Not analyzed" : "待分析"))
            let manual = app.buttons["scope.analyze"]
            revealInScope(manual, app: app)
            XCTAssertFalse(app.staticTexts["scope.analysisComplete"].exists)
            press(manual, app: app)
            XCTAssertTrue(app.staticTexts["scope.analysisComplete"].waitForExistence(timeout: 60))
            XCTAssertEqual(scopeSwitch.value as? String, "0", "Manual scan does not enable automatic scanning")
            attachDesignScreenshot("Analysis-switch-\(language)-manual-complete")
            press(scopeSwitch, app: app, horizontalTapFraction: 0.94)
            let switchedOn = NSPredicate { _, _ in scopeSwitch.value as? String == "1" }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: switchedOn, object: nil)], timeout: 5),
                           .completed)
            app.terminate()
        }
    }

    func testApprovedDesignAInLightAndDark() {
        for appearance in ["light", "dark"] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", appearance,
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            XCTAssertTrue(app.buttons["home.keep"].waitForExistence(timeout: 10))
            attachDesignScreenshot("Design-A-\(appearance)-home")
            openSortingTools(app)
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.buttons["home.keep"].isHittable)
            attachDesignScreenshot("Design-A-\(appearance)-workspace")
            press(app.buttons["home.mark"], app: app)
            press(app.buttons["home.keep"], app: app)
            press(app.buttons["home.mark"], app: app)
            press(app.buttons["home.done"], app: app)
            XCTAssertTrue(app.buttons["review.commit"].isHittable)
            XCTAssertTrue(app.buttons["review.keepSelected"].isHittable)
            let select = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).firstMatch
            XCTAssertTrue(select.isHittable)
            XCTAssertGreaterThanOrEqual(select.frame.width, 44)
            XCTAssertGreaterThanOrEqual(select.frame.height, 44)
            attachDesignScreenshot("Design-A-\(appearance)-review")
            press(select, app: app)
            XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "已选 1 项")
            let preview = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.preview.")).firstMatch
            press(preview, app: app)
            XCTAssertTrue(app.navigationBars["查看照片"].waitForExistence(timeout: 5))
            press(app.buttons["完成"], app: app)
            press(app.buttons["review.information"], app: app)
            XCTAssertTrue(app.switches["review.simulateFailure"].waitForExistence(timeout: 5))
            press(app.buttons["完成"], app: app)
            XCTAssertTrue(app.buttons["review.commit"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    private func attachDesignScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Photo permissions are reset only for this test app.
    func testSystemEntryRequestsPermissionAndHandlesDenial() throws {
        let app = validationApplication()
        let restoreDeviceAuthorization = ProcessInfo.processInfo.environment["PIXORT_RESTORE_DEVICE_AUTHORIZATION"] == "1"
        if restoreDeviceAuthorization { try configureControlledLibrary(app) }
        app.launchArguments = ["--reset-system", "-kacha.language", "en"]
        app.resetAuthorizationStatus(for: .photos)
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Don't Allow", "Don’t Allow", "不允许"])).firstMatch
        XCTAssertTrue(app.buttons["welcome.library"].waitForExistence(timeout: 8))
        XCTAssertFalse(deny.exists, "First launch is an invitation, not a permission prompt")
        XCTAssertFalse(app.buttons["home.keep"].exists)
        attachDesignScreenshot("First launch before authorization")
        press(app.buttons["welcome.icons"], app: app)
        let chooser = app.buttons["icons.apply"]
        XCTAssertTrue(chooser.waitForExistence(timeout: 5))
        XCTAssertFalse(chooser.isEnabled, "The picker opens on the installed icon")
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "icons.choice."))
        let alternate = try XCTUnwrap(choices.allElementsBoundByIndex.first { !$0.isSelected })
        press(alternate, app: app)
        XCTAssertTrue(chooser.wait(for: \.isEnabled, toEqual: true, timeout: 4))
        press(app.buttons["icons.done"], app: app)
        XCTAssertTrue(chooser.waitForNonExistence(timeout: 4))
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "Browsing icons must not trigger a system prompt")
        press(app.buttons["welcome.practice"], app: app)
        for _ in 0..<3 { press(app.buttons["practice.next"], app: app) }
        press(app.buttons["practice.done"], app: app)
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "Practice must not require photo access")
        press(app.buttons["welcome.library"], app: app)
        XCTAssertTrue(deny.waitForExistence(timeout: 10), "Opening the library must request photo access")
        add(XCTAttachment(screenshot: XCUIScreen.main.screenshot()))
        if deny.exists { deny.tap() }
        XCTAssertTrue(app.buttons["home.permissionSettings"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home.keep"].exists)
        XCTAssertFalse(app.buttons["home.connect"].exists)
        add(XCTAttachment(screenshot: XCUIScreen.main.screenshot()))
        app.terminate()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["home.permissionSettings"].waitForExistence(timeout: 10))
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "Denied access must not repeatedly request permission")
        openSortingTools(app)
        press(app.buttons["home.settings"], app: app)
        let access = app.buttons["Manage photo access"]
        for _ in 0..<5 where !access.isHittable { app.swipeUp() }
        XCTAssertTrue(access.isHittable)
        XCTAssertFalse(app.buttons["Try demo library"].exists)
        XCTAssertFalse(app.buttons["Reset demo"].exists)
        XCTAssertFalse(app.switches["home.offline"].exists)
        press(app.buttons["Done"], app: app)
        if restoreDeviceAuthorization {
            // The owner already granted this isolated App full access. Restore
            // it after the denial check, while keeping reads scoped and analysis off.
            app.terminate()
            app.resetAuthorizationStatus(for: .photos)
            app.launchEnvironment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] = "1"
            app.launch()
            press(app.buttons["welcome.library"], app: app)
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            XCTAssertTrue(allow.waitForExistence(timeout: 10))
            guard allow.exists else { return }
            allow.tap()
            let restored = NSPredicate { _, _ in app.buttons["home.keep"].exists && !app.buttons["home.permissionSettings"].exists }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)], timeout: 20), .completed)
        }
    }

    func testPartialReviewShowsRemainderBeforeConfirmation() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en", "-kacha.appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.done"], app: app)
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).firstMatch
        press(item, app: app)
        press(app.buttons["review.commit"], app: app)
        let message = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "1 item on the removal list")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        attachDesignScreenshot("Partial review confirmation")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["review.commit"].waitForExistence(timeout: 5))
        XCTAssertFalse(item.isSelected)
    }

    func testReviewBulkSelectDeselectAndRemove() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.done"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].isEnabled)
        XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "2 selected items")
        press(app.buttons["review.selectAll"], app: app)
        XCTAssertFalse(app.buttons["review.commit"].isEnabled)
        press(app.buttons["review.selectAll"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].isEnabled)
        XCTAssertEqual(app.buttons["review.selectAll"].label, "Deselect all")
        press(app.buttons["review.keepSelected"], app: app)
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.commit"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).count, 0)
        app.terminate()
        app.launchArguments = ["--offline-demo", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        XCTAssertFalse(app.buttons["home.pending"].exists)
    }

    func testSimilarCloudSampleStaysDeferredUntilSwipedInReview() {
        let app = launch()
        press(app.buttons["category.similar"], app: app)
        press(app.buttons["scope.start"], app: app)
        // The first three photos are the city group. Demo-7 has a cloud preview.
        for _ in 0..<3 { press(app.buttons["home.keep"], app: app) }
        press(app.buttons["swipe.later"], app: app)
        XCTAssertEqual(app.staticTexts["workspace.progress"].label, "Seen 4 / 5")
        openSortingTools(app)
        press(app.buttons["home.pending"], app: app)
        let deferred = app.buttons["review.revisit.demo-7"]
        XCTAssertTrue(deferred.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.select.demo-7"].exists)
        press(deferred, app: app)
        let card = app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.swipeLeft()
        let marked = app.buttons["review.select.demo-7"]
        XCTAssertTrue(marked.waitForExistence(timeout: 5))
        XCTAssertFalse(marked.isSelected, "A deferred photo still requires explicit confirmation")
        XCTAssertFalse(app.buttons["review.commit"].isEnabled)
    }

    /// Captures the production UI with synthetic artwork for both store localizations.
    func testStoreScreenshotsWithConfirmedBrand() {
        for (locale, language) in [("en-US", "en"), ("zh-Hans", "zh-Hans")] {
            let app = validationApplication()
            app.launchArguments = [
                "--reset-demo", "--offline-demo", "-kacha.language", language, "-kacha.appearance", "light",
                "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN"
            ]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            XCTAssertTrue(app.buttons["home.keep"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["home.taskMenu"].isHittable)
            XCTAssertEqual(app.buttons["home.taskMenu"].label, language == "en" ? "Sorting options" : "整理方式")
            capture(app, "Store-\(locale)-01-home")
            press(app.buttons["home.day"], app: app)
            capture(app, "Store-\(locale)-06-day")
            press(app.buttons["day.done"], app: app)
            press(app.buttons["workspace.albums"], app: app)
            XCTAssertTrue(app.buttons["album.done"].waitForExistence(timeout: 5))
            capture(app, "Store-\(locale)-07-filing")
            press(app.buttons["album.done"], app: app)
            XCTAssertTrue(app.buttons["album.done"].waitForNonExistence(timeout: 5))
            capture(app, "Store-\(locale)-13-tray")
            press(app.buttons["workspace.albums"], app: app)
            openSortingTools(app)
            capture(app, "Store-\(locale)-02-scope")
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.buttons["home.keep"].waitForExistence(timeout: 5))
            for position in 1...10 {
                let action = [1, 3, 7, 8, 10].contains(position) ? "home.mark" : "home.keep"
                press(app.buttons[action], app: app)
                if position == 3 { capture(app, "Store-\(locale)-03-swipe") }
            }
            press(app.buttons["home.done"], app: app)
            XCTAssertTrue(app.buttons["review.commit"].isEnabled)
            let estimate = language == "en" ? "to free" : "预计腾出"
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", estimate)).firstMatch.exists)
            capture(app, "Store-\(locale)-04-review")

            app.terminate()
            app.launchArguments.removeAll { $0 == "--reset-demo" }
            app.launch()
            openSortingTools(app)
            press(app.buttons["home.history"], app: app)
            let overview = language == "en" ? "Overall progress" : "总整理进度"
            XCTAssertTrue(app.staticTexts[overview].exists)
            capture(app, "Store-\(locale)-05-progress")
            app.terminate()
        }
    }

    func testStoreComparisonAndPicks() {
        for (locale, language) in [("en-US", "en"), ("zh-Hans", "zh-Hans")] {
            let app = validationApplication()
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launchArguments = [
                "--reset-demo", "-kacha.language", language, "-kacha.appearance", "light",
                "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN"
            ]
            app.launch()
            openSortingTools(app)
            press(app.buttons["category.similar"], app: app)
            press(app.buttons["scope.start"], app: app)
            press(app.buttons["workspace.compare"], app: app)
            capture(app, "Store-\(locale)-08-group")
            press(app.buttons["group.link"], app: app)
            capture(app, "Store-\(locale)-09-compare")
            app.terminate()

            app.launch()
            for _ in 0..<8 { press(app.buttons["home.keep"], app: app) }
            press(app.buttons["home.done"], app: app)
            press(app.buttons["home.highlights"], app: app)
            let file = app.buttons["highlights.file"]
            XCTAssertTrue(file.waitForExistence(timeout: 5))
            XCTAssertFalse(file.isEnabled)
            for id in ["demo-2", "demo-4", "demo-6"] {
                let pick = app.buttons["highlights.select." + id]
                press(pick, app: app)
                XCTAssertTrue(pick.isSelected)
            }
            XCTAssertTrue(file.isEnabled)
            capture(app, "Store-\(locale)-10-picks")
            press(file, app: app)
            XCTAssertTrue(app.buttons["album.create"].waitForExistence(timeout: 5))
            capture(app, "Store-\(locale)-11-albums")
            app.terminate()

            app.launch()
            openSortingTools(app)
            press(app.buttons["home.settings"], app: app)
            press(app.buttons["settings.icons"], app: app)
            XCTAssertTrue(app.buttons["icons.choice.AppIcon"].waitForExistence(timeout: 5))
            capture(app, "Store-\(locale)-12-icons")
            app.terminate()
        }
    }

    func testPhotoActionsStayReachableAndUndoPreservesProgress() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en", "-kacha.appearance", "dark"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        press(app.buttons["category.screenshots"], app: app)
        capture(app, "Experience photo type selection")
        press(app.buttons["scope.start"], app: app)
        for id in ["home.mark", "home.keep", "swipe.later", "home.protect"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.isHittable, "\(id) must be reachable without scrolling")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertLessThanOrEqual(button.frame.maxY, app.frame.maxY)
        }
        XCTAssertGreaterThan(app.descendants(matching: .any).matching(identifier: "workspace.currentPhoto").firstMatch.frame.height, 160)
        capture(app, "Experience pinned actions")
        press(app.buttons["home.keep"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("1 / 2"))
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 2"))
        press(app.buttons["home.keep"], app: app)
        press(app.buttons["home.keep"], app: app)
        XCTAssertTrue(app.descendants(matching: .any)["workspace.complete"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.mark"].exists)
        capture(app, "Experience completion")
        app.terminate()
        app.launchArguments.removeAll { $0 == "--reset-demo" }
        app.launch()
        XCTAssertTrue(app.buttons["workspace.changePool"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch.exists)
        press(app.buttons["home.undoLast"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].wait(for: \.label, toEqual: "Seen 1 / 2", timeout: 5))
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["workspace.finish"], app: app)
        XCTAssertTrue(app.buttons["review.preview.demo-10"].waitForExistence(timeout: 5))
    }

    func testRefreshedFlowInBothAppearances() {
        for appearance in ["light", "dark"] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", appearance]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            XCTAssertTrue(app.buttons["home.keep"].waitForExistence(timeout: 10))
            capture(app, "UI refresh \(appearance) home")
            openSortingTools(app)
            capture(app, "UI refresh \(appearance) scope")
            press(app.buttons["scope.location"], app: app)
            XCTAssertTrue(app.textFields["location.search"].exists)
            capture(app, "UI refresh \(appearance) places")
            press(app.buttons["location.apply"], app: app)
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.buttons["home.keep"].exists)
            capture(app, "UI refresh \(appearance) workspace")
            press(app.buttons["home.keep"], app: app)
            openSortingTools(app)
            XCTAssertTrue(app.buttons["home.resume"].isHittable, "The current task should be immediately reachable")
            capture(app, "UI refresh \(appearance) resume")
            app.terminate()
        }
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        var screenshot = app.screenshot()
        var previous = layoutPixels(screenshot)
        let settled = NSPredicate { _, _ in
            screenshot = app.screenshot()
            guard let current = self.layoutPixels(screenshot) else { return false }
            defer { previous = current }
            guard let previous else { return false }
            let changed = zip(previous, current).filter { abs(Int($0) - Int($1)) > 8 }.count
            return changed <= current.count / 100
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 8), .completed, name)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    /// Compare visible layout, excluding system bars, PNG metadata and subpixel drawing noise.
    private func layoutPixels(_ screenshot: XCUIScreenshot) -> ArraySlice<UInt8>? {
        let width = 48, height = 96
        guard let image = screenshot.image.cgImage,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height))
        return pixels[(8 * width)..<((height - 8) * width)]
    }

    /// Check rendered pixels: accessibility labels alone remain present when the title is invisible.
    func testScopeStartTitleIsVisibleInDarkAndLightAppearances() throws {
        for appearance in ["dark", "light"] {
            for language in ["zh-Hans", "en"] {
                let app = validationApplication()
                app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language, "-kacha.appearance", appearance]
                app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
                app.launch()
                openSortingTools(app)
                let start = app.buttons["scope.start"]
                XCTAssertTrue(start.wait(for: \.isEnabled, toEqual: true, timeout: 5))
                XCTAssertEqual(start.label, language == "en" ? "Start sorting" : "开始整理")
                try assertButtonTitleIsRendered(start, name: "Scope start \(appearance) \(language) enabled")

                press(app.buttons["scope.location"], app: app)
                let search = app.textFields["location.search"]
                press(search, app: app)
                search.typeText("nomatchingplace")
                press(app.buttons["location.apply"], app: app)
                XCTAssertFalse(start.isEnabled)
                try assertButtonTitleIsRendered(start, name: "Scope start \(appearance) \(language) disabled")
                app.terminate()
            }
        }
    }

    private func assertButtonTitleIsRendered(_ button: XCUIElement, name: String) throws {
        let expected = button.label.filter { !$0.isWhitespace }.lowercased()
        var screenshot = button.screenshot()
        var recognized = ""
        // The accessibility frame can be final while the navigation slide is still drawing.
        let visible = NSPredicate { _, _ in
            screenshot = button.screenshot()
            guard let image = screenshot.image.cgImage else { return false }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = false
            guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return false }
            recognized = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                .joined().filter { !$0.isWhitespace }.lowercased()
            return recognized.contains(expected)
        }
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 5)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        XCTAssertEqual(result, .completed, "\(name): expected visible title '\(button.label)', OCR read '\(recognized)'")
    }

    func testOfflineProvinceAndCityFilteringFromBundledCoordinates() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "--offline-location-fixtures", "-kacha.language", "zh-Hans"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        press(app.buttons["scope.location"], app: app)
        XCTAssertEqual(app.maps.count, 0)
        let search = app.textFields["location.search"]
        press(search, app: app)
        search.typeText("zhejiang")
        XCTAssertEqual(app.staticTexts["location.count"].label, "符合条件 7 项")
        press(app.buttons["location.apply"], app: app)
        press(app.buttons["scope.location"], app: app)
        press(app.buttons["location.any"], app: app)
        press(search, app: app)
        search.typeText("hangzhou")
        XCTAssertEqual(app.staticTexts["location.count"].label, "符合条件 7 项")
        press(app.buttons["location.apply"], app: app)
        press(app.buttons["scope.location"], app: app)
        press(app.buttons["location.any"], app: app)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Chinese offline province and city filter"; shot.lifetime = .keepAlways; add(shot)
        press(app.buttons["location.apply"], app: app)
    }
    func testPlaceTextSearchAndUnknownPhotosOffline() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        press(app.buttons["scope.location"], app: app)
        XCTAssertEqual(app.maps.count, 0)
        let coverage = app.staticTexts["location.coverage"]
        for _ in 0..<8 where !coverage.exists { app.swipeUp() }
        XCTAssertTrue(coverage.label.contains("9 / 12"))
        let search = app.textFields["location.search"]
        for _ in 0..<8 where !search.isHittable { app.swipeDown() }
        press(search, app: app)
        search.typeText("shangha")
        XCTAssertEqual(app.staticTexts["location.count"].label, "2 matching photos")
        press(app.buttons["location.apply"], app: app)
        press(app.buttons["scope.location"], app: app)
        XCTAssertEqual(search.value as? String, "shangha")
        press(app.buttons["location.unknown"], app: app)
        XCTAssertEqual(app.staticTexts["location.count"].label, "3 matching photos")
        press(app.buttons["location.any"], app: app)
        XCTAssertEqual(app.staticTexts["location.count"].label, "12 matching photos")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Text location filter without a map"; shot.lifetime = .keepAlways; add(shot)
        press(app.buttons["location.apply"], app: app)
    }
    /// Explicit opt-in: the person holding the phone chooses the authorized photos.
    /// This test reads local metadata only and never invokes deletion or writes photo labels.
    func testOptInRealLibraryLocalMetadata() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["KACHA_REAL_PHOTO_READONLY"] == "1",
                          "Requires a connected test phone and user-selected photo access")
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", "system"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        revealInScope(app.buttons["home.connect"], app: app)
        XCTAssertTrue(app.buttons["home.connect"].waitForExistence(timeout: 15))
        press(app.buttons["home.connect"], app: app)
        // Do not auto-accept full access. Let the user select a few suitable test photos.
        let connected = NSPredicate { _, _ in app.staticTexts["系统相册"].exists && !app.buttons["home.connect"].exists }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: connected, object: nil)], timeout: 180), .completed,
                       "Select test photos in the iPhone permission dialog to continue")
        guard !app.buttons["home.connect"].exists else { return }
        let loadStart = Date()
        let readyToSort = NSPredicate { _, _ in app.buttons["scope.start"].exists && app.buttons["scope.start"].isEnabled }
        let libraryReady = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: readyToSort, object: nil)], timeout: 180)
        XCTAssertEqual(libraryReady, .completed, "Wait until the real library finishes loading before tapping a disabled entry")
        print("REAL_LIBRARY_LOAD_WAIT_SECONDS: \(Date().timeIntervalSince(loadStart))")
        guard libraryReady == .completed else { return }
        press(app.buttons["scope.origins"], app: app)
        // Only index the two clearly marked integration fixtures, even if the owner granted full access.
        let fixtureAlbum = ProcessInfo.processInfo.environment["PIXORT_OWNED_METADATA_ALBUM_ID"].map {
            app.buttons["filters.album.\($0)"]
        } ?? app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kacha Test Photos (safe to delete)")).firstMatch
        let countLabel = app.staticTexts["filters.count"]
        func waitForCount(_ count: Int) -> XCTWaiter.Result {
            let matches = NSPredicate(format: "label == %@", "符合条件 \(count) 项")
            return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: matches, object: countLabel)], timeout: 12)
        }
        for _ in 0..<12 where !fixtureAlbum.exists || !fixtureAlbum.isHittable { app.swipeUp() }
        XCTAssertTrue(fixtureAlbum.exists, "Prepare the opt-in PhotoKit fixtures before this UI test")
        guard fixtureAlbum.exists else { return }
        press(fixtureAlbum, app: app)
        let isFixtureScope = waitForCount(2) == .completed
        XCTAssertTrue(isFixtureScope, "Limit the read-only scan to the two test fixtures")
        guard isFixtureScope else { return }
        let scan = app.buttons["filters.scan"]
        let filterList = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        XCTAssertTrue(filterList.exists)
        for _ in 0..<10 where !scan.exists || !scan.isHittable { filterList.swipeDown() }
        let ready = NSPredicate { _, _ in scan.exists && scan.isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 60), .completed,
                       "Wait for PhotoKit to finish fetching the authorized library")
        guard scan.exists && scan.isEnabled else { return }
        press(scan, app: app)
        let pause = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "暂停读取")).firstMatch
        let finished = NSPredicate { _, _ in scan.exists && !pause.exists }
        let completion = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finished, object: nil)], timeout: 120)
        if completion != .completed, pause.exists { press(pause, app: app) }
        XCTAssertEqual(completion, .completed, "Local metadata scan should finish for the small test selection")
        let firstModel = app.buttons["filters.camera.camera:kacha|test camera"]
        for _ in 0..<10 where !firstModel.exists || !firstModel.isHittable { filterList.swipeDown() }
        XCTAssertTrue(firstModel.exists, "The fixture's camera metadata must be readable through PhotoKit")
        guard firstModel.exists else { return }
        let modelID = firstModel.identifier
        press(firstModel, app: app)
        XCTAssertEqual(waitForCount(1), .completed, "The model filter must exclude the fixture without camera metadata")
        press(app.buttons["filters.apply"], app: app)
        XCTAssertTrue(app.buttons["scope.start"].isEnabled)
        // Stop before the photo workspace. No personal-photo screenshot attachment is recorded.
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        app.terminate()
        app.launchArguments = ["-kacha.language", "zh-Hans", "-kacha.appearance", "system"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        let restoredLibraryReady = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: readyToSort, object: nil)], timeout: 180)
        XCTAssertEqual(restoredLibraryReady, .completed)
        guard restoredLibraryReady == .completed else { return }
        press(app.buttons["scope.origins"], app: app)
        for _ in 0..<12 where !fixtureAlbum.exists || !fixtureAlbum.isHittable { app.swipeUp() }
        press(fixtureAlbum, app: app)
        let cachedModel = app.buttons[modelID]
        for _ in 0..<10 where !cachedModel.exists || !cachedModel.isHittable { filterList.swipeDown() }
        XCTAssertTrue(cachedModel.waitForExistence(timeout: 30), "The camera index must survive relaunch without rescanning")
        guard cachedModel.exists else { return }
        press(cachedModel, app: app)
        XCTAssertEqual(waitForCount(1), .completed, "The restored camera index must match the same fixture")
        press(app.buttons["filters.apply"], app: app)
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
    }

    /// Sample the neutral surface next to the appearance section, away from text.
    func testPhotoBackdropSwitchAndRelaunchPreserveProgress() {
        let app = launch()
        let toggle = app.switches["settings.photoBackdrop"]
        let picker = app.buttons["settings.pickBackdrop"]
        func setBackdrop(_ enabled: Bool) {
            let expected = enabled ? "1" : "0"
            guard toggle.waitForExistence(timeout: 8) else {
                XCTFail("The backdrop setting must be available")
                return
            }
            if toggle.value as? String != expected {
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap()
            }
            XCTAssertEqual(toggle.value as? String, expected)
            XCTAssertEqual(picker.exists, enabled)
        }
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["home.keep"], app: app)
        openSortingTools(app)
        press(app.buttons["home.settings"], app: app)
        setBackdrop(true)
        XCTAssertTrue(app.buttons["settings.shuffleBackdrop"].exists)
        setBackdrop(false)
        press(app.buttons["Done"], app: app)
        press(app.buttons["home.resume"], app: app)
        XCTAssertTrue(app.buttons["home.undoLast"].isEnabled)
        app.terminate()
        app.launchArguments = ["-kacha.language", "en"]
        app.launch()
        openSortingTools(app)
        press(app.buttons["home.settings"], app: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(picker.exists)
        setBackdrop(true)
        press(app.buttons["Done"], app: app)
        XCTAssertTrue(app.buttons["home.resume"].exists)
    }

    private func launch(largeText: Bool = false, language: String = "en") -> XCUIApplication {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_PERFORMANCE_VALIDATION"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", language]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        XCTAssertTrue(app.buttons["scope.start"].waitForExistence(timeout: 10))
        return app
    }

    func testUnfiledFilterLargeTypeCanBeCleared() {
        let app = launch(largeText: true)
        press(app.buttons["scope.origins"], app: app)
        let unfiled = app.buttons["filters.unfiled"]
        press(unfiled, app: app)
        XCTAssertTrue(unfiled.isSelected)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Not in an album large type"; shot.lifetime = .keepAlways; add(shot)
        press(unfiled, app: app)
        XCTAssertFalse(unfiled.isSelected)
        XCTAssertTrue(app.staticTexts["filters.count"].label.contains("12"))
    }

    func testUnfiledFilterSwitchesAlbumsAndAppliesToSwipeQueue() {
        let app = launch(language: "zh-Hans")
        press(app.buttons["scope.origins"], app: app)
        let unfiled = app.buttons["filters.unfiled"]
        press(unfiled, app: app)
        XCTAssertTrue(unfiled.isSelected)
        XCTAssertTrue(app.staticTexts["filters.count"].label.contains("2"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Unfiled photos"; shot.lifetime = .keepAlways; add(shot)
        let travel = app.buttons["filters.album.demo-travel"]
        for _ in 0..<4 where !travel.isHittable { app.swipeUp() }
        press(travel, app: app)
        XCTAssertTrue(travel.isSelected)
        for _ in 0..<4 where !unfiled.isHittable { app.swipeDown() }
        XCTAssertFalse(unfiled.isSelected)
        press(unfiled, app: app)
        XCTAssertEqual(app.staticTexts["filters.count"].label, "符合条件 2 项")
        press(app.buttons["filters.apply"], app: app)
        let count = app.staticTexts["scope.photoCount"]
        XCTAssertTrue(count.wait(for: \.label, toEqual: "2 项照片", timeout: 5))
        press(app.buttons["scope.start"], app: app)
        XCTAssertTrue(app.buttons["home.keep"].waitForExistence(timeout: 8))
    }

    func testSourceFiltersAndBatchLabelsSurviveRelaunch() {
        let app = launch()
        press(app.buttons["scope.origins"], app: app)
        press(app.buttons["filters.camera.camera:apple|iphone 13"], app: app)
        XCTAssertTrue(app.staticTexts["filters.count"].label.contains("1 "))
        let filterShot = XCTAttachment(screenshot: app.screenshot())
        filterShot.name = "Device filter one photo"; filterShot.lifetime = .keepAlways; add(filterShot)
        press(app.buttons["filters.apply"], app: app)
        press(app.buttons["scope.tagging"], app: app)
        XCTAssertFalse(app.buttons["tagging.apply"].isEnabled)
        let taggingPhotos = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tagging.photo."))
        XCTAssertTrue(taggingPhotos.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(taggingPhotos.count, 1)
        press(app.buttons["Select this scope"], app: app)
        XCTAssertTrue(app.buttons["tagging.apply"].isEnabled)
        press(app.buttons["tagging.apply"], app: app)
        press(app.buttons["Saved from WeChat"], app: app)
        press(app.alerts.buttons["Cancel"], app: app)
        XCTAssertTrue(app.buttons["tagging.apply"].isEnabled)
        press(app.buttons["tagging.apply"], app: app)
        press(app.buttons["Saved from WeChat"], app: app)
        press(app.alerts.buttons["Confirm"], app: app)
        XCTAssertTrue(app.buttons["scope.start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tagging.apply"].exists)
        app.terminate()
        app.launchArguments = ["-kacha.language", "zh-Hans", "-kacha.appearance", "dark"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        press(app.buttons["scope.origins"], app: app)
        let tag = app.buttons["filters.tag.wechat"]
        for _ in 0..<6 where !tag.exists || !tag.isHittable { app.swipeUp() }
        press(tag, app: app)
        XCTAssertTrue(app.staticTexts["filters.count"].label.contains("1"))
        let tagShot = XCTAttachment(screenshot: app.screenshot())
        tagShot.name = "Chinese dark source filter after relaunch"; tagShot.lifetime = .keepAlways; add(tagShot)
        press(app.buttons["filters.apply"], app: app)
        press(app.buttons["scope.start"], app: app)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled, "Tagging must not create a cleaning decision")
        press(app.buttons["home.keep"], app: app)
        XCTAssertTrue(app.buttons["home.undoLast"].isEnabled)
    }
    private func press(_ element: XCUIElement, app: XCUIApplication, horizontalTapFraction: CGFloat? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
        if !element.exists && !element.waitForExistence(timeout: 5) {
            // Never search for a control by swiping an active photo card.
            if app.staticTexts["scope.photoCount"].exists {
                revealInScope(element, app: app)
            } else if !app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch.exists {
                for _ in 0..<6 where !element.exists { app.swipeUp() }
            }
        }
        XCTAssertTrue(element.exists, file: file, line: line)
        guard element.exists else { return }
        let identifier = element.identifier
        if (identifier.hasPrefix("scope.") && identifier != "scope.start") || identifier.hasPrefix("category.")
            || ["home.resume", "home.history", "home.pending", "home.protected", "home.discovery", "home.throwback", "home.connect"].contains(identifier) {
            revealInScope(element, app: app)
        } else if ["home.done", "home.undoLast", "home.keep", "home.mark", "home.protect", "home.tools", "swipe.later", "swipe.keep", "swipe.delete"].contains(identifier) {
            // Wait for the previous card to leave before using its replacement.
            let reachable = NSPredicate { _, _ in element.isHittable && element.isEnabled }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reachable, object: nil)], timeout: 5),
                           .completed, file: file, line: line)
        } else {
            // Returning from a lower Home entry can leave the next control above
            // the viewport. Scroll toward the target in either direction.
            for _ in 0..<6 {
                if element.isHittable { break }
                if element.frame.midY < app.frame.midY { app.swipeDown() }
                else { app.swipeUp() }
            }
        }
        // A menu item can already exist while UIKit is still presenting the
        // menu. Require a hittable target before sending the event.
        guard element.isHittable || element.wait(for: \.isHittable, toEqual: true, timeout: 5) else {
            XCTFail("Control never became hittable: \(identifier)", file: file, line: line)
            return
        }
        if identifier == "scope.start" {
            XCTAssertTrue(element.wait(for: \.isEnabled, toEqual: true, timeout: 5), file: file, line: line)
        }
        let animatedDecision = ["home.keep", "home.mark", "swipe.later"].contains(identifier)
        let progress = app.staticTexts["workspace.progress"]
        let before = animatedDecision && progress.exists ? progress.label : nil
        if let horizontalTapFraction {
            element.coordinate(withNormalizedOffset: CGVector(dx: horizontalTapFraction, dy: 0.5)).press(forDuration: 0.15)
        } else {
            #if !targetEnvironment(simulator)
            // Leave room for the device's AssistiveTouch control at the right edge.
            if element.identifier == "review.keepSelected" {
                element.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.75)).tap()
            } else if ["Done", "完成"].contains(element.label), element.frame.minY < app.frame.height * 0.18 {
                element.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.20)).tap()
            } else {
                element.press(forDuration: 0.15)
            }
            #else
            element.press(forDuration: 0.15)
            #endif
        }
        if animatedDecision {
            let completed = NSPredicate { _, _ in
                if let before { return !progress.exists || progress.label != before }
                return !element.exists || element.isEnabled
            }
            // Fetch the post-press snapshot before starting the polling timer.
            // An initial AX connection retry can itself take several seconds.
            if completed.evaluate(with: nil) { return }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: completed, object: nil)], timeout: 5),
                           .completed, "Wait for the card exit to commit its decision", file: file, line: line)
        }
    }

    private func revealInScope(_ element: XCUIElement, app: XCUIApplication) {
        for attempt in 0..<16 {
            guard app.staticTexts["scope.photoCount"].exists else { return }
            if !element.exists {
                if attempt < 8 { scrollScope(app) } else { app.swipeDown() }
                continue
            }
            // SwiftUI can mark rows underneath the dock as hittable.
            let top = app.navigationBars.firstMatch.frame.maxY + 8
            let bottom = app.staticTexts["scope.photoCount"].frame.minY - 16
            let frame = element.frame
            if element.isHittable && frame.midY >= top && frame.midY <= bottom { return }
            let origin = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.frame.midX, dy: (top + bottom) / 2))
            let distance = min(app.frame.height * 0.25, max(80, abs(frame.midY - (top + bottom) / 2)))
            let destination = origin.withOffset(CGVector(dx: 0, dy: frame.midY < top ? distance : -distance))
            origin.press(forDuration: 0.05, thenDragTo: destination)
        }
    }

    private func scrollScope(_ app: XCUIApplication) {
        let top = app.navigationBars.firstMatch.frame.maxY + 24
        let bottom = app.staticTexts["scope.photoCount"].frame.minY - 16
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: app.frame.midX, dy: top + (bottom - top) * 0.8))
        let end = origin.withOffset(CGVector(dx: app.frame.midX, dy: top + (bottom - top) * 0.2))
        start.press(forDuration: 0.05, thenDragTo: end)
    }
    func testEnglishAccessibilityTextCanReachSortingAndReview() {
        let app = launch(largeText: true)
        XCTAssertTrue(app.buttons["scope.start"].exists)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["home.mark"], app: app)
        press(app.buttons["home.done"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].isEnabled)
        XCTAssertTrue(app.buttons["review.commit"].isHittable)
        let footerTop = app.staticTexts["review.selectionCount"].frame.minY
        XCTAssertGreaterThan(footerTop - app.navigationBars.firstMatch.frame.maxY, app.frame.height * 0.3,
                             "Large text must leave space for reviewing photos above the fixed actions")
        let preview = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.preview.")).firstMatch
        for _ in 0..<3 where !preview.isHittable { app.swipeUp() }
        XCTAssertTrue(preview.isHittable, "A photo must remain reachable at the largest text size")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "English accessibility size"; shot.lifetime = .keepAlways; add(shot)
    }
    func testIconPreviewsLeaveTheSystemChoiceUntouched() {
        for language in ["zh-Hans", "en"] {
            let app = launch(language: language)
            let english = language == "en"
            press(app.buttons["home.settings"], app: app)
            press(app.buttons["settings.icons"], app: app)
            let names = ["AppIcon", "PixortRibbon", "PixortLens", "PixortMuse", "PixortShore"]
            let labels = english ? ["Beacon", "Keepsake", "Silver", "Wink", "Moonrise"] : ["灯塔", "心迹", "银盐", "眨眨", "月岸"]
            let installed = english ? "Current icon" : "当前图标"
            let buttons = names.map { app.buttons["icons.choice." + $0] }
            XCTAssertTrue(buttons[0].waitForExistence(timeout: 5))
            let current = buttons.firstIndex { $0.value as? String == installed }
            XCTAssertNotNil(current)
            let apply = app.buttons["icons.apply"]
            for (index, button) in buttons.enumerated() {
                press(button, app: app)
                let heading = app.staticTexts["icons.name"]
                XCTAssertTrue(heading.wait(for: \.label, toEqual: labels[index], timeout: 4))
                XCTAssertTrue(button.isSelected)
                XCTAssertEqual(apply.isEnabled, index != current)
            }
            press(app.segmentedControls["icons.appearance"].buttons[english ? "Dark preview" : "深色预览"], app: app)
            XCTAssertEqual(app.staticTexts["icons.name"].label, labels.last)
            XCTAssertEqual(buttons.firstIndex { $0.value as? String == installed }, current)
            XCTAssertFalse(app.alerts.firstMatch.exists)
            app.terminate()
        }
    }

    func testPrivacyPolicyIsBundledAndReadableInBothLanguages() {
        for (language, heading) in [("en", "Pixort Privacy Policy"), ("zh-Hans", "图甄隐私政策")] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            openSortingTools(app)
            press(app.buttons["home.settings"], app: app)
            for _ in 0..<5 where !app.buttons["settings.privacy"].exists {
                app.swipeUp()
            }
            press(app.buttons["settings.privacy"], app: app)
            let policy = app.staticTexts["privacy.body"]
            XCTAssertTrue(policy.waitForExistence(timeout: 5))
            XCTAssertTrue(policy.label.contains(heading))
            XCTAssertTrue(policy.label.contains("Core Location"))
            app.terminate()
        }
    }
    func testOfflineChoicesSurviveLanguageSwitchAndRelaunch() {
        let app = launch()
        press(app.buttons["home.settings"], app: app)
        press(app.switches["home.offline"], app: app)
        press(app.buttons["Done"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.later"], app: app)
        press(app.buttons["home.mark"], app: app)
        openSortingTools(app)
        XCTAssertTrue(app.buttons["home.pending"].label.contains("2 items"))
        press(app.buttons["home.settings"], app: app)
        press(app.buttons.matching(NSPredicate(format: "label == %@", "简体中文")).firstMatch, app: app)
        press(app.buttons["完成"], app: app)
        XCTAssertTrue(app.buttons["home.pending"].label.contains("2 项"))
        app.terminate()
        app.launchArguments = ["-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        XCTAssertTrue(app.buttons["recovery.review"].waitForExistence(timeout: 10))
        press(app.buttons["recovery.review"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.commit"].isEnabled, "Recovered choices must be explicitly reselected")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).count, 1)
        XCTAssertTrue(app.buttons["review.revisit.demo-2"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Recovered choices are unchecked"; shot.lifetime = .keepAlways; add(shot)
    }

    func testProtectionSurvivesRelaunchAndOnlyCollectionCanUnlock() {
        let app = launch()
        press(app.buttons["scope.start"], app: app)
        XCTAssertEqual(app.buttons["home.mark"].label, "Mark for removal")
        XCTAssertEqual(app.buttons["home.keep"].label, "Keep")
        press(app.buttons["home.protect"], app: app)
        XCTAssertFalse(app.buttons["home.undoLast"].isEnabled, "Protect must not add a reversible decision")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Sorting actions with protection"; shot.lifetime = .keepAlways; add(shot)
        openSortingTools(app)
        press(app.buttons["home.protected"], app: app)
        let unlock = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "protected.unlock.")).firstMatch
        XCTAssertTrue(unlock.exists)
        let unlockID = unlock.identifier
        press(unlock, app: app)
        press(app.buttons["Cancel"], app: app)
        XCTAssertTrue(app.buttons[unlockID].exists)
        app.terminate()
        app.launchArguments = ["-kacha.language", "zh-Hans", "--offline-demo"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        openSortingTools(app)
        press(app.buttons["home.protected"], app: app)
        XCTAssertTrue(app.buttons[unlockID].exists)
        let collection = XCTAttachment(screenshot: app.screenshot()); collection.name = "Protected collection in Chinese"; collection.lifetime = .keepAlways; add(collection)
        press(app.buttons[unlockID], app: app)
        press(app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "解除保护", unlockID)).firstMatch, app: app)
        XCTAssertTrue(app.staticTexts["还没有受保护照片"].exists)
        XCTAssertFalse(app.buttons[unlockID].exists)
    }

    func testBackdropPhotosPickerOpensCleanly() {
        let app = launch()
        press(app.buttons["home.settings"], app: app)
        let toggle = app.switches["settings.photoBackdrop"]
        guard toggle.waitForExistence(timeout: 8) else {
            XCTFail("The backdrop setting must be available")
            return
        }
        if toggle.value as? String == "0" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap()
        }
        let picker = app.buttons["settings.pickBackdrop"]
        press(picker, app: app)
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Close", "取消", "关闭"])).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), "The system photo picker must open")
        if close.exists { close.tap() }
        XCTAssertTrue(picker.waitForExistence(timeout: 8), "Closing the picker must return to settings")
    }

    func testSimilarAndDuplicatePoolsUseIndividualSwipeDecisions() {
        for (category, expectedCount, firstID) in [("similar", 5, "demo-5"), ("duplicates", 2, "demo-2")] {
            let app = launch(language: "zh-Hans")
            press(app.buttons["category.\(category)"], app: app)
            XCTAssertTrue(app.staticTexts["scope.photoCount"].wait(for: \.label, toEqual: "\(expectedCount) 项照片", timeout: 5))
            press(app.buttons["scope.start"], app: app)
            let progress = app.staticTexts["workspace.progress"]
            XCTAssertTrue(progress.wait(for: \.label, toEqual: "已看 0 / \(expectedCount)", timeout: 5))
            XCTAssertFalse(app.segmentedControls["workspace.mode"].exists)
            XCTAssertFalse(app.buttons["similar.save"].exists)
            press(app.buttons["workspace.compare"], app: app)
            XCTAssertTrue(app.buttons["group.close"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["similar.keepAll"].exists)
            XCTAssertFalse(app.buttons["similar.mark.\(firstID)"].exists)
            attachDesignScreenshot("Pool-\(category)-read-only")
            press(app.buttons["group.close"], app: app)
            XCTAssertEqual(progress.label, "已看 0 / \(expectedCount)")
            XCTAssertFalse(app.buttons["home.undoLast"].isEnabled)
            let card = app.descendants(matching: .any)["workspace.currentPhoto"].firstMatch
            card.swipeLeft()
            XCTAssertTrue(progress.wait(for: \.label, toEqual: "已看 1 / \(expectedCount)", timeout: 5))
            press(app.buttons["home.done"], app: app)
            XCTAssertTrue(app.buttons["review.preview.\(firstID)"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "已选 1 项")
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.preview.")).count, 1)
            press(app.buttons["review.commit"], app: app)
            press(app.alerts.buttons["确认处理"], app: app)
            XCTAssertTrue(app.staticTexts["review.result.count"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["review.result.count"].label, "1 张照片")
            app.terminate()
        }
    }
}
