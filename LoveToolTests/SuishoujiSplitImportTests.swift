import Foundation
import SwiftData
import XCTest
@testable import LoveTool

@MainActor
final class SuishoujiSplitImportTests: XCTestCase {
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV4.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func syntheticSheets() -> [XLSXReader.Sheet] {
        let expHeader = ["A": "交易类型", "B": "日期", "C": "一级分类", "D": "二级分类", "E": "支出账户", "F": "账户币种", "G": "金额", "H": "记账人", "I": "备注"]
        let incHeader = ["A": "交易类型", "B": "日期", "C": "一级分类", "D": "二级分类", "E": "收入账户", "F": "账户币种", "G": "金额", "H": "记账人", "I": "备注"]
        let trHeader = ["A": "交易类型", "B": "日期", "C": "转出账户", "D": "转入账户", "E": "账户币种", "F": "金额", "G": "记账人", "H": "备注"]
        let miscHeader = ["A": "交易类型", "B": "日期", "C": "一级分类", "D": "二级分类", "E": "账户1", "F": "账户2", "G": "账户币种", "H": "金额", "I": "记账人", "J": "备注", "K": "支出账户", "L": "收入账户"]

        return [
            XLSXReader.Sheet(name: "支出", rows: [
                (1, expHeader),
                (2, ["A": "支出", "B": "2026-01-10 12:00:00", "C": "食品酒水", "D": "午餐", "E": "甲储蓄卡", "F": "CNY", "G": "50.00", "H": "甲", "I": "午饭"]),
                (3, ["A": "支出", "B": "2026-01-11 12:00:00", "C": "购物消费", "D": "日用", "E": "通用钱包", "F": "CNY", "G": "20.00", "H": "甲", "I": "标记乙购买"]),
                (4, ["A": "支出", "B": "2026-01-12 12:00:00", "C": "食品酒水", "D": "晚餐", "E": "通用钱包", "F": "CNY", "G": "30.00", "H": "甲", "I": "常规餐饮"]),
                (5, ["A": "支出", "B": "2026-01-13 12:00:00", "C": "其他杂项", "D": "其他", "E": "", "F": "CNY", "G": "15.00", "H": "乙", "I": "历史缺失账户支出"]),
            ]),
            XLSXReader.Sheet(name: "收入", rows: [
                (1, incHeader),
                (2, ["A": "收入", "B": "2026-01-05 09:00:00", "C": "职业收入", "D": "工资收入", "E": "乙工资卡", "F": "CNY", "G": "1000.00", "H": "乙", "I": "发薪"]),
                (3, ["A": "收入", "B": "2026-01-06 09:00:00", "C": "职业收入", "D": "工资收入", "E": "旧别名账户", "F": "CNY", "G": "200.00", "H": "乙", "I": "并入乙公积金"]),
            ]),
            XLSXReader.Sheet(name: "转账", rows: [
                (1, trHeader),
                (2, ["A": "转账", "B": "2026-01-14 10:00:00", "C": "乙工资卡", "D": "甲储蓄卡", "E": "CNY", "F": "300.00", "G": "乙", "H": "跨账本生活费"]),
                (3, ["A": "转账", "B": "2026-01-15 10:00:00", "C": "甲储蓄卡", "D": "", "E": "CNY", "F": "40.00", "G": "甲", "H": "单空转账"]),
                (4, ["A": "转账", "B": "2026-01-16 10:00:00", "C": "", "D": "", "E": "CNY", "F": "10.00", "G": "乙", "H": "双空转账"]),
            ]),
            XLSXReader.Sheet(name: "退款", rows: [
                (1, miscHeader),
                (2, ["A": "退款", "B": "2026-01-17 11:00:00", "C": "食品酒水", "D": "午餐", "E": "", "F": "", "G": "CNY", "H": "-10.00", "I": "甲", "J": "退餐费走支出账户回退", "K": "甲储蓄卡", "L": ""]),
            ]),
            XLSXReader.Sheet(name: "余额变更", rows: [
                (1, miscHeader),
                (2, ["A": "余额变更", "B": "2026-01-01 08:00:00", "C": "", "D": "", "E": "甲储蓄卡", "F": "", "G": "CNY", "H": "500.00", "I": "甲", "J": "初始正调"]),
                (3, ["A": "余额变更", "B": "2026-01-02 08:00:00", "C": "", "D": "", "E": "乙工资卡", "F": "", "G": "CNY", "H": "-50.00", "I": "乙", "J": "初始负调"]),
            ]),
            XLSXReader.Sheet(name: "负债变更", rows: [
                (1, miscHeader),
                (2, ["A": "负债变更", "B": "2026-01-03 08:00:00", "C": "", "D": "", "E": "家庭房贷", "F": "", "G": "CNY", "H": "10000.00", "I": "乙", "J": "贷款本金"]),
            ]),
            XLSXReader.Sheet(name: "债权变更", rows: [
                (1, miscHeader),
                (2, ["A": "债权变更", "B": "2026-01-04 08:00:00", "C": "", "D": "", "E": "某保险", "F": "", "G": "CNY", "H": "800.00", "I": "乙", "J": "保单累计"]),
            ]),
        ]
    }

