import AppIntents
import SwiftUI
import SwiftData

struct RecognizeReceiptIntent: AppIntent {
    static var title: LocalizedStringResource = "智能识别屏幕记账"
    static var description = IntentDescription("识别当前付款屏幕截图中的金额、账户与分类，在顶部弹窗确认入账，无需离开当前页面")

    // Key: Keep app in background, show top banner snippet
    static var openAppWhenRun: Bool = false

    @Parameter(title: "屏幕截图", description: "待识别的账单截图文件")
    var image: IntentFile?

    init() {}

    init(image: IntentFile?) {
        self.image = image
    }

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView & ProvidesDialog {
        guard let imageFile = image else {
            return .result(
                dialog: "未接收到屏幕截图文件",
                view: ReceiptBannerSnippetView(
                    amountFormatted: "0.00",
                    accountName: "未指定账户",
                    accountSymbol: "exclamationmark.triangle",
                    categoryName: "未识别",
                    merchantName: "请在快捷指令中传入屏幕截图",
                    isConfirmed: false
                )
            )
        }

        let data = imageFile.data
        guard let uiImage = UIImage(data: data) else {
            return .result(
                dialog: "截图数据解析失败",
                view: ReceiptBannerSnippetView(
                    amountFormatted: "0.00",
                    accountName: "错误",
                    accountSymbol: "exclamationmark.triangle",
                    categoryName: "未识别",
                    merchantName: "无法解析该图片格式",
                    isConfirmed: false
                )
            )
        }

        // 1. OCR text recognition & layout parsing
        let parsed = try await ReceiptParser.shared.parse(image: uiImage)

        // 2. Resolve account & category in active ledger
        let context = DatabaseProvider.mainContext
        let ledger = ActiveLedgerManager.shared.resolveActiveLedger(in: context)
        let match = ReceiptMatcher.match(parsed: parsed, in: context, ledger: ledger)

        guard let account = match.account, match.amountMinor > 0 else {
            let fallbackAmount = parsed.formattedAmount
            return .result(
                dialog: "未能完全识别账单（识别金额: ¥\(fallbackAmount)）",
                view: ReceiptBannerSnippetView(
                    amountFormatted: fallbackAmount,
                    accountName: match.account?.name ?? "未匹配账户",
                    accountSymbol: match.account?.systemSymbol ?? "questionmark.circle",
                    categoryName: match.categoryName,
                    merchantName: match.note.isEmpty ? "未识别商户" : match.note,
                    isConfirmed: false
                )
            )
        }

        let amountFormatted = String(format: "%.2f", Double(match.amountMinor) / 100.0)

        // 3. Save to SwiftData
        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: match.amountMinor,
            categoryName: match.categoryName,
            categorySourceIdentifier: match.categorySourceIdentifier,
            note: match.note,
            occurredAt: Date(),
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )

        do {
            try TransactionWriter.save(draft: draft, in: context)
            HapticFeedback.tap()
        } catch {
            let errorView = ReceiptBannerSnippetView(
                amountFormatted: amountFormatted,
                accountName: account.name,
                accountSymbol: account.systemSymbol,
                categoryName: match.categoryName,
                merchantName: "保存失败: \(error.localizedDescription)",
                isConfirmed: false
            )
            return .result(
                dialog: "记账失败：\(error.localizedDescription)",
                view: errorView
            )
        }

        // 5. Success Snippet
        let successView = ReceiptBannerSnippetView(
            amountFormatted: amountFormatted,
            accountName: account.name,
            accountSymbol: account.systemSymbol,
            categoryName: match.categoryName,
            merchantName: match.note.isEmpty ? nil : match.note,
            isConfirmed: true
        )

        return .result(
            dialog: "记账成功！¥\(amountFormatted) 已入账",
            view: successView
        )
    }
}
