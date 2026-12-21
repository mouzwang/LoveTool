import SwiftData
import XCTest
@testable import LoveTool

@MainActor
final class SuishoujiImporterTests: XCTestCase {
    private func assertImportRejected(_ preview: SuishoujiPreview, ledger: Ledger, container: ModelContainer) async {
        do {
            _ = try await SuishoujiImporter.commit(preview, ledgerID: ledger.id, container: container)
            XCTFail("导入应被拒绝")
        } catch {}
    }
    private func container() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }
    private func preview() throws -> SuishoujiPreview {
        try SuishoujiParser.parse(data: SuishoujiFixture.workbook(), fileName: "测试.xlsx")
    }
    func testSixTypesAndExactAmounts() throws {
        let p = try preview()
        XCTAssertTrue(p.issues.isEmpty)
        XCTAssertEqual(p.rows.count, 6)
        XCTAssertEqual(p.accounts.count, 2)
        XCTAssertEqual(p.accounts.first { $0.name == "测试现金" }?.movement, 7000)
        XCTAssertEqual(p.accounts.first { $0.name == "测试储蓄" }?.movement, 2500)
        XCTAssertEqual(p.rows.first { $0.kind == .refund }?.amount, 234)
        XCTAssertEqual(p.rows.first?.category, "午餐")
        XCTAssertTrue(p.rows.first!.note.contains("成员：家人"))
        XCTAssertFalse(p.isReady)
    }
    func testImportAtomicBalancedAndDuplicateProtected() async throws {
        let c = try container(), ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        c.mainContext.insert(ledger); try c.mainContext.save()
        var p = try preview()
        await assertImportRejected(p, ledger: ledger, container: c)
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        for i in p.accounts.indices { p.accounts[i].confirmed = true; p.accounts[i].opening = "100.00" }
        let imported = try await SuishoujiImporter.commit(p, ledgerID: ledger.id, container: c)
        XCTAssertEqual(imported.entryCount, 6)
        let fresh = ModelContext(c)
        let accounts = try fresh.fetch(FetchDescriptor<Account>())
        XCTAssertEqual(accounts.first { $0.name == "测试现金" }?.currentBalanceMinor, 17000)
        XCTAssertEqual(accounts.first { $0.name == "测试储蓄" }?.currentBalanceMinor, 12500)
        for account in accounts { XCTAssertEqual(LedgerMath.balanceMinor(for: account), account.currentBalanceMinor) }
        let entries = try fresh.fetch(FetchDescriptor<LedgerEntry>())
        for entry in entries { for posting in entry.postings { XCTAssertEqual(posting.createdAt, entry.occurredAt) } }
        XCTAssertEqual(entries.first { $0.kind == .transfer }?.postings.reduce(0) { $0 + $1.amountMinor }, 0)
        XCTAssertEqual(LedgerMath.daySummary(entries: entries), LedgerMonthSummary(expenseMinor: 1000, incomeMinor: 10000))
        XCTAssertEqual(LedgerMath.daySummary(entries: entries).balanceMinor, 9000)
        XCTAssertEqual(entries.first { $0.kind == .refund }?.sourceType, 4)
        XCTAssertEqual(entries.first { $0.kind == .transfer }?.sourceType, 3)
        XCTAssertEqual(entries.first { $0.kind == .adjustment }?.sourceType, 5)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Posting>()), 7)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<ImportReceipt>()), 1)
        XCTAssertGreaterThan(try fresh.fetchCount(FetchDescriptor<ChangeEvent>()), 6)
        await assertImportRejected(p, ledger: ledger, container: c)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<LedgerEntry>()), 6)
    }
    func testInvalidRowBlocksWholeFileAndNamesCannotCollide() async throws {
        let p = try SuishoujiParser.parse(data: SuishoujiFixture.workbook(invalid: true), fileName: "坏文件.xlsx")
        XCTAssertEqual(p.issues.count, 1)
        XCTAssertTrue(p.issues[0].contains("支出 第 2 行"))
        XCTAssertFalse(p.isReady)
        let c = try container(), ledger = Ledger(name: "账本", currencyCode: "CNY")
        c.mainContext.insert(ledger)
        c.mainContext.insert(Account(name: "测试现金", kind: .cash, typeName: "现金", systemSymbol: "banknote", colorHex: "568BFF", ledger: ledger))
        try c.mainContext.save()
        var good = try preview()
        for i in good.accounts.indices { good.accounts[i].confirmed = true }
        await assertImportRejected(good, ledger: ledger, container: c)
        let fresh = ModelContext(c)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Account>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<ImportReceipt>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<ChangeEvent>()), 0)
    }
    func testMalformedZIPAndStrictMoneyRejected() throws {
        XCTAssertThrowsError(try SuishoujiParser.parse(data: Data("bad".utf8), fileName: "bad.xlsx"))
        var broken = SuishoujiFixture.workbook()
        let range = broken.range(of: Data("<workbook".utf8))!
        broken[range.lowerBound] ^= 1
        XCTAssertThrowsError(try XLSXReader.read(broken))
        for text in ["1x", "1.234", "NaN", "1e10", "9999999999999999999999", ""] { XCTAssertNil(SuishoujiParser.money(text), text) }
        XCTAssertEqual(SuishoujiParser.money("-12.34"), -1234)
        XCTAssertEqual(SuishoujiParser.money("100。00"), 10_000)
        XCTAssertEqual(SuishoujiParser.money("100．00"), 10_000)
        XCTAssertEqual(SuishoujiParser.money("17.670000000000002", exported: true), 1767)
        XCTAssertNil(SuishoujiParser.money("1.234", exported: true))
    }
    func testZeroAndNegativeSourceAmountsArePreserved() throws {
        let header = ["A": "交易类型", "B": "日期", "C": "支出账户", "D": "账户币种", "E": "金额"]
        let sheet = XLSXReader.Sheet(name: "支出", rows: [(1, header), (2, ["A": "支出", "B": "2026-09-01 12:00:00", "C": "现金", "D": "CNY", "E": "-62"]), (3, ["A": "支出", "B": "2026-09-01 13:00:00", "C": "现金", "D": "CNY", "E": "0"])])
        let p = try SuishoujiParser.parse(sheets: [sheet], fileName: "signed.xlsx", digest: "signed")
        XCTAssertEqual(p.issues, [])
        XCTAssertEqual(p.rows.map(\.amount), [-6200, 0])
        XCTAssertEqual(p.accounts.first?.movement, 6200)
        let refund = XLSXReader.Sheet(name: "退款", rows: [(1, ["A": "交易类型", "B": "日期", "C": "账户1", "D": "账户币种", "E": "金额"]), (2, ["A": "退款", "B": "2026-09-01 12:00:00", "C": "现金", "D": "CNY", "E": "14.70"])])
        let reversal = try SuishoujiParser.parse(sheets: [refund], fileName: "refund.xlsx", digest: "refund")
        XCTAssertEqual(reversal.rows.first?.amount, -1470)
        XCTAssertEqual(reversal.accounts.first?.movement, -1470)
    }
    func testCategoryIconMatchingUsesPathAliasesParentAndDirectionFallback() {
        func icon(_ kind: EntryKind = .expense, _ parent: String? = nil, _ name: String) -> String {
            CategorySymbolResolver.importAsset(for: CategoryPath(kind: kind, parent: parent, name: name))
        }
        XCTAssertEqual(icon(.expense, "居家物业", "房租"), "finance_3")
        XCTAssertEqual(icon(.expense, "居家生活", "房租"), "finance_3")
        XCTAssertEqual(icon(.expense, "行车交通", "公车"), "icon_151")
        XCTAssertEqual(icon(.expense, "食品酒水", "早午晚餐"), "food_54")
        XCTAssertEqual(icon(.expense, nil, "三餐"), "food_54")
        XCTAssertEqual(icon(.expense, "餐饮", "三餐"), "food_17")
        XCTAssertEqual(icon(.expense, "食品酒水", "未知食品细项"), "food_89")
        XCTAssertEqual(icon(.expense, nil, "宠物医院"), "import_outcome_default_icon")
        XCTAssertEqual(icon(.income, nil, "投资亏损"), "import_income_default_icon")
    }

    func testImportReusesExactPathAndUpdatesOnlyApprovedLegacyIcon() async throws {
        let store = try container()
        let context = store.mainContext
        let ledger = Ledger(name: "分类复用", currencyCode: "CNY")
        context.insert(ledger)
        let root = LedgerCategory(sourceIdentifier: "old-food", name: "食品酒水", kind: .expense,
                                  systemSymbol: "receipt", colorHex: "27C76F", sortOrder: 0, ledger: ledger)
        let lunch = LedgerCategory(sourceIdentifier: "old-lunch", parentSourceIdentifier: "old-food", sourceLevel: 1,
            name: "午餐", kind: .expense, systemSymbol: "tag", colorHex: "27C76F", sortOrder: 0, ledger: ledger)
        let salary = LedgerCategory(sourceIdentifier: "old-salary", name: "工资", kind: .income,
            systemSymbol: "asset:icon_7", colorHex: "F66052", sortOrder: 0, ledger: ledger)
        let duplicateRoot = LedgerCategory(sourceIdentifier: "old-food-duplicate", name: "食品酒水", kind: .expense,
            systemSymbol: "tag", colorHex: "27C76F", sortOrder: 1, ledger: ledger)
        let duplicateLunch = LedgerCategory(sourceIdentifier: "old-lunch-duplicate", parentSourceIdentifier: "old-food",
            sourceLevel: 1, name: "午餐", kind: .expense, systemSymbol: "tag", colorHex: "27C76F", sortOrder: 1, ledger: ledger)
        [root, lunch, salary, duplicateRoot, duplicateLunch].forEach { context.insert($0) }
        try context.save()

        var preview = try SuishoujiParser.parse(data: SuishoujiFixture.workbook(addsSecondLunch: true), fileName: "测试.xlsx")
        for index in preview.accounts.indices { preview.accounts[index].confirmed = true }
        let proposals = try await SuishoujiImporter.proposals(preview, ledgerID: ledger.id, container: store)
        XCTAssertEqual(Set(proposals.map(\.id)), [root.id, lunch.id])
        let chosen = try XCTUnwrap(proposals.first { $0.id == lunch.id })
        let result = try await SuishoujiImporter.commit(preview, ledgerID: ledger.id, container: store, approvedIcons: [chosen])
        XCTAssertEqual(result.entryCount, 7)
        XCTAssertEqual(result.reusedCategories, 3)
        XCTAssertEqual(result.updatedIcons, 1)
        XCTAssertEqual(result.genericIcons, 1)
        let fresh = ModelContext(store)
        let categories = try fresh.fetch(FetchDescriptor<LedgerCategory>())
        XCTAssertEqual(categories.first { $0.id == lunch.id }?.systemSymbol, "asset:food_30")
        XCTAssertEqual(categories.first { $0.id == root.id }?.systemSymbol, "receipt")
        XCTAssertEqual(categories.first { $0.id == salary.id }?.systemSymbol, "asset:icon_7")
        XCTAssertEqual(categories.filter { $0.name == "食品酒水" }.count, 2)
        XCTAssertEqual(categories.first { $0.id == duplicateLunch.id }?.systemSymbol, "tag")
        let secondParent = try XCTUnwrap(categories.first { $0.name == "专项开支" })
        let secondLunch = try XCTUnwrap(categories.first {
            $0.name == "午餐" && $0.parentSourceIdentifier == secondParent.sourceIdentifier
        })
        let entries = try fresh.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entries.filter { $0.categorySourceIdentifier == "old-lunch" }.count, 2)
        XCTAssertEqual(entries.filter { $0.categorySourceIdentifier == secondLunch.sourceIdentifier }.count, 1)
    }

}
