import XCTest

final class CategoryFeatureUITests: XCTestCase {
    func testDefaultTreeAndEditIconsInLedgerAndSearch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-category-flow"]
        app.launch()
        app.openBookkeepingFromToolbox()

        app.buttons["记一笔"].tap()
        let root = app.buttons["category-食品酒水"]
        XCTAssertTrue(root.waitForExistence(timeout: 10))
        app.buttons["收入"].tap()
        let otherIncome = app.buttons["category-其他收入"]
        XCTAssertTrue(otherIncome.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["category-职业收入"].isHittable)
        XCTAssertTrue(app.buttons["category-人情收礼"].isHittable)
        capture(app, "phase3-income-categories")
        otherIncome.tap()
        XCTAssertTrue(app.buttons["subcategory-礼金收入"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["subcategory-考试补贴"].exists)
        app.buttons["关闭"].tap()
        app.buttons["支出"].tap()
        XCTAssertTrue(root.waitForExistence(timeout: 5))

        let expenseRoots = ["食品酒水", "居家生活", "交流通讯", "休闲娱乐", "人情费用", "出差旅游", "行车交通",
                            "购物消费", "医疗教育", "其他杂项", "装修费用", "金融保险", "其他", "筹备婚礼"]
        for name in expenseRoots {
            XCTAssertTrue(app.buttons["category-\(name)"].isHittable, name)
        }
        capture(app, "phase3-expense-categories")
        let drawers = [
            ("筹备婚礼", ["婚纱照", "西服婚纱", "婚鞋佩饰", "婚戒五金", "婚礼物料", "火车票", "入住酒店", "四大金刚"], "wedding"),
            ("行车交通", ["保养", "停车", "驾照", "加油"], "transport"),
            ("休闲娱乐", ["话剧", "K歌", "演唱会", "温泉洗浴"], "entertainment")
        ]
        for (name, children, screenshot) in drawers {
            app.buttons["category-\(name)"].tap()
            for child in children {
                XCTAssertTrue(app.buttons["subcategory-\(child)"].isHittable, child)
            }
            capture(app, "phase3-children-\(screenshot)")
            app.buttons["关闭"].tap()
        }
        root.tap()
        for name in ["早餐", "午餐", "晚餐"] {
            XCTAssertTrue(app.buttons["subcategory-\(name)"].exists)
        }
        XCTAssertFalse(app.buttons["subcategory-三餐"].exists)
        let direct = app.buttons["category-select-parent"]
        XCTAssertTrue(direct.isHittable)
        capture(app, "phase3-children-food")
        direct.tap()
        app.buttons["transaction-key-2"].tap()
        app.buttons["transaction-key-7"].tap()
        app.buttons["save-transaction-button"].tap()
        let row = app.descendants(matching: .any)["transaction-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(row.label.contains("食品酒水"))

        app.buttons["记一笔"].tap()
        let settings = app.buttons["category-settings"]
        let grid = app.scrollViews["transaction-category-grid"]
        for _ in 0..<5 where !settings.isHittable { grid.swipeUp() }
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        let food = app.buttons["category-manage-食品酒水"]
        XCTAssertTrue(food.waitForExistence(timeout: 8))
        food.tap()
        app.buttons["category-edit-root"].tap()
        app.buttons["category-open-icons"].tap()
        let clothing = app.buttons["category-group-服饰、美妆与护理"]
        XCTAssertTrue(clothing.isHittable)
        clothing.tap()
        XCTAssertTrue(app.buttons["category-choose-icon_146"].isHittable)
        capture(app, "phase3-icon-groups")

        let search = app.textFields["category-icon-search"]
        for (query, key) in [("加油", "custom_fuel"), ("停车", "custom_parking"), ("话剧", "custom_drama")] {
            search.tap()
            search.typeText(query)
            let match = app.buttons["category-choose-\(key)"]
            XCTAssertTrue(match.waitForExistence(timeout: 5), query)
            match.tap()
            capture(app, "phase3-icon-search-\(key)")
            if key != "custom_drama" { app.buttons["清除搜索"].tap() }
        }
        app.buttons["category-icon-done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["category-icon-custom_drama"].firstMatch.exists)
        capture(app, "phase3-root-edit")
        app.buttons["category-save"].tap()

        let lunch = app.buttons["category-edit-午餐"]
        XCTAssertTrue(lunch.waitForExistence(timeout: 5))
        lunch.tap()
        app.buttons["category-open-icons"].tap()
        let searchAgain = app.textFields["category-icon-search"]
        searchAgain.tap()
        searchAgain.typeText("机票")
        let plane = app.buttons["category-choose-travel_4"]
        XCTAssertTrue(plane.waitForExistence(timeout: 5))
        plane.tap()
        capture(app, "phase3-icon-search-selected")
        app.buttons["category-icon-done"].tap()
        capture(app, "phase3-child-edit")
        app.buttons["category-save"].tap()
        XCTAssertTrue(lunch.waitForExistence(timeout: 5))
        XCTAssertTrue((lunch.value as? String)?.contains("机票") == true)
        capture(app, "phase3-child-management")

        app.navigationBars["食品酒水"].buttons.firstMatch.tap()
        XCTAssertTrue(food.waitForExistence(timeout: 5))
        XCTAssertTrue((food.value as? String)?.contains("话剧") == true)
        capture(app, "phase3-category-settings")
        app.buttons["category-settings-done"].tap()
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue((row.value as? String)?.contains("话剧") == true)
        capture(app, "phase3-ledger-icon")

        app.buttons["资产"].tap()
        app.buttons["assets_search_button"].tap()
        let global = app.textFields["搜索所有账单、分类、备注、账户"]
        XCTAssertTrue(global.waitForExistence(timeout: 8))
        global.typeText("27")
        let hit = app.buttons["global-search-result"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10))
        XCTAssertTrue((hit.value as? String)?.contains("话剧") == true)
        capture(app, "phase3-global-search-icon")
    }

    func testRenamingSelectedCategoryUpdatesUncommittedEntry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-category-flow"]
        app.launch()
        app.openBookkeepingFromToolbox()

        app.buttons["记一笔"].tap()
        let food = app.buttons["category-食品酒水"]
        XCTAssertTrue(food.waitForExistence(timeout: 10))
        food.tap()
        app.buttons["subcategory-午餐"].tap()
        app.buttons["category-settings"].tap()
        app.buttons["category-manage-食品酒水"].tap()
        app.buttons["category-edit-午餐"].tap()
        let name = app.textFields["category-name"]
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "测试新名")
        XCTAssertEqual(name.value as? String, "测试新名")
        app.buttons["category-save"].tap()
        XCTAssertTrue(app.buttons["category-edit-测试新名"].waitForExistence(timeout: 5))
        app.navigationBars["食品酒水"].buttons.firstMatch.tap()
        app.buttons["category-settings-done"].tap()
        app.buttons["transaction-key-1"].tap()
        app.buttons["save-transaction-button"].tap()
        let row = app.descendants(matching: .any)["transaction-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.label.contains("测试新名"))
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