    private func syntheticConfig() -> SuishoujiImportSplitConfig {
        SuishoujiImportSplitConfig(
            ledgers: [
                SuishoujiLedgerSpec(key: "a", name: "账本甲", currencyCode: "CNY", sortOrder: 1),
                SuishoujiLedgerSpec(key: "b", name: "账本乙", currencyCode: "CNY", sortOrder: 2),
            ],
            defaultLedgerKey: "a",
            accountAliases: ["旧别名账户": "乙公积金"],
            accountExactLedger: ["家庭房贷": "b", "某保险": "b"],
            accountKeywordRules: [SuishoujiKeywordRule(keyword: "乙", ledgerKey: "b")],
            genericAccountSplitRule: SuishoujiGenericSplitRule(
                accountNames: ["通用钱包"],
                orderedNoteRules: [SuishoujiKeywordRule(keyword: "标记乙", ledgerKey: "b")],
                recorderToLedger: ["乙": "b", "甲": "a"],
                defaultLedgerKey: "a",
                accountNamePattern: "{account}（{ledgerName}）",
                includesInNetWorth: false
            ),
            missingAccountPolicy: .holdingAccountByRecorder(
                recorderToLedger: ["甲": "a", "乙": "b"],
                defaultLedgerKey: "a",
                accountNamePattern: "{ledgerName}待核对",
                includesInNetWorth: false
            ),
            accountGroupOverrides: [
                "甲储蓄卡": .funds,
                "乙工资卡": .funds,
                "家庭房贷": .payable,
                "某保险": .investment,
            ],
            excludedFromNetWorthAccounts: ["家庭房贷"],
            targetBalancesMinor: [
                "甲储蓄卡": 75_000, // historical: 500 - 50 + 300 - 40 + 10 = 720.00 -> cal +30.00
                "乙工资卡": 65_000, // historical: -50 + 1000 - 300 = 650.00 -> cal 0.00
                "某保险": 100_000,  // historical: 800.00 -> cal +200.00
            ]
        )
    }

