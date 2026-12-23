import XCTest

final class TransactionLifecycleUITests: XCTestCase {
    func testTransferDetailShowsBothAccountNames() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        createSavingsAccount(in: app, named: "账户A")
        createSavingsAccount(in: app, named: "账户B")
        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()
        app.segmentedControls.buttons["转账"].tap()

        let source = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "账户A")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        app.buttons["请选择转入账户"].tap()
        let destination = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "账户B")).firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        destination.tap()

        app.buttons["transaction-key-1"].tap()
        app.buttons["transaction-key-5"].tap()
        app.buttons["save-transaction-button"].tap()

        let savedRow = app.descendants(matching: .any).matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5))
        savedRow.tap()
        XCTAssertTrue(app.navigationBars["账单详情"].waitForExistence(timeout: 5))
        let route = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "转出 / 转入")).firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        let text = try XCTUnwrap(route.value as? String)
        XCTAssertEqual(text, "账户A → 账户B")
        XCTAssertFalse(text.contains("Optional("))
        keepScreenshot(app, named: "lovetool-item108-transfer-detail-fixed")
    }

    func testSubcategoryDiscountAndTagPersistToDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        createSavingsAccount(in: app)
        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()

        let food = app.buttons["category-食品酒水"]
        XCTAssertTrue(food.waitForExistence(timeout: 5))
        keepScreenshot(app, named: "implemented-add-expense")
        food.tap()
        let meal = app.buttons["subcategory-午餐"]
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        meal.tap()

        app.buttons["transaction-discount"].tap()
        let discount = app.descendants(matching: .any)["transaction-extra-amount"]
        XCTAssertTrue(discount.waitForExistence(timeout: 5))
        app.buttons["transaction-extra-key-3"].tap()
        app.buttons["transaction-extra-key-."].tap()
        app.buttons["transaction-extra-key-5"].tap()
        app.buttons["transaction-extra-key-0"].tap()
        keepScreenshot(app, named: "implemented-discount")
        app.buttons["transaction-quick-action-done"].tap()

        let tagButton = app.buttons["transaction-tags"]
        app.scrollViews["transaction-quick-actions"].swipeLeft()
        tagButton.tap()
        let tagSearch = app.textFields["transaction-tag-search"]
        XCTAssertTrue(tagSearch.waitForExistence(timeout: 5))
        let tagName = "FixtureLifecycleTag"
        tagSearch.tap()
        tagSearch.typeText(tagName)
        let createTag = app.buttons["创建标签“\(tagName)”"]
        XCTAssertTrue(createTag.waitForExistence(timeout: 5))
        createTag.tap()
        app.buttons["transaction-quick-action-done"].tap()

        app.buttons["transaction-key-1"].tap()
        app.buttons["transaction-key-2"].tap()
        app.buttons["save-transaction-button"].tap()

        let createdRow = app.descendants(matching: .any).matching(identifier: "transaction-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "8.50"))
            .firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["¥12.00"].exists)
        XCTAssertTrue(app.staticTexts["-¥8.50"].exists)
        createdRow.tap()
        let categoryRow = app.descendants(matching: .any)["transaction-detail-row-0"].firstMatch
        XCTAssertTrue(categoryRow.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForValue(of: categoryRow, containing: "午餐"))
        let tagRow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "标签")).firstMatch
        XCTAssertTrue(waitForValue(of: tagRow, containing: tagName))
        let discountRow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "优惠")).firstMatch
        XCTAssertTrue(waitForValue(of: discountRow, containing: "3.50"))
        keepScreenshot(app, named: "implemented-synthetic-tag")
    }

    func testLedgerRowSwipeRevealsRefundEditAndDelete() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        createSavingsAccount(in: app)

        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()
        XCTAssertTrue(app.textFields["transaction-amount-field"].waitForExistence(timeout: 5))
        app.buttons["transaction-key-1"].tap()
        app.buttons["transaction-key-2"].tap()
        app.buttons["save-transaction-button"].tap()

        let row = app.descendants(matching: .any).matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        XCTAssertTrue(app.buttons["退款"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["复制"].exists)
        XCTAssertTrue(app.buttons["删除"].exists)
        keepScreenshot(app, named: "implemented-ledger-swipe-actions")
    }

    func testDateButtonShowsDateAndPickerIsCentered() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()
        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()

        let dateButton = app.buttons["transaction-date-button"]
        XCTAssertTrue(dateButton.waitForExistence(timeout: 5))
        XCTAssertTrue(dateButton.label.contains("/"), "时间按钮应显示年/月/日：\(dateButton.label)")
        dateButton.tap()

        let picker = app.datePickers.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let verticalCenter = picker.frame.midY / app.frame.height
        XCTAssertTrue((0.30...0.70).contains(verticalCenter), "时间选择器应在屏幕中段：\(verticalCenter)")
        keepScreenshot(app, named: "implemented-centered-date-picker")
    }

    func testCreateViewEditDeleteTransaction() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        createSavingsAccount(in: app)

        app.buttons["账本"].tap()
        let addTransaction = app.buttons["记一笔"]
        XCTAssertTrue(addTransaction.waitForExistence(timeout: 5))
        addTransaction.tap()

        XCTAssertTrue(app.textFields["transaction-amount-field"].waitForExistence(timeout: 5))
        app.buttons["transaction-key-1"].tap()
        app.buttons["transaction-key-2"].tap()

        app.buttons["save-transaction-button"].tap()

        let createdRow = app.descendants(matching: .any).matching(identifier: "transaction-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "12.00"))
            .firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 5))
        createdRow.tap()
        XCTAssertTrue(app.navigationBars["账单详情"].waitForExistence(timeout: 5))

        app.buttons["edit-entry-button"].tap()
        XCTAssertTrue(app.textFields["transaction-amount-field"].waitForExistence(timeout: 5))
        for _ in 0..<5 { app.buttons["transaction-key-delete"].tap() }
        app.buttons["transaction-key-2"].tap()
        app.buttons["transaction-key-0"].tap()
        app.buttons["save-transaction-button"].tap()
        let detailAmount = app.descendants(matching: .any)["transaction-detail-amount"]
        XCTAssertTrue(detailAmount.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForValue(of: detailAmount, containing: "20.00"))

        app.buttons["delete-entry-button"].tap()
        let confirmDelete = app.buttons["确认删除账单"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        confirmDelete.tap()
        XCTAssertTrue(app.descendants(matching: .any)["ledger-empty-state"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openBookkeepingFromToolbox()
        XCTAssertTrue(app.descendants(matching: .any)["ledger-empty-state"].waitForExistence(timeout: 5))
    }

    func testFirstGlobalSearchFindsPersistedTransaction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()
        createSavingsAccount(in: app)

        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()
        XCTAssertTrue(app.buttons["transaction-key-1"].waitForExistence(timeout: 5))
        app.buttons["transaction-key-1"].tap()
        app.buttons["transaction-key-2"].tap()
        app.buttons["save-transaction-button"].tap()
        let row = app.descendants(matching: .any).matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openBookkeepingFromToolbox()
        app.buttons["资产"].tap()
        app.buttons["assets_search_button"].tap()
        let search = app.textFields["搜索所有账单、分类、备注、账户"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.typeText("12")
        XCTAssertEqual(search.value as? String, "12")
        XCTAssertTrue(app.staticTexts["找到 1 笔账单 (跨 1 个月份)"].waitForExistence(timeout: 10))
        keepScreenshot(app, named: "first-global-search-result")
    }

    private func createSavingsAccount(in app: XCUIApplication, named name: String = "日常储蓄卡") {
        let assetsTab = app.buttons["资产"]
        XCTAssertTrue(assetsTab.waitForExistence(timeout: 15))
        assetsTab.tap()
        app.buttons["添加账户"].firstMatch.tap()
        app.buttons["储蓄卡"].tap()
        let bank = app.buttons["招商银行"]
        XCTAssertTrue(bank.waitForExistence(timeout: 5))
        bank.tap()

        let nameField = app.textFields["account-name-field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText(name)

        let balanceField = app.textFields["account-balance-field"]
        balanceField.tap()
        balanceField.clearAndType("100.50")
        app.buttons["save-account-button"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
    }

    private func waitForValue(of element: XCUIElement, containing expectedText: String) -> Bool {
        let predicate = NSPredicate(format: "value CONTAINS %@", expectedText)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter.wait(for: [expectation], timeout: 5) == .completed
    }

    func testCalculatorFullExpressionDeferredEvaluationAndRunningTotal() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        createSavingsAccount(in: app)
        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()

        let amountField = app.textFields["transaction-amount-field"]
        XCTAssertTrue(amountField.waitForExistence(timeout: 5))

        // 1. 验证初始状态：公式行隐藏，右下角为「完成」
        let formulaDisplay = app.staticTexts["transaction-formula-display"]
        XCTAssertFalse(formulaDisplay.exists, "初始状态公式行不应显示")
        XCTAssertTrue(app.buttons["save-transaction-button"].exists, "初始状态右下角应为完成按钮")

        // 2. 点击 3：主金额为 3，公式行仍不显示（未点运算符）
        app.buttons["transaction-key-3"].tap()
        XCTAssertEqual(amountField.value as? String, "3")
        XCTAssertFalse(formulaDisplay.exists, "仅输入单笔数字时公式行不应显示")

        // 3. 点击 +：开始计算，公式行出现并显示 3 +，右下角切换为 =
        app.buttons["transaction-key-+"].tap()
        XCTAssertTrue(formulaDisplay.waitForExistence(timeout: 2))
        XCTAssertEqual(formulaDisplay.label, "3 +")
        XCTAssertEqual(amountField.value as? String, "3")
        XCTAssertTrue(app.buttons["transaction-key-equals"].exists, "开始计算后右下角应切换为等号键")

        // 4. 点击 3：公式行保持未折算的 3 + 3，主金额实时汇总为 6
        app.buttons["transaction-key-3"].tap()
        XCTAssertEqual(formulaDisplay.label, "3 + 3")
        XCTAssertEqual(amountField.value as? String, "6")

        // 5. 再次点击 +：公式行显示 3 + 3 +，主金额保持 6
        app.buttons["transaction-key-+"].tap()
        XCTAssertEqual(formulaDisplay.label, "3 + 3 +")
        XCTAssertEqual(amountField.value as? String, "6")

        // 6. 点击第三个 3：公式行显示 3 + 3 + 3，主金额实时汇总为 9
        app.buttons["transaction-key-3"].tap()
        XCTAssertEqual(formulaDisplay.label, "3 + 3 + 3")
        XCTAssertEqual(amountField.value as? String, "9")

        // 保存截图 1：显示公式 3 + 3 + 3，主结果 9，等号按键
        saveScreenshot(app, named: "test_calculator_expression_running_total")

        // 7. 点击 =：计算完成，公式行消失，主金额为 9，右下角切回完成
        app.buttons["transaction-key-equals"].tap()
        XCTAssertFalse(formulaDisplay.exists, "点击等号后公式行应清空并收起")
        XCTAssertEqual(amountField.value as? String, "9")
        XCTAssertTrue(app.buttons["save-transaction-button"].exists, "计算完成后右下角应切回完成按钮")

        // 保存截图 2：公式行已收起，主金额保持 9，按键切回完成
        saveScreenshot(app, named: "test_calculator_after_equals_completed")

        // 8. 保存流水并验证流水列表
        app.buttons["save-transaction-button"].tap()
        let createdRow = app.descendants(matching: .any).matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["¥9.00"].exists, "保存后流水列表应成功展示 ¥9.00 账单")
    }

    func testCompareLedgerAndAssetsTopHeaderPositions() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        // 1. 测量账本页面头部组件位置
        app.buttons["账本"].tap()
        let ledgerSearch = app.buttons["ledger_search_button"]
        let ledgerEllipsis = app.buttons["ledger_more_button"]
        let ledgerTitle = app.staticTexts["ledger_title"]
        let ledgerAvatar = app.buttons["ledger_avatar_button"]

        XCTAssertTrue(ledgerTitle.waitForExistence(timeout: 5))
        saveScreenshot(app, named: "compare_ledger_header_after")

        let ledgerSearchFrame = ledgerSearch.frame
        let ledgerEllipsisFrame = ledgerEllipsis.frame
        let ledgerTitleFrame = ledgerTitle.frame
        let ledgerAvatarFrame = ledgerAvatar.frame

        print("=== 账本页面顶部组件 Frame (After Fix) ===")
        print("Search: \(ledgerSearchFrame)")
        print("Ellipsis: \(ledgerEllipsisFrame)")
        print("Title: \(ledgerTitleFrame)")
        print("Avatar: \(ledgerAvatarFrame)")

        // 2. 测量资产页面头部组件位置
        app.buttons["资产"].tap()
        let assetsSearch = app.buttons["assets_search_button"]
        let assetsEllipsis = app.buttons["assets_more_button"]
        let assetsTitle = app.staticTexts["assets_title"]
        let assetsAvatar = app.buttons["assets_avatar_button"]

        XCTAssertTrue(assetsTitle.waitForExistence(timeout: 5))
        saveScreenshot(app, named: "compare_assets_header_after")

        let assetsSearchFrame = assetsSearch.frame
        let assetsEllipsisFrame = assetsEllipsis.frame
        let assetsTitleFrame = assetsTitle.frame
        let assetsAvatarFrame = assetsAvatar.frame

        print("=== 资产页面顶部组件 Frame (After Fix) ===")
        print("Search: \(assetsSearchFrame)")
        print("Ellipsis: \(assetsEllipsisFrame)")
        print("Title: \(assetsTitleFrame)")
        print("Avatar: \(assetsAvatarFrame)")

        // 3. 严格断言头部组件完全像素级对齐
        XCTAssertEqual(ledgerSearchFrame.minY, assetsSearchFrame.minY, accuracy: 1.0, "放大镜 Y 坐标应完全对齐")
        XCTAssertEqual(ledgerSearchFrame.minX, assetsSearchFrame.minX, accuracy: 1.0, "放大镜 X 坐标应完全对齐")
        XCTAssertEqual(ledgerEllipsisFrame.minY, assetsEllipsisFrame.minY, accuracy: 1.0, "更多按钮 Y 坐标应完全对齐")
        XCTAssertEqual(ledgerEllipsisFrame.minX, assetsEllipsisFrame.minX, accuracy: 1.0, "更多按钮 X 坐标应完全对齐")
        XCTAssertEqual(ledgerTitleFrame.minY, assetsTitleFrame.minY, accuracy: 1.0, "大标题 Y 坐标应完全对齐")
        XCTAssertEqual(ledgerAvatarFrame.minY, assetsAvatarFrame.minY, accuracy: 1.0, "头像 Y 坐标应完全对齐")
        XCTAssertEqual(ledgerAvatarFrame.minX, assetsAvatarFrame.minX, accuracy: 1.0, "头像 X 坐标应完全对齐")
    }

    func testZeroAmountSavingAndEditOverwriteInteraction() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.openBookkeepingFromToolbox()

        createSavingsAccount(in: app)
        app.buttons["账本"].tap()

        // 1. 录入一笔金额为 0 的流水
        app.buttons["记一笔"].tap()
        XCTAssertTrue(app.textFields["transaction-amount-field"].waitForExistence(timeout: 5))
        app.buttons["transaction-key-0"].tap()
        XCTAssertEqual(app.textFields["transaction-amount-field"].value as? String, "0")

        saveScreenshot(app, named: "implemented-zero-amount-entry")
        app.buttons["save-transaction-button"].tap()

        // 2. 验证账本列表中成功保存并展示 ¥0.00
        let zeroRow = app.descendants(matching: .any).matching(identifier: "transaction-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "0.00"))
            .firstMatch
        XCTAssertTrue(zeroRow.waitForExistence(timeout: 5))
        saveScreenshot(app, named: "implemented-zero-amount-in-ledger")

        // 3. 点击详情页并进入编辑模式
        zeroRow.tap()
        let editButton = app.buttons["edit-entry-button"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        editButton.tap()

        let amountField = app.textFields["transaction-amount-field"]
        XCTAssertTrue(amountField.waitForExistence(timeout: 5))
        saveScreenshot(app, named: "implemented-edit-initial-overwrite-state")

        // 4. 验证直接输入数字瞬间覆盖原金额，无需反复点删除键
        app.buttons["transaction-key-5"].tap()
        XCTAssertEqual(amountField.value as? String, "5")
        app.buttons["transaction-key-0"].tap()
        XCTAssertEqual(amountField.value as? String, "50")

        // 5. 验证面板快捷一键清空按钮
        let clearButton = app.buttons["transaction-amount-clear-button"]
        XCTAssertTrue(clearButton.waitForExistence(timeout: 2))
        clearButton.tap()
        XCTAssertEqual(amountField.value as? String, "0")

        // 6. 输入新金额 8 并成功保存
        app.buttons["transaction-key-8"].tap()
        XCTAssertEqual(amountField.value as? String, "8")
        app.buttons["save-transaction-button"].tap()

        // 7. 详情与账本中金额成功更新为 ¥8.00
        let detailAmount = app.descendants(matching: .any)["transaction-detail-amount"].firstMatch
        XCTAssertTrue(detailAmount.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForValue(of: detailAmount, containing: "8.00"))
        saveScreenshot(app, named: "implemented-edit-saved-success")
    }

    private func saveScreenshot(_ app: XCUIApplication, named name: String) {
        let screenshot = app.screenshot()
        let url = URL(fileURLWithPath: "/tmp/\(name).png")
        try? screenshot.pngRepresentation.write(to: url)
        keepScreenshot(app, named: name)
    }

    private func keepScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCUIElement {
    func clearAndType(_ text: String) {
        guard let value = value as? String else {
            typeText(text)
            return
        }
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count) + text)
    }
}
