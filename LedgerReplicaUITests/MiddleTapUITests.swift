import XCTest

/// Bug 2 复现测试：点击流水行"中间空白区"是否能进入详情。
/// 注意：不使用 -ui-testing-reset，复用真机真实数据。
final class MiddleTapUITests: XCTestCase {

    override func tearDownWithError() throws {
        // 测试结束尽量回到账本页，避免留在详情页
    }

    /// 账本页：流水行中间 / 左侧 / 右侧 三个位置分别点击
    func testLedgerRowMiddleTap() {
        let app = XCUIApplication()
        app.launch()

        let row = app.descendants(matching: .any)
            .matching(identifier: "transaction-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "账本页应存在流水行")

        let cases: [(name: String, dx: CGFloat)] = [
            ("左侧(dx=0.2)", 0.2),
            ("中间(dx=0.5)", 0.5),
            ("右侧(dx=0.85)", 0.85),
        ]

        var results: [String] = []
        for c in cases {
            XCTAssertTrue(row.waitForExistence(timeout: 10), "流水行应存在（\(c.name)）")
            row.coordinate(withNormalizedOffset: CGVector(dx: c.dx, dy: 0.5)).tap()
            let opened = app.navigationBars["账单详情"].waitForExistence(timeout: 4)
            results.append("\(c.name): \(opened ? "进详情✅" : "无反应❌")")
            if opened {
                app.navigationBars["账单详情"].buttons.firstMatch.tap()
                _ = row.waitForExistence(timeout: 5)
            }
        }

        let summary = results.joined(separator: "；")
        // 只要有一个位置无反应即视为复现，输出汇总方便判断
        XCTAssertFalse(results.contains { $0.contains("无反应") }, "账本页点击测试：\(summary)")
    }

    /// 资产-账户详情页：流水行中间 / 左侧 / 右侧
    func testAccountPostingRowMiddleTap() {
        let app = XCUIApplication()
        app.launch()

        app.buttons["资产"].tap()

        // 找到第一个有余额的账户（避免空账户没有流水）
        let accountCell = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'account-row'")).firstMatch
        if !accountCell.waitForExistence(timeout: 8) {
            // 无专用 identifier 时，退而求其次：点第一个静态文本为账户名的区域
        }

        // 直接点击“招商银行”账户（真实数据里存在且有流水）
        let account = app.staticTexts["招商银行"]
        XCTAssertTrue(account.waitForExistence(timeout: 10), "资产页应存在账户")
        account.tap()

        let row = app.descendants(matching: .any)
            .matching(identifier: "account-transaction-row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "账户详情页应存在流水行")

        let cases: [(name: String, dx: CGFloat)] = [
            ("左侧(dx=0.2)", 0.2),
            ("中间(dx=0.5)", 0.5),
            ("右侧(dx=0.85)", 0.85),
        ]

        var results: [String] = []
        for c in cases {
            XCTAssertTrue(row.waitForExistence(timeout: 10), "流水行应存在（\(c.name)）")
            row.coordinate(withNormalizedOffset: CGVector(dx: c.dx, dy: 0.5)).tap()
            let opened = app.navigationBars["账单详情"].waitForExistence(timeout: 4)
            results.append("\(c.name): \(opened ? "进详情✅" : "无反应❌")")
            if opened {
                app.navigationBars["账单详情"].buttons.firstMatch.tap()
                _ = row.waitForExistence(timeout: 5)
            }
        }

        let summary = results.joined(separator: "；")
        XCTAssertFalse(results.contains { $0.contains("无反应") }, "账户页点击测试：\(summary)")
    }
}
