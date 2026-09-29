import SwiftData
import XCTest
@testable import LedgerReplica

@MainActor
final class TransactionWriterTests: XCTestCase {
    func testDiscountStoresGrossAmountButPostsOnlyPaidAmount() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV3.self), configurations: configuration)
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(name: "钱包", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 10_000, ledger: ledger)
        context.insert(ledger)
        context.insert(account)

        let entry = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .expense,
                amountMinor: 1_000,
                originalAmountMinor: 1_200,
                discountMinor: 200,
                categoryName: "餐饮",
                categorySourceIdentifier: nil,
                note: "",
                occurredAt: .now,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )

        XCTAssertEqual(entry.amountMinor, 1_000)
        XCTAssertEqual(entry.originalAmountMinor, 1_200)
        XCTAssertEqual(entry.discountMinor, 200)
        XCTAssertEqual(entry.postings.first?.amountMinor, -1_000)
        XCTAssertEqual(entry.postings.first?.accountIdentifier, account.id)
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
    }

    func testCreateEditAndDeleteReconcilesBothAccounts() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let bank = Account(
            name: "银行卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "building.columns",
            colorHex: "4C7DF0",
            openingBalanceMinor: 10_000,
            ledger: ledger
        )
        let cash = Account(
            name: "现金",
            kind: .cash,
            typeName: "现金钱包",
            systemSymbol: "wallet.pass",
            colorHex: "F6B51F",
            openingBalanceMinor: 2_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(bank)
        context.insert(cash)

        try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .expense,
                amountMinor: 1_500,
                categoryName: "餐饮",
                categorySourceIdentifier: nil,
                note: "午餐",
                occurredAt: .now,
                sourceAccount: bank,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )

        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerEntry>()).first)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Posting>()).count, 1)
        XCTAssertEqual(LedgerMath.balanceMinor(for: bank), 8_500)

        try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .transfer,
                amountMinor: 2_500,
                categoryName: "账户转账",
                categorySourceIdentifier: nil,
                note: "调拨",
                occurredAt: entry.occurredAt,
                sourceAccount: bank,
                destinationAccount: cash,
                ledger: ledger
            ),
            editing: entry,
            in: context
        )

        XCTAssertEqual(entry.kind, .transfer)
        XCTAssertEqual(entry.postings.count, 2)
        XCTAssertEqual(LedgerMath.balanceMinor(for: bank), 7_500)
        XCTAssertEqual(LedgerMath.balanceMinor(for: cash), 4_500)
        XCTAssertEqual(
            LedgerMath.balanceMinor(for: bank) + LedgerMath.balanceMinor(for: cash),
            12_000
        )

        try TransactionWriter.delete(entry, in: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Posting>()), 0)
        XCTAssertEqual(LedgerMath.balanceMinor(for: bank), 10_000)
        XCTAssertEqual(LedgerMath.balanceMinor(for: cash), 2_000)
    }

    func testIncomeCreateEditAndDeleteReconcilesBalance() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(
            name: "工资卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "building.columns",
            colorHex: "4C7DF0",
            openingBalanceMinor: 10_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .income,
                amountMinor: 3_000,
                categoryName: "工资",
                categorySourceIdentifier: nil,
                note: "九月工资",
                occurredAt: .now,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )

        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerEntry>()).first)
        XCTAssertEqual(account.currentBalanceMinor, 13_000)
        XCTAssertEqual(entry.postings.first?.amountMinor, 3_000)

        try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .expense,
                amountMinor: 1_200,
                categoryName: "餐饮",
                categorySourceIdentifier: nil,
                note: "",
                occurredAt: entry.occurredAt,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            editing: entry,
            in: context
        )

        XCTAssertEqual(account.currentBalanceMinor, 8_800)
        XCTAssertEqual(entry.postings.first?.amountMinor, -1_200)

        try TransactionWriter.delete(entry, in: context)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
    }

    func testEditingTransferMovesBothSidesWithoutBalanceDrift() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let first = Account(name: "账户一", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 10_000, ledger: ledger)
        let second = Account(name: "账户二", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 5_000, ledger: ledger)
        let third = Account(name: "账户三", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 2_000, ledger: ledger)
        context.insert(ledger)
        [first, second, third].forEach(context.insert)

        try TransactionWriter.save(
            draft: TransactionDraft(kind: .transfer, amountMinor: 2_000, categoryName: "账户转账", categorySourceIdentifier: nil, note: "", occurredAt: .now, sourceAccount: first, destinationAccount: second, ledger: ledger),
            in: context
        )
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerEntry>()).first)
        try TransactionWriter.save(
            draft: TransactionDraft(kind: .transfer, amountMinor: 3_000, categoryName: "账户转账", categorySourceIdentifier: nil, note: "", occurredAt: entry.occurredAt, sourceAccount: second, destinationAccount: third, ledger: ledger),
            editing: entry,
            in: context
        )

        XCTAssertEqual(first.currentBalanceMinor, 10_000)
        XCTAssertEqual(second.currentBalanceMinor, 2_000)
        XCTAssertEqual(third.currentBalanceMinor, 5_000)
        XCTAssertEqual([first, second, third].compactMap(\.currentBalanceMinor).reduce(0, +), 17_000)
    }

    func testTransferFeeOnlyReducesSourceBalance() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let source = Account(name: "转出", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 10_000, ledger: ledger)
        let destination = Account(name: "转入", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 2_000, ledger: ledger)
        context.insert(ledger)
        context.insert(source)
        context.insert(destination)

        let entry = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .transfer,
                amountMinor: 3_000,
                categoryName: "账户转账",
                categorySourceIdentifier: nil,
                note: "",
                occurredAt: .now,
                sourceAccount: source,
                destinationAccount: destination,
                transferFeeMinor: 50,
                ledger: ledger
            ),
            in: context
        )

        XCTAssertEqual(source.currentBalanceMinor, 6_950)
        XCTAssertEqual(destination.currentBalanceMinor, 5_000)
        XCTAssertEqual(entry.postings.map(\.amountMinor).sorted(), [-3_050, 3_000])

        try TransactionWriter.delete(entry, in: context)
        XCTAssertEqual(source.currentBalanceMinor, 10_000)
        XCTAssertEqual(destination.currentBalanceMinor, 2_000)
    }

    func testHideVoidsEntryAndRestoresBalance() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(
            name: "钱包",
            kind: .cash,
            typeName: "现金",
            systemSymbol: "wallet.pass",
            colorHex: "F6B51F",
            openingBalanceMinor: 10_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        let entry = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .expense,
                amountMinor: 1_200,
                categoryName: "餐饮",
                categorySourceIdentifier: nil,
                note: "",
                occurredAt: .now,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )
        XCTAssertEqual(account.currentBalanceMinor, 8_800)

        try TransactionWriter.hide(entry, in: context)

        XCTAssertEqual(entry.status, .voided)
        XCTAssertEqual(entry.postings.first?.entryStatusRaw, EntryStatus.voided.rawValue)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Posting>()), 1)
    }

    func testPartialRefundsKeepOriginalExpenseAndCapTotal() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(
            name: "支付宝",
            kind: .mobileWallet,
            typeName: "电子钱包",
            systemSymbol: "wallet.pass",
            colorHex: "1677FF",
            openingBalanceMinor: 10_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        let expense = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .expense,
                amountMinor: 1_000,
                categoryName: "餐饮",
                categorySourceIdentifier: nil,
                note: "午饭",
                occurredAt: .now,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )
        XCTAssertEqual(account.currentBalanceMinor, 9_000)

        let firstRefund = try TransactionWriter.refund(from: expense, amountMinor: 400, note: "第一次", in: context)
        XCTAssertEqual(expense.amountMinor, 1_000)
        XCTAssertEqual(firstRefund.kind, .refund)
        XCTAssertEqual(firstRefund.amountMinor, 400)
        XCTAssertEqual(account.currentBalanceMinor, 9_400)
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: expense.id), 400)

        _ = try TransactionWriter.refund(from: expense, amountMinor: 600, note: "第二次", in: context)
        XCTAssertEqual(expense.amountMinor, 1_000)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: expense.id), 1_000)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 3)

        XCTAssertThrowsError(
            try TransactionWriter.refund(from: expense, amountMinor: 1, note: "", in: context)
        )
        XCTAssertEqual(expense.amountMinor, 1_000)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
    }

    func testAccountTypeModificationUpdatesMetadata() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV3.self), configurations: configuration)
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(name: "现金", kind: .cash, typeName: "现金钱包", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 10_000, ledger: ledger)
        context.insert(ledger)
        context.insert(account)
        try context.save()

        XCTAssertEqual(account.group, .funds)
        XCTAssertEqual(account.typeName, "现金钱包")

        // Simulate user picking 信用卡 -> 招商银行
        let creditOption = AccountTypeOption.all.first(where: { $0.id == "credit-card" })!
        let bankOption = BankOption.allBanks.first(where: { $0.name == "招商银行" })!

        account.name = "招行信用卡"
        account.group = creditOption.group
        account.kind = creditOption.kind
        account.typeName = bankOption.name
        account.systemSymbol = bankOption.brandAssetName ?? creditOption.systemSymbol
        account.colorHex = bankOption.colorHex
        try ChangeJournal.recordAccount(account, op: .upsert, in: context)
        try context.save()

        XCTAssertEqual(account.group, .credit)
        XCTAssertEqual(account.kind, .creditCard)
        XCTAssertEqual(account.typeName, "招商银行")
        XCTAssertEqual(account.name, "招行信用卡")
        XCTAssertTrue(account.systemSymbol.hasPrefix("bank-"))
    }

    func testZeroAmountTransactionExpenseAndIncome() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV3.self), configurations: configuration)
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(name: "零钱包", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 10_000, ledger: ledger)
        context.insert(ledger)
        context.insert(account)

        // 1. 创建金额为 0 的支出流水
        let zeroExpense = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .expense,
                amountMinor: 0,
                categoryName: "餐饮",
                categorySourceIdentifier: nil,
                note: "0元试吃",
                occurredAt: .now,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )

        XCTAssertEqual(zeroExpense.amountMinor, 0)
        XCTAssertEqual(zeroExpense.postings.count, 1)
        XCTAssertEqual(zeroExpense.postings.first?.amountMinor, 0)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)

        // 2. 创建金额为 0 的收入流水
        let zeroIncome = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .income,
                amountMinor: 0,
                categoryName: "奖金",
                categorySourceIdentifier: nil,
                note: "0元利息",
                occurredAt: .now,
                sourceAccount: account,
                destinationAccount: nil,
                ledger: ledger
            ),
            in: context
        )

        XCTAssertEqual(zeroIncome.amountMinor, 0)
        XCTAssertEqual(zeroIncome.postings.count, 1)
        XCTAssertEqual(zeroIncome.postings.first?.amountMinor, 0)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
    }


    func testZeroAmountEntryAllowedAndUpdatesBalances() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: configuration)
        let context = container.mainContext
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard.fill",
            colorHex: "F6B51F",
            openingBalanceMinor: 5_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        // 0-amount expense (e.g. 0元购, 赠品打卡)
        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: 0,
            categoryName: "餐饮",
            categorySourceIdentifier: nil,
            note: "免费试吃",
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        let entry = try TransactionWriter.save(draft: draft, in: context)
        XCTAssertEqual(entry.amountMinor, 0)
        XCTAssertEqual(entry.postings.count, 1)
        XCTAssertEqual(entry.postings.first?.amountMinor, 0)
        XCTAssertEqual(account.currentBalanceMinor, 5_000)

        // MoneyValue parsing 0 and 0.00
        XCTAssertEqual(MoneyValue.minorUnits(from: "0", allowsNegative: false), 0)
        XCTAssertEqual(MoneyValue.minorUnits(from: "0.00", allowsNegative: false), 0)
        XCTAssertEqual(MoneyValue.minorUnits(from: "0.0", allowsNegative: false), 0)
    }
}
