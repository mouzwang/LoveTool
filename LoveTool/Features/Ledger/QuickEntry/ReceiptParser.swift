import Foundation
import UIKit
import Vision

enum ReceiptParserError: LocalizedError {
    case invalidImage
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "无效的屏幕截图"
        case .recognitionFailed(let message):
            return "OCR 识别失败: \(message)"
        }
    }
}

struct ParsedReceiptLine: Sendable {
    let text: String
    let boundingBox: CGRect // Normalized coordinates (0,0) bottom-left to (1,1) top-right
}

struct ParsedReceipt: Sendable {
    var amountCandidates: [ReceiptAmountCandidate] = []
    var merchantName: String?
    var rawPaymentMethod: String?
    var suggestedCategoryName: String?
    var recognizedLines: [ParsedReceiptLine] = []

    var formattedAmount: String {
        guard let amount = amountCandidates.first?.amountMinor else { return "0.00" }
        return MoneyValue.decimalString(amount)
    }
}

struct ReceiptAmountCandidate: Codable, Sendable, Equatable {
    let amountMinor: Int64
    let score: Int
    let evidence: String

    var displayTitle: String { "¥\(MoneyValue.decimalString(amountMinor))" }
}

final class ReceiptParser: Sendable {
    static let shared = ReceiptParser()

    private static let amountPattern = try! NSRegularExpression(pattern: "[¥￥\\-\\+]?\\s*([0-9]{1,6}(?:\\.[0-9]{1,2})?)")
    private static let paymentLabelPattern = try? NSRegularExpression(
        pattern: "(?:支付方式|付款方式|扣款方式|扣款渠道|支付渠道|付款账户|扣款账户|付款卡号)[：:\\s]*(.*)",
        options: .caseInsensitive
    )

    private static let merchantLabelPattern = try? NSRegularExpression(
        pattern: "(?:商户全称|商户名称|收款方|收款人|收款商户|商品说明|商品名称|消费商户)[：:\\s]*(.*)",
        options: .caseInsensitive
    )

    func parse(image: UIImage) async throws -> ParsedReceipt {
        guard let cgImage = image.cgImage else {
            throw ReceiptParserError.invalidImage
        }
        return try await parse(cgImage: cgImage)
    }

    func parse(cgImage: CGImage) async throws -> ParsedReceipt {
        let lines = try await recognizeText(cgImage: cgImage)
        return parse(lines: lines)
    }

    func recognizeText(cgImage: CGImage) async throws -> [ParsedReceiptLine] {
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }

