import XCTest

final class GrowthShortcutUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-growth-reset", "-ui-testing-growth-mock"]
        app.launch(); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["growth_enable"].waitForExistence(timeout: 10))
        app.buttons["growth_enable"].tap(); app.alerts.buttons["启用在线处理"].tap()
        return app
    }
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func showPreview(_ app: XCUIApplication) {
        let preview = app.buttons["growth_widget_preview"]
        for _ in 0..<8 { if preview.exists && preview.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(preview.waitForExistence(timeout: 3)); preview.tap()
    }
    func testShortcutSettingsWidgetStatesAndDeepLink() {
        let app = launch()
        app.buttons["语音快捷入口"].tap()
        XCTAssertTrue(app.buttons["growth_shortcut_import"].waitForExistence(timeout: 5))
        shot("Growth-shortcut-settings")
        showPreview(app)
        XCTAssertTrue(app.buttons["growth_shortcut_test"].waitForExistence(timeout: 5)); app.buttons["growth_shortcut_test"].tap()
        XCTAssertTrue(app.staticTexts["1. 先冷静，再确认双方的需求"].waitForExistence(timeout: 8))
        shot("Growth-widget-result")
        let modes = app.segmentedControls["growth_widget_modes"]
        modes.buttons["空状态"].tap()
        XCTAssertTrue(app.staticTexts["点击语音提问，回答重点会显示在这里。"].exists); shot("Growth-widget-empty")
        modes.buttons["隐藏"].tap()
        XCTAssertTrue(app.staticTexts["桌面内容已隐藏"].exists); XCTAssertFalse(app.staticTexts["1. 先冷静，再确认双方的需求"].exists)
        shot("Growth-widget-hidden")
        modes.buttons["长内容"].tap(); XCTAssertTrue(app.descendants(matching: .any)["growth_widget_voice"].firstMatch.exists); shot("Growth-widget-long")
        modes.buttons["最近回答"].tap(); app.buttons["growth_deeplink_test"].tap()
        XCTAssertTrue(app.staticTexts["growth_question"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["growth_question"].label.contains("我们又发生分歧"))
        let input = app.descendants(matching: .any)["growth_input"].firstMatch
        input.tap(); input.typeText("接下来应该说什么？"); app.buttons["growth_send"].tap()
        XCTAssertTrue(app.buttons["存为复盘"].firstMatch.waitForExistence(timeout: 10))
        shot("Growth-shortcut-continue-conversation")
        app.terminate()
        app.launchArguments = ["-ui-testing-growth-mock"]; app.launch(); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.staticTexts["growth_question"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["语音快捷入口"].tap(); showPreview(app)
        app.buttons["growth_shortcut_test"].tap()
        XCTAssertTrue(app.staticTexts["1. 先冷静，再确认双方的需求"].waitForExistence(timeout: 8))
        shot("Growth-widget-result-after-relaunch")
        XCUIDevice.shared.press(.home)
    }
    func testWidgetLargeTypeAndPrivacyToggle() {
        let app = launch()
        app.buttons["语音快捷入口"].tap(); app.swipeUp()
        let privacy = app.switches["growth_widget_hide"]
        privacy.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(privacy.value as? String, "1")
        showPreview(app)
        XCTAssertTrue(app.staticTexts["桌面内容已隐藏"].waitForExistence(timeout: 5)); shot("Growth-widget-private-preview")
        app.buttons["growth_widget_preview_done"].tap()
        privacy.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(privacy.value as? String, "0")
        app.buttons["growth_shortcut_settings_done"].tap()
        app.terminate()
        app.launchArguments = ["-ui-testing-growth-mock", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch(); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["语音快捷入口"].waitForExistence(timeout: 10)); app.buttons["语音快捷入口"].tap()
        showPreview(app)
        let modes = app.segmentedControls["growth_widget_modes"]; XCTAssertTrue(modes.waitForExistence(timeout: 5))
        modes.buttons["长内容"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["growth_widget_voice"].firstMatch.exists); shot("Growth-widget-accessibility-type")
    }
}