    func testBalanceAdjustmentAndAccountFallbackParsing() throws {
        let preview = try SuishoujiParser.parse(
            sheets: syntheticSheets(),
            fileName: "合成全类型.xlsx",
            digest: "synth-1",
            allowMissingAccounts: true
        )
        XCTAssertTrue(preview.issues.isEmpty, preview.issues.joined(separator: "; "))
        XCTAssertEqual(preview.rows.count, 14)
        let adjRows = preview.rows.filter { $0.sourceType == "余额变更" }
        XCTAssertEqual(adjRows.map(\.amount), [50_000, -5_000])
        XCTAssertEqual(adjRows.map(\.kind), [.adjustment, .adjustment])
        XCTAssertEqual(adjRows.map(\.delta), [50_000, -5_000])
        let refund = try XCTUnwrap(preview.rows.first { $0.sourceType == "退款" })
        XCTAssertEqual(refund.account, "甲储蓄卡")
        XCTAssertEqual(refund.amount, 1_000)

        // Strict default mode rejects missing accounts.
        let strict = try SuishoujiParser.parse(
            sheets: syntheticSheets(),
            fileName: "合成全类型.xlsx",
            digest: "synth-strict",
            allowMissingAccounts: false
        )
        XCTAssertEqual(strict.issues.count, 3)
    }

