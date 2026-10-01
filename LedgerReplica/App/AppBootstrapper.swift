import Foundation
import SQLite3
import SwiftData

enum AppBootstrapper {
    private static let accountStatusSemanticsRepairKey = "icost.account-status-semantics.v1"
    private static let transactionIntegrityRepairKey = "icost.transaction-integrity.v2"
    private static let legacyDiscountRepairKey = "icost.legacy-discount.v1"
    private static let accountGroupRepairKey = "icost.account-groups.v2"
    private static let expenseIncomeColorsRepairKey = "icost.expense-income-colors.v1"

    static func prepare(in container: ModelContainer) async {
        await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            prepareSynchronously(in: context)
        }.value
    }

    private static func prepareSynchronously(in context: ModelContext) {
        do {
            let isUITestingReset = ProcessInfo.processInfo.arguments.contains("-ui-testing-reset")
            if !isUITestingReset {
                switch try ICostMigrationImporter.importPendingArchive(in: context) {
                case .imported, .alreadyImported:
                    try repairImportedAccountStatusSemanticsIfNeeded(in: context)
                    try repairTransactionIntegrityIfNeeded(in: context)
                    try repairLegacyDiscountsIfNeeded(in: context)
                    try backfillCurrentBalancesIfNeeded(in: context)
                    try repairAccountGroupsIfNeeded(in: context)
                    try repairExpenseIncomeColorsIfNeeded(in: context)
                    return
                case .noArchive:
                    break
                }
            }

            var ledgerDescriptor = FetchDescriptor<Ledger>()
            ledgerDescriptor.fetchLimit = 1
            if let existingLedger = try context.fetch(ledgerDescriptor).first {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-ui-testing-ledger-split-fixture") {
                }
                #endif
                try repairImportedAccountStatusSemanticsIfNeeded(in: context)
                try repairTransactionIntegrityIfNeeded(in: context)
                try repairLegacyDiscountsIfNeeded(in: context)
                try backfillCurrentBalancesIfNeeded(in: context)
                try repairAccountGroupsIfNeeded(in: context)
                try repairExpenseIncomeColorsIfNeeded(in: context)
                return
            }

            let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
            context.insert(ledger)

            let expenseCategories = [
                ("default:expense:food", "餐饮", "fork.knife", "27C76F"),
                ("default:expense:shopping", "购物", "bag", "27C76F"),
                ("default:expense:clothing", "服饰", "tshirt", "27C76F"),
                ("default:expense:daily", "日用", "cart", "27C76F"),
                ("default:expense:digital", "数码", "iphone", "27C76F"),
                ("default:expense:housing", "住房", "house", "27C76F"),
                ("default:expense:transport", "交通", "car", "27C76F"),
                ("default:expense:entertainment", "娱乐", "gamecontroller", "27C76F"),
                ("default:expense:medical", "医疗", "cross.case", "27C76F"),
                ("default:expense:travel", "旅行", "airplane", "27C76F")
            ]
            let incomeCategories = [
                ("default:income:salary", "工资", "banknote", "F66052"),
                ("default:income:bonus", "奖金", "gift", "F66052"),
                ("default:income:part-time", "兼职", "briefcase", "F66052"),
                ("default:income:investment", "投资", "chart.line.uptrend.xyaxis", "F66052"),
                ("default:income:other", "其他收入", "plus.circle", "F66052")
            ]

            for (index, item) in expenseCategories.enumerated() {
                context.insert(
                    LedgerCategory(
                        sourceIdentifier: item.0,
                        name: item.1,
                        kind: .expense,
                        systemSymbol: item.2,
                        colorHex: item.3,
                        sortOrder: index,
                        ledger: ledger
                    )
                )
            }

            for (index, item) in incomeCategories.enumerated() {
                context.insert(
                    LedgerCategory(
                        sourceIdentifier: item.0,
                        name: item.1,
                        kind: .income,
                        systemSymbol: item.2,
                        colorHex: item.3,
                        sortOrder: index,
                        ledger: ledger
                    )
                )
            }

            for (index, name) in ["三餐", "零食", "水果", "蔬菜"].enumerated() {
                context.insert(
                    LedgerCategory(
                        sourceIdentifier: "default:expense:food:\(index)",
                        parentSourceIdentifier: "default:expense:food",
                        sourceLevel: 1,
                        name: name,
                        kind: .expense,
                        systemSymbol: "fork.knife",
                        colorHex: "27C76F",
                        sortOrder: index,
                        ledger: ledger
                    )
                )
            }

            try context.save()

            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-ledger-split-fixture") {
            }
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-performance-fixture") {
                try seedPerformanceFixture(in: context, ledger: ledger)
            }
            #endif

            if isUITestingReset || ProcessInfo.processInfo.arguments.contains("-ui-testing-ai-mock") {
                let mockProfile = AIProviderProfile(
                    name: "测试模型",
                    apiBaseURL: "https://api.openai.com/v1",
                    apiKey: "sk-mock-key-for-ui-testing",
                    modelName: "gpt-4o-mini"
                )
                AIProviderStore.saveProfiles([mockProfile], activeID: mockProfile.id)
            }
        } catch {
            assertionFailure("初始化默认数据失败：\(error.localizedDescription)")
        }
    }

    #if DEBUG

    private static func seedPerformanceFixture(in context: ModelContext, ledger: Ledger) throws {
        let accounts: [Account] = (0..<60).map { index in
            let account = Account(
                name: "性能账户\(index + 1)",
                kind: index.isMultiple(of: 3) ? .mobileWallet : .debitCard,
                group: AccountGroup.allCases[index % AccountGroup.allCases.count],
                typeName: index.isMultiple(of: 3) ? "网络账户" : "储蓄卡",
                systemSymbol: index.isMultiple(of: 3) ? "wallet.pass" : "creditcard",
                colorHex: "568BFF",
                openingBalanceMinor: 0,
                currentBalanceMinor: 0,
                sortOrder: index,
                ledger: ledger
            )
            context.insert(account)
            return account
        }

        let existingCategoryCount = (try? context.fetchCount(FetchDescriptor<LedgerCategory>())) ?? 0
        if existingCategoryCount < 250 {
            for index in existingCategoryCount..<250 {
                context.insert(LedgerCategory(
                    sourceIdentifier: "performance:category:\(index)",
                    name: "性能分类\(index + 1)",
                    kind: index.isMultiple(of: 7) ? .income : .expense,
                    systemSymbol: "tag",
                    colorHex: index.isMultiple(of: 7) ? "F66052" : "27C76F",
                    sortOrder: index,
                    ledger: ledger
                ))
            }
        }
        try context.save()

        let calendar = Calendar(identifier: .gregorian)
        let currentMonth = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        var balances = Array(repeating: Int64.zero, count: accounts.count)

        for index in 0..<18_000 {
            let monthOffset = index < 1_200 ? 0 : -((index - 1_200) % 24)
            let monthStart = calendar.date(byAdding: .month, value: monthOffset, to: currentMonth) ?? currentMonth
            let dayOffset = index % 28
            let secondOffset = (index * 37) % 86_400
            let date = calendar.date(byAdding: .second, value: secondOffset, to:
                calendar.date(byAdding: .day, value: dayOffset, to: monthStart) ?? monthStart
            ) ?? monthStart
            let isIncome = index.isMultiple(of: 7)
            let kind: EntryKind = isIncome ? .income : .expense
            let amount = Int64(100 + (index % 10_000))
            let accountIndex = index % accounts.count
            let account = accounts[accountIndex]
            let entry = LedgerEntry(
                sourceIdentifier: "performance:entry:\(index)",
                categorySourceIdentifier: "performance:category:\(index % 250)",
                kind: kind,
                amountMinor: amount,
                categoryName: "性能分类\((index % 250) + 1)",
                accountDisplayText: account.name,
                note: String(format: "性能流水-%05d", index),
                occurredAt: date,
                createdAt: date,
                updatedAt: date,
                ledger: ledger
            )
            context.insert(entry)
            let postingAmount = isIncome ? amount : -amount
            context.insert(Posting(amountMinor: postingAmount, createdAt: date, account: account, entry: entry))
            balances[accountIndex] += postingAmount

            if (index + 1).isMultiple(of: 1_000) {
                try context.save()
            }
        }

        for (index, account) in accounts.enumerated() {
            account.currentBalanceMinor = balances[index]
        }
        try context.save()
    }
    #endif

    static func repairImportedAccountStatusSemanticsIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = .standard
    ) throws {
        guard !defaults.bool(forKey: accountStatusSemanticsRepairKey) else { return }

        let accounts = try context.fetch(FetchDescriptor<Account>())
        for account in accounts where account.sourceIdentifier != nil && account.sourceStatus == 1 {
            account.isArchived = false
            account.includesInNetWorth = false
        }
        try context.save()
        defaults.set(true, forKey: accountStatusSemanticsRepairKey)
    }

    static func repairTransactionIntegrityIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = .standard
    ) throws {
        guard !defaults.bool(forKey: transactionIntegrityRepairKey) else { return }

        let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let postings = try context.fetch(FetchDescriptor<Posting>())
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let metadataEntryIDs = TransactionMetadataStore.storedEntryIDs()

        for entry in entries {
            if entry.sourceIdentifier != nil {
                entry.status = entry.sourceStatus == 0 ? .confirmed : .voided
            }

            if entry.kind != .transfer,
               entry.originalAmountMinor == nil,
               entry.discountMinor == nil,
               metadataEntryIDs.contains(entry.id),
               let discount = TransactionMetadataStore.load(for: entry.id)?.discountMinor,
               discount > 0,
               discount <= entry.amountMinor {
                let gross = entry.amountMinor
                let paid = gross - discount
                entry.originalAmountMinor = gross
                entry.discountMinor = discount
                entry.amountMinor = paid

                for posting in entry.postings {
                    let replacement = posting.amountMinor < 0 ? -paid : paid
                    if let account = posting.account {
                        account.currentBalanceMinor = (account.currentBalanceMinor ?? account.openingBalanceMinor)
                            + replacement - posting.amountMinor
                    }
                    posting.amountMinor = replacement
                }
            }
        }

        for posting in postings {
            guard let entry = posting.entry else {
                context.delete(posting)
                continue
            }
            if entry.sourceIdentifier != nil && entry.sourceStatus != 0 {
                context.delete(posting)
                continue
            }
            posting.accountIdentifier = posting.account?.id
            posting.entryIdentifier = entry.id
            posting.entryStatusRaw = entry.statusRaw
            posting.entryKindRaw = entry.kindRaw
            posting.entryCategoryName = entry.categoryName
            posting.occurredAt = entry.occurredAt
            if entry.accountDisplayText == nil || entry.accountDisplayText?.isEmpty == true {
                entry.accountDisplayText = entry.kind == .transfer
                    ? entry.postings.compactMap { $0.account?.name }.joined(separator: " → ")
                    : posting.account?.name
            }
        }

        try context.save()

        let remainingPostings = try context.fetch(FetchDescriptor<Posting>())
        var postingTotals: [UUID: Int64] = [:]
        for posting in remainingPostings where posting.entryStatusRaw == EntryStatus.confirmed.rawValue {
            guard let accountID = posting.accountIdentifier else { continue }
            postingTotals[accountID, default: 0] += posting.amountMinor
        }
        for account in accounts {
            let current = account.currentBalanceMinor ?? account.openingBalanceMinor
            account.openingBalanceMinor = current - postingTotals[account.id, default: 0]
        }
        try context.save()
        defaults.set(true, forKey: transactionIntegrityRepairKey)
    }

    static func repairLegacyDiscountsIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = .standard
    ) throws {
        guard !defaults.bool(forKey: legacyDiscountRepairKey) else { return }
        for identifier in TransactionMetadataStore.storedEntryIDs() {
            let descriptor = FetchDescriptor<LedgerEntry>(
                predicate: #Predicate<LedgerEntry> { entry in entry.id == identifier }
            )
            guard let entry = try context.fetch(descriptor).first,
                  entry.kind != .transfer,
                  entry.originalAmountMinor == nil,
                  entry.discountMinor == nil,
                  let discount = TransactionMetadataStore.load(for: identifier)?.discountMinor,
                  discount > 0,
                  discount <= entry.amountMinor else { continue }

            let gross = entry.amountMinor
            let paid = gross - discount
            entry.originalAmountMinor = gross
            entry.discountMinor = discount
            entry.amountMinor = paid
            for posting in entry.postings {
                let replacement = posting.amountMinor < 0 ? -paid : paid
                if let account = posting.account {
                    account.currentBalanceMinor = (account.currentBalanceMinor ?? account.openingBalanceMinor)
                        + replacement - posting.amountMinor
                }
                posting.amountMinor = replacement
            }
        }
        try context.save()
        defaults.set(true, forKey: legacyDiscountRepairKey)
    }

    static func repairAccountGroupsIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = .standard
    ) throws {
        guard !defaults.bool(forKey: accountGroupRepairKey) else { return }
        let accounts = try context.fetch(FetchDescriptor<Account>())
        for account in accounts where account.sourceIdentifier != nil {
            account.group = AccountGroup.recommended(name: account.name, typeName: account.typeName)
        }
        try context.save()
        defaults.set(true, forKey: accountGroupRepairKey)
    }

    private static func backfillCurrentBalancesIfNeeded(in context: ModelContext) throws {
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let missingBalances = accounts.filter { $0.currentBalanceMinor == nil }
        guard !missingBalances.isEmpty else { return }

        let missingIDs = Set(missingBalances.map(\.id))
        var postingTotals: [UUID: Int64] = [:]
        for posting in try context.fetch(FetchDescriptor<Posting>()) {
            guard posting.entry?.status != .voided,
                  let accountID = posting.account?.id,
                  missingIDs.contains(accountID) else { continue }
            postingTotals[accountID, default: 0] += posting.amountMinor
        }

        for account in missingBalances {
            account.currentBalanceMinor = account.openingBalanceMinor + postingTotals[account.id, default: 0]
        }
        try context.save()
    }

    static func repairExpenseIncomeColorsIfNeeded(
        in context: ModelContext,
        defaults: UserDefaults = .standard
    ) throws {
        guard !defaults.bool(forKey: expenseIncomeColorsRepairKey) else { return }

        let categories = try context.fetch(FetchDescriptor<LedgerCategory>())
        var changed = false
        for category in categories {
            if category.kind == .expense && category.colorHex.uppercased() == "F66052" {
                category.colorHex = "27C76F"
                changed = true
            } else if category.kind == .income && category.colorHex.uppercased() == "27C76F" {
                category.colorHex = "F66052"
                changed = true
            }
        }
        if changed {
            try context.save()
        }
        defaults.set(true, forKey: expenseIncomeColorsRepairKey)
    }


}

