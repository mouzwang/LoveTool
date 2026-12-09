import XCTest

final class AIAssistantUITests: XCTestCase {
    func testAIAssistantWelcomeAndPromptSamplesPresentation() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-ai-mock"]
        app.launch()
        app.openBookkeepingFromToolbox()

        // Locate and tap the AI launcher floating button on the ledger home screen
        let aiButton = app.buttons["AI 记账"].firstMatch
        XCTAssertTrue(aiButton.waitForExistence(timeout: 5), "AI 记账浮动启动按钮应存在")
        aiButton.tap()

        // Verify navigation title
        let navBar = app.navigationBars["AI 记账"]
        XCTAssertTrue(navBar.waitForExistence(timeout: 5), "AI 记账弹窗导航栏应展示")

        // Verify the interactive prompt samples exist
        let sample0 = app.buttons["prompt-sample-0"]
        let sample1 = app.buttons["prompt-sample-1"]
        let sample2 = app.buttons["prompt-sample-2"]
        let sample3 = app.buttons["prompt-sample-3"]

        XCTAssertTrue(sample0.waitForExistence(timeout: 5), "第1个快捷 Prompt 胶囊应存在")
        XCTAssertTrue(sample1.exists, "第2个快捷 Prompt 胶囊应存在")
        XCTAssertTrue(sample2.exists, "第3个快捷 Prompt 胶囊应存在")
        XCTAssertTrue(sample3.exists, "第4个快捷 Prompt 胶囊应存在")

        // Capture real runtime visual screenshot
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "ai-assistant-welcome-interactive-prompts"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        // Verify input bar elements
        let inputField = app.descendants(matching: .any)["ai-input-field"]
        let micButton = app.descendants(matching: .any)["ai-mic-button"]
        XCTAssertTrue(inputField.waitForExistence(timeout: 5), "输入框应存在")
        XCTAssertTrue(micButton.waitForExistence(timeout: 5), "语音录音按钮应存在")

        // Tap 完成 to dismiss
        let doneButton = app.buttons["完成"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()

        // Verify dismissal back to home screen
        XCTAssertTrue(aiButton.waitForExistence(timeout: 5), "关闭弹窗后应回到账本首页")
    }

    func testAIAssistantHistoryMenuAndNewConversation() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-reset", "-ui-testing-ai-mock"]
        app.launch()
        app.openBookkeepingFromToolbox()

        let aiButton = app.buttons["AI 记账"].firstMatch
        XCTAssertTrue(aiButton.waitForExistence(timeout: 5), "AI 记账浮动启动按钮应存在")
        aiButton.tap()

        let historyMenu = app.buttons["ai-history-menu"].firstMatch
        XCTAssertTrue(historyMenu.waitForExistence(timeout: 5), "顶部历史对话菜单应存在")
        historyMenu.tap()

        let newConvButton = app.buttons["新建会话"].firstMatch
        XCTAssertTrue(newConvButton.waitForExistence(timeout: 5), "新建会话菜单项应存在")
        newConvButton.tap()

        // Capture screenshot of new conversation state
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "ai-assistant-history-menu-new-conversation"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let doneButton = app.buttons["完成"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()
    }
}
