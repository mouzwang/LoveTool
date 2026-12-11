import SwiftData
import XCTest
@testable import LoveTool

@MainActor
final class MultiLedgerTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var ledgerManager: ActiveLedgerManager!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV4.self),
            configurations: configuration
        )
        context = container.mainContext
        ledgerManager = ActiveLedgerManager.shared
        ledgerManager.activeLedgerID = nil
        QuickEntryPreferences.defaultLedgerID = nil
    }

    override func tearDownWithError() throws {
        ledgerManager.activeLedgerID = nil
        QuickEntryPreferences.defaultLedgerID = nil
        ledgerManager = nil
        container = nil
        context = nil
        try super.tearDownWithError()
    }

    func testSeedingCategoriesForLedger() throws {
        let ledger = Ledger(name: "旅行专账", currencyCode: "USD")
        context.insert(ledger)
        LedgerCategorySeeder.seedDefaultCategories(for: ledger, in: context)
        try context.save()

        let categories = try context.fetch(FetchDescriptor<LedgerCategory>())
        let ledgerCategories = categories.filter { $0.ledger?.id == ledger.id }

        XCTAssertFalse(ledgerCategories.isEmpty)
        XCTAssertTrue(ledgerCategories.contains(where: { $0.name == "食品酒水" && $0.kind == .expense }))
        XCTAssertTrue(ledgerCategories.contains(where: { $0.name == "行车交通" && $0.kind == .expense }))
        XCTAssertTrue(ledgerCategories.contains(where: { $0.name == "工资收入" && $0.kind == .income }))
        XCTAssertTrue(ledgerCategories.contains(where: { $0.name == "午餐" && $0.parentSourceIdentifier != nil }))
    }

    func testCrossLedgerTransferKeepsSingleEntryAndIsVisibleInBothLedgers() throws {
        let ledgerA = Ledger(name: "测试账本甲", currencyCode: "CNY")
        let ledgerB = Ledger(name: "测试账本乙", currencyCode: "CNY")
        let source = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "FF0000",
            openingBalanceMinor: 10_000,
            ledger: ledgerA
        )
        let destination = Account(
            name: "测试工资卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "00FF00",
            openingBalanceMinor: 2_000,
            ledger: ledgerB
        )
        context.insert(ledgerA)
        context.insert(ledgerB)
        context.insert(source)
        context.insert(destination)

        let entry = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .transfer,
                amountMinor: 1_500,
                categoryName: "账户转账",
                categorySourceIdentifier: nil,
                note: "跨账本",
                occurredAt: .now,
                sourceAccount: source,
                destinationAccount: destination,
                ledger: ledgerA
            ),
            in: context
        )

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(entry.postings.count, 2)
        XCTAssertEqual(entry.ledger?.id, ledgerA.id)
        XCTAssertEqual(source.currentBalanceMinor, 8_500)
        XCTAssertEqual(destination.currentBalanceMinor, 3_500)
        XCTAssertTrue(LedgerScope.contains(entry, ledgerID: ledgerA.id))
        XCTAssertTrue(LedgerScope.contains(entry, ledgerID: ledgerB.id))
        XCTAssertTrue(LedgerScope.isCrossLedgerTransfer(entry))
        XCTAssertEqual(LedgerScope.sourceLedgerID(for: entry), ledgerA.id)
        XCTAssertEqual(LedgerScope.destinationLedgerID(for: entry), ledgerB.id)
    }

    func testOrdinaryTransactionRejectsMismatchedLedger() throws {
        let ledgerA = Ledger(name: "测试账本甲", currencyCode: "CNY")
        let ledgerB = Ledger(name: "测试账本乙", currencyCode: "CNY")
        let account = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "FF0000",
            openingBalanceMinor: 10_000,
            ledger: ledgerA
        )
        context.insert(ledgerA)
        context.insert(ledgerB)
        context.insert(account)

        XCTAssertThrowsError(
            try TransactionWriter.save(
                draft: TransactionDraft(
                    kind: .expense,
                    amountMinor: 500,
                    categoryName: "餐饮",
                    categorySourceIdentifier: nil,
                    note: "",
                    occurredAt: .now,
                    sourceAccount: account,
                    destinationAccount: nil,
                    ledger: ledgerB
                ),
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? TransactionWriteError, .accountLedgerMismatch)
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
    }

    func testDeletingLedgerWithCrossLedgerTransferIsBlocked() throws {
        let ledgerA = Ledger(name: "测试账本甲", currencyCode: "CNY")
        let ledgerB = Ledger(name: "测试账本乙", currencyCode: "CNY")
        let source = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "FF0000",
            openingBalanceMinor: 10_000,
            ledger: ledgerA
        )
        let destination = Account(
            name: "测试工资卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard",
            colorHex: "00FF00",
            openingBalanceMinor: 2_000,
            ledger: ledgerB
        )
        context.insert(ledgerA)
        context.insert(ledgerB)
        context.insert(source)
        context.insert(destination)
        _ = try TransactionWriter.save(
            draft: TransactionDraft(
                kind: .transfer,
                amountMinor: 1_500,
                categoryName: "账户转账",
                categorySourceIdentifier: nil,
                note: "跨账本",
                occurredAt: .now,
                sourceAccount: source,
                destinationAccount: destination,
                ledger: ledgerA
            ),
            in: context
        )

        XCTAssertThrowsError(try ActiveLedgerManager().delete(ledger: ledgerA, in: context)) { error in
            XCTAssertEqual(error as? LedgerDeletionError, .hasCrossLedgerTransfers(1))
        }
        XCTAssertThrowsError(try ActiveLedgerManager().delete(ledger: ledgerB, in: context)) { error in
            XCTAssertEqual(error as? LedgerDeletionError, .hasCrossLedgerTransfers(1))
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Posting>()), 2)
    }

    func testQuickReceiptChoicesRespectDefaultLedgerAndCategoryOwnership() throws {
        let personal = Ledger(name: "个人", currencyCode: "CNY")
        let family = Ledger(name: "家庭", currencyCode: "CNY")
        context.insert(personal)
        context.insert(family)
        let personalAccount = Account(name: "微信", kind: .mobileWallet, typeName: "网络账户", systemSymbol: "wallet.pass", colorHex: "123456", ledger: personal)
        let familyAccount = Account(name: "微信", kind: .mobileWallet, typeName: "网络账户", systemSymbol: "wallet.pass", colorHex: "123456", ledger: family)
        context.insert(personalAccount)
        context.insert(familyAccount)
        let personalExpense = LedgerCategory(name: "餐饮", kind: .expense, systemSymbol: "fork.knife", colorHex: "123456", sortOrder: 0, ledger: personal)
        let familyExpense = LedgerCategory(name: "购物", kind: .expense, systemSymbol: "bag", colorHex: "123456", sortOrder: 0, ledger: family)
        let familyIncome = LedgerCategory(name: "工资", kind: .income, systemSymbol: "banknote", colorHex: "123456", sortOrder: 1, ledger: family)
        context.insert(personalExpense)
        context.insert(familyExpense)
        context.insert(familyIncome)
        try context.save()

        let all = QuickReceiptChoices.accounts(in: context, paymentMethod: "微信")
        XCTAssertEqual(Set(all.map(\.id)), Set([personalAccount.id, familyAccount.id]))
        XCTAssertTrue(all.allSatisfy { $0.title.contains("·") })

        QuickEntryPreferences.defaultLedgerID = family.id
        let scoped = QuickReceiptChoices.accounts(in: context, paymentMethod: "微信")
        XCTAssertEqual(scoped.map(\.id), [familyAccount.id])
        XCTAssertEqual(scoped.map(\.title), ["微信"])
        XCTAssertEqual(QuickReceiptChoices.categories(in: context, accountID: familyAccount.id).map(\.id), [familyExpense.id])

        family.isArchived = true
        try context.save()
        XCTAssertNil(QuickEntryPreferences.validDefaultLedgerID(in: context))
        XCTAssertNil(QuickEntryPreferences.defaultLedgerID)
        XCTAssertEqual(QuickReceiptChoices.accounts(in: context, paymentMethod: nil).map(\.id), [personalAccount.id])
    }

    func testActiveLedgerManagerResolveAndSwitch() throws {
        // Initially empty, resolve creates default ledger
        let defaultLedger = ledgerManager.resolveActiveLedger(in: context)
        XCTAssertEqual(defaultLedger.name, "默认账本")
        XCTAssertTrue(defaultLedger.isDefault)
        XCTAssertEqual(ledgerManager.activeLedgerID, defaultLedger.id)

        // Create a new ledger
        let familyLedger = ledgerManager.createLedger(
            name: "家庭账本",
            currencyCode: "CNY",
            in: context,
            switchImmediately: true
        )
        XCTAssertEqual(familyLedger.name, "家庭账本")
        XCTAssertEqual(ledgerManager.activeLedgerID, familyLedger.id)
        XCTAssertEqual(ledgerManager.activeLedger(in: context).name, "家庭账本")

        // Switch back to default
        ledgerManager.switchTo(ledger: defaultLedger)
        XCTAssertEqual(ledgerManager.activeLedgerID, defaultLedger.id)
        XCTAssertEqual(ledgerManager.activeLedger(in: context).name, "默认账本")
    }

    func testMultiLedgerDataIsolation() throws {
        let ledgerA = ledgerManager.createLedger(name: "日常日常", in: context, switchImmediately: true)
        let ledgerB = ledgerManager.createLedger(name: "旅行出差", in: context, switchImmediately: false)

        let cashAccountA = Account(
            name: "现金A",
            kind: .cash,
            typeName: "现金",
            systemSymbol: "banknote",
            colorHex: "27C76F",
            openingBalanceMinor: 100_000,
            ledger: ledgerA
        )
        let cashAccountB = Account(
            name: "现金B",
            kind: .cash,
            typeName: "现金",
            systemSymbol: "banknote",
            colorHex: "27C76F",
            openingBalanceMinor: 100_000,
            ledger: ledgerB
        )
        context.insert(cashAccountA)
        context.insert(cashAccountB)

        // Add 2 entries to ledgerA
        let draftA1 = TransactionDraft(
            kind: .expense,
            amountMinor: 3_500,
            categoryName: "餐饮",
            categorySourceIdentifier: nil,
            note: "工作午餐",
            occurredAt: .now,
            sourceAccount: cashAccountA,
            destinationAccount: nil,
            ledger: ledgerA
        )
        let draftA2 = TransactionDraft(
            kind: .expense,
            amountMinor: 1_200,
            categoryName: "交通",
            categorySourceIdentifier: nil,
            note: "地铁",
            occurredAt: .now,
            sourceAccount: cashAccountA,
            destinationAccount: nil,
            ledger: ledgerA
        )
        try TransactionWriter.save(draft: draftA1, in: context)
        try TransactionWriter.save(draft: draftA2, in: context)

        // Add 1 entry to ledgerB
        let draftB1 = TransactionDraft(
            kind: .expense,
            amountMinor: 80_000,
            categoryName: "旅行",
            categorySourceIdentifier: nil,
            note: "机票",
            occurredAt: .now,
            sourceAccount: cashAccountB,
            destinationAccount: nil,
            ledger: ledgerB
        )
        try TransactionWriter.save(draft: draftB1, in: context)
        try context.save()

        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(allEntries.count, 3)

        // Filter for ledger A
        let entriesA = allEntries.filter { $0.ledger?.id == ledgerA.id }
        XCTAssertEqual(entriesA.count, 2)
        let sumA = entriesA.reduce(0) { $0 + $1.amountMinor }
        XCTAssertEqual(sumA, 4_700)

        // Filter for ledger B
        let entriesB = allEntries.filter { $0.ledger?.id == ledgerB.id }
        XCTAssertEqual(entriesB.count, 1)
        XCTAssertEqual(entriesB.first?.amountMinor, 80_000)
    }

    func testLegacyEntryCompatibilityWithDefaultLedger() throws {
        let defaultLedger = ledgerManager.resolveActiveLedger(in: context)
        let subLedger = ledgerManager.createLedger(name: "副账本", in: context, switchImmediately: false)

        let account = Account(
            name: "通用钱包",
            kind: .cash,
            typeName: "现金",
            systemSymbol: "wallet.pass",
            colorHex: "F6B51F",
            openingBalanceMinor: 50_000
        )
        context.insert(account)

        // Legacy entry without ledger pointer
        let legacyEntry = LedgerEntry(
            kind: .expense,
            amountMinor: 1_500,
            categoryName: "日用",
            note: "老数据",
            occurredAt: .now,
            ledger: nil
        )
        context.insert(legacyEntry)
        context.insert(Posting(amountMinor: -1_500, account: account, entry: legacyEntry))
        try context.save()
        XCTAssertNil(legacyEntry.ledger)

        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())

        // Under default ledger: legacy unassigned entries should be visible
        let defaultScoped = allEntries.filter { entry in
            if let entryLedger = entry.ledger {
                return entryLedger.id == defaultLedger.id || (defaultLedger.isDefault && entryLedger.isDefault)
            } else {
                return defaultLedger.isDefault
            }
        }
        XCTAssertTrue(defaultScoped.contains(where: { $0.id == legacyEntry.id }))

        // Under sub ledger: legacy unassigned entries should NOT be visible
        let subScoped = allEntries.filter { entry in
            if let entryLedger = entry.ledger {
                return entryLedger.id == subLedger.id || (subLedger.isDefault && entryLedger.isDefault)
            } else {
                return subLedger.isDefault
            }
        }
        XCTAssertFalse(subScoped.contains(where: { $0.id == legacyEntry.id }))
    }

    func testLedgerArchiveAndFallback() throws {
        let ledger1 = ledgerManager.createLedger(name: "主账本", in: context, switchImmediately: true)
        let ledger2 = ledgerManager.createLedger(name: "备用账本", in: context, switchImmediately: false)

        XCTAssertEqual(ledgerManager.activeLedgerID, ledger1.id)

        // Archive active ledger1 -> should automatically fall back to ledger2
        ledgerManager.archive(ledger: ledger1, in: context)
        XCTAssertTrue(ledger1.isArchived)
        XCTAssertEqual(ledgerManager.activeLedgerID, ledger2.id)

        // Unarchive ledger1
        ledgerManager.unarchive(ledger: ledger1, in: context)
        XCTAssertFalse(ledger1.isArchived)
    }

    func testLedgerDeletionSafety() throws {
        let ledger1 = ledgerManager.createLedger(name: "将被删除的账本", in: context, switchImmediately: true)
        let ledger2 = ledgerManager.createLedger(name: "保留的账本", in: context, switchImmediately: false)

        XCTAssertEqual(ledgerManager.activeLedgerID, ledger1.id)

        try ledgerManager.delete(ledger: ledger1, in: context)

        // Active ledger switched to ledger2
        XCTAssertEqual(ledgerManager.activeLedgerID, ledger2.id)

        let ledgers = try context.fetch(FetchDescriptor<Ledger>())
        XCTAssertFalse(ledgers.contains(where: { $0.id == ledger1.id }))
        XCTAssertTrue(ledgers.contains(where: { $0.id == ledger2.id }))
    }

    func testDeleteActiveLedgerWithArchivedFallback() throws {
        let ledger1 = ledgerManager.createLedger(name: "活跃账本A", in: context, switchImmediately: true)
        let ledger2 = ledgerManager.createLedger(name: "已归档账本B", in: context, switchImmediately: false)
        ledgerManager.archive(ledger: ledger2, in: context)
        XCTAssertTrue(ledger2.isArchived)

        // Delete active ledger1 -> should automatically unarchive ledger2 and switch to it
        try ledgerManager.delete(ledger: ledger1, in: context)
        XCTAssertEqual(ledgerManager.activeLedgerID, ledger2.id)
        XCTAssertFalse(ledger2.isArchived)
    }

    func testCloneLedgerStructureOnly() throws {
        let sourceLedger = ledgerManager.createLedger(name: "源账本-结构", in: context, switchImmediately: true)

        let bankAccount = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "银行卡",
            systemSymbol: "creditcard",
            colorHex: "4A90E2",
            openingBalanceMinor: 200_000,
            ledger: sourceLedger
        )
        bankAccount.currentBalanceMinor = 250_000
        context.insert(bankAccount)

        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: 5_000,
            categoryName: "餐饮",
            categorySourceIdentifier: nil,
            note: "大餐",
            occurredAt: .now,
            sourceAccount: bankAccount,
            destinationAccount: nil,
            ledger: sourceLedger
        )
        try TransactionWriter.save(draft: draft, in: context)
        try context.save()

        // Clone with structureOnly
        let clonedLedger = ledgerManager.createLedger(
            name: "克隆账本-仅结构",
            sourceMode: .clone,
            sourceLedgerID: sourceLedger.id,
            cloneScope: .structureOnly,
            in: context,
            switchImmediately: false
        )

        // 1. Verify accounts cloned with zeroed balances
        let allAccounts = try context.fetch(FetchDescriptor<Account>())
        let clonedAccounts = allAccounts.filter { $0.ledger?.id == clonedLedger.id }
        XCTAssertEqual(clonedAccounts.count, 1)
        let clonedBank = try XCTUnwrap(clonedAccounts.first)
        XCTAssertEqual(clonedBank.name, "招商银行")
        XCTAssertEqual(clonedBank.openingBalanceMinor, 0)
        XCTAssertEqual(clonedBank.currentBalanceMinor, 0)
        XCTAssertNotEqual(clonedBank.id, bankAccount.id)

        // 2. Verify categories cloned
        let allCategories = try context.fetch(FetchDescriptor<LedgerCategory>())
        let sourceCategories = allCategories.filter { $0.ledger?.id == sourceLedger.id }
        let clonedCategories = allCategories.filter { $0.ledger?.id == clonedLedger.id }
        XCTAssertEqual(sourceCategories.count, clonedCategories.count)
        XCTAssertFalse(clonedCategories.isEmpty)
        XCTAssertTrue(clonedCategories.contains(where: { $0.name == "食品酒水" }))

        // 3. Verify entries are 0 for cloned ledger
        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let clonedEntries = allEntries.filter { $0.ledger?.id == clonedLedger.id }
        XCTAssertEqual(clonedEntries.count, 0)

        // Source ledger entries remain 1
        let sourceEntries = allEntries.filter { $0.ledger?.id == sourceLedger.id }
        XCTAssertEqual(sourceEntries.count, 1)
    }

    func testCloneLedgerFullData() throws {
        let sourceLedger = ledgerManager.createLedger(name: "源账本-全量", in: context, switchImmediately: true)

        let walletAccount = Account(
            name: "微信零钱",
            kind: .cash,
            typeName: "网络账户",
            systemSymbol: "wallet.pass",
            colorHex: "27C76F",
            openingBalanceMinor: 50_000,
            ledger: sourceLedger
        )
        context.insert(walletAccount)

        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: 5_000,
            categoryName: "日用",
            categorySourceIdentifier: nil,
            note: "超市采购",
            occurredAt: .now,
            sourceAccount: walletAccount,
            destinationAccount: nil,
            ledger: sourceLedger
        )
        let savedEntry = try TransactionWriter.save(draft: draft, in: context)
        try context.save()

        // Clone with fullData
        let clonedLedger = ledgerManager.createLedger(
            name: "克隆账本-全量",
            sourceMode: .clone,
            sourceLedgerID: sourceLedger.id,
            cloneScope: .fullData,
            in: context,
            switchImmediately: false
        )

        // 1. Verify accounts cloned with preserved balances
        let allAccounts = try context.fetch(FetchDescriptor<Account>())
        let clonedAccounts = allAccounts.filter { $0.ledger?.id == clonedLedger.id }
        XCTAssertEqual(clonedAccounts.count, 1)
        let clonedWallet = try XCTUnwrap(clonedAccounts.first)
        XCTAssertEqual(clonedWallet.name, "微信零钱")
        XCTAssertEqual(clonedWallet.openingBalanceMinor, 50_000)
        XCTAssertEqual(clonedWallet.currentBalanceMinor, 45_000)
        XCTAssertNotEqual(clonedWallet.id, walletAccount.id)

        // 2. Verify entries cloned
        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let clonedEntries = allEntries.filter { $0.ledger?.id == clonedLedger.id }
        XCTAssertEqual(clonedEntries.count, 1)
        let clonedEntry = try XCTUnwrap(clonedEntries.first)
        XCTAssertEqual(clonedEntry.amountMinor, 5_000)
        XCTAssertEqual(clonedEntry.note, "超市采购")
        XCTAssertEqual(clonedEntry.categoryName, "日用")
        XCTAssertNotEqual(clonedEntry.id, savedEntry.id)

        // 3. Verify postings remapped to the cloned account, not source account
        XCTAssertFalse(clonedEntry.postings.isEmpty)
        for posting in clonedEntry.postings {
            if let acc = posting.account {
                XCTAssertEqual(acc.id, clonedWallet.id)
                XCTAssertNotEqual(acc.id, walletAccount.id)
            }
        }

        // 4. Verify decoupling: deleting cloned entry does not affect source ledger
        context.delete(clonedEntry)
        try context.save()

        let remainingEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let sourceRemaining = remainingEntries.filter { $0.ledger?.id == sourceLedger.id }
        XCTAssertEqual(sourceRemaining.count, 1)
        let clonedRemaining = remainingEntries.filter { $0.ledger?.id == clonedLedger.id }
        XCTAssertEqual(clonedRemaining.count, 0)
    }
}
