import Foundation
import SwiftData
@testable import LoveTool

/// All balances, descriptions and dates are synthetic. UUIDs are fresh for each store.
enum LedgerPerformanceFixture {
    static let month = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 1))!
    static let accountCount = 40
    static let entryCount = 6_135
    static let monthEntryCount = 500

    struct Dataset {
        let ledgers: [Ledger]
        let accounts: [Account]
        let refundIDs: [UUID]
        var busyAccount: Account { accounts[0] }
    }

    @MainActor
    static func populate(in context: ModelContext, seed: UInt64 = 20261209) throws -> Dataset {
        let calendar = Calendar.current
        let ledgers = (0..<3).map { index in
            let ledger = Ledger(
                sourceIdentifier: index == 0 ? "lovetool:default" : "fixture:ledger:\(index)",
                name: index == 0 ? "合成默认账本" : "合成分账本 \(index)",
                currencyCode: "CNY", sortOrder: index, createdAt: month, updatedAt: month
            )
            context.insert(ledger)
            LedgerCategorySeeder.seedDefaultCategories(for: ledger, in: context)
            return ledger
        }

        let currencies = ["CNY", "USD", "HKD"]
        let groups = AccountGroup.allCases
        let types = groups.map { group in AccountTypeOption.all.first { $0.group == group }! }
        let accounts = (0..<accountCount).map { index in
            let type = types[(index + index / 6) % types.count]
            let account = Account(
                name: "合成账户 \(index + 1)", kind: type.kind, typeName: type.name,
                systemSymbol: type.systemSymbol, colorHex: type.colorHex,
                currencyCode: currencies[(index / 3) % currencies.count],
                sortOrder: index, createdAt: month, updatedAt: month, ledger: ledgers[index % 3]
            )
            context.insert(account)
            return account
        }
        try context.save()

        let categories = try context.fetch(FetchDescriptor<LedgerCategory>(
            sortBy: [SortDescriptor(\.sourceLevel), SortDescriptor(\.sortOrder)]
        ))
        let accountsByLedger = ledgers.map { ledger in accounts.filter { $0.ledger?.id == ledger.id } }
        let expenseCategories = ledgers.map { ledger in categories.filter { $0.ledger?.id == ledger.id && $0.kind == .expense } }
        let incomeCategories = ledgers.map { ledger in categories.filter { $0.ledger?.id == ledger.id && $0.kind == .income } }
        var random = SeededGenerator(state: seed)
        var populated = 0
        var refundIDs: [UUID] = []
        var rollbackRefunds = true
        defer {
            if rollbackRefunds {
                for id in refundIDs { try? TransactionMetadataStore.delete(for: id) }
            }
        }

        for monthOffset in 0..<24 {
            let firstDay = calendar.date(byAdding: .month, value: -monthOffset, to: month)!
            let entriesThisMonth = monthOffset == 0 ? monthEntryCount : 245
            var previousExpense: (entry: LedgerEntry, account: Account)?
            for row in 0..<entriesThisMonth {
                let refund = row % 37 == 1 ? previousExpense : nil
                let inBusyAccount = monthOffset > 0 && (1...9).contains(monthOffset)
                let ledgerIndex = monthOffset == 0 || inBusyAccount ? 0 : populated % ledgers.count
                let pool = accountsByLedger[ledgerIndex]
                let source = refund?.account ?? (inBusyAccount ? accounts[0] : pool[random.index(in: pool.count)])
                let kind: EntryKind
                switch row % 37 {
                case 1: kind = .refund
                case 2, 3: kind = .transfer
                default: kind = row % 37 != 0 && row.isMultiple(of: 7) ? .income : .expense
                }
                let destination: Account?
                if kind == .transfer {
                    let targetPool = accountsByLedger[row % 37 == 2 ? ledgerIndex : (ledgerIndex + 1) % ledgers.count]
                    destination = targetPool.first { $0.id != source.id && $0.currencyCode == source.currencyCode }!
                } else {
                    destination = nil
                }
                // Rows 0 and 1 deliberately share a timestamp in each month.
                let day = calendar.date(byAdding: .day, value: row * 28 / entriesThisMonth, to: firstDay)!
                let occurredAt = day.addingTimeInterval(TimeInterval(60 + (row < 2 ? 0 : row * 100)))
                let amount = refund.map { $0.entry.amountMinor / 2 } ?? Int64(250 + random.index(in: 14_750))
                let discount: Int64? = kind == .expense && row.isMultiple(of: 11) ? 125 : nil
                let categoryPool = kind == .income ? incomeCategories[ledgerIndex] : expenseCategories[ledgerIndex]
                let category = kind == .income || kind == .expense ? categoryPool[random.index(in: categoryPool.count)] : nil
                let categoryName = category?.name ?? (kind == .refund ? "退款" : "账户转账")
                let entry = LedgerEntry(
                    sourceIdentifier: "fixture:entry:\(populated)", categorySourceIdentifier: category?.sourceIdentifier,
                    kind: kind, amountMinor: amount, originalAmountMinor: discount.map { amount + $0 },
                    discountMinor: discount, currencyCode: source.currencyCode, categoryName: categoryName,
                    accountDisplayText: destination.map { "\(source.name) → \($0.name)" } ?? source.name,
                    note: row.isMultiple(of: 7) ? "Synthetic Alpha" : "合成流水 \(populated)",
                    occurredAt: occurredAt, createdAt: occurredAt, updatedAt: occurredAt, ledger: source.ledger
                )
                context.insert(entry)
                addPosting(kind == .expense || kind == .transfer ? -amount : amount, account: source, entry: entry, in: context)
                if let destination { addPosting(amount, account: destination, entry: entry, in: context) }
                if let refund {
                    var metadata = TransactionMetadata()
                    metadata.relatedEntryID = refund.entry.id
                    metadata.relatedAmountMinor = amount
                    refundIDs.append(entry.id)
                    try TransactionMetadataStore.save(metadata, for: entry.id)
                }
                if kind == .expense { previousExpense = (entry, source) }
                populated += 1
                if populated.isMultiple(of: 256) { try context.save() }
            }
        }
        try context.save()
        rollbackRefunds = false
        return Dataset(ledgers: ledgers, accounts: accounts, refundIDs: refundIDs)
    }

    private static func addPosting(_ amount: Int64, account: Account, entry: LedgerEntry, in context: ModelContext) {
        context.insert(Posting(amountMinor: amount, currencyCode: account.currencyCode, createdAt: entry.occurredAt, account: account, entry: entry))
        account.currentBalanceMinor = (account.currentBalanceMinor ?? account.openingBalanceMinor) + amount
    }

    private struct SeededGenerator {
        var state: UInt64

        mutating func index(in count: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1
            return Int((state >> 32) % UInt64(count))
        }
    }
}
