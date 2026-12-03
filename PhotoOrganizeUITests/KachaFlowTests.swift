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

    func testContentAndScreenshotCategoriesChooseOnlyTheirPhotosInBothLanguages() {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launchArguments = ["--reset-demo", "-kacha.language", language]
            app.launch()
            press(app.buttons["home.swipe"], app: app)
            let screenshot = app.buttons["category.screenshots"]
            for _ in 0..<6 where !screenshot.exists || !screenshot.isHittable { app.swipeUp() }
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
            press(app.buttons["home.swipe"], app: app)
            let content = app.buttons["scope.contentTypes"]
            for _ in 0..<6 where !content.exists || !content.isHittable { app.swipeUp() }
            press(content, app: app)
            let people = app.buttons["category.people"]
            for _ in 0..<5 where !people.exists || !people.isHittable { app.swipeUp() }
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
            press(app.buttons["home.resume"], app: app)
            XCTAssertTrue(app.staticTexts["workspace.progress"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 3"))
            app.terminate()
        }
    }

    func testSwipeExitCommitsOnceAndUndoRestoresCard() {
        let app = launch()
        press(app.buttons["home.swipe"], app: app)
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
        press(app.buttons["workspace.undo"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 12"))
        press(app.buttons["swipe.delete"], app: app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: kept, object: nil)], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("1 / 12"))
        XCTAssertTrue(app.buttons["workspace.review"].label.contains("1"))
        press(app.buttons["workspace.undo"], app: app)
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
        let ready = NSPredicate { _, _ in app.buttons["home.swipe"].exists && app.buttons["home.swipe"].isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.start"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 1"), "Only the newly owned disposable photo may enter this task")
        guard app.staticTexts["workspace.progress"].label.contains("0 / 1") else { return }
        press(app.buttons["swipe.delete"], app: app)
        press(app.buttons["workspace.review"], app: app)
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
        let cancelled = NSPredicate { _, _ in app.staticTexts["review.result"].label == "Not completed. Your choices are saved." }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: cancelled, object: nil)], timeout: 15), .completed)
        let notice = app.alerts["Notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        press(notice.buttons["Got it"], app: app)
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
        XCTAssertTrue(app.buttons["home.swipe"].waitForExistence(timeout: 10))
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
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        let batch = app.buttons["home.batch"]
        let ready = NSPredicate { _, _ in batch.exists && batch.isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 30), .completed)
        app.terminate()
    }

    func testRealLibraryEntryAndBatchScrollingReadOnly() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PIXORT_REAL_ICLOUD_VALIDATION"] == "1", "Explicit real-device validation only")
        let app = validationApplication()
        app.launchArguments = ["--reset-system", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_PERFORMANCE_VALIDATION"] = "1"
        app.launchEnvironment["PIXORT_DISABLE_ANALYSIS_FOR_VALIDATION"] = "1"
        let start = Date()
        app.launch()
        let batch = app.buttons["home.batch"]
        let ready = NSPredicate { _, _ in batch.exists && batch.isEnabled }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 30), .completed)
        print("PERFORMANCE_HOME_ENTRY_SECONDS: \(Date().timeIntervalSince(start))")
        batch.tap()
        press(app.buttons["scope.start"], app: app)
        XCTAssertTrue(app.buttons["workspace.keepRemaining"].waitForExistence(timeout: 10))
        // No screenshot, selection, label write, or deletion of personal photos.
        let options = XCTMeasureOptions()
        options.iterationCount = 2
        let scroll = app.scrollViews.firstMatch
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()], options: options) {
            for _ in 0..<3 { scroll.swipeUp() }
            for _ in 0..<3 { scroll.swipeDown() }
        }
        print("PERFORMANCE_BATCH_NAVIGATION: \(app.navigationBars.firstMatch.identifier)")
        XCTAssertTrue(app.buttons["workspace.review"].isHittable)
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
            let allowPhotos = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            if allowPhotos.waitForExistence(timeout: 3) { allowPhotos.tap() }
            let title = language == "en" ? "Use mobile data to download iCloud originals?" : "使用流量下载 iCloud 原件？"
            let prompt = app.alerts[title]
            XCTAssertTrue(prompt.waitForExistence(timeout: 15))
            let sortFrameDuringUpdate = app.buttons["home.batch"].frame
            attachDesignScreenshot("Cellular-consent-\(language)-home")
            prompt.buttons[language == "en" ? "Analyze local photos only" : "仅分析本地照片"].tap()
            XCTAssertTrue(app.staticTexts["home.analysisComplete"].waitForExistence(timeout: 10))
            XCTAssertFalse(sortFrameDuringUpdate.isEmpty)
            XCTAssertEqual(app.buttons["home.batch"].frame, sortFrameDuringUpdate)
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
            press(app.buttons["home.batch"], app: app)
            press(app.buttons["scope.preset.randomTwenty"], app: app)
            attachDesignScreenshot("Small-round-\(language)-scope")
            press(app.buttons["scope.start"], app: app)
            // Settle the lazy grid before targeting a button above it. A cached
            // accessibility frame can otherwise land on the first tile.
            app.scrollViews.firstMatch.swipeDown()
            attachDesignScreenshot("Small-round-\(language)-before-keep")
            print("SMALL_ROUND_KEEP_TARGET: \(app.buttons["workspace.keepRemaining"].debugDescription)")
            press(app.buttons["workspace.keepRemaining"], app: app)
            XCTAssertEqual(app.staticTexts["workspace.progress"].label,
                           language == "en" ? "Reviewed 12 / 12" : "已决定 12 / 12")
            let complete = app.staticTexts[language == "en" ? "Round complete" : "本轮已完成"]
            for _ in 0..<6 where !complete.isHittable { app.swipeUp() }
            XCTAssertTrue(complete.isHittable)
            XCTAssertFalse(app.buttons["workspace.nextRound"].exists, "All 12 fixtures were kept, so none are new")
            attachDesignScreenshot("Small-round-\(language)-all-kept")
            app.terminate()
            app.launchArguments = ["--offline-demo", "-kacha.language", language, "-kacha.appearance", appearance]
            app.launch()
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
        press(app.buttons["home.swipe"], app: app)
        for _ in 0..<6 where !app.buttons["scope.preset.randomTwenty"].exists { app.swipeUp() }
        press(app.buttons["scope.preset.randomTwenty"], app: app)
        capture(app, "Design-skills-accessibility-scope")
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.later"], app: app)
        press(app.buttons["swipe.keep"], app: app)
        let progress = app.staticTexts["workspace.progress"].label
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        press(app.buttons["home.batch"], app: app)
        for _ in 0..<6 where !app.buttons["scope.resume"].exists { app.swipeUp() }
        press(app.buttons["scope.resume"], app: app)
        XCTAssertEqual(app.staticTexts["workspace.progress"].label, progress)
        XCTAssertEqual(app.segmentedControls["workspace.mode"].buttons["Swipe"].isSelected, true)
        app.terminate()
        app.launchArguments = ["--offline-demo", "-kacha.language", "en"]
        app.launch()
        press(app.buttons["home.pending"], app: app)
        let later = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.commit"].isEnabled, "Later was not silently promoted to deletion")
        attachDesignScreenshot("Small-round-later-restored")
        app.terminate()
    }

    /// Uses dedicated simulator samples or the explicitly scoped owned device fixtures.
    func testAnalysisStartsAutomaticallyOnHomeAndSurvivesRelaunch() throws {
        for language in ["zh-Hans", "en"] {
            let app = validationApplication()
            try configureControlledLibrary(app)
            app.launchArguments = ["--reset-system", "-kacha.language", language]
            app.launch()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            let ready = NSPredicate { _, _ in app.buttons["home.batch"].exists && app.buttons["home.batch"].isEnabled }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed,
                           "Grant the test app access to the dedicated test photos")
            guard app.buttons["home.batch"].isEnabled else { return }
            // Stay on Home until automatic analysis has completed; never tap a
            // category or the analysis button to trigger this scan.
            // The startup scheduler coalesces changes for 500 ms. Waiting on a
            // visible completion signal avoids confusing that delay with completion.
            XCTAssertTrue(app.staticTexts["home.analysisComplete"].waitForExistence(timeout: 60))
            attachDesignScreenshot("Auto-analysis-\(language)-home")
            press(app.buttons["home.batch"], app: app)
            for _ in 0..<6 where !app.buttons["scope.analyze"].isHittable { app.swipeUp() }
            XCTAssertTrue(app.buttons["scope.analyze"].isHittable, "Analysis must be visible beside the categories")
            let category = app.buttons["category.similar"]
            XCTAssertTrue(app.staticTexts["scope.analysisComplete"].waitForExistence(timeout: 60))
            let completedLabel = category.label
            XCTAssertFalse(completedLabel.contains(language == "en" ? "Not analyzed" : "待分析"))
            attachDesignScreenshot("Analysis-\(language)-complete")
            app.terminate()
            app.launchArguments = ["-kacha.language", language]
            app.launch()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
            XCTAssertTrue(app.staticTexts["home.analysisComplete"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.progressIndicators["home.analysisProgress"].exists)
            press(app.buttons["home.batch"], app: app)
            for _ in 0..<6 where !app.buttons["scope.analyze"].isHittable { app.swipeUp() }
            XCTAssertTrue(app.staticTexts["scope.analysisComplete"].waitForExistence(timeout: 10))
            XCTAssertEqual(app.buttons["category.similar"].label, completedLabel)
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
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            let ready = NSPredicate { _, _ in app.buttons["home.batch"].exists && app.buttons["home.batch"].isEnabled }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
            press(app.buttons["home.settings"], app: app)
            let setting = app.switches["settings.automaticAnalysis"]
            XCTAssertTrue(setting.waitForExistence(timeout: 5))
            if setting.value as? String == "1" {
                setting.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).press(forDuration: 0.15)
            }
            XCTAssertEqual(setting.value as? String, "0")
            attachDesignScreenshot("Analysis-switch-\(language)-settings-off")
            app.terminate()
            // Clear only the test analysis results, preserving the saved switch.
            app.launch()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 20), .completed)
            press(app.buttons["home.batch"], app: app)
            let scopeSwitch = app.switches["scope.automaticAnalysis"]
            for _ in 0..<6 where !scopeSwitch.exists || !scopeSwitch.isHittable { app.swipeUp() }
            XCTAssertTrue(scopeSwitch.waitForExistence(timeout: 5))
            XCTAssertEqual(scopeSwitch.value as? String, "0")
            press(app.buttons["category.similar"], app: app)
            XCTAssertTrue(app.buttons["category.similar"].label.contains(language == "en" ? "Not analyzed" : "待分析"))
            XCTAssertFalse(app.staticTexts["scope.analysisComplete"].exists)
            let manual = app.buttons["scope.analyze"]
            for _ in 0..<3 where !manual.isHittable { app.swipeUp() }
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
            XCTAssertTrue(app.buttons["home.swipe"].waitForExistence(timeout: 10))
            attachDesignScreenshot("Design-A-\(appearance)-home")
            press(app.buttons["home.swipe"], app: app)
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.buttons["swipe.keep"].isHittable)
            attachDesignScreenshot("Design-A-\(appearance)-workspace")
            press(app.buttons["swipe.delete"], app: app)
            press(app.buttons["swipe.keep"], app: app)
            press(app.buttons["swipe.delete"], app: app)
            press(app.buttons["workspace.review"], app: app)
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
        XCTAssertTrue(deny.waitForExistence(timeout: 10), "A fresh system entry must request photo access")
        add(XCTAttachment(screenshot: XCUIScreen.main.screenshot()))
        if deny.exists { deny.tap() }
        XCTAssertTrue(app.buttons["home.permissionSettings"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home.swipe"].isEnabled)
        XCTAssertFalse(app.buttons["home.connect"].exists)
        add(XCTAttachment(screenshot: XCUIScreen.main.screenshot()))
        app.terminate()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["home.permissionSettings"].waitForExistence(timeout: 10))
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "Denied access must not repeatedly request permission")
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
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["允许完全访问", "Allow Full Access"])).firstMatch
            XCTAssertTrue(allow.waitForExistence(timeout: 10))
            guard allow.exists else { return }
            allow.tap()
            let restored = NSPredicate { _, _ in app.buttons["home.batch"].isEnabled && !app.buttons["home.permissionSettings"].exists }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)], timeout: 20), .completed)
        }
    }

    func testReviewBulkSelectDeselectAndRemove() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.delete"], app: app)
        press(app.buttons["swipe.delete"], app: app)
        press(app.buttons["workspace.review"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].isEnabled)
        XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "2 selected items")
        press(app.buttons["review.selectAll"], app: app)
        XCTAssertFalse(app.buttons["review.commit"].isEnabled)
        press(app.buttons["review.selectAll"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].isEnabled)
        XCTAssertEqual(app.buttons["review.selectAll"].label, "Deselect all")
        press(app.buttons["review.keepSelected"], app: app)
        XCTAssertFalse(app.buttons["review.commit"].isEnabled)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).count, 0)
        app.terminate()
        app.launchArguments = ["--offline-demo", "-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        XCTAssertFalse(app.buttons["home.pending"].exists)
    }

    func testSimilarCloudSampleCanBeToggledAndSubmittedFromComparison() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", "light"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        press(app.buttons["home.batch"], app: app)
        press(app.buttons["category.similar"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["workspace.compare.demo-similar-2"], app: app)
        let local = app.buttons["compare.delete.demo-6"]
        let cloud = app.buttons["compare.delete.demo-7"]
        press(local, app: app)
        press(cloud, app: app)
        XCTAssertTrue(cloud.isSelected)
        press(cloud, app: app)
        XCTAssertFalse(cloud.isSelected)
        XCTAssertTrue(local.isSelected)
        press(cloud, app: app)
        press(app.navigationBars.buttons["完成"], app: app)
        press(app.buttons["workspace.review"], app: app)
        XCTAssertEqual(app.staticTexts["review.selectionCount"].label, "已选 2 项")
        press(app.buttons["review.commit"], app: app)
        press(app.buttons["确认处理"], app: app)
        XCTAssertTrue(app.staticTexts["review.result"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["review.result.count"].label, "2 张照片")
        XCTAssertEqual(app.staticTexts["review.result.percentage"].label, "16.7%")
        XCTAssertTrue(app.staticTexts["review.result.space"].label.contains("MB"))
        XCTAssertTrue(app.buttons["review.done"].isHittable)
        XCTAssertTrue(app.navigationBars["整理结果"].exists)
        capture(app, "Pixort-zh-Hans-deletion-summary")
    }

    /// Captures the production UI with synthetic artwork for both store localizations.
    func testStoreScreenshotsWithConfirmedBrand() {
        for (locale, language) in [("en-US", "en"), ("zh-Hans", "zh-Hans")] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language, "-kacha.appearance", "light"]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            XCTAssertTrue(app.buttons["home.swipe"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.staticTexts["图甄"].exists)
            capture(app, "Store-\(locale)-01-home")
            press(app.buttons["home.swipe"], app: app)
            capture(app, "Store-\(locale)-02-scope")
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.buttons["swipe.keep"].waitForExistence(timeout: 5))
            capture(app, "Store-\(locale)-03-swipe")

            press(app.buttons["swipe.keep"], app: app)
            press(app.buttons["swipe.delete"], app: app)
            press(app.buttons["swipe.delete"], app: app)
            press(app.buttons["workspace.review"], app: app)
            XCTAssertTrue(app.buttons["review.commit"].isEnabled)
            let estimate = language == "en" ? "to free" : "约可释放"
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", estimate)).firstMatch.exists)
            capture(app, "Store-\(locale)-04-review")

            app.terminate()
            app.launchArguments.removeAll { $0 == "--reset-demo" }
            app.launch()
            press(app.buttons["home.history"], app: app)
            let overview = language == "en" ? "Overall progress" : "总整理进度"
            XCTAssertTrue(app.staticTexts[overview].exists)
            capture(app, "Store-\(locale)-05-progress")
            app.terminate()
        }
    }

    func testPhotoActionsStayReachableAndUndoPreservesProgress() {
        let app = validationApplication()
        app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "en", "-kacha.appearance", "dark"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["category.screenshots"], app: app)
        capture(app, "Experience photo type selection")
        press(app.buttons["scope.start"], app: app)
        for id in ["swipe.delete", "swipe.keep", "swipe.later", "swipe.protect"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.isHittable, "\(id) must be reachable without scrolling")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertLessThanOrEqual(button.frame.maxY, app.buttons["workspace.review"].frame.minY)
        }
        XCTAssertGreaterThan(app.descendants(matching: .any).matching(identifier: "workspace.currentPhoto").firstMatch.frame.height, 160)
        capture(app, "Experience pinned actions")
        press(app.buttons["swipe.keep"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("1 / 2"))
        press(app.buttons["workspace.undo"], app: app)
        XCTAssertTrue(app.staticTexts["workspace.progress"].label.contains("0 / 2"))
        press(app.buttons["swipe.keep"], app: app)
        press(app.buttons["swipe.keep"], app: app)
        XCTAssertTrue(app.scrollViews["workspace.complete"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["swipe.delete"].exists)
        capture(app, "Experience completion")
    }

    func testRefreshedFlowInBothAppearances() {
        for appearance in ["light", "dark"] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", "zh-Hans", "-kacha.appearance", appearance]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
            XCTAssertTrue(app.buttons["home.swipe"].waitForExistence(timeout: 10))
            capture(app, "UI refresh \(appearance) home")
            press(app.buttons["home.swipe"], app: app)
            capture(app, "UI refresh \(appearance) scope")
            press(app.buttons["scope.location"], app: app)
            XCTAssertTrue(app.textFields["location.search"].exists)
            capture(app, "UI refresh \(appearance) places")
            press(app.buttons["location.apply"], app: app)
            press(app.buttons["scope.start"], app: app)
            XCTAssertTrue(app.buttons["swipe.keep"].exists)
            capture(app, "UI refresh \(appearance) workspace")
            press(app.buttons["swipe.keep"], app: app)
            press(app.navigationBars.buttons.element(boundBy: 0), app: app)
            XCTAssertTrue(app.buttons["home.resume"].isHittable, "The current task should be immediately reachable")
            capture(app, "UI refresh \(appearance) resume")
            app.terminate()
        }
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        var screenshot = app.screenshot()
        var previous: Data?
        let settled = NSPredicate { _, _ in
            screenshot = app.screenshot()
            let current = screenshot.pngRepresentation
            defer { previous = current }
            return previous == current
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 5), .completed)
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    /// Check rendered pixels: accessibility labels alone remain present when the title is invisible.
    func testScopeStartTitleIsVisibleInDarkAndLightAppearances() throws {
        for appearance in ["dark", "light"] {
            for language in ["zh-Hans", "en"] {
                let app = validationApplication()
                app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language, "-kacha.appearance", appearance]
                app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
                app.launch()
                press(app.buttons["home.swipe"], app: app)
                let start = app.buttons["scope.start"]
                XCTAssertTrue(start.isEnabled)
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
        press(app.buttons["home.swipe"], app: app)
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
        press(app.buttons["home.swipe"], app: app)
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
        XCTAssertTrue(app.buttons["home.connect"].waitForExistence(timeout: 15))
        press(app.buttons["home.connect"], app: app)
        // Do not auto-accept full access. Let the user select a few suitable test photos.
        let connected = NSPredicate { _, _ in app.staticTexts["系统相册"].exists && !app.buttons["home.connect"].exists }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: connected, object: nil)], timeout: 180), .completed,
                       "Select test photos in the iPhone permission dialog to continue")
        guard !app.buttons["home.connect"].exists else { return }
        let loadStart = Date()
        let readyToSort = NSPredicate { _, _ in app.buttons["home.swipe"].exists && app.buttons["home.swipe"].isEnabled }
        let libraryReady = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: readyToSort, object: nil)], timeout: 180)
        XCTAssertEqual(libraryReady, .completed, "Wait until the real library finishes loading before tapping a disabled entry")
        print("REAL_LIBRARY_LOAD_WAIT_SECONDS: \(Date().timeIntervalSince(loadStart))")
        guard libraryReady == .completed else { return }
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.origins"], app: app)
        // Only index the two clearly marked integration fixtures, even if the owner granted full access.
        let fixtureAlbum = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kacha Test Photos (safe to delete)")).firstMatch
        for _ in 0..<12 where !fixtureAlbum.exists || !fixtureAlbum.isHittable { app.swipeUp() }
        XCTAssertTrue(fixtureAlbum.exists, "Prepare the opt-in PhotoKit fixtures before this UI test")
        guard fixtureAlbum.exists else { return }
        press(fixtureAlbum, app: app)
        let isFixtureScope = app.staticTexts["filters.count"].label == "符合条件 2 项"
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
        let count = app.staticTexts["filters.count"].label
        XCTAssertEqual(count, "符合条件 1 项", "The model filter must exclude the fixture without camera metadata")
        press(app.buttons["filters.apply"], app: app)
        XCTAssertTrue(app.buttons["scope.start"].isEnabled)
        // Stop before the photo workspace. No personal-photo screenshot attachment is recorded.
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        app.terminate()
        app.launchArguments = ["-kacha.language", "zh-Hans", "-kacha.appearance", "system"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        let restoredLibraryReady = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: readyToSort, object: nil)], timeout: 180)
        XCTAssertEqual(restoredLibraryReady, .completed)
        guard restoredLibraryReady == .completed else { return }
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.origins"], app: app)
        for _ in 0..<12 where !fixtureAlbum.exists || !fixtureAlbum.isHittable { app.swipeUp() }
        press(fixtureAlbum, app: app)
        let cachedModel = app.buttons[modelID]
        for _ in 0..<10 where !cachedModel.exists || !cachedModel.isHittable { filterList.swipeDown() }
        XCTAssertTrue(cachedModel.waitForExistence(timeout: 30), "The camera index must survive relaunch without rescanning")
        guard cachedModel.exists else { return }
        press(cachedModel, app: app)
        XCTAssertEqual(app.staticTexts["filters.count"].label, count)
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
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.keep"], app: app)
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        press(app.buttons["home.settings"], app: app)
        setBackdrop(true)
        XCTAssertTrue(app.buttons["settings.shuffleBackdrop"].exists)
        setBackdrop(false)
        press(app.buttons["Done"], app: app)
        press(app.buttons["home.resume"], app: app)
        XCTAssertTrue(app.buttons["workspace.undo"].isEnabled)
        app.terminate()
        app.launchArguments = ["-kacha.language", "en"]
        app.launch()
        press(app.buttons["home.settings"], app: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(picker.exists)
        setBackdrop(true)
        press(app.buttons["Done"], app: app)
        XCTAssertTrue(app.buttons["home.resume"].exists)
    }

    private func launch(largeText: Bool = false) -> XCUIApplication {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_PERFORMANCE_VALIDATION"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "en"]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["home.swipe"].waitForExistence(timeout: 10))
        return app
    }

    func testSourceFiltersAndBatchLabelsSurviveRelaunch() {
        let app = launch()
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.origins"], app: app)
        press(app.buttons["filters.camera.camera:apple|iphone 13"], app: app)
        XCTAssertTrue(app.staticTexts["filters.count"].label.contains("1 "))
        let filterShot = XCTAttachment(screenshot: app.screenshot())
        filterShot.name = "Device filter one photo"; filterShot.lifetime = .keepAlways; add(filterShot)
        press(app.buttons["filters.apply"], app: app)
        press(app.buttons["scope.tagging"], app: app)
        XCTAssertFalse(app.buttons["tagging.apply"].isEnabled)
        press(app.buttons["Select this scope"], app: app)
        press(app.buttons["tagging.apply"], app: app)
        press(app.buttons["Saved from WeChat"], app: app)
        press(app.alerts.buttons["Cancel"], app: app)
        XCTAssertTrue(app.buttons["tagging.apply"].isEnabled)
        press(app.buttons["tagging.apply"], app: app)
        press(app.buttons["Saved from WeChat"], app: app)
        press(app.alerts.buttons["Confirm"], app: app)
        XCTAssertTrue(app.buttons["scope.origins"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-kacha.language", "zh-Hans", "-kacha.appearance", "dark"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.origins"], app: app)
        let tag = app.buttons["filters.tag.wechat"]
        for _ in 0..<6 where !tag.exists || !tag.isHittable { app.swipeUp() }
        press(tag, app: app)
        XCTAssertTrue(app.staticTexts["filters.count"].label.contains("1"))
        let tagShot = XCTAttachment(screenshot: app.screenshot())
        tagShot.name = "Chinese dark source filter after relaunch"; tagShot.lifetime = .keepAlways; add(tagShot)
        press(app.buttons["filters.apply"], app: app)
        press(app.buttons["scope.start"], app: app)
        XCTAssertFalse(app.buttons["workspace.undo"].isEnabled, "Tagging must not create a cleaning decision")
        press(app.buttons["swipe.keep"], app: app)
        XCTAssertTrue(app.buttons["workspace.undo"].isEnabled)
    }
    private func press(_ element: XCUIElement, app: XCUIApplication, horizontalTapFraction: CGFloat? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
        if !element.waitForExistence(timeout: 5) {
            // SwiftUI List instantiates distant rows only after scrolling.
            for _ in 0..<6 {
                if element.exists { break }
                if app.staticTexts["scope.photoCount"].exists {
                    scrollScope(app)
                } else {
                    app.swipeUp()
                }
            }
        }
        XCTAssertTrue(element.exists, file: file, line: line)
        guard element.exists else { return }
        if element.identifier.hasPrefix("swipe.") {
            let footer = app.buttons["workspace.review"]
            for _ in 0..<6 {
                if element.isHittable && element.frame.maxY <= footer.frame.minY { break }
                app.scrollViews.firstMatch.swipeUp()
            }
        } else if (element.identifier.hasPrefix("scope.") || element.identifier.hasPrefix("category.")), element.identifier != "scope.start" {
            // List rows may report hittable under either fixed bar. Large rows
            // need short, bidirectional scrolling so we don't overshoot them.
            for _ in 0..<6 {
                let top = app.navigationBars.firstMatch.frame.maxY + 24
                let bottom = app.staticTexts["scope.photoCount"].frame.minY - 16
                let frame = element.frame
                if element.isHittable && frame.midY >= top && frame.maxY <= bottom { break }
                let origin = app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: app.frame.midX, dy: (top + bottom) / 2))
                let distance = min(app.frame.height * 0.25, max(80, abs(frame.midY - (top + bottom) / 2)))
                let destination = origin.withOffset(CGVector(dx: 0, dy: frame.midY < top ? distance : -distance))
                origin.press(forDuration: 0.05, thenDragTo: destination)
            }
        } else if element.identifier == "workspace.review" || element.identifier == "workspace.undo" {
            // The footer is fixed. A swipe through the photo card is a decision,
            // so wait for the footer to settle instead of scrolling the workspace.
            let reachable = NSPredicate { _, _ in element.isHittable }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reachable, object: nil)], timeout: 5),
                           .completed, file: file, line: line)
        } else {
            // A smaller phone at the largest text size can require several
            // screens of scrolling, especially after returning to Home.
            for _ in 0..<6 {
                if element.isHittable { break }
                app.swipeUp()
            }
        }
        XCTAssertTrue(element.isHittable, file: file, line: line)
        let animatedDecision = ["swipe.keep", "swipe.delete"].contains(element.identifier)
        let before = animatedDecision ? app.staticTexts["workspace.progress"].label : ""
        if let horizontalTapFraction {
            element.coordinate(withNormalizedOffset: CGVector(dx: horizontalTapFraction, dy: 0.5)).press(forDuration: 0.15)
        } else {
            #if !targetEnvironment(simulator)
            if ["Done", "完成"].contains(element.label), element.frame.minY < app.frame.height * 0.18 {
                // Leave room for the device's AssistiveTouch control at the right edge.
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
                !app.staticTexts["workspace.progress"].exists || app.staticTexts["workspace.progress"].label != before
                    || app.sheets.count > 0 || app.alerts.count > 0
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: completed, object: nil)], timeout: 5),
                           .completed, "Wait for the card exit to commit its decision", file: file, line: line)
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
        XCTAssertTrue(app.buttons["home.swipe"].exists)
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.delete"], app: app)
        press(app.buttons["workspace.review"], app: app)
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
    func testPrivacyPolicyIsBundledAndReadableInBothLanguages() {
        for (language, heading) in [("en", "Pixort Privacy Policy"), ("zh-Hans", "图甄隐私政策")] {
            let app = validationApplication()
            app.launchArguments = ["--reset-demo", "--offline-demo", "-kacha.language", language]
            app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
            app.launch()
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
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.start"], app: app)
        press(app.buttons["swipe.later"], app: app)
        press(app.buttons["swipe.delete"], app: app)
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        XCTAssertTrue(app.buttons["home.pending"].label.contains("2 items"))
        press(app.buttons["home.settings"], app: app)
        press(app.buttons.matching(NSPredicate(format: "label == %@", "简体中文")).firstMatch, app: app)
        press(app.buttons["完成"], app: app)
        XCTAssertTrue(app.buttons["home.pending"].label.contains("2 项"))
        app.terminate()
        app.launchArguments = ["-kacha.language", "en"]
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["recovery.review"].waitForExistence(timeout: 10))
        press(app.buttons["recovery.review"], app: app)
        XCTAssertTrue(app.buttons["review.commit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["review.commit"].isEnabled, "Recovered choices must be explicitly reselected")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "review.select.")).count, 2)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Recovered choices are unchecked"; shot.lifetime = .keepAlways; add(shot)
    }

    func testProtectionSurvivesRelaunchAndOnlyCollectionCanUnlock() {
        let app = launch()
        press(app.buttons["home.swipe"], app: app)
        press(app.buttons["scope.start"], app: app)
        XCTAssertEqual(app.buttons["swipe.delete"].label, "Delete")
        XCTAssertEqual(app.buttons["swipe.keep"].label, "Keep")
        press(app.buttons["swipe.protect"], app: app)
        XCTAssertFalse(app.buttons["workspace.undo"].isEnabled, "Protect must not add a reversible decision")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Sorting actions with protection"; shot.lifetime = .keepAlways; add(shot)
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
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

    func testSimilarQuickMissionAlwaysVisibleAndOneTapCleanup() {
        let app = validationApplication()
        app.launchEnvironment["PIXORT_DEMO_FIXTURES"] = "1"
        app.launchArguments = ["--reset-demo", "-kacha.language", "zh-Hans"]
        app.launch()

        let similarCard = app.buttons["home.quick.similar"]
        for _ in 0..<4 where !similarCard.exists || !similarCard.isHittable { app.swipeUp() }
        XCTAssertTrue(similarCard.waitForExistence(timeout: 5))
        XCTAssertTrue(similarCard.isEnabled)
        press(similarCard, app: app)

        // Reason text should not be displayed on similar group cards.
        XCTAssertFalse(app.staticTexts["已收藏 · 演示分组"].exists)
        XCTAssertFalse(app.staticTexts["预览可用 · 演示分组"].exists)
        let quickClean = app.buttons["workspace.similarQuickClean"]
        XCTAssertTrue(quickClean.waitForExistence(timeout: 5))
        XCTAssertFalse(quickClean.isEnabled, "One-tap cleanup stays disabled until at least one photo is marked ✕")
        capture(app, "Similar-X-01-initial")

        // Use "只留推荐" on group 1 (marks non-suggested photos with red ✕),
        // and manually tap demo-6 in group 2 to mark it with red ✕ (keeping demo-7).
        let markGroup1 = app.buttons["workspace.markOthers.demo-similar-1"]
        XCTAssertTrue(markGroup1.waitForExistence(timeout: 5))
        press(markGroup1, app: app)
        let markDemo6 = app.buttons["photo.demo-6"]
        for _ in 0..<3 where !markDemo6.exists || !markDemo6.isHittable { app.swipeUp() }
        press(markDemo6, app: app)
        XCTAssertTrue(markDemo6.isSelected)
        XCTAssertTrue(quickClean.isEnabled)
        capture(app, "Similar-X-02-marked-x")

        press(quickClean, app: app)
        press(app.buttons["确认清理"], app: app)
        XCTAssertTrue(app.staticTexts["本轮已完成"].waitForExistence(timeout: 8))
        capture(app, "Similar-X-03-after-cleanup")

        // Return to Home: "相似速清" must still be shown, now disabled / grayed out with "暂无相似照片".
        press(app.navigationBars.buttons.element(boundBy: 0), app: app)
        for _ in 0..<4 where !similarCard.exists { app.swipeUp() }
        XCTAssertTrue(similarCard.waitForExistence(timeout: 5))
        XCTAssertFalse(similarCard.isEnabled, "Similar quick mission must stay visible and disabled when 0 groups remain")
        XCTAssertTrue(similarCard.label.contains("暂无相似照片"))
        capture(app, "Similar-X-04-home-disabled")
    }
}
