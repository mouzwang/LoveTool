import XCTest

final class SuishoujiImportUITests: XCTestCase {
    func testWithdrawPreviewCancelConfirmRelaunchAndReimport() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launchEnvironment["SUISHOUJI_UI_FIXTURE"] = SuishoujiFixture.workbook().base64EncodedString()
        app.launch()
        app.openBookkeepingFromToolbox()
        openImport(app); pickFile(app)
        XCTAssertTrue(app.staticTexts["文件预览"].waitForExistence(timeout: 10))
        for index in 0..<2 {
            let row = app.buttons["import-account-\(index)"]
            scrollTo(row, app); row.tap()
            let confirm = app.buttons["import-account-confirm"]
            scrollTo(confirm, app); confirm.tap()
        }
        let submit = app.buttons["import-submit"]
        scrollTo(submit, app); submit.tap(); app.buttons["确认完成导入"].tap()
        XCTAssertTrue(app.staticTexts["import-success"].waitForExistence(timeout: 30))
        app.buttons["import-history"].tap()
        app.buttons["import-history-record"].firstMatch.tap()
        let withdraw = app.buttons["withdraw-submit"]
        scrollTo(withdraw, app)
        XCTAssertTrue(withdraw.isEnabled)
        capture(app, "07-withdraw-impact")
        withdraw.tap()
        app.buttons["取消"].tap()
        XCTAssertFalse(app.staticTexts["withdraw-success"].exists)
        withdraw.tap(); app.buttons["确认撤回"].tap()
        XCTAssertTrue(app.staticTexts["withdraw-success"].waitForExistence(timeout: 30))
        capture(app, "08-withdraw-success")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["import-choose-file"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["import-success"].exists)
        app.terminate(); app.launchArguments = []; app.launch()
        app.openBookkeepingFromToolbox()
        app.buttons["资产"].tap()
        XCTAssertFalse(app.buttons["account-row-测试现金"].exists)
        XCTAssertFalse(app.buttons["account-row-测试储蓄"].exists)
        app.buttons["账本"].tap()
        openImport(app)
        app.buttons["import-history"].tap()
        XCTAssertTrue(app.staticTexts["已撤回"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pickFile(app)
        XCTAssertTrue(app.staticTexts["文件预览"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["import-error"].exists)
    }
    func testFilePickerAccountReviewImportPersistenceAndDuplicate() throws {
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("suishouji-ui.xlsx")
        try SuishoujiFixture.workbook().write(to: fixture)
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launchEnvironment["SUISHOUJI_UI_FIXTURE"] = SuishoujiFixture.workbook().base64EncodedString()
        app.launch()
        app.openBookkeepingFromToolbox()
        openImport(app)
        pickFile(app)
        XCTAssertTrue(app.staticTexts["文件预览"].waitForExistence(timeout: 10))
        capture(app, "01-file-preview")
        for index in 0..<2 {
            let account = app.buttons["import-account-\(index)"]
            scrollTo(account, app)
            account.tap()
            XCTAssertTrue(app.navigationBars["核对账户"].waitForExistence(timeout: 5))
            let field = app.textFields["import-opening-balance"]
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "100.00")
            let normalizedValue = (field.value as? String)?.replacingOccurrences(of: "。", with: ".")
            XCTAssertEqual(normalizedValue, "100.00")
            app.buttons["完成输入"].tap()
            let confirm = app.buttons["import-account-confirm"]
            scrollTo(confirm, app)
            XCTAssertTrue(confirm.isEnabled)
            capture(app, "02-account-review-\(index)")
            confirm.tap()
        }
        let submit = app.buttons["import-submit"]
        scrollTo(submit, app)
        XCTAssertTrue(submit.isEnabled)
        capture(app, "03-all-accounts-confirmed")
        submit.tap()
        app.buttons["确认完成导入"].tap()
        XCTAssertTrue(app.staticTexts["import-success"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["import-success"].label, "已导入 6 条账目")
        capture(app, "04-import-success")
        app.buttons["继续导入其他文件"].tap()
        pickFile(app)
        XCTAssertTrue(app.staticTexts["import-error"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["import-error"].label.contains("已经导入"))
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openBookkeepingFromToolbox()
        app.buttons["资产"].tap()
        XCTAssertTrue(app.staticTexts["测试现金"].waitForExistence(timeout: 10))
        let persisted = app.buttons["account-row-测试现金"]
        scrollTo(persisted, app)
        persisted.tap()
        XCTAssertTrue(app.navigationBars["账户详情"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "170.00")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "187.66")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "167.66")).firstMatch.exists)
        capture(app, "05-persisted-account")
    }

