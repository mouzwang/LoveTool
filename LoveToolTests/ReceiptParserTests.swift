import XCTest
@testable import LoveTool

final class ReceiptParserTests: XCTestCase {

    func testWeChatPayReceipt() {
        let lines: [ParsedReceiptLine] = [
            ParsedReceiptLine(text: "微信支付", boundingBox: CGRect(x: 0.1, y: 0.9, width: 0.3, height: 0.02)),
            ParsedReceiptLine(text: "支付成功", boundingBox: CGRect(x: 0.1, y: 0.85, width: 0.3, height: 0.02)),
            ParsedReceiptLine(text: "麦当劳（科技园店）", boundingBox: CGRect(x: 0.1, y: 0.75, width: 0.5, height: 0.025)),
            ParsedReceiptLine(text: "¥38.50", boundingBox: CGRect(x: 0.1, y: 0.65, width: 0.5, height: 0.05)),
            ParsedReceiptLine(text: "支付方式 招商银行信用卡(1234)", boundingBox: CGRect(x: 0.1, y: 0.45, width: 0.6, height: 0.02)),
            ParsedReceiptLine(text: "交易时间 2026-09-13 12:30:15", boundingBox: CGRect(x: 0.1, y: 0.40, width: 0.6, height: 0.02))
        ]

        let result = ReceiptParser.shared.parse(lines: lines)

        XCTAssertEqual(result.amountCandidates.first?.amountMinor, 3_850)
        XCTAssertEqual(result.suggestedCategoryName, "食品酒水")
        XCTAssertTrue(result.rawPaymentMethod?.contains("招商银行信用卡") ?? false)
        XCTAssertEqual(result.merchantName, "麦当劳（科技园店）")
    }

    func testAlipayReceipt() {
        let lines: [ParsedReceiptLine] = [
            ParsedReceiptLine(text: "支付宝", boundingBox: CGRect(x: 0.1, y: 0.9, width: 0.3, height: 0.02)),
            ParsedReceiptLine(text: "支付成功", boundingBox: CGRect(x: 0.1, y: 0.85, width: 0.3, height: 0.02)),
            ParsedReceiptLine(text: "-128.00", boundingBox: CGRect(x: 0.1, y: 0.70, width: 0.5, height: 0.06)),
            ParsedReceiptLine(text: "收款方：优衣库官方旗舰店", boundingBox: CGRect(x: 0.1, y: 0.55, width: 0.6, height: 0.02)),
            ParsedReceiptLine(text: "付款方式：花呗", boundingBox: CGRect(x: 0.1, y: 0.45, width: 0.4, height: 0.02))
        ]

        let result = ReceiptParser.shared.parse(lines: lines)

        XCTAssertEqual(result.amountCandidates.first?.amountMinor, 12_800)
        XCTAssertEqual(result.suggestedCategoryName, "购物消费")
        XCTAssertEqual(result.rawPaymentMethod, "花呗")
        XCTAssertEqual(result.merchantName, "优衣库官方旗舰店")
    }

    func testDidiTransportReceipt() {
        let lines: [ParsedReceiptLine] = [
            ParsedReceiptLine(text: "支付成功", boundingBox: CGRect(x: 0.1, y: 0.85, width: 0.3, height: 0.02)),
            ParsedReceiptLine(text: "滴滴出行-快车行程", boundingBox: CGRect(x: 0.1, y: 0.75, width: 0.5, height: 0.025)),
            ParsedReceiptLine(text: "¥45.20", boundingBox: CGRect(x: 0.1, y: 0.65, width: 0.5, height: 0.05)),
            ParsedReceiptLine(text: "付款方式：工商银行储蓄卡(8888)", boundingBox: CGRect(x: 0.1, y: 0.45, width: 0.6, height: 0.02))
        ]

        let result = ReceiptParser.shared.parse(lines: lines)

        XCTAssertEqual(result.amountCandidates.first?.amountMinor, 4_520)
        XCTAssertEqual(result.suggestedCategoryName, "行车交通")
        XCTAssertTrue(result.rawPaymentMethod?.contains("工商银行储蓄卡") ?? false)
    }

    func testRanksActualPaymentAboveOriginalPriceAndDiscount() {
        let lines = [
            ParsedReceiptLine(text: "商品原价 ¥80.00", boundingBox: CGRect(x: 0.1, y: 0.8, width: 0.6, height: 0.05)),
            ParsedReceiptLine(text: "优惠 ¥20.00", boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.6, height: 0.04)),
            ParsedReceiptLine(text: "实付金额 ¥60.00", boundingBox: CGRect(x: 0.1, y: 0.6, width: 0.6, height: 0.03)),
            ParsedReceiptLine(text: "余额 ¥240.00", boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.6, height: 0.03))
        ]
        let candidates = ReceiptParser.shared.parse(lines: lines).amountCandidates
        XCTAssertEqual(candidates.first?.amountMinor, 6_000)
        XCTAssertFalse(candidates.contains { $0.amountMinor == 20_000 || $0.amountMinor == 24_000 })
    }

    func testMissingAmountOffersManualFallback() {
        let lines = [ParsedReceiptLine(text: "支付成功", boundingBox: CGRect(x: 0.1, y: 0.8, width: 0.4, height: 0.03))]
        let candidates = ReceiptParser.shared.parse(lines: lines).amountCandidates
        XCTAssertTrue(candidates.isEmpty)
        XCTAssertEqual(QuickReceiptChoices.amountTitles(from: candidates), [QuickReceiptChoices.manualAmount])
    }

    func testMultiplePaymentAmountsRemainSelectable() {
        let lines = [
            ParsedReceiptLine(text: "实付金额 ¥18.60", boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.6, height: 0.04)),
            ParsedReceiptLine(text: "订单金额 ¥22.60", boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.6, height: 0.03))
        ]
        let candidates = ReceiptParser.shared.parse(lines: lines).amountCandidates
        XCTAssertEqual(candidates.map(\.amountMinor), [1_860, 2_260])
        let titles = QuickReceiptChoices.amountTitles(from: candidates)
        XCTAssertTrue(titles[0].hasPrefix("推荐 "))
        XCTAssertEqual(QuickReceiptChoices.amountMinor(for: titles[1], candidates: candidates), 2_260)
        XCTAssertEqual(titles.last, QuickReceiptChoices.manualAmount)
    }

    func testManualAmountAcceptsChineseKeyboardDecimalPoint() {
        XCTAssertEqual(QuickReceiptChoices.manualAmountMinor(from: "12。34"), 1_234)
        XCTAssertEqual(QuickReceiptChoices.manualAmountMinor(from: "12．34"), 1_234)
        XCTAssertNil(QuickReceiptChoices.manualAmountMinor(from: "0"))
    }
}
