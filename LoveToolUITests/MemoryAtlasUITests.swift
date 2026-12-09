import XCTest

/// Uses only synthetic photos in MemoriesDeviceQA, safe on a personal phone.
final class MemoryAtlasUITests: XCTestCase {
    private let names = ["杭州市", "上海市", "黄山市", "南昌市", "长沙市", "珠海市", "深圳市", "惠州市", "三亚市"]
    private func launch(reset: Bool, staticBeacons: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-memory-device-qa", "-ui-testing-memory-atlas-qa"] + (reset ? ["-ui-testing-memory-device-qa-reset"] : [])
        if staticBeacons { app.launchArguments.append("-ui-testing-memory-reduce-motion") }
        app.launch()
        XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 30)); app.openToolFromToolbox("回忆")
        XCTAssertTrue(app.staticTexts["memory_summary"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["memory_summary"].label, "9 座城市 · 9 段回忆")
        return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func atlas(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["memory_atlas"].firstMatch }
    private func waitForCities(_ app: XCUIApplication) {
        for name in names {
            let marker = app.buttons["memory_marker_CN_\(name)"]
            XCTAssertTrue(marker.waitForExistence(timeout: 20), name)
            XCTAssertTrue(marker.isHittable, name)
            XCTAssertFalse(marker.label.contains("张"))
            XCTAssertGreaterThanOrEqual(marker.frame.height, 43.99)
            XCTAssertFalse(marker.frame.intersects(app.buttons["memory_map_zoom_in"].frame))
            XCTAssertFalse(marker.frame.intersects(app.buttons["memory_map_zoom_out"].frame))
            XCTAssertFalse(marker.frame.intersects(app.buttons["memory_fit_footprints"].frame))
        }
        XCTAssertFalse(app.buttons["memory_marker_cluster"].exists)
    }
    func test00DraggingKeepsLabelOffsetsAndGlobeRemainsResponsive() {
        let app = launch(reset: true); waitForCities(app)
        let names = ["杭州市", "上海市", "黄山市", "南昌市"]
        let before = names.map { app.buttons["memory_marker_CN_\($0)"].frame }
        let map = atlas(app)
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.35))
            .press(forDuration: 0.1, thenDragTo: map.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.38)), withVelocity: .slow, thenHoldForDuration: 1)
        let settle = expectation(description: "camera stops before comparing positions")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { settle.fulfill() }
        wait(for: [settle], timeout: 3)
        let after = names.map { app.buttons["memory_marker_CN_\($0)"].frame }
        let dx = after[0].midX - before[0].midX, dy = after[0].midY - before[0].midY
        XCTAssertGreaterThan(abs(dx) + abs(dy), 5)
        for index in names.indices {
            XCTAssertEqual(after[index].midX - before[index].midX, dx, accuracy: 2, names[index])
            XCTAssertEqual(after[index].midY - before[index].midY, dy, accuracy: 2, names[index])
        }
        capture(app, "Perf-01-stable-labels-after-pan")
        let options = XCTMeasureOptions(); options.iterationCount = 2
        measure(metrics: [XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            for _ in 0..<3 { map.swipeLeft(); map.swipeRight() }
        }
        app.buttons["memory_fit_footprints"].tap(); waitForCities(app)
        app.buttons["memory_mode_globe"].tap()
        let globe = app.descendants(matching: .any)["memory_globe"].firstMatch
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "已加载"), object: globe)], timeout: 30), .completed)
        let initial = globe.value as? String
        for _ in 0..<4 { globe.swipeLeft(); globe.swipeRight() }
        globe.swipeLeft()
        XCTAssertNotEqual(globe.value as? String, initial)
        let rotated = globe.value as? String
        app.openToolFromToolbox("记账"); app.buttons["资产"].tap(); app.openToolFromToolbox("回忆")
        XCTAssertEqual(globe.value as? String, rotated)
        capture(app, "Perf-02-globe-after-repeated-drags")
        app.buttons["memory_fit_footprints"].tap(); waitForCities(app)
    }
    func test01NineCitiesPreviewDenseLabelsZoomAndRelaunch() {
        let app = launch(reset: true)
        waitForCities(app)
        // Let native base-map tiles settle before saving visual evidence.
        let loaded = expectation(description: "map tiles")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { loaded.fulfill() }
        wait(for: [loaded], timeout: 7)
        capture(app, "Atlas-01-nine-independent-cities")
        let beacons = app.otherElements["memory_beacons_map"]
        XCTAssertEqual(beacons.value as? String, "呼吸中")
        for phase in 0..<4 {
            let pause = expectation(description: "breathing phase")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { pause.fulfill() }
            wait(for: [pause], timeout: 2)
            capture(app, "Beacon-phase-\(phase)")
        }
        let targets = names.map { app.buttons["memory_marker_CN_\($0)"].frame }
        for i in targets.indices {
            for j in targets.indices where j > i { XCTAssertFalse(targets[i].intersects(targets[j]), "City hit targets overlap") }
        }
        for name in ["珠海市", "深圳市", "惠州市"] {
            app.buttons["memory_marker_CN_\(name)"].tap()
            XCTAssertEqual(app.buttons["memory_marker_CN_\(name)"].value as? String, "已选中")
            XCTAssertTrue(app.buttons["memory_preview_open"].waitForExistence(timeout: 5))
            app.buttons["memory_preview_open"].tap()
            XCTAssertTrue(app.staticTexts["memory_city_summary"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["memory_city_summary"].label, "1 段回忆 · 1 张照片")
            XCTAssertTrue(app.navigationBars[name].exists)
            app.navigationBars.buttons["完成"].tap()
            app.buttons["memory_preview_close"].tap()
        }
        app.buttons["memory_marker_CN_杭州市"].tap()
        capture(app, "Atlas-02-city-preview")
        app.buttons["memory_preview_close"].tap()
        let before = atlas(app).value as? String
        app.buttons["memory_map_zoom_in"].tap()
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", before ?? ""), object: atlas(app))
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 10), .completed)
        app.buttons["memory_map_zoom_in"].tap()
        let pinchStart = atlas(app).value as? String ?? ""
        atlas(app).pinch(withScale: 1.3, velocity: 1)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", pinchStart), object: atlas(app))], timeout: 10), .completed)
        capture(app, "Atlas-03-regional-zoom")
        app.buttons["memory_fit_footprints"].tap(); waitForCities(app)
        let viewport = atlas(app).value as? String
        app.openToolFromToolbox("记账"); app.buttons["资产"].tap(); app.openToolFromToolbox("回忆")
        XCTAssertEqual(atlas(app).value as? String, viewport)
        app.terminate()
        let reopened = launch(reset: false); waitForCities(reopened)
        capture(reopened, "Atlas-04-cold-launch-auto-fit")
    }
    func test02GlobeSwitchAndCityDetailsRemainUsable() {
        let app = launch(reset: true); waitForCities(app)
        app.buttons["memory_mode_globe"].tap()
        let globe = app.descendants(matching: .any)["memory_globe"].firstMatch
        XCTAssertTrue(globe.waitForExistence(timeout: 15))
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "已加载"), object: globe)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 30), .completed)
        XCTAssertFalse(app.buttons["memory_marker_cluster"].exists)
        capture(app, "Atlas-05-globe-independent-labels")
        globe.swipeLeft(); globe.swipeRight()
        app.buttons["memory_fit_footprints"].tap(); waitForCities(app)
        app.buttons["memory_marker_CN_上海市"].tap(); app.buttons["memory_preview_open"].tap()
        XCTAssertTrue(app.staticTexts["memory_city_summary"].waitForExistence(timeout: 10))
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "memory_city_entry_")).firstMatch
        entry.tap()
        XCTAssertTrue(app.staticTexts["memory_detail_count"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["memory_detail_count"].label, "1 / 1")
        capture(app, "Atlas-06-city-photo-detail")
        app.terminate(); app.launchArguments = ["-ui-testing-memory-device-qa-cleanup"]; app.launch()
        app.terminate(); app.launchArguments = []; app.launch()
    }
    func test02bReducedMotionKeepsCityNavigation() {
        let app = launch(reset: true, staticBeacons: true)
        waitForCities(app)
        XCTAssertEqual(app.otherElements["memory_beacons_map"].value as? String, "静态")
        app.buttons["memory_marker_CN_深圳市"].tap()
        XCTAssertTrue(app.buttons["memory_preview_open"].waitForExistence(timeout: 5))
        capture(app, "Beacon-reduced-motion")
        app.buttons["memory_preview_open"].tap()
        XCTAssertTrue(app.staticTexts["memory_city_summary"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments = ["-ui-testing-memory-device-qa-cleanup"]; app.launch()
        app.terminate()
    }
    func test03RealMemoriesHomeReadOnly() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Personal memories are checked only on the physical phone")
        #else
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = []; app.launch()
        XCTAssertTrue(app.buttons["回忆"].waitForExistence(timeout: 30)); app.openToolFromToolbox("回忆")
        XCTAssertTrue(app.staticTexts["memory_summary"].waitForExistence(timeout: 15))
        let summary = app.staticTexts["memory_summary"].label
        app.buttons["memory_fit_footprints"].tap()
        let settle = expectation(description: "Real home base map")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { settle.fulfill() }
        wait(for: [settle], timeout: 7)
        capture(app, "Atlas-07-real-phone-home")
        let marker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "memory_marker_")).firstMatch
        if marker.exists {
            marker.tap(); XCTAssertTrue(app.buttons["memory_preview_open"].waitForExistence(timeout: 5))
            capture(app, "Atlas-08-real-phone-preview")
            app.buttons["memory_preview_close"].tap()
        }
        XCTAssertEqual(app.staticTexts["memory_summary"].label, summary)
        #endif
    }
}