    func testInvalidFileAndCancellationNeverImport() throws {
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("suishouji-invalid-ui.xlsx")
        try SuishoujiFixture.workbook(invalid: true).write(to: fixture)
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launchEnvironment["SUISHOUJI_UI_FIXTURE"] = SuishoujiFixture.workbook(invalid: true).base64EncodedString()
        app.launch()
        app.openBookkeepingFromToolbox()
        openImport(app)
        app.buttons["import-choose-file"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertFalse(app.staticTexts["文件预览"].exists)
        pickFile(app)
        let issue = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "金额无效")).firstMatch
        scrollTo(issue, app)
        XCTAssertTrue(issue.exists)
        capture(app, "06-invalid-row")
        let submit = app.buttons["import-submit"]
        scrollTo(submit, app)
        XCTAssertFalse(submit.isEnabled)
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openBookkeepingFromToolbox()
        app.buttons["资产"].tap()
        XCTAssertFalse(app.staticTexts["测试现金"].exists)
    }

    func testConfirmOptionalIconsAndOpenCategoryManagement() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-import-icon-fixture"]
        app.launchEnvironment["SUISHOUJI_UI_FIXTURE"] = SuishoujiFixture.workbook().base64EncodedString()
        app.launch()
        app.openBookkeepingFromToolbox()
        openImport(app); pickFile(app)
        XCTAssertTrue(app.staticTexts["文件预览"].waitForExistence(timeout: 10))
        for index in 0..<2 {
            let row = app.buttons["import-account-\(index)"]
            scrollTo(row, app); row.tap()
            let confirm = app.buttons["import-account-confirm"]
            scrollTo(confirm, app); confirm.tap()
        }
        let submit = app.buttons["import-submit"]
        scrollTo(submit, app); submit.tap()
        let proposal = app.buttons["import-icon-proposal-食品酒水 / 午餐"]
        XCTAssertTrue(proposal.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertEqual(proposal.value as? String, "未勾选")
        app.buttons["import-icons-select-all"].tap()
        XCTAssertEqual(proposal.value as? String, "已勾选")
        app.buttons["import-icons-select-none"].tap()
        XCTAssertEqual(proposal.value as? String, "未勾选")
        proposal.tap()
        XCTAssertEqual(proposal.value as? String, "已勾选")
        XCTAssertTrue(app.staticTexts["已选 1 项"].waitForExistence(timeout: 5))
        capture(app, "phase3-09-import-review-icons")
        app.buttons["import-icons-confirm"].tap()
        XCTAssertTrue(app.staticTexts["import-success"].waitForExistence(timeout: 30))
        let count = app.descendants(matching: .any)["import-updated-icons"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("1") || (count.value as? String)?.contains("1") == true)
        capture(app, "phase3-10-import-summary")
        let manage = app.buttons["import-manage-icons"]
        scrollTo(manage, app); manage.tap()
        let food = app.buttons["category-manage-食品酒水"]
        XCTAssertTrue(food.waitForExistence(timeout: 5))
        food.tap()
        let lunch = app.buttons["category-edit-午餐"]
        XCTAssertTrue(lunch.waitForExistence(timeout: 5))
        lunch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["category-icon-food_30"].firstMatch.exists)
        capture(app, "phase3-11-import-edit")
    }

    private func openImport(_ app: XCUIApplication) {
        let avatar = app.buttons["ledger_avatar_button"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 10)); avatar.tap()
        let link = app.buttons["settings-import"]
        scrollTo(link, app); link.tap()
        XCTAssertTrue(app.buttons["import-choose-file"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["记一笔"].exists)
        XCTAssertFalse(app.buttons["资产"].exists)
    }
    private func pickFile(_ app: XCUIApplication) {
        let choose = app.buttons["import-choose-file"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in choose.isHittable }, object: choose)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        choose.tap()
        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "随手记测试")).firstMatch
        if !file.waitForExistence(timeout: 3) {
            let folder = app.cells.matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@",
                                                        "爱情工具箱", "爱情工具箱")).firstMatch
            if !folder.isHittable {
                let browse = app.tabBars.buttons.matching(NSPredicate(format: "label IN %@", ["浏览", "Browse"])).firstMatch
                if browse.isHittable && !browse.isSelected { browse.tap() }
                if !folder.waitForExistence(timeout: 3) {
                    let localStorage = app.cells.matching(NSPredicate(
                        format: "label IN %@", ["我的iPhone", "我的 iPhone", "On My iPhone"]
                    )).firstMatch
                    if localStorage.isHittable { localStorage.tap() }
                }
            }
            if folder.waitForExistence(timeout: 4) { folder.tap() }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10), app.debugDescription)
        file.tap()
    }
    private func scrollTo(_ element: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<15 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists, app.debugDescription)
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
