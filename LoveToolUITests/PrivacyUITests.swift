import XCTest

final class PrivacyUITests: XCTestCase {
    func testSettingsRetiresPersonalMigrationAndKeepsLedgerManagement() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()
        app.buttons["ledger_avatar_button"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let management = app.buttons["settings_ledger_management"]
        XCTAssertTrue(management.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settings_ledger_split"].exists)
        XCTAssertFalse(app.staticTexts["默认账本拆分"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "privacy-settings-retired-migration"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        management.tap()
        XCTAssertTrue(app.navigationBars["多账本管理"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["默认账本"].exists)
    }
}
