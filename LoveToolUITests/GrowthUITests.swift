import XCTest

final class GrowthUITests: XCTestCase {
    private func launch(reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-growth-mock"] + (reset ? ["-ui-testing-reset", "-ui-testing-growth-reset"] : [])
        app.launch()
        XCTAssertTrue(app.staticTexts["toolbox_title"].waitForExistence(timeout: 15))
        return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = name.contains("keyboard") ? XCUIScreen.main.screenshot() : app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func addExperience(_ app: XCUIApplication) {
        app.buttons["经验库"].tap(); app.buttons["growth_add"].tap()
        app.textFields["growth_title"].tap(); app.textFields["growth_title"].typeText("沟通复盘")
        let body = app.textViews["growth_body"]
        body.tap(); body.typeText("上次争执时，我先暂停十分钟，等情绪稳定后再表达感受，对方愿意继续交流。教训是先说清楚什么时候恢复沟通。")
        capture(app, "Growth-editor-keyboard")
        app.buttons["growth_save"].tap()
        XCTAssertTrue(app.staticTexts["沟通复盘"].waitForExistence(timeout: 5))
        app.buttons["完成"].firstMatch.tap()
    }
    func testExperienceChatCitationReviewAndRelaunch() {
        let app = launch(); capture(app, "Toolbox-home")
        app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["growth_enable"].waitForExistence(timeout: 10))
        addExperience(app)
        app.buttons["growth_enable"].tap(); app.alerts.buttons["启用在线处理"].tap()
        let input = app.descendants(matching: .any)["growth_input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5)); input.tap(); input.typeText("我们又发生分歧，应该怎么沟通？")
        app.buttons["growth_send"].tap()
        let reference = app.buttons["growth_reference_S1"].firstMatch
        XCTAssertTrue(reference.waitForExistence(timeout: 15))
        capture(app, "Growth-answer-with-source")
        reference.tap()
        XCTAssertTrue(app.staticTexts["growth_quote"].waitForExistence(timeout: 5))
        XCTAssertTrue((app.staticTexts["growth_quote"].label).contains("暂停十分钟"))
        capture(app, "Growth-citation-original")
        app.buttons["完成"].firstMatch.tap()
        app.buttons["growth_save_review"].firstMatch.tap()
        XCTAssertTrue(app.textViews["growth_body"].waitForExistence(timeout: 5))
        app.textFields["growth_title"].tap(); app.textFields["growth_title"].typeText("本次复盘")
        app.buttons["growth_save"].tap()
        app.buttons["经验库"].tap()
        XCTAssertTrue(app.staticTexts["本次复盘"].waitForExistence(timeout: 5))
        capture(app, "Growth-library-two-records")
        app.buttons["完成"].firstMatch.tap()
        app.returnToToolbox()
        XCTAssertTrue(app.staticTexts["toolbox_title"].waitForExistence(timeout: 5))
        app.buttons["改进自己"].tap()
        XCTAssertTrue(reference.waitForExistence(timeout: 5))
        app.terminate()
        let reopened = launch(reset: false); reopened.buttons["改进自己"].tap()
        XCTAssertTrue(reopened.buttons["growth_reference_S1"].firstMatch.waitForExistence(timeout: 10))
        reopened.buttons["经验库"].tap()
        XCTAssertTrue(reopened.staticTexts["本次复盘"].waitForExistence(timeout: 5))
        reopened.staticTexts["沟通复盘"].tap()
        reopened.swipeUp()
        reopened.buttons["编辑经验"].tap()
        let title = reopened.textFields["growth_title"]; title.tap(); title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (title.value as? String)?.count ?? 0)); title.typeText("沟通复盘更新")
        reopened.buttons["growth_save"].tap()
        // Return from the detail, then close the library.
        reopened.navigationBars["沟通复盘更新"].buttons.element(boundBy: 0).tap()
        reopened.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(reopened.buttons.matching(NSPredicate(format: "label CONTAINS %@", "来源已更新")).firstMatch.waitForExistence(timeout: 5))
        capture(reopened, "Growth-updated-source")
    }
    func testToolboxBookkeepingAndMemoriesNavigation() {
        let app = launch()
        app.buttons["记账"].tap()
        XCTAssertTrue(app.buttons["资产"].waitForExistence(timeout: 10)); app.buttons["资产"].tap()
        XCTAssertTrue(app.staticTexts["assets_title"].waitForExistence(timeout: 10))
        app.buttons["统计"].tap(); capture(app, "Toolbox-bookkeeping-statistics")
        app.returnToToolbox(); app.buttons["回忆"].tap()
        XCTAssertTrue(app.staticTexts["memory_home_title"].waitForExistence(timeout: 20)); capture(app, "Toolbox-memories")
        app.returnToToolbox(); app.buttons["记账"].tap()
        app.buttons["账本"].tap()
        XCTAssertTrue(app.buttons["AI 记账"].waitForExistence(timeout: 5))
    }
    func testNetworkErrorRetryAndLongTextLayout() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-growth-reset", "-ui-testing-growth-mock", "-ui-testing-growth-network-error"]
        app.launch(); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["growth_enable"].waitForExistence(timeout: 10))
        app.buttons["growth_enable"].tap(); app.alerts.buttons["启用在线处理"].tap()
        let input = app.descendants(matching: .any)["growth_input"].firstMatch
        input.tap(); input.typeText("最近遇到沟通问题，我希望先理清自己的想法，再找到可以执行的方法。")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "必须实际显示软件键盘以验证遮挡")
        XCTAssertTrue(keyboard.isHittable)
        XCTAssertLessThan(keyboard.frame.minY, app.frame.maxY)
        XCTAssertLessThanOrEqual(app.buttons["growth_send"].frame.maxY, keyboard.frame.minY + 1)
        XCTAssertTrue(app.buttons["growth_send"].isHittable)
        capture(app, "Growth-small-question-keyboard")
        app.buttons["growth_send"].tap()
        XCTAssertTrue(app.staticTexts["growth_error"].waitForExistence(timeout: 10))
        app.buttons["重试回答"].tap()
        XCTAssertTrue(app.staticTexts["growth_error"].waitForExistence(timeout: 10))
        capture(app, "Growth-network-error-retry")
        app.buttons["经验库"].tap(); app.buttons["growth_add"].tap()
        let body = app.textViews["growth_body"]; body.tap()
        body.typeText(String(repeating: "记录当时的背景、自己的感受与事后的反思。\n", count: 15))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.isHittable)
        XCTAssertLessThan(app.keyboards.firstMatch.frame.minY, app.frame.maxY)
        XCTAssertTrue(app.buttons["growth_save"].isHittable)
        capture(app, "Growth-long-editor-keyboard")
        app.buttons["growth_save"].tap()
    }
    func testFileImportThroughSystemPicker() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-growth-reset", "-ui-testing-growth-mock", "-ui-testing-growth-files"]
        app.launch(); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["经验库"].waitForExistence(timeout: 10)); app.buttons["经验库"].tap()
        app.buttons["growth_import"].tap()
        capture(app, "Growth-file-picker")
        let browse = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Browse", "浏览")).firstMatch
        if browse.waitForExistence(timeout: 3) { browse.tap() }
        let onPhone = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label == %@", "On My iPhone", "我的 iPhone")).firstMatch
        if onPhone.waitForExistence(timeout: 3) { onPhone.tap() }
        let folder = app.staticTexts["爱情工具箱"].firstMatch
        if folder.waitForExistence(timeout: 3) { folder.tap() }
        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "成长导入测试")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 5)); file.tap()
        let open = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Open", "打开")).firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.alerts["处理结果"].waitForExistence(timeout: 10))
        app.alerts.buttons["好的"].tap()
        XCTAssertTrue(app.staticTexts["成长导入测试"].waitForExistence(timeout: 5))
        app.staticTexts["成长导入测试"].tap()
        XCTAssertTrue(app.staticTexts["growth_original"].label.contains("先确认彼此的需求"))
        capture(app, "Growth-imported-file")
    }
    func testOfflineLibraryAndEmptyQuestion() {
        let app = launch(); app.buttons["改进自己"].tap()
        XCTAssertTrue(app.buttons["growth_enable"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["growth_send"].isEnabled)
        addExperience(app)
        app.buttons["经验库"].tap()
        let search = app.searchFields.firstMatch; search.tap(); search.typeText("不存在的词")
        XCTAssertFalse(app.staticTexts["沟通复盘"].exists)
        capture(app, "Growth-local-search-keyboard")
    }
    func testSwipeBackToToolbox() {
        let app = launch()
        app.buttons["改进自己"].tap()
        XCTAssertTrue(app.navigationBars["改进自己"].waitForExistence(timeout: 5))
        // 校验界面不再展示顶部的“工具箱”文字按钮
        XCTAssertFalse(app.staticTexts["工具箱"].exists)
        // 从屏幕左边缘向右侧滑动，测试左滑返回退出到工具箱
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["toolbox_title"].waitForExistence(timeout: 5))
    }
}
