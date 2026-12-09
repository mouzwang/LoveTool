import XCTest

/// 视觉自检：确认注册表驱动的工具箱首页与三个工具入口都能真实渲染。
final class ToolboxSelfCheckUITests: XCTestCase {
    func testToolboxHomeRendersRegistryCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset"]
        app.launch()

        XCTAssertTrue(app.staticTexts["toolbox_title"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["toolbox_title"].label, "爱情工具箱")

        // 注册表里的三个工具都必须作为可点击卡片出现。
        for title in ["记账", "回忆", "改进自己"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5), "缺少工具卡片：\(title)")
        }

        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Toolbox-home"
        home.lifetime = .keepAlways
        add(home)
    }

    func testEachToolOpensAndReturnsToToolbox() {
        for (title, marker) in [("记账", "ledger_switch_button"), ("回忆", "memory_home_title"), ("改进自己", "growth_enable")] {
            let app = XCUIApplication()
            app.launchArguments = ["-ui-testing-reset"]
            app.launch()
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 20), "缺少工具卡片：\(title)")
            app.buttons[title].tap()

            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Toolbox-tool-\(title)"
            shot.lifetime = .keepAlways
            add(shot)

            // 工具视图已真实渲染（各自的可识别元素出现），而不只是首页卡片消失。
            let markerElement = marker == "ledger_switch_button" ? app.buttons[marker] : app.descendants(matching: .any).matching(identifier: marker).firstMatch
            XCTAssertTrue(markerElement.waitForExistence(timeout: 25), "\(title) 工具未渲染：\(marker)")

            // 真实边缘拖拽手势返回工具箱。
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
            XCTAssertTrue(app.staticTexts["toolbox_title"].waitForExistence(timeout: 10), "未能从 \(title) 返回工具箱")
        }
    }
}
