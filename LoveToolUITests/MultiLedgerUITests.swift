import XCTest

final class MultiLedgerUITests: XCTestCase {
    func testSwitchAndCreateLedgerFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        // 首页检查切换账本按钮
        let switchButton = app.buttons["ledger_switch_button"]
        XCTAssertTrue(switchButton.waitForExistence(timeout: 5), "首页应有切换账本按钮")

        // 初始大标题
        let title = app.staticTexts["ledger_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "默认账本")

        // 点击切换账本按钮呼出抽屉
        switchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let newButton = app.buttons["ledger_new_button"]
        XCTAssertTrue(newButton.waitForExistence(timeout: 5), "抽屉中应有新建账本按钮")

        // 点击新建账本
        newButton.tap()

        let nameField = app.textFields["ledger_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "应出现账本名称输入框")
        nameField.tap()
        nameField.typeText("家庭公账")

        let saveButton = app.buttons["ledger_save_button"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()

        // 验证首页大标题已自动切换为新建的账本名称
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "家庭公账")

        // 再次打开抽屉切回默认账本
        XCTAssertTrue(switchButton.waitForExistence(timeout: 5))
        switchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let defaultItem = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'ledger_switch_item_默认账本'")).firstMatch
        XCTAssertTrue(defaultItem.waitForExistence(timeout: 5))
        defaultItem.tap()

        // 验证切回默认账本生效
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "默认账本")

        // 验证设置页包含多账本管理入口
        let avatarButton = app.buttons["ledger_avatar_button"]
        avatarButton.tap()

        let managementLink = app.buttons["settings_ledger_management"]
        XCTAssertTrue(managementLink.waitForExistence(timeout: 5), "设置页应有多账本管理入口")
        managementLink.tap()

        XCTAssertTrue(app.navigationBars["多账本管理"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["默认账本"].exists)
        XCTAssertTrue(app.staticTexts["家庭公账"].exists)
        XCTAssertTrue(app.staticTexts["左滑可对账本进行「归档」或「删除」。归档后数据仍完好保留，删除将清理该账本与其关联数据。"].exists)
    }

    func testCreateLedgerByCloningFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        // 首页点击切换账本呼出抽屉
        let switchButton = app.buttons["ledger_switch_button"]
        XCTAssertTrue(switchButton.waitForExistence(timeout: 5))
        switchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let newButton = app.buttons["ledger_new_button"]
        XCTAssertTrue(newButton.waitForExistence(timeout: 5))
        newButton.tap()

        // 输入新账本名称
        let nameField = app.textFields["ledger_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("复制账本测试")

        // 切换数据来源为“从已有账本复制”
        let sourceModePicker = app.segmentedControls["ledger_source_mode_picker"]
        XCTAssertTrue(sourceModePicker.waitForExistence(timeout: 5))
        sourceModePicker.buttons["从已有账本复制"].tap()

        // 验证源账本选择器与复制范围分段器出现
        let cloneScopePicker = app.segmentedControls["ledger_clone_scope_picker"]
        XCTAssertTrue(cloneScopePicker.waitForExistence(timeout: 5))
        cloneScopePicker.buttons["全量数据复制（含全部流水）"].tap()

        // 保存
        let saveButton = app.buttons["ledger_save_button"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()

        // 验证首页大标题已自动切换为新建的克隆账本名称
        let title = app.staticTexts["ledger_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "复制账本测试")
    }

    func testTapManageButtonInSwitcherSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        let switchButton = app.buttons["ledger_switch_button"]
        XCTAssertTrue(switchButton.waitForExistence(timeout: 5))
        switchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let manageButton = app.buttons["ledger_manage_button"]
        XCTAssertTrue(manageButton.waitForExistence(timeout: 5))
        manageButton.tap()

        XCTAssertTrue(app.navigationBars["多账本管理"].waitForExistence(timeout: 5))

        // Tap "完成" button to dismiss back to home
        let doneButton = app.buttons["完成"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()

        // Verify back to home
        let title = app.staticTexts["ledger_title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
    }
}
