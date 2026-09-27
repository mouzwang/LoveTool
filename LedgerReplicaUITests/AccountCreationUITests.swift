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

    func testSettingsViewHasNoMembershipEntry() {
        let app = XCUIApplication()
        app.launch()

        let avatarButton = app.buttons["ledger_avatar_button"]
        XCTAssertTrue(avatarButton.waitForExistence(timeout: 5), "首页应存在设置头像入口")
        avatarButton.tap()

        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5), "应进入设置页")

        // 验证会员入口已被彻底移除
        XCTAssertFalse(app.staticTexts["会员超值购买"].exists, "设置页不应存在会员超值购买")
        XCTAssertFalse(app.staticTexts["普通用户"].exists, "设置页不应存在普通用户等级标签")

        // 验证其他设置模块正常存在
        XCTAssertTrue(app.staticTexts["智能记账"].exists, "设置页应包含智能记账")
        XCTAssertTrue(app.staticTexts["周期记账"].exists, "设置页应包含周期记账")
        XCTAssertTrue(app.staticTexts["局域网同步"].exists, "设置页应包含局域网同步")

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "SettingsView-no-membership-entry"
        screenshot.lifetime = .keepAlways
        add(screenshot)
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