enum PersistentStoreIntegrityRepair {
    private static let repairKey = "icost.sqlite-integrity.v3"
    private static let swiftDataRepairKey = "icost.transaction-integrity.v2"

    static func runIfNeeded(defaults: UserDefaults = .standard, storeURL suppliedURL: URL? = nil) throws {
        guard !defaults.bool(forKey: repairKey) else { return }
        let storeURL = suppliedURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("default.store")
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return }

        var database: OpaquePointer?
        guard sqlite3_open_v2(storeURL.path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let database else {
            throw PersistentStoreRepairError.openFailed
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 10_000)
        // Older schemas must be migrated by SwiftData first. Their integrity repair
        // continues through AppBootstrapper's managed-context repair path.
        guard try supportsRepair(in: database) else { return }
        // SQLite's backup API includes committed WAL pages; copying just default.store
        // would produce an incomplete recovery snapshot while WAL is present.
        try createBackup(of: database, storeURL: storeURL)

        do {
            try execute("BEGIN IMMEDIATE", in: database)
            try execute("""
                UPDATE ZLEDGERENTRY
                SET ZSTATUSRAW = CASE WHEN ZSOURCESTATUS = 0 THEN 'confirmed' ELSE 'voided' END,
                    Z_OPT = Z_OPT + 1
                WHERE ZSOURCEIDENTIFIER IS NOT NULL
                  AND ZSTATUSRAW <> CASE WHEN ZSOURCESTATUS = 0 THEN 'confirmed' ELSE 'voided' END
                """, in: database)
            try execute("""
                DELETE FROM ZPOSTING
                WHERE ZENTRY IN (
                    SELECT Z_PK FROM ZLEDGERENTRY
                    WHERE ZSOURCEIDENTIFIER IS NOT NULL AND ZSOURCESTATUS <> 0
                )
                """, in: database)
            try execute("""
                UPDATE ZPOSTING
                SET ZACCOUNTIDENTIFIER = (SELECT ZID FROM ZACCOUNT WHERE Z_PK = ZPOSTING.ZACCOUNT),
                    ZENTRYIDENTIFIER = (SELECT ZID FROM ZLEDGERENTRY WHERE Z_PK = ZPOSTING.ZENTRY),
                    ZENTRYSTATUSRAW = (SELECT ZSTATUSRAW FROM ZLEDGERENTRY WHERE Z_PK = ZPOSTING.ZENTRY),
                    ZENTRYKINDRAW = (SELECT ZKINDRAW FROM ZLEDGERENTRY WHERE Z_PK = ZPOSTING.ZENTRY),
                    ZENTRYCATEGORYNAME = (SELECT ZCATEGORYNAME FROM ZLEDGERENTRY WHERE Z_PK = ZPOSTING.ZENTRY),
                    ZOCCURREDAT = (SELECT ZOCCURREDAT FROM ZLEDGERENTRY WHERE Z_PK = ZPOSTING.ZENTRY),
                    Z_OPT = Z_OPT + 1
                """, in: database)
            try execute("""
                UPDATE ZLEDGERENTRY
                SET ZACCOUNTDISPLAYTEXT = (
                    SELECT ZACCOUNT.ZNAME
                    FROM ZPOSTING JOIN ZACCOUNT ON ZACCOUNT.Z_PK = ZPOSTING.ZACCOUNT
                    WHERE ZPOSTING.ZENTRY = ZLEDGERENTRY.Z_PK
                    LIMIT 1
                ), Z_OPT = Z_OPT + 1
                WHERE (ZACCOUNTDISPLAYTEXT IS NULL OR ZACCOUNTDISPLAYTEXT = '')
                  AND ZKINDRAW <> 'transfer'
                """, in: database)
            try execute("""
                UPDATE ZACCOUNT
                SET ZOPENINGBALANCEMINOR = COALESCE(ZCURRENTBALANCEMINOR, ZOPENINGBALANCEMINOR)
                    - COALESCE((
                        SELECT SUM(ZPOSTING.ZAMOUNTMINOR)
                        FROM ZPOSTING
                        WHERE ZPOSTING.ZACCOUNT = ZACCOUNT.Z_PK
                          AND ZPOSTING.ZENTRYSTATUSRAW = 'confirmed'
                    ), 0),
                    Z_OPT = Z_OPT + 1
                """, in: database)
            try execute("""
                CREATE INDEX IF NOT EXISTS ZPOSTING_ACCOUNT_STATUS_DATE
                ON ZPOSTING (ZACCOUNTIDENTIFIER, ZENTRYSTATUSRAW, ZOCCURREDAT DESC)
                """, in: database)
            try execute("COMMIT", in: database)
        } catch {
            try? execute("ROLLBACK", in: database)
            throw error
        }

        defaults.set(true, forKey: repairKey)
        defaults.set(true, forKey: swiftDataRepairKey)
    }

