import XCTest

final class AccountCreationUITests: XCTestCase {
    func testSavingsAccountPersistsAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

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
        app.openBookkeepingFromToolbox()
        app.buttons["资产"].tap()

        XCTAssertTrue(app.staticTexts["日常储蓄卡"].waitForExistence(timeout: 5))
        let accountRow = app.descendants(matching: .any)["account-row-日常储蓄卡"].firstMatch
        XCTAssertTrue(accountRow.waitForExistence(timeout: 5))
        accountRow.tap()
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
        app.openBookkeepingFromToolbox()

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

    func testAssetsBorrowAndLendCardsUpdateDynamically() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        let assetsTab = app.buttons["资产"]
        XCTAssertTrue(assetsTab.waitForExistence(timeout: 5))
        assetsTab.tap()

        let borrowInCard = app.descendants(matching: .any).matching(identifier: "assets_total_borrow_in_card").firstMatch
        let borrowOutCard = app.descendants(matching: .any).matching(identifier: "assets_total_borrow_out_card").firstMatch
        XCTAssertTrue(borrowInCard.waitForExistence(timeout: 5))
        XCTAssertTrue(borrowOutCard.waitForExistence(timeout: 5))

        let borrowInAmount = app.staticTexts["assets_total_borrow_in_amount"]
        let borrowOutAmount = app.staticTexts["assets_total_borrow_out_amount"]
        XCTAssertEqual(borrowInAmount.label, "¥0.00")
        XCTAssertEqual(borrowOutAmount.label, "¥0.00")

        let initialScreenshot = XCTAttachment(screenshot: app.screenshot())
        initialScreenshot.name = "Assets-borrow-cards-initial"
        initialScreenshot.lifetime = .keepAlways
        add(initialScreenshot)

        // 1. Add a receivable account (借出)
        let addAccount = app.buttons["添加账户"].firstMatch
        XCTAssertTrue(addAccount.waitForExistence(timeout: 5))
        addAccount.tap()

        let searchField = app.searchFields["搜索账户类型"]
        if searchField.waitForExistence(timeout: 3) {
            searchField.tap()
            searchField.typeText("借出\n")
        }

        let lentOption = app.buttons["account_type_option_lent"]
        XCTAssertTrue(lentOption.waitForExistence(timeout: 5))
        lentOption.tap()

        let nameField = app.textFields["account-name-field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.clearAndType("借出小明")

        let balanceField = app.textFields["account-balance-field"]
        balanceField.tap()
        balanceField.clearAndType("1200")

        app.buttons["save-account-button"].tap()

        XCTAssertTrue(app.staticTexts["借出小明"].waitForExistence(timeout: 5))
        XCTAssertEqual(borrowOutAmount.label, "¥1,200.00")
        XCTAssertEqual(borrowInAmount.label, "¥0.00")

        // 2. Add a payable account (借入)
        addAccount.tap()
        sleep(1)

        let searchField2 = app.searchFields["搜索账户类型"]
        if searchField2.waitForExistence(timeout: 5) {
            searchField2.tap()
            sleep(1)
            searchField2.typeText("借入\n")
        }

        let borrowOption = app.buttons["account_type_option_borrowed"]
        XCTAssertTrue(borrowOption.waitForExistence(timeout: 5))
        borrowOption.tap()

        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.clearAndType("朋友借入")

        balanceField.tap()
        balanceField.clearAndType("3500")

        app.buttons["save-account-button"].tap()

        XCTAssertTrue(app.staticTexts["朋友借入"].waitForExistence(timeout: 5))
        XCTAssertEqual(borrowInAmount.label, "¥3,500.00")
        XCTAssertEqual(borrowOutAmount.label, "¥1,200.00")

        let updatedScreenshot = XCTAttachment(screenshot: app.screenshot())
        updatedScreenshot.name = "Assets-borrow-cards-updated"
        updatedScreenshot.lifetime = .keepAlways
        add(updatedScreenshot)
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
