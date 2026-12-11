import Foundation
import SwiftData

struct MatchResult {
    let account: Account?
    let categoryName: String
    let categorySourceIdentifier: String?
    let amountMinor: Int64
    let note: String
}

enum ReceiptMatcher {
    @MainActor
    static func match(
        parsed: ParsedReceipt,
        in context: ModelContext,
        ledger: Ledger
    ) -> MatchResult {
        // 1. Fetch available accounts for the active ledger
        let ledgerID = ledger.id
        let accountDescriptor = FetchDescriptor<Account>(
            predicate: #Predicate { $0.ledger?.id == ledgerID && !$0.isArchived },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        let accounts = (try? context.fetch(accountDescriptor)) ?? []

        // Match account based on rawPaymentMethod
        var matchedAccount: Account?
        if let rawMethod = parsed.rawPaymentMethod {
            matchedAccount = accounts.first { acc in
                // Exact or substring match on account name
                if rawMethod.localizedCaseInsensitiveContains(acc.name) || acc.name.localizedCaseInsensitiveContains(rawMethod) {
                    return true
                }
                // Match type name (e.g. "支付宝", "微信", "花呗", "余额宝")
                if !acc.typeName.isEmpty && (rawMethod.localizedCaseInsensitiveContains(acc.typeName) || acc.typeName.localizedCaseInsensitiveContains(rawMethod)) {
                    return true
                }
                // Check bank aliases (e.g. 招行 -> 招商银行)
                if containsBankAlias(rawMethod: rawMethod, accountName: acc.name) {
                    return true
                }
                return false
            }
        }

        // Fallback to first available account
        if matchedAccount == nil {
            matchedAccount = accounts.first(where: { $0.isSelectable }) ?? accounts.first
        }

        // 2. Resolve Category
        let categoryName = parsed.suggestedCategoryName ?? "食品酒水"

        let kind = EntryKind.expense.rawValue
        let categoryDescriptor = FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.ledger?.id == ledgerID && !$0.isArchived && $0.kindRaw == kind },
            sortBy: [SortDescriptor(\.sourceLevel), SortDescriptor(\.sortOrder)]
        )
        let categories = (try? context.fetch(categoryDescriptor)) ?? []
        let matchedCategory = CategorySymbolResolver.compatibleNames(for: categoryName)
            .lazy.compactMap { candidate in categories.first { $0.name == candidate } }.first
            ?? categories.first

        let finalCategoryName = matchedCategory?.name ?? categoryName
        let finalSourceIdentifier = matchedCategory?.sourceIdentifier

        // 3. Amount Minor
        let minor = parsed.amountCandidates.first?.amountMinor ?? 0

        // 4. Note
        let note = parsed.merchantName ?? ""

        return MatchResult(
            account: matchedAccount,
            categoryName: finalCategoryName,
            categorySourceIdentifier: finalSourceIdentifier,
            amountMinor: minor,
            note: note
        )
    }

    private static func containsBankAlias(rawMethod: String, accountName: String) -> Bool {
        let aliases = [
            ("招行", "招商银行"),
            ("工行", "工商银行"),
            ("建行", "建设银行"),
            ("农行", "农业银行"),
            ("中行", "中国银行"),
            ("交行", "交通银行"),
            ("邮储", "邮政储蓄"),
            ("中信", "中信银行"),
            ("光大", "光大银行"),
            ("民生", "民生银行"),
            ("广发", "广发银行"),
            ("平安", "平安银行"),
            ("浦发", "浦东发展银行"),
            ("兴业", "兴业银行")
        ]

        for (short, full) in aliases {
            if (rawMethod.contains(short) || rawMethod.contains(full)) &&
               (accountName.contains(short) || accountName.contains(full)) {
                return true
            }
        }
        return false
    }
}
