import XCTest

final class MemoryUITests: XCTestCase {
    private func launch(reset: Bool = true, mockSearch: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = (reset ? ["-ui-testing-reset", "-ui-testing-memory-reset"] : []) + (mockSearch ? ["-ui-testing-memory-search"] : []) + extra
        app.launch()
        XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 15))
        app.openToolFromToolbox("回忆")
        XCTAssertTrue(app.staticTexts["memory_home_title"].waitForExistence(timeout: 10))
        return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func waitLabel(_ element: XCUIElement, contains text: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)], timeout: 15) == .completed, element.debugDescription)
    }
    private func selectPhotos(_ app: XCUIApplication, count: Int) {
        let picker = app.buttons["memory_photo_picker"]
        if !picker.isHittable { app.swipeDown() }
        XCTAssertTrue(picker.waitForExistence(timeout: 5)); picker.tap()
        let photos = app.images.matching(NSPredicate(format: "label BEGINSWITH %@", "照片"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 30))
        for index in 0..<count { photos.element(boundBy: index).tap() }
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5)); add.tap()
        XCTAssertTrue(app.buttons["memory_choose_city"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Add"].waitForNonExistence(timeout: 10))
    }
    private func chooseCity(_ app: XCUIApplication, query: String, identifier: String) {
        let choose = app.buttons["memory_choose_city"]
        if !choose.isHittable { app.swipeUp() }
        choose.tap()
        let search = app.textFields["memory_city_search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText(query)
        let city = app.buttons[identifier].firstMatch
        XCTAssertTrue(city.waitForExistence(timeout: 15)); city.tap()
        XCTAssertTrue(app.buttons["memory_save"].waitForExistence(timeout: 5))
    }
    private func fillTitle(_ app: XCUIApplication, _ title: String) {
        let field = app.textFields["memory_title"]
        for _ in 0..<3 { if field.isHittable { break }; app.swipeUp() }
        field.tap()
        if let value = field.value as? String, value != "标题（选填）" { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count)) }
        field.typeText(title)
        if app.toolbars.buttons["完成"].exists { app.toolbars.buttons["完成"].tap() }
    }
    private func create(_ app: XCUIApplication, title: String, photoCount: Int = 2, query: String = "杭州", cityID: String = "memory_city_CN_杭州市") {
        app.buttons["memory_add"].tap()
        selectPhotos(app, count: photoCount)
        waitLabel(app.staticTexts["memory_photo_count"], contains: "\(photoCount) 张照片")
        chooseCity(app, query: query, identifier: cityID)
        fillTitle(app, title)
        capture(app, "Memories-editor-filled")
        XCTAssertTrue(app.buttons["memory_save"].isEnabled); app.buttons["memory_save"].tap()
        XCTAssertTrue(app.staticTexts["memory_home_title"].waitForExistence(timeout: 15))
    }
    private func globe(_ app: XCUIApplication) -> XCUIElement {
        if app.buttons["memory_mode_globe"].exists && !app.descendants(matching: .any)["memory_globe"].firstMatch.exists { app.buttons["memory_mode_globe"].tap() }
        return app.descendants(matching: .any)["memory_globe"].firstMatch
    }

    func test01ImportMultiplePhotosBrowseEditCityRelaunchAndDelete() {
        let app = launch()
        let map = app.descendants(matching: .any)["memory_atlas"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "经度105.00"), object: map)], timeout: 5) == .completed)
        capture(app, "Memories-map-empty")
        create(app, title: "西湖测试回忆")
        waitLabel(app.staticTexts["memory_summary"], contains: "1 座城市 · 1 段回忆")
        let marker = app.buttons["memory_marker_CN_杭州市"]
        XCTAssertTrue(marker.waitForExistence(timeout: 10)); marker.tap(); app.buttons["memory_preview_open"].tap()
        waitLabel(app.staticTexts["memory_city_summary"], contains: "1 段回忆 · 2 张照片")
        XCTAssertTrue(app.staticTexts["memory_city_summary"].isHittable, "City summary must remain visible above the photo card")
        XCTAssertLessThan(app.buttons["memory_city_entry_西湖测试回忆"].frame.height, 240)
        capture(app, "Memories-city-panel")
        app.buttons["memory_city_entry_西湖测试回忆"].tap()
        XCTAssertTrue(app.staticTexts["memory_detail_title"].waitForExistence(timeout: 5))
        waitLabel(app.staticTexts["memory_detail_count"], contains: "1 / 2")
        app.descendants(matching: .any)["memory_photo_pager"].firstMatch.swipeLeft()
        waitLabel(app.staticTexts["memory_detail_count"], contains: "2 / 2")
        capture(app, "Memories-photo-detail")
        app.buttons["memory_detail_photo_1"].tap()
        XCTAssertTrue(app.buttons["关闭照片"].waitForExistence(timeout: 5))
        app.scrollViews.firstMatch.pinch(withScale: 2, velocity: 1)
        capture(app, "Memories-fullscreen-photo")
        app.buttons["关闭照片"].tap()
        app.buttons["memory_edit"].tap()
        selectPhotos(app, count: 1)
        waitLabel(app.staticTexts["memory_photo_count"], contains: "3 张照片")
        let photoMenu = app.descendants(matching: .any)["memory_adjust_1"].firstMatch
        for _ in 0..<3 { if photoMenu.isHittable { break }; app.swipeDown() }
        photoMenu.tap()
        XCTAssertTrue(app.buttons["设为封面"].waitForExistence(timeout: 5)); app.buttons["设为封面"].tap()
        photoMenu.tap()
        XCTAssertTrue(app.buttons["向前移动"].waitForExistence(timeout: 5)); app.buttons["向前移动"].tap()
        chooseCity(app, query: "巴黎", identifier: "memory_city_FR_Paris")
        fillTitle(app, "巴黎测试回忆")
        app.buttons["memory_save"].tap()
        waitLabel(app.staticTexts["memory_detail_title"], contains: "巴黎测试回忆")
        app.terminate()
        app.launchArguments = ["-ui-testing-memory-search"]
        app.launch(); app.openToolFromToolbox("回忆")
        XCTAssertTrue(app.staticTexts["memory_home_title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["memory_marker_FR_Paris"].waitForExistence(timeout: 10), "Cold launch fits the existing overseas city")
        app.buttons["memory_all_cities"].tap()
        app.buttons["memory_list_FR_Paris"].tap()
        waitLabel(app.staticTexts["memory_city_summary"], contains: "1 段回忆 · 3 张照片")
        app.buttons["memory_city_entry_巴黎测试回忆"].tap()
        XCTAssertTrue(app.staticTexts["memory_detail_title"].waitForExistence(timeout: 10))
        capture(app, "Memories-relaunched-overseas-detail")
        let menu = app.descendants(matching: .any)["memory_detail_menu"].firstMatch
        if !menu.isHittable { app.swipeUp() }
        menu.tap(); app.buttons["删除整段回忆"].tap()
        XCTAssertTrue(app.staticTexts["删除这段回忆及所有照片？"].waitForExistence(timeout: 5))
        app.sheets.buttons["删除整段回忆"].tap()
        XCTAssertTrue(app.staticTexts["memory_detail_title"].waitForNonExistence(timeout: 10))
        app.terminate(); app.launch(); app.openToolFromToolbox("回忆")
        waitLabel(app.staticTexts["memory_summary"], contains: "0 座城市 · 0 段回忆")
    }

    func test02SameCityGroupsGesturesTabPreservationAndReset() {
        let app = launch()
        create(app, title: "第一次杭州", photoCount: 1)
        create(app, title: "第二次杭州", photoCount: 1)
        waitLabel(app.staticTexts["memory_summary"], contains: "1 座城市 · 2 段回忆")
        XCTAssertEqual(app.buttons.matching(identifier: "memory_marker_CN_杭州市").count, 1)
        capture(app, "Memories-China-with-memories")
        app.buttons["memory_marker_CN_杭州市"].tap(); app.buttons["memory_preview_open"].tap()
        waitLabel(app.staticTexts["memory_city_summary"], contains: "2 段回忆 · 2 张照片")
        app.navigationBars.buttons["完成"].tap()
        let earth = globe(app)
        let start = earth.value as? String
        earth.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: earth.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.4)))
        XCTAssertNotEqual(earth.value as? String, start)
        earth.pinch(withScale: 0.6, velocity: -1)
        let changed = earth.value as? String
        app.openToolFromToolbox("记账"); app.buttons["资产"].tap(); XCTAssertTrue(app.staticTexts["assets_title"].waitForExistence(timeout: 5))
        capture(app, "Memories-regression-assets-after-tab")
        app.openToolFromToolbox("回忆"); XCTAssertEqual(globe(app).value as? String, changed)
        app.buttons["memory_fit_footprints"].tap()
        _ = globe(app)
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "经度105.0"), object: earth)], timeout: 5) == .completed)
        capture(app, "Memories-reset-to-China")
        app.openToolFromToolbox("记账"); app.buttons["统计"].tap(); XCTAssertTrue(app.staticTexts["暂无统计数据"].waitForExistence(timeout: 5))
        app.buttons["账本"].tap(); XCTAssertTrue(app.buttons["ledger_avatar_button"].waitForExistence(timeout: 5))
        capture(app, "Memories-regression-ledger-after-tab")
    }

    func test03CancelOfflineSearchAndFailedSaveKeepDraft() {
        let app = launch(extra: ["-ui-testing-memory-search-offline", "-ui-testing-memory-save-failure"])
        app.buttons["memory_add"].tap()
        app.buttons["memory_photo_picker"].tap()
        XCTAssertTrue(app.images.matching(NSPredicate(format: "label BEGINSWITH %@", "照片")).firstMatch.waitForExistence(timeout: 30))
        app.navigationBars["Photos"].buttons["取消"].tap()
        waitLabel(app.staticTexts["memory_photo_count"], contains: "0 张照片")
        XCTAssertFalse(app.buttons["memory_save"].isEnabled)
        selectPhotos(app, count: 1)
        app.buttons["memory_choose_city"].tap()
        let search = app.textFields["memory_city_search"]; search.tap(); search.typeText("未知城市")
        XCTAssertTrue(app.buttons["memory_city_retry"].waitForExistence(timeout: 10))
        capture(app, "Memories-offline-city-search")
        app.buttons["memory_city_retry"].tap()
        XCTAssertTrue(app.buttons["memory_city_retry"].waitForExistence(timeout: 10))
        app.navigationBars["选择城市"].buttons["取消"].tap()
        app.navigationBars["添加回忆"].buttons["取消"].tap()
        waitLabel(app.staticTexts["memory_summary"], contains: "0 座城市 · 0 段回忆")
        app.terminate()
        let failed = launch(extra: ["-ui-testing-memory-save-failure"])
        failed.buttons["memory_add"].tap(); selectPhotos(failed, count: 1)
        chooseCity(failed, query: "杭州", identifier: "memory_city_CN_杭州市")
        fillTitle(failed, "失败后保留内容")
        failed.buttons["memory_save"].tap()
        XCTAssertTrue(failed.alerts["无法完成操作"].waitForExistence(timeout: 10))
        failed.alerts.buttons["好"].tap()
        XCTAssertEqual(failed.textFields["memory_title"].value as? String, "失败后保留内容")
        waitLabel(failed.staticTexts["memory_photo_count"], contains: "1 张照片")
        failed.buttons["memory_save"].tap()
        XCTAssertTrue(failed.alerts["无法完成操作"].waitForExistence(timeout: 10))
        capture(failed, "Memories-save-failure-retryable")
        failed.alerts.buttons["好"].tap(); failed.navigationBars["添加回忆"].buttons["取消"].tap()
        waitLabel(failed.staticTexts["memory_summary"], contains: "0 座城市 · 0 段回忆")
    }

    func test04LiveGlobalCitySearch() {
        let app = launch(mockSearch: false)
        app.buttons["memory_add"].tap(); app.buttons["memory_choose_city"].tap()
        let search = app.textFields["memory_city_search"]; search.tap(); search.typeText("浙江省杭州市")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "memory_city_CN_")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 30), "Real MapKit search must resolve Hangzhou")
        capture(app, "Memories-live-MapKit-China")
        app.buttons["清除城市搜索"].tap(); search.tap(); search.typeText("法国巴黎")
        let overseas = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "memory_city_FR_")).firstMatch
        XCTAssertTrue(overseas.waitForExistence(timeout: 30), "Global city fallback must resolve Paris in France")
        capture(app, "Memories-live-global-overseas")
    }
    func test05DateAndStoryForm() {
        let app = launch()
        app.buttons["memory_add"].tap()
        selectPhotos(app, count: 1)
        app.datePickers["memory_date"].tap()
        capture(app, "Memories-date-calendar")
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label == %@", "10月10日", "10")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5)); day.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        chooseCity(app, query: "杭州", identifier: "memory_city_CN_杭州市")
        fillTitle(app, "日期故事测试")
        let story = app.textViews["memory_story"]
        if !story.isHittable { app.swipeUp() }
        story.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.15)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        story.typeText("一起看西湖晚霞")
        app.toolbars.buttons["完成"].tap()
        app.buttons["memory_save"].tap()
        XCTAssertTrue(app.buttons["memory_card_日期故事测试"].waitForExistence(timeout: 10))
        app.buttons["memory_card_日期故事测试"].tap()
        XCTAssertTrue(app.staticTexts["一起看西湖晚霞"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "2026年10月10日")).firstMatch.exists)
        capture(app, "Memories-date-story-saved")
    }

    func test06DenseCitiesSeparateLabelsAndOfflineReuse() {
        let app = launch()
        create(app, title: "杭州聚合测试", photoCount: 1)
        create(app, title: "绍兴聚合测试", photoCount: 1, query: "绍兴", cityID: "memory_city_CN_绍兴市")
        app.buttons["memory_mode_map"].tap(); app.buttons["memory_fit_footprints"].tap()
        XCTAssertTrue(app.buttons["memory_marker_CN_杭州市"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["memory_marker_CN_绍兴市"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["memory_marker_cluster"].exists)
        capture(app, "Memories-dense-city-selection")
        app.buttons["memory_marker_CN_绍兴市"].tap(); app.buttons["memory_preview_open"].tap()
        waitLabel(app.staticTexts["memory_city_summary"], contains: "1 段回忆 · 1 张照片")
        app.terminate()
        let offline = launch(reset: false, extra: ["-ui-testing-memory-search-offline"])
        offline.buttons["memory_add"].tap()
        selectPhotos(offline, count: 1)
        chooseCity(offline, query: "杭州", identifier: "memory_city_CN_杭州市")
        XCTAssertTrue(offline.buttons["memory_save"].isEnabled)
        offline.buttons["memory_save"].tap()
        waitLabel(offline.staticTexts["memory_summary"], contains: "2 座城市 · 3 段回忆")
        capture(offline, "Memories-offline-cached-city-save")
    }

    func test08AlternateLanguageCityNamesShareOneMarkerAfterRelaunch() {
        let app = launch()
        create(app, title: "杭州中文", photoCount: 1)
        create(app, title: "杭州英文", photoCount: 1, query: "Hangzhou", cityID: "memory_city_CN_Hangzhou")
        waitLabel(app.staticTexts["memory_summary"], contains: "1 座城市 · 2 段回忆")
        app.terminate()
        let reopened = launch(reset: false)
        waitLabel(reopened.staticTexts["memory_summary"], contains: "1 座城市 · 2 段回忆")
        XCTAssertEqual(reopened.buttons.matching(identifier: "memory_marker_CN_杭州市").count, 1)
        reopened.buttons["memory_marker_CN_杭州市"].tap(); reopened.buttons["memory_preview_open"].tap()
        waitLabel(reopened.staticTexts["memory_city_summary"], contains: "2 段回忆 · 2 张照片")
        capture(reopened, "Memories-multilingual-city-reuse")
    }
    func test07MissingImageCanBeDeletedAndLastPhotoRemovesMarker() {
        let app = launch()
        create(app, title: "最后一张照片", photoCount: 1)
        app.terminate()
        let reopened = launch(reset: false, extra: ["-ui-testing-memory-missing-preview"])
        reopened.buttons["memory_card_最后一张照片"].tap()
        XCTAssertTrue(reopened.staticTexts["memory_detail_title"].waitForExistence(timeout: 5))
        XCTAssertTrue(reopened.buttons.matching(NSPredicate(format: "label CONTAINS %@", "照片暂时无法读取")).firstMatch.waitForExistence(timeout: 10))
        capture(reopened, "Memories-missing-photo-placeholder")
        let menu = reopened.descendants(matching: .any)["memory_detail_menu"].firstMatch
        if !menu.isHittable { reopened.swipeUp() }
        menu.tap(); reopened.buttons["删除当前照片"].tap()
        XCTAssertTrue(reopened.staticTexts["这是最后一张照片，删除后整段回忆也会移除。"].waitForExistence(timeout: 5))
        reopened.buttons["删除照片"].tap()
        waitLabel(reopened.staticTexts["memory_summary"], contains: "0 座城市 · 0 段回忆")
        XCTAssertFalse(reopened.buttons["memory_marker_CN_杭州市"].exists)
    }

}
