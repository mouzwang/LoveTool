import XCTest
@testable import LedgerReplica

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

        XCTAssertEqual(result.amount, 38.50)
        XCTAssertEqual(result.suggestedCategoryName, "餐饮")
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

        XCTAssertEqual(result.amount, 128.00)
        XCTAssertEqual(result.suggestedCategoryName, "购物")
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

        XCTAssertEqual(result.amount, 45.20)
        XCTAssertEqual(result.suggestedCategoryName, "交通")
        XCTAssertTrue(result.rawPaymentMethod?.contains("工商银行储蓄卡") ?? false)
    }
}
