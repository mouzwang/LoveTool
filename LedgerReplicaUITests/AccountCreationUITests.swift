import XCTest

final class AccountCreationUITests: XCTestCase {
    func testSavingsAccountPersistsAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()

        let assetsTab = app.buttons["资产"]
        XCTAssertTrue(assetsTab.waitForExistence(timeout: 5))
        assetsTab.tap()

        let addAccount = app.buttons["添加账户"].firstMatch
        XCTAssertTrue(addAccount.waitForExistence(timeout: 5))
        addAccount.tap()

        let savingsCard = app.buttons["储蓄卡"]
        XCTAssertTrue(savingsCard.waitForExistence(timeout: 5))
        savingsCard.tap()
        let bank = app.buttons["招商银行"]
        XCTAssertTrue(bank.waitForExistence(timeout: 5))
        bank.tap()

        let nameField = app.textFields["account-name-field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.clearAndType("日常储蓄卡")

        let balanceField = app.textFields["account-balance-field"]
        balanceField.tap()
        balanceField.clearAndType("100.50")

        app.buttons["save-account-button"].tap()
        XCTAssertTrue(app.staticTexts["日常储蓄卡"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = []
        app.launch()
        app.buttons["资产"].tap()

        XCTAssertTrue(app.staticTexts["日常储蓄卡"].waitForExistence(timeout: 5))
        app.staticTexts["日常储蓄卡"].tap()
        XCTAssertTrue(app.navigationBars["账户详情"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["记一笔"].exists)
        XCTAssertTrue(app.buttons["AI 记账"].exists)
        XCTAssertFalse(app.navigationBars.buttons["记一笔"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Account balance card with bookkeeping actions"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["AI 记账"].tap()
        XCTAssertTrue(app.navigationBars["AI 记账"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["账户详情"].waitForExistence(timeout: 5))
    }
}

private extension XCUIElement {
    func clearAndType(_ text: String) {
        guard let value = value as? String else {
            typeText(text)
            return
        }
        let deleteSequence = String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count)
        typeText(deleteSequence + text)
    }
}