    private static func supportsRepair(in database: OpaquePointer) throws -> Bool {
        let required: [String: Set<String>] = [
            "ZACCOUNT": ["Z_PK", "ZID", "ZNAME", "ZOPENINGBALANCEMINOR", "ZCURRENTBALANCEMINOR", "Z_OPT"],
            "ZLEDGERENTRY": ["Z_PK", "ZID", "ZSOURCEIDENTIFIER", "ZSOURCESTATUS", "ZSTATUSRAW", "ZKINDRAW", "ZCATEGORYNAME", "ZOCCURREDAT", "ZACCOUNTDISPLAYTEXT", "Z_OPT"],
            "ZPOSTING": ["ZACCOUNT", "ZENTRY", "ZACCOUNTIDENTIFIER", "ZENTRYIDENTIFIER", "ZENTRYSTATUSRAW", "ZENTRYKINDRAW", "ZENTRYCATEGORYNAME", "ZOCCURREDAT", "ZAMOUNTMINOR", "Z_OPT"]
        ]
        for (table, columns) in required {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, "PRAGMA table_info(\(table))", -1, &statement, nil) == SQLITE_OK else {
                throw PersistentStoreRepairError.statementFailed("无法检查数据库版本")
            }
            defer { sqlite3_finalize(statement) }
            var actual = Set<String>()
            var result = sqlite3_step(statement)
            while result == SQLITE_ROW {
                if let name = sqlite3_column_text(statement, 1) { actual.insert(String(cString: name)) }
                result = sqlite3_step(statement)
            }
            guard result == SQLITE_DONE else { throw PersistentStoreRepairError.statementFailed("无法检查数据库字段") }
            if !columns.isSubset(of: actual) { return false }
        }
        return true
    }

    private static func createBackup(of source: OpaquePointer, storeURL: URL) throws {
        let directory = storeURL.deletingLastPathComponent().appendingPathComponent("IntegrityBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("before-integrity-v3-\(UUID().uuidString).sqlite")
        var destination: OpaquePointer?
        guard sqlite3_open_v2(url.path, &destination, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let destination else { throw PersistentStoreRepairError.openFailed }
        defer { sqlite3_close(destination) }
        guard let backup = sqlite3_backup_init(destination, "main", source, "main") else {
            throw PersistentStoreRepairError.statementFailed("无法创建修复前备份")
        }
        let result = sqlite3_backup_step(backup, -1)
        let finish = sqlite3_backup_finish(backup)
        guard result == SQLITE_DONE, finish == SQLITE_OK else {
            try? FileManager.default.removeItem(at: url)
            throw PersistentStoreRepairError.statementFailed("修复前备份未完成，已停止修复")
        }
    }

    private static func execute(_ sql: String, in database: OpaquePointer) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown SQLite error"
            sqlite3_free(errorMessage)
            throw PersistentStoreRepairError.statementFailed(message)
        }
    }
}

enum PersistentStoreRepairError: LocalizedError {
    case openFailed
    case statementFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed: "无法打开账本数据库"
        case .statementFailed(let message): "账本修复失败：\(message)"
        }
    }
}