                let lines: [ParsedReceiptLine] = observations.compactMap { obs in
                    guard let top = obs.topCandidates(1).first else { return nil }
                    let cleaned = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { return nil }
                    return ParsedReceiptLine(text: cleaned, boundingBox: obs.boundingBox)
                }
                continuation.resume(returning: lines)
            }

            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func parse(lines: [ParsedReceiptLine]) -> ParsedReceipt {
        // Sort lines top-to-bottom (in Vision coordinates, higher midY is higher on screen)
        let sorted = lines.sorted { $0.boundingBox.midY > $1.boundingBox.midY }

        var result = ParsedReceipt(recognizedLines: sorted)

        // 1. Amount Parsing
        result.amountCandidates = extractAmounts(from: sorted)

        // 2. Payment Method (Account) Parsing
        result.rawPaymentMethod = extractPaymentMethod(from: sorted)

        // 3. Merchant Name Parsing
        result.merchantName = extractMerchant(from: sorted)

        // 4. Category Suggestion based on Merchant or Text
        result.suggestedCategoryName = categorize(merchant: result.merchantName, lines: sorted)

        return result
    }

    // MARK: - Amount Extraction

    private func extractAmounts(from lines: [ParsedReceiptLine]) -> [ReceiptAmountCandidate] {
        let paidWords = ["实付", "付款金额", "支付金额", "扣款金额", "实际支付", "合计支付"]
        let transactionWords = ["交易金额", "消费金额", "订单金额", "付款成功", "支付成功"]
        let successLines = lines.filter { $0.text.contains("支付成功") || $0.text.contains("付款成功") || $0.text.contains("交易成功") }
        let excludedWords = ["原价", "优惠", "折扣", "立减", "余额", "积分", "红包", "退款", "找零", "累计", "运费"]
        var bestByAmount: [Int64: ReceiptAmountCandidate] = [:]

        for (index, line) in lines.enumerated() {
            let text = line.text
            let nsText = text as NSString
            let matches = Self.amountPattern.matches(in: text, range: NSRange(location: 0, length: nsText.length))
            for match in matches {
                let raw = nsText.substring(with: match.range(at: 1))
                guard let minor = MoneyValue.minorUnits(from: raw), minor > 0, minor < 100_000_000 else { continue }
                // Standalone years, order numbers and timestamps are not amounts.
                if !raw.contains("."), let year = Int(raw), (2020...2035).contains(year) { continue }
                let left = text.prefix(upTo: String.Index(utf16Offset: match.range.location, in: text))
                let near = String(left.suffix(12)) + text
                let isCurrency = text.contains("¥") || text.contains("￥") || text.contains("元")
                let isStandalone = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    .range(of: "^[¥￥\\-\\+]?\\s*[0-9]{1,6}(?:\\.[0-9]{1,2})?\\s*元?$", options: .regularExpression) != nil
                guard isCurrency || isStandalone || paidWords.contains(where: { near.contains($0) }) || transactionWords.contains(where: { near.contains($0) }) else { continue }

                var score = Int(line.boundingBox.height * 1_000)
                if isCurrency { score += 25 }
                if raw.contains(".") { score += 12 }
                if paidWords.contains(where: { near.contains($0) }) { score += 180 }
                else if transactionWords.contains(where: { near.contains($0) }) { score += 80 }
                if successLines.contains(where: { abs($0.boundingBox.midY - line.boundingBox.midY) < 0.18 }) { score += 45 }
                if excludedWords.contains(where: { near.contains($0) }) { score -= 220 }
                if index > 0 {
                    let previous = lines[index - 1]
                    if paidWords.contains(where: { previous.text.contains($0) }) &&
                        abs(previous.boundingBox.midY - line.boundingBox.midY) < 0.14 { score += 100 }
                    if excludedWords.contains(where: { previous.text.contains($0) }) &&
                        abs(previous.boundingBox.midY - line.boundingBox.midY) < 0.08 { score -= 100 }
                }
                guard score > 0 else { continue }
                let candidate = ReceiptAmountCandidate(amountMinor: minor, score: score, evidence: text)
                if score > (bestByAmount[minor]?.score ?? Int.min) { bestByAmount[minor] = candidate }
            }
        }
        return bestByAmount.values.sorted { $0.score == $1.score ? $0.amountMinor < $1.amountMinor : $0.score > $1.score }
    }

    // MARK: - Payment Method Extraction

    private func extractPaymentMethod(from lines: [ParsedReceiptLine]) -> String? {
        for (index, line) in lines.enumerated() {
            let text = line.text
            let nsText = text as NSString
            let fullRange = NSRange(location: 0, length: nsText.length)

            if let match = Self.paymentLabelPattern?.firstMatch(in: text, options: [], range: fullRange) {
                if match.numberOfRanges > 1 {
                    let extracted = nsText.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extracted.isEmpty {
                        return extracted
                    }
                }
                // If label was standalone on this line, check next line
                if index + 1 < lines.count {
                    let nextText = lines[index + 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !nextText.isEmpty && !nextText.contains("：") && !nextText.contains(":") {
                        return nextText
                    }
                }
            }
        }

        // Fallback: search known payment keyword indicators
        let knownKeywords = [
            "花呗", "余额宝", "余利宝", "小荷包", "微信零钱", "零钱通", "云闪付", "数字人民币",
            "美团月付", "抖音月付", "京东白条", "招商银行", "工商银行", "建设银行",
            "农业银行", "中国银行", "交通银行", "平安银行", "浦发银行", "中信银行",
            "光大银行", "民生银行", "广发银行", "兴业银行", "华夏银行", "邮储银行"
        ]

        for line in lines {
            for kw in knownKeywords {
                if line.text.contains(kw) {
                    return line.text
                }
            }
        }

        return nil
    }

    // MARK: - Merchant Extraction

    private func extractMerchant(from lines: [ParsedReceiptLine]) -> String? {
        for (index, line) in lines.enumerated() {
            let text = line.text
            let nsText = text as NSString
            let fullRange = NSRange(location: 0, length: nsText.length)

            if let match = Self.merchantLabelPattern?.firstMatch(in: text, options: [], range: fullRange) {
                if match.numberOfRanges > 1 {
                    let extracted = nsText.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extracted.isEmpty {
                        return extracted
                    }
                }
                if index + 1 < lines.count {
                    let nextText = lines[index + 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !nextText.isEmpty && !nextText.contains("：") && !nextText.contains(":") {
                        return nextText
                    }
                }
            }
        }

        // Heuristic: In WeChat/Alipay, the top title above amount is often the merchant name
        // (ignoring "支付成功", "付款成功", "微信支付", "支付宝", status icons)
        let ignoredWords = ["支付成功", "付款成功", "交易成功", "微信支付", "支付宝", "账单详情", "完成", "收款成功"]
        for line in lines {
            let t = line.text
            if ignoredWords.contains(where: { t.contains($0) }) {
                continue
            }
            // If line contains characters and looks like a store/name
            if t.count >= 2 && t.count <= 25 && !t.contains("¥") && !t.contains("￥") && Double(t) == nil {
                if line.boundingBox.midY > 0.5 {
                    return t
                }
            }
        }

        return nil
    }

    // MARK: - Category Heuristic

    private func categorize(merchant: String?, lines: [ParsedReceiptLine]) -> String {
        let allText = ([merchant ?? ""] + lines.map(\.text)).joined(separator: " ")

        let foodKeywords = [
            "麦当劳", "肯德基", "必胜客", "汉堡王", "星巴克", "瑞幸", "喜茶", "奈雪", "茶百道",
            "一点点", "蜜雪冰城", "饭", "餐", "饮", "咖啡", "茶", "面", "菜", "烤肉", "火锅",
            "外卖", "饿了么", "美团外卖", "美团", "烧烤", "汉堡", "烘焙", "面包", "早餐",
            "午餐", "晚餐", "食堂", "餐饮", "酒楼", "料理", "披萨", "甜品", "蛋糕", "超市",
            "便利店", "7-ELEVEn", "罗森", "全家", "快客"
        ]

        let transportKeywords = [
            "滴滴", "花小猪", "曹操", "T3", "打车", "出行", "地铁", "公交", "一卡通",
            "铁路", "12306", "高铁", "火车", "航空", "飞机", "机票", "南航", "国航", "东航",
            "加油", "中石化", "中石油", "特来电", "停车", "高速", "ETC"
        ]

        let shoppingKeywords = [
            "淘宝", "天猫", "京东", "拼多多", "唯品会", "闲鱼", "得物", "优衣库", "Zara",
            "商场", "百货", "服饰", "衣服", "鞋", "数码", "Apple", "苹果"
        ]

        let dailyKeywords = [
            "话费", "水费", "电费", "燃气", "物业", "宽带", "移动", "联通", "电信", "屈臣氏"
        ]

        let entertainmentKeywords = [
            "影院", "电影", "万达", "淘票票", "猫眼", "KTV", "网易云", "腾讯视频", "爱奇艺",
            "B站", "哔哩哔哩", "Steam", "Nintendo", "游戏"
        ]

        let medicalKeywords = [
            "医院", "诊所", "门诊", "药房", "药店", "大药房", "体检", "挂号"
        ]

        if let meal = ["早餐", "午餐", "晚餐"].first(where: { allText.contains($0) }) { return meal }
        if allText.contains("座机") { return "座机费" }
        if allText.contains("话费") { return "手机话费" }
        if allText.contains("宽带") { return "网费" }
        if allText.contains("加油") { return "加油" }
        if allText.contains("停车") { return "停车" }
        if allText.contains("话剧") { return "话剧" }
        if containsAny(allText, ["KTV", "ktv", "K歌", "卡拉OK"]) { return "K歌" }
        if allText.contains("温泉") { return "温泉洗浴" }
        if containsAny(allText, foodKeywords) { return "食品酒水" }
        if containsAny(allText, transportKeywords) { return "行车交通" }
        if containsAny(allText, shoppingKeywords) { return "购物消费" }
        if containsAny(allText, dailyKeywords) { return "居家生活" }
        if containsAny(allText, entertainmentKeywords) { return "休闲娱乐" }
        if containsAny(allText, medicalKeywords) { return "医疗教育" }

        return "食品酒水" // Default most frequent
    }

    private func containsAny(_ target: String, _ keywords: [String]) -> Bool {
        return keywords.contains(where: { target.localizedCaseInsensitiveContains($0) })
    }
}