    func testDualLedgerSplitCommitReconciliationDeleteDefaultAndWithdraw() async throws {
        let container = try makeContainer()
        let defaultLedger = Ledger(sourceIdentifier: "lovetool:default", name: "默认账本", currencyCode: "CNY", sortOrder: 0)
        container.mainContext.insert(defaultLedger)
        try container.mainContext.save()

        let config = syntheticConfig()
        let encoded = try JSONEncoder().encode(config)
        let decoded = try SuishoujiImportSplitConfig.load(from: encoded)
        XCTAssertEqual(decoded, config)

        let parsed = try SuishoujiParser.parse(
            sheets: syntheticSheets(),
            fileName: "合成双账本.xlsx",
            digest: "synth-split-v1",
            allowMissingAccounts: decoded.allowsMissingAccounts
        )
        let splitPreview = try await SuishoujiImporter.buildSplitPreview(parsed, config: decoded, container: container)
        XCTAssertTrue(splitPreview.isReady, splitPreview.issues.joined(separator: "; "))
        XCTAssertEqual(splitPreview.createdLedgerNames, ["账本甲", "账本乙"])
        XCTAssertEqual(splitPreview.crossLedgerTransferCount, 1)
        XCTAssertEqual(splitPreview.crossLedgerTransferAmountMinor, 30_000)
        XCTAssertEqual(splitPreview.genericSplitRowCount, 2)
        XCTAssertEqual(splitPreview.missingAccountRowCount, 3)
        XCTAssertEqual(splitPreview.calibrationEntryCount, 2) // 甲储蓄卡 +30, 某保险 +200

        let result = try await SuishoujiImporter.commitSplit(splitPreview, container: container)
        let report = result.report
        XCTAssertTrue(report.isZeroDiff, "mismatched=\(report.mismatchedAccounts), types=\(report.typeSummaries)")
        XCTAssertEqual(report.parsedRowCount, 14)
        XCTAssertEqual(report.importedOriginalRowCount, 14)
        XCTAssertEqual(report.calibrationEntryCount, 2)
        XCTAssertEqual(report.totalImportedEntryCount, 16)
        XCTAssertEqual(report.transferPostingSumMinor, 0)
        XCTAssertTrue(report.allAccountBalancesMatchPostings)
        XCTAssertEqual(report.crossLedgerTransferCount, 1)

        // Verify persisted data, alias merge, groups, excluded flags, cross-ledger visibility, refund sourceType.
        let fresh = ModelContext(container)
        let ledgers = try fresh.fetch(FetchDescriptor<Ledger>())
        let ledgerA = try XCTUnwrap(ledgers.first { $0.name == "账本甲" })
        let ledgerB = try XCTUnwrap(ledgers.first { $0.name == "账本乙" })
        XCTAssertEqual(ledgerA.categories.filter { $0.sourceIdentifier?.hasPrefix("default:") == true }.count, 162)
        XCTAssertEqual(ledgerB.categories.filter { $0.sourceIdentifier?.hasPrefix("default:") == true }.count, 162)

        let accounts = try fresh.fetch(FetchDescriptor<Account>())
        XCTAssertEqual(accounts.first { $0.name == "甲储蓄卡" }?.currentBalanceMinor, 75_000)
        XCTAssertEqual(accounts.first { $0.name == "乙工资卡" }?.currentBalanceMinor, 65_000)
        XCTAssertEqual(accounts.first { $0.name == "乙公积金" }?.currentBalanceMinor, 20_000)
        XCTAssertEqual(accounts.first { $0.name == "家庭房贷" }?.includesInNetWorth, false)
        XCTAssertEqual(accounts.first { $0.name == "家庭房贷" }?.group, .payable)
        XCTAssertEqual(accounts.first { $0.name == "某保险" }?.group, .investment)
        XCTAssertEqual(accounts.first { $0.name == "某保险" }?.currentBalanceMinor, 100_000)
        XCTAssertEqual(accounts.first { $0.name == "通用钱包（账本甲）" }?.includesInNetWorth, false)
        XCTAssertEqual(accounts.first { $0.name == "通用钱包（账本乙）" }?.includesInNetWorth, false)

        let entries = try fresh.fetch(FetchDescriptor<LedgerEntry>())
        let cross = try XCTUnwrap(entries.first { $0.kind == .transfer && $0.amountMinor == 30_000 })
        XCTAssertTrue(LedgerScope.isCrossLedgerTransfer(cross))
        XCTAssertEqual(cross.ledger?.id, ledgerB.id)
        XCTAssertTrue(LedgerScope.contains(cross, ledgerID: ledgerA.id))
        XCTAssertTrue(LedgerScope.contains(cross, ledgerID: ledgerB.id))
        XCTAssertEqual(entries.first { $0.kind == .refund }?.sourceType, 4)

        // Calibration entries must predate earliest imported row.
        let earliest = try XCTUnwrap(parsed.rows.map(\.date).min())
        let calEntries = entries.filter { $0.sourceIdentifier?.contains(":calibration:") == true }
        XCTAssertEqual(calEntries.count, 2)
        for ce in calEntries { XCTAssertLessThan(ce.occurredAt, earliest) }

        // Test deleting empty default ledger works cleanly.
        let mgr = ActiveLedgerManager.shared
        mgr.activeLedgerID = defaultLedger.id
        let liveDefault = try XCTUnwrap(try fresh.fetch(FetchDescriptor<Ledger>()).first { $0.id == defaultLedger.id })
        try mgr.delete(ledger: liveDefault, in: fresh)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Ledger>()), 2)
        XCTAssertNotEqual(mgr.activeLedgerID, defaultLedger.id)

        // Test whole-batch withdrawal deletes entries, accounts, batch categories, and 1 empty ledger (keeps last ledger safe).
        let wp = try await ImportWithdrawal.preview(receiptID: result.receiptID, container: container)
        XCTAssertTrue(wp.canWithdraw, wp.blockers.joined(separator: "; "))
        XCTAssertEqual(wp.entryCount, 16)
        XCTAssertEqual(wp.deletedLedgersCount, 1) // keeps >= 1 ledger in store
        try await ImportWithdrawal.withdraw(wp, container: container)
        let afterWithdraw = ModelContext(container)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<Posting>()), 0)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<Account>()), 0)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<Ledger>()), 1)
        XCTAssertEqual(try afterWithdraw.fetch(FetchDescriptor<ImportReceipt>()).first?.statusRaw, "withdrawn")

        // Re-import after withdrawal works cleanly.
        let rePreview = try await SuishoujiImporter.buildSplitPreview(parsed, config: decoded, container: container)
        let reResult = try await SuishoujiImporter.commitSplit(rePreview, container: container)
        XCTAssertTrue(reResult.report.isZeroDiff)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<ImportReceipt>()), 2)
    }

    func testAccountBrandMatcherAndLegacyPlaceholderFallback() {
        // Common banks (abbreviations and card suffixes)
        XCTAssertEqual(AccountBrandMatcher.match(name: "某招商储蓄卡", group: .funds).assetName, "bank-logo-005")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某工商信用卡", group: .credit).assetName, "bank-logo-002")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某中国卡", group: .funds).assetName, "bank-logo-001")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某交通银行", group: .funds).assetName, "bank-logo-007")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某宁波房贷储蓄卡", group: .funds).assetName, "bank-logo-260")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某中信卡", group: .funds).assetName, "bank-logo-006")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某微众", group: .funds).assetName, "bank-logo-333")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某网商", group: .investment).assetName, "bank-logo-332")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某众邦", group: .funds).assetName, "bank-logo-345")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某苏宁", group: .funds).assetName, "bank-logo-189")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某金华", group: .funds).assetName, "bank-logo-201")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某华兴", group: .funds).assetName, "bank-logo-099")

        // Non-bank priority: insurance/pension must not mis-match bank prefix
        XCTAssertEqual(AccountBrandMatcher.match(name: "某招商重疾险", group: .investment).assetName, "account-type-insurance")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某银行人寿", group: .investment).assetName, "account-type-insurance")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某银行养老金", group: .investment).assetName, "account-type-pension")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某公积金", group: .investment).assetName, "account-type-provident-fund")
        XCTAssertEqual(AccountBrandMatcher.match(name: "家庭房贷", group: .payable).assetName, "account-type-loan")

        // Wallets, credit products, investment, cash, and holding fallback
        XCTAssertEqual(AccountBrandMatcher.match(name: "某支付宝", group: .funds).assetName, "account-type-alipay")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某微信", group: .funds).assetName, "account-type-wechat")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某花呗", group: .credit).assetName, "account-type-huabei")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某京东卡", group: .recharge).assetName, "account-type-jd-card")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某京东金融", group: .investment).assetName, "account-type-jd-finance")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某抖音/美团月付", group: .credit).assetName, "account-type-douyin-monthly")
        XCTAssertEqual(AccountBrandMatcher.match(name: "理财通", group: .investment).assetName, "account-type-tencent-lc")
        XCTAssertEqual(AccountBrandMatcher.match(name: "某基金", group: .investment).assetName, "account-type-fund")
        XCTAssertEqual(AccountBrandMatcher.match(name: "现金", group: .funds).assetName, "account-type-cash-wallet")
        XCTAssertEqual(AccountBrandMatcher.match(name: "账本甲待核对", group: .funds).assetName, "account-type-other-funds")
        XCTAssertNotEqual(AccountBrandMatcher.match(name: "账本甲待核对", group: .funds).colorHex, "568BFF")

        // Already-imported legacy default placeholder automatically resolves to real brand logo
        XCTAssertEqual(
            LedgerAccountIconResolver.assetName(name: "某招商储蓄卡", typeName: "资金账户", systemSymbol: "building.columns", colorHex: "568BFF", group: .funds),
            "bank-logo-005"
        )
        XCTAssertEqual(
            LedgerAccountIconResolver.assetName(name: "某支付宝", typeName: "资金账户", systemSymbol: "creditcard", colorHex: "568BFF", group: .funds),
            "account-type-alipay"
        )
        // Stored explicit asset or customized symbol is never overridden
        XCTAssertEqual(
            LedgerAccountIconResolver.assetName(name: "某招商储蓄卡", typeName: "资金账户", systemSymbol: "account-type-cash-wallet", colorHex: "568BFF", group: .funds),
            "account-type-cash-wallet"
        )
        XCTAssertEqual(
            LedgerAccountIconResolver.assetName(name: "某招商储蓄卡", typeName: "资金账户", systemSymbol: "bank-logo-002", colorHex: "C7000B", group: .funds),
            "bank-logo-002"
        )
        XCTAssertNil(
            LedgerAccountIconResolver.assetName(name: "某招商储蓄卡", typeName: "自定义", systemSymbol: "star", colorHex: "123456", group: .funds)
        )
    }

    func testSplitImportPersistsMatchedBrandLogos() async throws {
        let container = try makeContainer()
        let config = syntheticConfig()
        let parsed = try SuishoujiParser.parse(
            sheets: syntheticSheets(),
            fileName: "品牌测试.xlsx",
            digest: "brand-test-v1",
            allowMissingAccounts: config.allowsMissingAccounts
        )
        let preview = try await SuishoujiImporter.buildSplitPreview(parsed, config: config, container: container)
        _ = try await SuishoujiImporter.commitSplit(preview, container: container)
        let accounts = try ModelContext(container).fetch(FetchDescriptor<Account>())
        XCTAssertEqual(accounts.first { $0.name == "家庭房贷" }?.systemSymbol, "account-type-loan")
        XCTAssertEqual(accounts.first { $0.name == "某保险" }?.systemSymbol, "account-type-insurance")
        XCTAssertEqual(accounts.first { $0.name == "乙公积金" }?.systemSymbol, "account-type-provident-fund")
        XCTAssertNotEqual(accounts.first { $0.name == "甲储蓄卡" }?.colorHex, "568BFF")
    }

    func testImportReorderSortOrderWithdrawLeavesNoZombieAccountsAndReimportsCleanly() async throws {
        let container = try makeContainer()
        let defaultLedger = Ledger(sourceIdentifier: "lovetool:default", name: "默认账本", currencyCode: "CNY", sortOrder: 0)
        container.mainContext.insert(defaultLedger)
        try container.mainContext.save()

        let config = syntheticConfig()
        let parsed = try SuishoujiParser.parse(
            sheets: syntheticSheets(),
            fileName: "排序撤回重导.xlsx",
            digest: "reorder-withdraw-v1",
            allowMissingAccounts: config.allowsMissingAccounts
        )
        let firstPreview = try await SuishoujiImporter.buildSplitPreview(parsed, config: config, container: container)
        let firstResult = try await SuishoujiImporter.commitSplit(firstPreview, container: container)

        // Simulate user opening AccountSortView and reordering sortOrder of every account in ledger B.
        let editContext = ModelContext(container)
        let ledgerBAccounts = try editContext.fetch(FetchDescriptor<Account>()).filter { $0.ledger?.name == "账本乙" }
        XCTAssertFalse(ledgerBAccounts.isEmpty)
        for (idx, account) in ledgerBAccounts.enumerated() {
            account.sortOrder = idx + 100
        }
        try editContext.save()

        // Withdrawal must NOT leave empty zero-balance zombie accounts behind just because sortOrder changed.
        let wp = try await ImportWithdrawal.preview(receiptID: firstResult.receiptID, container: container)
        XCTAssertTrue(wp.canWithdraw, wp.blockers.joined(separator: "; "))
        XCTAssertEqual(wp.accounts.filter { !$0.willDelete }.count, 0)
        XCTAssertEqual(wp.deletedLedgersCount, 2)
        try await ImportWithdrawal.withdraw(wp, container: container)

        let afterWithdraw = ModelContext(container)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<Account>()), 0)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        XCTAssertEqual(try afterWithdraw.fetchCount(FetchDescriptor<Ledger>()), 1)

        // Clean re-import must have zero conflicts and exact non-zero balances.
        let secondPreview = try await SuishoujiImporter.buildSplitPreview(parsed, config: config, container: container)
        XCTAssertTrue(secondPreview.conflictingAccountNames.isEmpty)
        let secondResult = try await SuishoujiImporter.commitSplit(secondPreview, container: container)
        XCTAssertTrue(secondResult.report.isZeroDiff)
        XCTAssertGreaterThan(secondResult.report.globalIncludedNetWorthMinor, 0)
        let mainAccounts = try container.mainContext.fetch(FetchDescriptor<Account>())
        XCTAssertTrue(mainAccounts.contains { ($0.currentBalanceMinor ?? 0) != 0 })
    }
}
