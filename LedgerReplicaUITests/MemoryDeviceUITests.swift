import XCTest

/// Safe on a personal phone: no finance reset, no real-photo selection, and all
/// writes go to the DEBUG-only MemoriesDeviceQA directory.
final class MemoryDeviceUITests: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func globe(_ app: XCUIApplication) -> XCUIElement {
        if !app.descendants(matching: .any)["memory_globe"].firstMatch.exists { app.buttons["memory_mode_globe"].tap() }
        return app.descendants(matching: .any)["memory_globe"].firstMatch
    }
    private func wait(_ element: XCUIElement, key: String = "label", contains value: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 20))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "%K CONTAINS %@", key, value), object: element)], timeout: 90), .completed)
    }
    private func openDetail(_ app: XCUIApplication) {
        app.buttons["memory_marker_CN_杭州市"].tap(); app.buttons["memory_preview_open"].tap()
        wait(app.staticTexts["memory_city_summary"], contains: "2 段回忆 · 31 张照片")
        app.buttons["memory_city_entry_真机测试 · 杭州30张"].tap()
        wait(app.staticTexts["memory_detail_count"], contains: "1 / 30")
    }
    func test01PhysicalGlobeGesturesViewPersistenceAndPerformance() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-memory-device-qa", "-ui-testing-memory-device-qa-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 30)); app.openToolFromToolbox("回忆")
        wait(app.staticTexts["memory_summary"], contains: "2 座城市 · 3 段回忆")
        wait(globe(app), key: "value", contains: "已加载")
        XCTAssertTrue((globe(app).value as? String ?? "").contains("经度105.0"))
        XCTAssertFalse(app.buttons["memory_marker_FR_Paris"].exists)
        capture(app, "Phone-China-home")
        let options = XCTMeasureOptions(); options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            globe(app).swipeLeft(); globe(app).swipeRight()
            globe(app).pinch(withScale: 0.8, velocity: -1)
            globe(app).pinch(withScale: 1.3, velocity: 1)
            app.buttons["memory_fit_footprints"].tap()
        }
        wait(globe(app), key: "value", contains: "经度105.0")
        globe(app).swipeLeft()
        let rotated = globe(app).value as? String ?? ""
        app.openToolFromToolbox("记账"); app.buttons["资产"].tap(); XCTAssertTrue(app.staticTexts["净资产"].waitForExistence(timeout: 15))
        app.openToolFromToolbox("回忆"); XCTAssertEqual(globe(app).value as? String ?? "", rotated)
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertEqual(globe(app).value as? String ?? "", rotated)
        app.buttons["memory_fit_footprints"].tap()
        wait(globe(app), key: "value", contains: "经度105.0")
        capture(app, "Phone-China-after-gestures")
        app.terminate()
    }
    func test02ThirtyPhotosSaveRelaunchAndPerformance() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-memory-device-qa", "-ui-testing-memory-device-qa-reset"]
        app.launch(); XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 30)); app.openToolFromToolbox("回忆")
        wait(app.staticTexts["memory_summary"], contains: "2 座城市 · 3 段回忆")
        wait(globe(app), key: "value", contains: "已加载")
        let options = XCTMeasureOptions(); options.iterationCount = 3
        openDetail(app); capture(app, "Phone-thirty-photo-detail")
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            app.descendants(matching: .any)["memory_photo_pager"].firstMatch.swipeLeft()
            app.descendants(matching: .any)["memory_photo_pager"].firstMatch.swipeRight()
            app.buttons["memory_detail_photo_0"].tap()
            XCTAssertTrue(app.buttons["关闭照片"].waitForExistence(timeout: 10))
            app.scrollViews.firstMatch.pinch(withScale: 2, velocity: 1)
            app.buttons["关闭照片"].tap()
        }
        wait(app.staticTexts["memory_detail_count"], contains: "1 / 30")
        for index in 1...3 {
            app.buttons["memory_edit"].tap()
            let title = app.textFields["memory_title"]
            for _ in 0..<3 { if title.isHittable { break }; app.swipeUp() }
            title.tap()
            let value = title.value as? String ?? ""
            title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count) + "真机保存\(index)")
            if app.toolbars.buttons["完成"].exists { app.toolbars.buttons["完成"].tap() }
            app.buttons["memory_save"].tap()
            wait(app.staticTexts["memory_detail_title"], contains: "真机保存\(index)")
            wait(app.staticTexts["memory_detail_count"], contains: "1 / 30")
            app.terminate(); app.launchArguments = ["-ui-testing-memory-device-qa"]; app.launch()
            app.openToolFromToolbox("回忆")
            wait(globe(app), key: "value", contains: "经度105.0")
            wait(app.staticTexts["memory_summary"], contains: "2 座城市 · 3 段回忆")
            app.buttons["memory_marker_CN_杭州市"].tap(); app.buttons["memory_preview_open"].tap()
            wait(app.staticTexts["memory_city_summary"], contains: "2 段回忆 · 31 张照片")
            app.buttons["memory_city_entry_真机保存\(index)"].tap()
            wait(app.staticTexts["memory_detail_count"], contains: "1 / 30")
        }
        capture(app, "Phone-saved-and-reopened")
        app.terminate(); app.launch(); app.openToolFromToolbox("回忆")
        wait(globe(app), key: "value", contains: "经度105.0")
        app.buttons["memory_all_cities"].tap(); app.buttons["memory_list_FR_Paris"].tap()
        wait(app.staticTexts["memory_city_summary"], contains: "1 段回忆 · 2 张照片")
        capture(app, "Phone-overseas-city")
        // End with the ordinary app and remove only the synthetic QA directory.
        app.terminate(); app.launchArguments = ["-ui-testing-memory-device-qa-cleanup"]; app.launch()
        app.openToolFromToolbox("回忆"); XCTAssertTrue(app.staticTexts["memory_home_title"].waitForExistence(timeout: 20))
        wait(globe(app), key: "value", contains: "已加载")
        capture(app, "Phone-real-memory-home")
        app.terminate(); app.launchArguments = []; app.launch()
    }
    func test04AppendPhotoAfterColdLaunchRepeatedly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-memory-device-qa", "-ui-testing-memory-device-qa-reset"]
        app.launch(); XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 30)); app.openToolFromToolbox("回忆")
        wait(app.staticTexts["memory_summary"], contains: "2 座城市 · 3 段回忆")
        for index in 1...3 {
            app.terminate()
            app.launchArguments = ["-ui-testing-memory-device-qa", "-ui-testing-memory-device-qa-append"]
            app.launch(); app.openToolFromToolbox("回忆")
            wait(globe(app), key: "value", contains: "已加载")
            app.buttons["memory_marker_CN_杭州市"].tap(); app.buttons["memory_preview_open"].tap()
            wait(app.staticTexts["memory_city_summary"], contains: "2 段回忆 · \(31 + index) 张照片")
            app.buttons["memory_city_entry_真机测试 · 杭州30张"].tap()
            wait(app.staticTexts["memory_detail_count"], contains: "1 / \(30 + index)")
        }
        // A further cold launch without append verifies the last inserted photo
        // was committed rather than only visible in the current model context.
        app.terminate(); app.launchArguments = ["-ui-testing-memory-device-qa"]; app.launch()
        app.openToolFromToolbox("回忆"); wait(globe(app), key: "value", contains: "已加载")
        app.buttons["memory_marker_CN_杭州市"].tap(); app.buttons["memory_preview_open"].tap()
        wait(app.staticTexts["memory_city_summary"], contains: "2 段回忆 · 34 张照片")
        app.buttons["memory_city_entry_真机测试 · 杭州30张"].tap()
        wait(app.staticTexts["memory_detail_count"], contains: "1 / 33")
        capture(app, "Phone-cold-launch-append-persisted")
        app.terminate(); app.launchArguments = ["-ui-testing-memory-device-qa-cleanup"]; app.launch()
        app.openToolFromToolbox("回忆"); wait(globe(app), key: "value", contains: "已加载")
        app.terminate(); app.launchArguments = []; app.launch()
    }
    func test03RealLibraryPickerCancellationAndReadOnlyFinance() {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = []; app.launch()
        XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 30)); app.openToolFromToolbox("回忆")
        wait(globe(app), key: "value", contains: "已加载")
        let originalSummary = app.staticTexts["memory_summary"].label
        // Wait out the device's temporary developer launch-statistics overlay.
        app.buttons["memory_fit_footprints"].tap()
        let settle = expectation(description: "System launch overlay settles")
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { settle.fulfill() }
        wait(for: [settle], timeout: 8)
        capture(app, "Phone-real-home-clean")
        app.buttons["memory_add"].tap()
        XCTAssertTrue(app.buttons["memory_photo_picker"].waitForExistence(timeout: 10))
        app.buttons["memory_photo_picker"].tap()
        // Only exercise the system picker entry/exit; do not select private photos
        // or attach screenshots of the user's library.
        let nativeBar = app.navigationBars.matching(NSPredicate(format: "identifier IN %@", ["照片", "Photos"])).firstMatch
        let cancel = nativeBar.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15)); cancel.tap()
        wait(app.staticTexts["memory_photo_count"], contains: "0 张照片")
        XCTAssertFalse(app.buttons["memory_save"].isEnabled)
        capture(app, "Phone-real-add-form")
        app.buttons["取消"].firstMatch.tap()
        wait(app.staticTexts["memory_summary"], contains: originalSummary)
        app.openToolFromToolbox("记账"); app.buttons["资产"].tap(); XCTAssertTrue(app.staticTexts["净资产"].waitForExistence(timeout: 15))
        app.buttons["统计"].tap(); XCTAssertTrue(app.staticTexts["收支统计"].waitForExistence(timeout: 15))
        app.buttons["账本"].tap(); XCTAssertTrue(app.staticTexts["ledger_title"].waitForExistence(timeout: 15))
        app.openToolFromToolbox("回忆"); wait(globe(app), key: "value", contains: "经度105.0")
        app.terminate(); app.launchArguments = []; app.launch()
    }
}
