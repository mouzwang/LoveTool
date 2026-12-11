import XCTest

final class QuickEntryUITests: XCTestCase {
    func testInstalledShortcutStartsInteractiveFlow() {
        let shortcutsUI = XCUIApplication(bundleIdentifier: "com.apple.ShortcutsUI")
        let leftoverDone = shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch
        if leftoverDone.exists { leftoverDone.tap() }
        let ledgerApp = XCUIApplication()
        ledgerApp.launchArguments = ["-ui-testing-reset"]
        ledgerApp.launch()
        createTestAccount(in: ledgerApp)
        ledgerApp.launchArguments = []
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.launch()
        let shortcutTile = shortcuts.buttons.matching(NSPredicate(format: "label CONTAINS %@", "双击自动记账")).firstMatch
        XCTAssertTrue(shortcutTile.waitForExistence(timeout: 10), "导入后应能找到双击自动记账")
        shortcutTile.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Always Allow"]
        if allow.waitForExistence(timeout: 5) {
            allow.tap()
        }
        sleep(8)
        let firstPrompt = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        firstPrompt.name = "QuickEntry-shortcut-first-prompt"
        firstPrompt.lifetime = .keepAlways
        add(firstPrompt)
        let manualAmountOption = shortcutsUI.staticTexts["手动输入其他金额"]
        XCTAssertTrue(manualAmountOption.waitForExistence(timeout: 5))
        manualAmountOption.tap()
        sleep(2)
        let manualPrompt = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        manualPrompt.name = "QuickEntry-manual-amount-prompt"
        manualPrompt.lifetime = .keepAlways
        add(manualPrompt)
        let amountField = shortcutsUI.textFields.firstMatch
        XCTAssertTrue(amountField.waitForExistence(timeout: 5))
        amountField.tap()
        amountField.typeText("12.34")
        let typedAmount = amountField.value as? String
        XCTAssertTrue(
            typedAmount == "12.34" || typedAmount == "12。34",
            "系统数字键盘应保留可解析的小数金额：\(typedAmount ?? "nil")"
        )
        shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        sleep(2)
        let accountPrompt = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        accountPrompt.name = "QuickEntry-account-prompt"
        accountPrompt.lifetime = .keepAlways
        add(accountPrompt)
        let accountOption = shortcutsUI.staticTexts["快捷测试卡 · 默认账本"]
        XCTAssertTrue(accountOption.waitForExistence(timeout: 5))
        accountOption.tap()
        sleep(2)
        let categoryPrompt = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        categoryPrompt.name = "QuickEntry-category-prompt"
        categoryPrompt.lifetime = .keepAlways
        add(categoryPrompt)
        XCTAssertTrue(shortcutsUI.staticTexts["选择消费分类"].waitForExistence(timeout: 5))
        shortcutsUI.staticTexts["食品酒水"].tap()
        sleep(2)
        let notePrompt = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        notePrompt.name = "QuickEntry-note-prompt"
        notePrompt.lifetime = .keepAlways
        add(notePrompt)
        let noteField = shortcutsUI.textFields["备注"]
        XCTAssertTrue(noteField.waitForExistence(timeout: 5))
        noteField.tap()
        noteField.typeText("午餐测试")
        shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        sleep(2)
        let confirmation = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        confirmation.name = "QuickEntry-final-confirmation"
        confirmation.lifetime = .keepAlways
        add(confirmation)
        XCTAssertTrue(shortcutsUI.staticTexts["12.34"].waitForExistence(timeout: 5))
        XCTAssertTrue(shortcutsUI.staticTexts["快捷测试卡"].exists)
        XCTAssertTrue(shortcutsUI.staticTexts["食品酒水"].exists)
        XCTAssertTrue(shortcutsUI.staticTexts["午餐测试"].exists)
        shortcutsUI.buttons["Continue"].tap()
        let success = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        success.name = "QuickEntry-shortcut-saved"
        success.lifetime = .keepAlways
        add(success)
        XCTAssertTrue(shortcutsUI.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "记账成功")).firstMatch.waitForExistence(timeout: 5))
        shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        ledgerApp.activate()
        let accountRow = ledgerApp.buttons["account-row-快捷测试卡"]
        XCTAssertTrue(accountRow.waitForExistence(timeout: 10))
        XCTAssertTrue(accountRow.label.contains("-¥12.34"))
        let transactionRow = ledgerApp.descendants(matching: .any)
            .matching(identifier: "transaction-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "午餐测试"))
            .firstMatch
        XCTAssertTrue(transactionRow.waitForExistence(timeout: 10))
        XCTAssertTrue(transactionRow.label.contains("-¥12.34"))
        let ledgerScreenshot = XCTAttachment(screenshot: ledgerApp.screenshot())
        ledgerScreenshot.name = "QuickEntry-ledger-verified"
        ledgerScreenshot.lifetime = .keepAlways
        add(ledgerScreenshot)
    }

    func testInstalledShortcutCancelDoesNotRecord() {
        let shortcutsUI = XCUIApplication(bundleIdentifier: "com.apple.ShortcutsUI")
        let leftoverDone = shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch
        if leftoverDone.exists { leftoverDone.tap() }
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()
        createTestAccount(in: app)
        app.launchArguments = []

        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.launch()
        let tile = shortcuts.buttons.matching(NSPredicate(format: "label CONTAINS %@", "双击自动记账")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Always Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(shortcutsUI.staticTexts["确认本笔实付金额"].waitForExistence(timeout: 15))
        shortcutsUI.staticTexts["手动输入其他金额"].tap()
        let amountField = shortcutsUI.textFields["手动金额"]
        XCTAssertTrue(amountField.waitForExistence(timeout: 5))
        amountField.tap()
        amountField.typeText("5")
        shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        XCTAssertTrue(shortcutsUI.staticTexts["快捷测试卡 · 默认账本"].waitForExistence(timeout: 5))
        shortcutsUI.staticTexts["快捷测试卡 · 默认账本"].tap()
        XCTAssertTrue(shortcutsUI.staticTexts["食品酒水"].waitForExistence(timeout: 5))
        shortcutsUI.staticTexts["食品酒水"].tap()
        let noteField = shortcutsUI.textFields["备注"]
        XCTAssertTrue(noteField.waitForExistence(timeout: 5))
        shortcutsUI.buttons.matching(NSPredicate(format: "label == %@", "Done")).firstMatch.tap()
        XCTAssertTrue(shortcutsUI.staticTexts["5.00"].waitForExistence(timeout: 5))
        let confirmation = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        confirmation.name = "QuickEntry-cancel-confirmation"
        confirmation.lifetime = .keepAlways
        add(confirmation)
        shortcutsUI.buttons["Cancel"].tap()
        app.activate()
        let accountRow = app.buttons["account-row-快捷测试卡"]
        XCTAssertTrue(accountRow.waitForExistence(timeout: 10))
        XCTAssertTrue(accountRow.label.contains("¥0.00"))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "transaction-row").count, 0)
    }

    private func createTestAccount(in app: XCUIApplication) {
        let assetsTab = app.buttons["资产"]
        XCTAssertTrue(assetsTab.waitForExistence(timeout: 10))
        assetsTab.tap()
        let addAccount = app.buttons["添加账户"].firstMatch
        XCTAssertTrue(addAccount.waitForExistence(timeout: 10))
        addAccount.tap()
        let savings = app.buttons["储蓄卡"]
        XCTAssertTrue(savings.waitForExistence(timeout: 10))
        savings.tap()
        let bank = app.buttons["招商银行"]
        XCTAssertTrue(bank.waitForExistence(timeout: 10))
        bank.tap()
        let accountName = app.textFields["account-name-field"]
        XCTAssertTrue(accountName.waitForExistence(timeout: 5))
        accountName.tap()
        accountName.typeText("快捷测试卡")
        app.buttons["save-account-button"].tap()
        XCTAssertTrue(app.staticTexts["快捷测试卡"].waitForExistence(timeout: 5))
    }

    func testPhysicalDeviceBundledShortcutEntry() throws {
        guard !ProcessInfo.processInfo.environment.keys.contains("SIMULATOR_DEVICE_NAME") else {
            throw XCTSkip("真机专项验证")
        }
        let app = XCUIApplication()
        app.launch()
        app.openBookkeepingFromToolbox()
        let avatar = app.buttons["ledger_avatar_button"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 10))
        avatar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let quickEntryLink = app.buttons["settings_quick_entry"]
        XCTAssertTrue(quickEntryLink.waitForExistence(timeout: 5))
        for _ in 0..<5 where quickEntryLink.frame.maxY > app.frame.maxY - 120 {
            app.swipeUp()
        }
        XCTAssertTrue(quickEntryLink.isHittable)
        quickEntryLink.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        guard app.navigationBars["快捷记账设置"].waitForExistence(timeout: 5) else {
            XCTFail("应进入快捷记账设置")
            return
        }
        app.buttons["quick_entry_add_shortcut"].tap()
        XCTAssertFalse(app.alerts["快捷指令文件缺失"].exists)
        let shortcutsActivity = app.cells["快捷指令"]
        XCTAssertTrue(shortcutsActivity.waitForExistence(timeout: 12), "真机分享面板应提供快捷指令导入")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "QuickEntry-real-device-import-entry"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        shortcutsActivity.tap()
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        let addButton = shortcuts.buttons["添加快捷指令"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10))
        addButton.tap()
        let installed = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        installed.name = "QuickEntry-real-device-shortcut-installed"
        installed.lifetime = .keepAlways
        add(installed)
    }

    func testDefaultLedgerSettingAndBundledShortcutShare() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        let switchButton = app.buttons["ledger_switch_button"]
        XCTAssertTrue(switchButton.waitForExistence(timeout: 10))
        switchButton.tap()
        app.buttons["ledger_new_button"].tap()
        let nameField = app.textFields["ledger_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("家庭公账")
        app.buttons["ledger_save_button"].tap()

        let ledgerTitle = app.staticTexts["ledger_title"]
        XCTAssertTrue(ledgerTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(ledgerTitle.label, "家庭公账")
        let avatar = app.buttons["ledger_avatar_button"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        avatar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        let quickEntryLink = app.buttons["settings_quick_entry"]
        XCTAssertTrue(quickEntryLink.waitForExistence(timeout: 5))
        quickEntryLink.tap()
        XCTAssertTrue(app.navigationBars["快捷记账设置"].waitForExistence(timeout: 5))

        let ledgerPicker = app.buttons["quick_entry_default_ledger"]
        XCTAssertTrue(ledgerPicker.waitForExistence(timeout: 5))
        ledgerPicker.tap()
        XCTAssertTrue(app.buttons["家庭公账"].waitForExistence(timeout: 5))
        app.buttons["家庭公账"].tap()
        XCTAssertTrue(ledgerPicker.label.contains("家庭公账"))

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "QuickEntry-default-ledger"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let addShortcut = app.buttons["quick_entry_add_shortcut"]
        XCTAssertTrue(addShortcut.waitForExistence(timeout: 5))
        addShortcut.tap()
        XCTAssertFalse(app.alerts["快捷指令文件缺失"].exists)
        let shortcutsActivity = app.cells["快捷指令"]
        XCTAssertTrue(shortcutsActivity.waitForExistence(timeout: 10), "分享面板应提供快捷指令导入")

        let shareScreenshot = XCTAttachment(screenshot: app.screenshot())
        shareScreenshot.name = "QuickEntry-bundled-shortcut-share"
        shareScreenshot.lifetime = .keepAlways
        add(shareScreenshot)

        shortcutsActivity.tap()
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        let addButton = shortcuts.buttons["添加快捷指令"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "系统应显示包内快捷指令的导入确认")
        addButton.tap()
        let importScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        importScreenshot.name = "QuickEntry-shortcut-imported"
        importScreenshot.lifetime = .keepAlways
        add(importScreenshot)
    }

    func testQuickEntrySheetZeroAmountRecord() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()
        createTestAccount(in: app)

        app.terminate()
        app.launchArguments = ["-ui-testing-quick-entry"]
        app.launch()
        app.openBookkeepingFromToolbox()

        let amountText = app.staticTexts["quick_entry_amount_text"]
        XCTAssertTrue(amountText.waitForExistence(timeout: 5))
        XCTAssertEqual(amountText.label, "0")

        let sheetScreenshot = XCTAttachment(screenshot: app.screenshot())
        sheetScreenshot.name = "QuickEntrySheet-initial-zero"
        sheetScreenshot.lifetime = .keepAlways
        add(sheetScreenshot)

        let noteField = app.textFields["quick_entry_note_field"]
        if noteField.waitForExistence(timeout: 3) {
            noteField.tap()
            noteField.typeText("零元打卡")
        }

        let confirmButton = app.buttons["quick_entry_confirm_button"]
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 5))
        confirmButton.tap()

        let successOverlay = app.descendants(matching: .any).matching(identifier: "quick_entry_save_success").firstMatch
        XCTAssertTrue(successOverlay.waitForExistence(timeout: 5))

        let successScreenshot = XCTAttachment(screenshot: app.screenshot())
        successScreenshot.name = "QuickEntrySheet-save-success"
        successScreenshot.lifetime = .keepAlways
        add(successScreenshot)

        // Wait for sheet auto-dismiss
        sleep(2)

        // Switch to Ledger tab and check record
        let ledgerTab = app.buttons["明细"]
        if ledgerTab.waitForExistence(timeout: 5) {
            ledgerTab.tap()
        }

        let transactionRow = app.descendants(matching: .any)
            .matching(identifier: "transaction-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "零元打卡"))
            .firstMatch
        XCTAssertTrue(transactionRow.waitForExistence(timeout: 10))
        XCTAssertTrue(transactionRow.label.contains("¥0.00"))

        let ledgerScreenshot = XCTAttachment(screenshot: app.screenshot())
        ledgerScreenshot.name = "QuickEntrySheet-ledger-verified-zero"
        ledgerScreenshot.lifetime = .keepAlways
        add(ledgerScreenshot)
    }
}
