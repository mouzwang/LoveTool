import XCTest

final class LedgerPerformanceBaselineUITests: XCTestCase {
    func testCaptureLedgerBaselineScreens() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-performance-fixture"]
        app.launch()
        app.openToolFromToolbox("记账")

        XCTAssertTrue(app.buttons["ledger_switch_button"].waitForExistence(timeout: 30))
        app.buttons["资产"].tap()
        XCTAssertTrue(app.staticTexts["assets_title"].waitForExistence(timeout: 10))
        // The fixture persists account balances only after inserting the last batch of entries.
        let populatedAccount = app.descendants(matching: .any).matching(identifier: "account-row-性能账户1")
            .matching(NSPredicate(format: "label CONTAINS %@", "-¥")).firstMatch
        XCTAssertTrue(populatedAccount.waitForExistence(timeout: 90))
        capture("assets", in: app)

        app.buttons["统计"].tap()
        XCTAssertTrue(app.staticTexts["收支统计"].waitForExistence(timeout: 10))
        capture("statistics", in: app)

        app.buttons["账本"].tap()
        let transaction = app.descendants(matching: .any).matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(transaction.waitForExistence(timeout: 10))
        capture("ledger-home", in: app)

        app.buttons["记一笔"].tap()
        XCTAssertTrue(app.buttons["category-食品酒水"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["transaction-key-1"].waitForExistence(timeout: 10))
        capture("transaction-editor", in: app)
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
