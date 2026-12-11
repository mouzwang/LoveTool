import XCTest

final class RecurringRuleUITests: XCTestCase {
    func testManualOccurrencesCancelConfirmRelaunchAndVerifyLedger() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-recurring-fixture"]
        app.launch()
        app.openBookkeepingFromToolbox()
        openRecurring(app)
        let pending = app.buttons["recurring_pending_待确认房租"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["共 2 笔待确认，先处理最早一笔"].exists)
        capture(app, "Recurring-pending-two")
        app.buttons["recurring_rule_待确认房租"].tap()
        XCTAssertTrue(app.navigationBars["编辑周期规则"].waitForExistence(timeout: 5))
        capture(app, "Recurring-edit-preserves-category")
        let category = app.descendants(matching: .any).matching(identifier: "recurring_category_picker").firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        XCTAssertTrue(category.label.contains("居家生活") || (category.value as? String)?.contains("居家生活") == true, category.debugDescription)
        app.buttons["取消"].tap()

        pending.tap()
        XCTAssertTrue(app.alerts["确认周期账目"].waitForExistence(timeout: 5))
        capture(app, "Recurring-confirmation")
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["共 2 笔待确认，先处理最早一笔"].exists)

        pending.tap()
        app.alerts.buttons["确认入账"].tap()
        XCTAssertTrue(app.staticTexts["核对后确认入账"].waitForExistence(timeout: 5))
        capture(app, "Recurring-one-remaining")

        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openBookkeepingFromToolbox()
        openRecurring(app)
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["核对后确认入账"].exists)
        pending.tap()
        app.alerts.buttons["确认入账"].tap()
        XCTAssertTrue(pending.waitForNonExistence(timeout: 5))
        capture(app, "Recurring-all-confirmed")

        app.terminate()
        app.launch()
        app.openBookkeepingFromToolbox()
        let avatar = app.buttons["ledger_avatar_button"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        app.buttons["资产"].tap()
        let account = app.buttons["account-row-周期测试卡"]
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        XCTAssertTrue(account.label.contains("¥80.00"), account.label)
        account.tap()
        let rows = app.descendants(matching: .any).matching(identifier: "account-transaction-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "待确认房租"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 2)
        capture(app, "Recurring-ledger-and-balance")
    }

    func testCreateManualRuleWithExactAmountAndNotificationRoute() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-recurring-fixture", "-ui-testing-open-recurring"]
        app.launch()
        app.openBookkeepingFromToolbox()
        XCTAssertTrue(app.buttons["recurring_pending_待确认房租"].waitForExistence(timeout: 10))
        app.buttons["recurring_add_button"].tap()
        let name = app.textFields["recurring_name_field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("手动订阅")
        let amount = app.textFields["recurring_amount_field"]
        amount.tap(); amount.typeText("12.34")
        app.buttons["recurring_keyboard_done"].tap()
        app.swipeUp()
        let auto = app.switches["recurring_auto_commit"]
        for _ in 0..<4 {
            if auto.exists && auto.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(auto.waitForExistence(timeout: 5))
        auto.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(auto.value as? String, "0")
        let notification = app.switches["recurring_notification"]
        XCTAssertTrue(notification.exists)
        notification.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(notification.value as? String, "0")
        capture(app, "Recurring-manual-editor")
        app.buttons["recurring_save_button"].tap()
        let row = app.buttons["recurring_rule_手动订阅"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("12.34"), row.label)
        XCTAssertTrue(row.label.contains("确认后入账"), row.label)
        capture(app, "Recurring-manual-rule-created")
    }

    private func openRecurring(_ app: XCUIApplication) {
        let avatar = app.buttons["ledger_avatar_button"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 10))
        avatar.tap()
        let link = app.buttons["settings_recurring"]
        for _ in 0..<5 {
            if link.exists && link.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
