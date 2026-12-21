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
        let confirmDialogButton = app.buttons["确认完成导入"]
        XCTAssertTrue(confirmDialogButton.waitForExistence(timeout: 8))
        confirmDialogButton.tap()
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

    func testDualLedgerSplitImportPreviewReconcileAndWithdraw() throws {
        let nowComponents = Calendar.current.dateComponents([.year, .month], from: .now)
        let ym = String(format: "%04d-%02d", nowComponents.year ?? 2026, nowComponents.month ?? 12)
        let workbookData = Self.currentMonthSplitFixture(yearMonth: ym)
        let configJSON = """
        {
          "ledgers": [
            { "key": "a", "name": "账本甲", "currencyCode": "CNY", "sortOrder": 1 },
            { "key": "b", "name": "账本乙", "currencyCode": "CNY", "sortOrder": 2 }
          ],
          "defaultLedgerKey": "a",
          "accountAliases": {},
          "accountExactLedger": { "测试支付宝": "b" },
          "accountKeywordRules": [],
          "missingAccountPolicy": { "reject": {} },
          "accountGroupOverrides": {
            "测试招商储蓄": "funds",
            "测试支付宝": "funds",
            "测试花呗": "credit",
            "测试保险": "investment"
          },
          "excludedFromNetWorthAccounts": ["测试支付宝"],
          "targetBalancesMinor": { "测试招商储蓄": 12000 },
          "calibrationNote": "期初余额校准"
        }
        """
        let configData = Data(configJSON.utf8)
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launchEnvironment["SUISHOUJI_UI_FIXTURE"] = workbookData.base64EncodedString()
        app.launchEnvironment["SUISHOUJI_UI_SPLIT_CONFIG"] = configData.base64EncodedString()
        app.launch()
        app.openBookkeepingFromToolbox()
        openImport(app)

        // Load split JSON config first
        app.buttons["import-split-choose-config"].tap()
        pickNamedFile(app, contains: "随手记拆分配置")
        XCTAssertTrue(app.descendants(matching: .any)["import-split-config-summary"].waitForExistence(timeout: 8))

        // Pick workbook
        pickFile(app)
        XCTAssertTrue(app.staticTexts["文件与 7 类流水预览"].waitForExistence(timeout: 10))
        capture(app, "qa-01-split-preview-top")

        let calibrationRow = app.descendants(matching: .any)["import-split-calibration-count"]
        scrollTo(calibrationRow, app)
        XCTAssertTrue(calibrationRow.exists)

        let submit = app.buttons["import-split-submit"]
        scrollTo(submit, app)
        XCTAssertTrue(submit.isEnabled)
        capture(app, "qa-02-split-preview-accounts")
        submit.tap()
        let confirmSplitButton = app.buttons["确认完成拆分导入"]
        XCTAssertTrue(confirmSplitButton.waitForExistence(timeout: 8))
        confirmSplitButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["import-split-reconcile-badge"].waitForExistence(timeout: 30))
        capture(app, "qa-03-split-reconcile-summary")

        // Navigate back to ledger home, verify switcher shows refund-offset monthly totals
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let settingsBack = app.navigationBars.buttons.element(boundBy: 0)
        if settingsBack.waitForExistence(timeout: 3), !app.buttons["ledger_switch_button"].exists {
            settingsBack.tap()
        }
        let homeSwitch = app.buttons["ledger_switch_button"]
        XCTAssertTrue(homeSwitch.waitForExistence(timeout: 8), app.debugDescription)
        homeSwitch.tap()
        let ledgerAButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "账本甲")).firstMatch
        XCTAssertTrue(ledgerAButton.waitForExistence(timeout: 5), app.debugDescription)
        capture(app, "qa-04-ledger-switcher-refund")
        ledgerAButton.tap()

        // Capture ledger home with refund offsetting expense (12.34 - 2.34 = 10.00 net expense)
        let expenseCard = app.buttons["查看本月支出明细"]
        XCTAssertTrue(expenseCard.waitForExistence(timeout: 8), app.debugDescription)
        capture(app, "qa-05-ledger-home-refund")
        expenseCard.tap()
        XCTAssertTrue(app.descendants(matching: .any)["expense-list-net-total"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["expense-list-row-refund"].firstMatch.exists)
        capture(app, "qa-06-expense-detail-refund")

        // Back to home -> check Assets tab displays colorful brand logos, then capture qa-08
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let assetsTab = app.buttons["资产"]
        XCTAssertTrue(assetsTab.waitForExistence(timeout: 8))
        assetsTab.tap()
        XCTAssertTrue(app.staticTexts["测试招商储蓄"].waitForExistence(timeout: 8))
        capture(app, "qa-08-accounts-logos")

        // Back to ledger tab -> open import history and withdraw cleanly
        app.buttons["账本"].tap()
        openImport(app)
        app.buttons["import-history"].tap()
        app.buttons["import-history-record"].firstMatch.tap()
        let withdraw = app.buttons["withdraw-submit"]
        scrollTo(withdraw, app)
        XCTAssertTrue(withdraw.isEnabled)
        capture(app, "qa-07-withdraw-preview")
        withdraw.tap()
        app.buttons["确认撤回"].tap()
        XCTAssertTrue(app.staticTexts["withdraw-success"].waitForExistence(timeout: 30))
    }

    private static func currentMonthSplitFixture(yearMonth ym: String) -> Data {
        let regular = ["交易类型", "日期", "一级分类", "二级分类", "支出账户", "账户币种", "金额", "成员", "备注"]
        let sheets: [(String, [[String]])] = [
            ("支出", [regular, ["支出", "\(ym)-01 12:00:00", "食品酒水", "午餐", "测试招商储蓄", "CNY", "12.34", "家人", "午餐测试"]]),
            ("收入", [["交易类型", "日期", "一级分类", "收入账户", "账户币种", "金额"], ["收入", "\(ym)-01 09:00:00", "工资", "测试招商储蓄", "CNY", "100"]]),
            ("转账", [["交易类型", "日期", "转出账户", "转入账户", "账户币种", "金额"], ["转账", "\(ym)-02 09:00:00", "测试招商储蓄", "测试支付宝", "CNY", "20"]]),
            ("退款", [["交易类型", "日期", "一级分类", "二级分类", "账户1", "账户币种", "金额"], ["退款", "\(ym)-03 09:00:00", "食品酒水", "午餐", "测试招商储蓄", "CNY", "-2.34"]]),
            ("余额变更", [["交易类型", "日期", "账户1", "账户2", "账户币种", "金额"], ["余额变更", "\(ym)-04 08:00:00", "测试招商储蓄", "", "CNY", "10"]]),
            ("负债变更", [["交易类型", "日期", "账户1", "账户2", "账户币种", "金额"], ["负债变更", "\(ym)-04 09:00:00", "测试花呗", "", "CNY", "5"]]),
            ("债权变更", [["交易类型", "日期", "账户1", "账户2", "账户币种", "金额"], ["债权变更", "\(ym)-05 09:00:00", "测试保险", "", "CNY", "10"]])
        ]
        var parts: [(String, String)] = []
        parts.append(("[Content_Types].xml", """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/></Types>
        """))
        parts.append(("_rels/.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"))
        parts.append(("xl/workbook.xml", "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets>" + sheets.enumerated().map { "<sheet name=\"\($0.element.0)\" sheetId=\"\($0.offset+1)\" r:id=\"rId\($0.offset+1)\"/>" }.joined() + "</sheets></workbook>"))
        parts.append(("xl/_rels/workbook.xml.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + sheets.indices.map { "<Relationship Id=\"rId\($0+1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0+1).xml\"/>" }.joined() + "</Relationships>"))
        for (index, sheet) in sheets.enumerated() {
            let xml = sheet.1.enumerated().map { row in
                "<row r=\"\(row.offset+1)\">" + row.element.enumerated().map { cell in
                    "<c r=\"\(String(UnicodeScalar(65+cell.offset)!))\(row.offset+1)\" t=\"inlineStr\"><is><t>\(cell.element)</t></is></c>"
                }.joined() + "</row>"
            }.joined()
            parts.append(("xl/worksheets/sheet\(index+1).xml", "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>" + xml + "</sheetData></worksheet>"))
        }
        return SuishoujiFixture.zip(parts)
    }

    private func pickNamedFile(_ app: XCUIApplication, contains keyword: String) {
        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", keyword)).firstMatch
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
            if element.exists && element.isHittable {
                let midY = element.frame.midY
                if midY > 80 && midY < app.frame.height * 0.86 { return }
            }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists, app.debugDescription)
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
