import AppIntents
import SwiftData
import SwiftUI

/// The bundled shortcut captures the screen before this intent runs.
/// The transaction is written only after the user completes every prompt.
struct RecognizeReceiptIntent: AppIntent {
    static var title: LocalizedStringResource = "智能识别屏幕记账"
    static var description = IntentDescription("识别付款截图，选择金额、账户、分类和备注，确认后入账")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "屏幕截图", description: "快捷指令截取的付款屏幕")
    var image: IntentFile?

    @Parameter(title: "触发时间")
    var triggerTime: Date?

    @Parameter(title: "金额", optionsProvider: ReceiptAmountOptions())
    var amountChoice: String?

    @Parameter(title: "手动金额")
    var manualAmount: String?

    @Parameter(title: "账户", optionsProvider: ReceiptAccountOptions())
    var accountChoice: String?

    @Parameter(title: "消费分类", optionsProvider: ReceiptCategoryOptions())
    var categoryChoice: String?

    @Parameter(title: "备注")
    var note: String?

    init() {}
    init(image: IntentFile?) { self.image = image }

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView & ProvidesDialog {
        let triggeredAt = triggerTime ?? Date()
        guard let image, let uiImage = UIImage(data: image.data) else {
            throw QuickReceiptIntentError("未收到有效的屏幕截图")
        }

        let parsed: ParsedReceipt
        do {
            parsed = try await ReceiptParser.shared.parse(image: uiImage)
        } catch {
            throw QuickReceiptIntentError("截图识别失败：\(error.localizedDescription)")
        }

        let context = DatabaseProvider.mainContext
        _ = ActiveLedgerManager.shared.resolveActiveLedger(in: context)
        QuickReceiptPromptStore.snapshot = QuickReceiptPromptSnapshot(
            candidates: parsed.amountCandidates,
            paymentMethod: parsed.rawPaymentMethod,
            selectedAccountID: nil
        )
        defer { QuickReceiptPromptStore.snapshot = nil }

        let amountTitle = try await $amountChoice.requestValue("确认本笔实付金额")
        let amountMinor: Int64
        if amountTitle == QuickReceiptChoices.manualAmount {
            let typed = try await $manualAmount.requestValue("输入本笔实付金额")
            guard let parsedMinor = QuickReceiptChoices.manualAmountMinor(from: typed) else {
                throw QuickReceiptIntentError("请输入大于零的有效金额")
            }
            amountMinor = parsedMinor
        } else if let selected = QuickReceiptChoices.amountMinor(for: amountTitle, candidates: parsed.amountCandidates) {
            amountMinor = selected
        } else {
            throw QuickReceiptIntentError("未选择有效金额")
        }

        let accountOptions = QuickReceiptChoices.accounts(in: context, paymentMethod: parsed.rawPaymentMethod)
        guard !accountOptions.isEmpty else { throw QuickReceiptIntentError("当前没有可用账户，请先创建账户") }
        let chosenAccount = try await $accountChoice.requestValue("选择本笔付款账户")
        guard let accountID = accountOptions.first(where: { $0.title == chosenAccount })?.id,
              let account = (try? context.fetch(FetchDescriptor<Account>()))?.first(where: { $0.id == accountID }),
              let ledger = account.ledger else {
            throw QuickReceiptIntentError("所选账户已不可用，请重新运行快捷指令")
        }

        var snapshot = QuickReceiptPromptStore.snapshot
        snapshot?.selectedAccountID = accountID
        QuickReceiptPromptStore.snapshot = snapshot
        let categoryOptions = QuickReceiptChoices.categories(in: context, accountID: accountID)
        guard !categoryOptions.isEmpty else { throw QuickReceiptIntentError("该账户所属账本没有支出分类") }
        let chosenCategory = try await $categoryChoice.requestValue("选择消费分类")
        guard let categoryID = categoryOptions.first(where: { $0.title == chosenCategory })?.id,
              let category = (try? context.fetch(FetchDescriptor<LedgerCategory>()))?.first(where: { $0.id == categoryID }) else {
            throw QuickReceiptIntentError("所选分类已不可用，请重新运行快捷指令")
        }

        let enteredNote = try await $note.requestValue("输入备注（可留空，可点键盘麦克风听写）")
        let finalNote = enteredNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let amountText = MoneyValue.decimalString(amountMinor)
        let preview = ReceiptBannerSnippetView(
            amountFormatted: amountText,
            accountName: account.name,
            accountSymbol: account.systemSymbol,
            categoryName: category.name,
            merchantName: finalNote.isEmpty ? nil : finalNote,
            isConfirmed: false
        )
        try await requestConfirmation(result: .result(view: preview))

        guard !account.isArchived, account.isSelectable, !ledger.isArchived,
              !category.isArchived, category.kind == .expense, category.ledger?.id == ledger.id,
              QuickEntryPreferences.validDefaultLedgerID(in: context).map({ $0 == ledger.id }) ?? true else {
            throw QuickReceiptIntentError("账户、分类或默认账本已变化，本次未入账")
        }
        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: amountMinor,
            categoryName: category.name,
            categorySourceIdentifier: category.sourceIdentifier,
            note: finalNote,
            occurredAt: triggeredAt,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        do {
            try TransactionWriter.save(draft: draft, in: context)
        } catch {
            throw QuickReceiptIntentError("记账失败：\(error.localizedDescription)")
        }
        return .result(
            dialog: "记账成功！¥\(amountText) 已入账",
            view: ReceiptBannerSnippetView(
                amountFormatted: amountText,
                accountName: account.name,
                accountSymbol: account.systemSymbol,
                categoryName: category.name,
                merchantName: finalNote.isEmpty ? nil : finalNote,
                isConfirmed: true
            )
        )
    }

}

private struct QuickReceiptIntentError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
