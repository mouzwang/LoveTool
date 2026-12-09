import XCTest

/// Explicit device QA uses only GrowthShortcutQA and a deterministic model, without resetting financial data.
final class GrowthShortcutDeviceUITests: XCTestCase {
    func testHeadlessShortcutWithSyntheticExperience() {
        continueAfterFailure = false
        let shortcutUI = XCUIApplication(bundleIdentifier: "com.apple.ShortcutsUI")
        let done = NSPredicate(format: "label == %@ OR label == %@", "完成", "Done")
        for _ in 0..<3 {
            let previousCard = shortcutUI.buttons.matching(done).firstMatch
            if previousCard.exists { previousCard.tap() } else { break }
        }
        XCUIDevice.shared.press(.home)
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ui-testing-growth-device-qa", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["改进自己"].waitForExistence(timeout: 20)); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["语音快捷入口"].waitForExistence(timeout: 10)); app.buttons["语音快捷入口"].tap()
        let importer = app.buttons["growth_device_shortcut_import"]
        XCTAssertTrue(importer.waitForExistence(timeout: 5), app.debugDescription); importer.tap()
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        let shareTarget = app.cells.matching(NSPredicate(format: "label == %@ OR label == %@", "快捷指令", "Shortcuts")).firstMatch
        XCTAssertTrue(shareTarget.waitForExistence(timeout: 8), app.debugDescription); shareTarget.tap()
        XCTAssertTrue(shortcuts.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "添加快捷指令", "Add Shortcut")).firstMatch.waitForExistence(timeout: 15), shortcuts.debugDescription)
        shortcuts.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "添加快捷指令", "Add Shortcut")).firstMatch.tap()
        let replace = shortcuts.alerts.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "替换", "Replace")).firstMatch
        if replace.waitForExistence(timeout: 2) { replace.tap() }
        app.terminate() // AskGrowthIntent must start headlessly, without the prior foreground service.
        shortcuts.activate()
        let run = shortcuts.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "运行快捷指令", "Run Shortcut")).firstMatch
        let fixture = run.waitForExistence(timeout: 3) ? run : shortcuts.buttons["成长快捷验收"].firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 10), shortcuts.debugDescription)
        fixture.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let permission = NSPredicate(format: "label == %@ OR label == %@", "允许", "Allow")
        for surface in [shortcutUI, springboard, shortcuts] {
            let allow = surface.buttons.matching(permission).firstMatch
            if allow.waitForExistence(timeout: 2) { allow.tap() }
        }
        let answer = NSPredicate(format: "label CONTAINS %@", "先冷静，再确认双方的需求")
        let appeared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            shortcuts.staticTexts.matching(answer).firstMatch.exists || springboard.staticTexts.matching(answer).firstMatch.exists || shortcutUI.staticTexts.matching(answer).firstMatch.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [appeared], timeout: 20), .completed, shortcuts.debugDescription)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); screenshot.name = "Growth-device-headless-shortcut"; screenshot.lifetime = .keepAlways; add(screenshot)
        XCTAssertNotEqual(app.state, .runningForeground)
        for _ in 0..<3 {
            let closeCard = shortcutUI.buttons.matching(done).firstMatch
            if closeCard.waitForExistence(timeout: 1) { closeCard.tap() } else { break }
        }
        // Restore the previous display snapshot and remove only the synthetic QA folder.
        app.launch(); app.buttons["改进自己"].tap(); app.buttons["语音快捷入口"].tap()
        app.buttons["growth_device_shortcut_cleanup"].tap()
        app.terminate(); app.launchArguments = []; app.launch()
    }
}
