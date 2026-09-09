import XCTest

final class TransactionLifecycleUITests: XCTestCase {
    func testSubcategoryDiscountAndTagPersistToDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()

        createSavingsAccount(in: app)
        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()

        let food = app.buttons["category-餐饮"]
        XCTAssertTrue(food.waitForExistence(timeout: 5))
        keepScreenshot(app, named: "implemented-add-expense")
        food.tap()
        let meal = app.buttons["subcategory-三餐"]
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
        let defaultTag = app.buttons["标签1"]
        XCTAssertTrue(defaultTag.waitForExistence(timeout: 5))
        defaultTag.tap()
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
        XCTAssertTrue(waitForValue(of: categoryRow, containing: "三餐"))
        let tagRow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "标签")).firstMatch
        XCTAssertTrue(waitForValue(of: tagRow, containing: "标签1"))
        let discountRow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "优惠")).firstMatch
        XCTAssertTrue(waitForValue(of: discountRow, containing: "3.50"))
    }

    func testLedgerRowSwipeRevealsRefundEditAndDelete() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
        app.buttons["账本"].tap()
        app.buttons["记一笔"].tap()
        app.buttons["transaction-key-1"].tap()
        app.buttons["transaction-key-2"].tap()
        app.buttons["save-transaction-button"].tap()

        let row = app.descendants(matching: .any).matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        XCTAssertTrue(app.buttons["退款"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["编辑"].exists)
        XCTAssertTrue(app.buttons["删除"].exists)
        keepScreenshot(app, named: "implemented-ledger-swipe-actions")
    }

    func testDateButtonShowsDateAndPickerIsCentered() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()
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
        XCTAssertTrue(app.descendants(matching: .any)["ledger-empty-state"].waitForExistence(timeout: 5))
    }

    private func createSavingsAccount(in app: XCUIApplication) {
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
        nameField.typeText("日常储蓄卡")

        let balanceField = app.textFields["account-balance-field"]
        balanceField.tap()
        balanceField.clearAndType("100.50")
        app.buttons["save-account-button"].tap()
        XCTAssertTrue(app.staticTexts["日常储蓄卡"].waitForExistence(timeout: 5))
    }

    private func waitForValue(of element: XCUIElement, containing expectedText: String) -> Bool {
        let predicate = NSPredicate(format: "value CONTAINS %@", expectedText)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter.wait(for: [expectation], timeout: 5) == .completed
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
