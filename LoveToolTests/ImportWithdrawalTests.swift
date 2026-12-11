import SwiftData
import XCTest
@testable import LoveTool

@MainActor
final class ImportWithdrawalTests: XCTestCase {
    private func imported() async throws -> (ModelContainer, UUID, SuishoujiPreview) {
        let c = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ledger = Ledger(name: "撤回测试", currencyCode: "CNY")
        c.mainContext.insert(ledger); try c.mainContext.save()
        var p = try SuishoujiParser.parse(data: SuishoujiFixture.workbook(), fileName: "撤回.xlsx")
        for i in p.accounts.indices { p.accounts[i].confirmed = true; p.accounts[i].opening = "100.00" }
        _ = try await SuishoujiImporter.commit(p, ledgerID: ledger.id, container: c)
        return (c, ledger.id, p)
    }
    private func receiptID(_ c: ModelContainer) throws -> UUID {
        try XCTUnwrap(ModelContext(c).fetch(FetchDescriptor<ImportReceipt>()).first).id
    }
    func testWithdrawalRemovesOnlyBatchAndAllowsReimport() async throws {
        let (c, ledger, source) = try await imported()
        let id = try receiptID(c)
        let p = try await ImportWithdrawal.preview(receiptID: id, container: c)
        XCTAssertEqual(p.blockers, [])
        XCTAssertEqual(p.entryCount, 6)
        XCTAssertEqual(p.accounts.filter(\.willDelete).count, 2)
        try await ImportWithdrawal.withdraw(p, container: c)
        let fresh = ModelContext(c)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Posting>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Account>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<LedgerCategory>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Ledger>()), 1)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<ImportReceipt>()).first?.statusRaw, "withdrawn")
        let deletes = try fresh.fetch(FetchDescriptor<ChangeEvent>()).filter { $0.op == .delete }
        XCTAssertEqual(deletes.filter { $0.entityType == .entry }.count, 6)
        _ = try await SuishoujiImporter.commit(source, ledgerID: ledger, container: c)
        do { try await ImportWithdrawal.withdraw(p, container: c); XCTFail("旧收据不能撤回新批次") } catch {}
        XCTAssertEqual(try ModelContext(c).fetchCount(FetchDescriptor<LedgerEntry>()), 6)
        XCTAssertEqual(try ModelContext(c).fetchCount(FetchDescriptor<ImportReceipt>()), 2)
    }
    func testLaterEntriesAndRecurringReferencesKeepAccountsAndCategoryAncestors() async throws {
        let (c, _, _) = try await imported()
        let context = ModelContext(c)
        let account = try XCTUnwrap(context.fetch(FetchDescriptor<Account>()).first { $0.name == "测试现金" })
        let leaf = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerCategory>()).first { $0.name == "午餐" })
        let extra = LedgerEntry(kind: .expense, amountMinor: 500, categoryName: "午餐", ledger: account.ledger)
        extra.categorySourceIdentifier = leaf.sourceIdentifier
        context.insert(extra); context.insert(Posting(amountMinor: -500, account: account, entry: extra))
        account.currentBalanceMinor! -= 500
        let ruleAccount = try XCTUnwrap(context.fetch(FetchDescriptor<Account>()).first { $0.name == "测试储蓄" })
        context.insert(RecurringRule(name: "后续规则", amountMinor: 100, categoryName: "午餐", categorySourceIdentifier: leaf.sourceIdentifier, accountName: ruleAccount.name, ledger: account.ledger))
        try context.save()
        let p = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        XCTAssertEqual(p.blockers, [])
        XCTAssertEqual(p.accounts.filter(\.willDelete).count, 0)
        XCTAssertEqual(p.accounts.first { $0.id == account.id }?.after, 9500)
        try await ImportWithdrawal.withdraw(p, container: c)
        let fresh = ModelContext(c)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<RecurringRule>()), 1)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Account>()), 2)
        let categories = try fresh.fetch(FetchDescriptor<LedgerCategory>())
        XCTAssertEqual(Set(categories.map(\.name)), Set(["午餐", "食品酒水"]))
        for account in try fresh.fetch(FetchDescriptor<Account>()) { XCTAssertEqual(account.currentBalanceMinor, LedgerMath.balanceMinor(for: account)) }
    }
    func testEditedEntryBlocksAndLeavesAllDataIntact() async throws {
        let (c, _, _) = try await imported()
        let context = ModelContext(c)
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerEntry>()).first)
        entry.note += "后续编辑"
        try context.save()
        let p = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        XCTAssertFalse(p.canWithdraw)
        XCTAssertTrue(p.blockers.joined().contains("已被修改"))
        do { try await ImportWithdrawal.withdraw(p, container: c); XCTFail("修改后的数据不得删除") } catch {}
        XCTAssertEqual(try ModelContext(c).fetchCount(FetchDescriptor<LedgerEntry>()), 6)
        XCTAssertEqual(try ModelContext(c).fetch(FetchDescriptor<ImportReceipt>()).first?.statusRaw, "complete")
    }
    func testStalePreviewRejectsNewPostingWithoutPartialDeletion() async throws {
        let (c, _, _) = try await imported()
        let p = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        let context = ModelContext(c)
        let account = try XCTUnwrap(context.fetch(FetchDescriptor<Account>()).first)
        let extra = LedgerEntry(kind: .income, amountMinor: 99, ledger: account.ledger)
        context.insert(extra); context.insert(Posting(amountMinor: 99, account: account, entry: extra))
        account.currentBalanceMinor! += 99; try context.save()
        do { try await ImportWithdrawal.withdraw(p, container: c); XCTFail("过期预览不能执行") } catch { XCTAssertTrue(error.localizedDescription.contains("发生变化")) }
        XCTAssertEqual(try ModelContext(c).fetchCount(FetchDescriptor<LedgerEntry>()), 7)
    }
    func testRelatedRefundBlocksWithdrawal() async throws {
        let (c, _, _) = try await imported()
        let context = ModelContext(c)
        let original = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerEntry>()).first)
        let refund = LedgerEntry(kind: .refund, amountMinor: 1, categoryName: "关联退款", ledger: original.ledger)
        context.insert(refund); try context.save()
        var metadata = TransactionMetadata(); metadata.relatedEntryID = original.id
        try TransactionMetadataStore.save(metadata, for: refund.id)
        defer { try? TransactionMetadataStore.delete(for: refund.id) }
        let p = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        XCTAssertFalse(p.canWithdraw)
        XCTAssertTrue(p.blockers.joined().contains("关联"))
    }
    func testRenamedAccountIsRetainedAndMissingBaselineBlocks() async throws {
        let (c, _, _) = try await imported()
        let context = ModelContext(c)
        let account = try XCTUnwrap(context.fetch(FetchDescriptor<Account>()).first)
        account.name = "后来改名"; try context.save()
        let p = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        XCTAssertEqual(p.accounts.first { $0.id == account.id }?.willDelete, false)
        let event = try XCTUnwrap(context.fetch(FetchDescriptor<ChangeEvent>()).first { $0.entityType == .entry })
        context.delete(event); try context.save()
        let blocked = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        XCTAssertFalse(blocked.canWithdraw)
    }
    func testLegacyV1BatchCanBeWithdrawn() async throws {
        let (c, _, _) = try await imported()
        let context = ModelContext(c)
        let receipt = try XCTUnwrap(context.fetch(FetchDescriptor<ImportReceipt>()).first)
        let legacyPrefix = "suishouji:\(receipt.archiveSHA256):"
        let prefix = legacyPrefix + receipt.id.uuidString + ":"
        func legacy(_ value: String?) -> String? { value?.replacingOccurrences(of: prefix, with: legacyPrefix) }
        for account in try context.fetch(FetchDescriptor<Account>()) { account.sourceIdentifier = legacy(account.sourceIdentifier) }
        for entry in try context.fetch(FetchDescriptor<LedgerEntry>()) {
            entry.sourceIdentifier = legacy(entry.sourceIdentifier)
            entry.categorySourceIdentifier = legacy(entry.categorySourceIdentifier)
        }
        for category in try context.fetch(FetchDescriptor<LedgerCategory>()) {
            category.sourceIdentifier = legacy(category.sourceIdentifier)
            category.parentSourceIdentifier = legacy(category.parentSourceIdentifier)
        }
        for event in try context.fetch(FetchDescriptor<ChangeEvent>()) {
            event.payload = Data(String(decoding: event.payload, as: UTF8.self).replacingOccurrences(of: prefix, with: legacyPrefix).utf8)
        }
        receipt.format = "suishouji.xlsx.v1"; try context.save()
        let p = try await ImportWithdrawal.preview(receiptID: receipt.id, container: c)
        XCTAssertEqual(p.blockers, [])
        try await ImportWithdrawal.withdraw(p, container: c)
        XCTAssertEqual(try ModelContext(c).fetchCount(FetchDescriptor<LedgerEntry>()), 0)
    }
    func testAlreadyDeletedEntryDoesNotPreventWithdrawal() async throws {
        let (c, _, _) = try await imported()
        let context = ModelContext(c)
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LedgerEntry>()).first)
        for posting in entry.postings { posting.account?.currentBalanceMinor = (posting.account?.currentBalanceMinor ?? 0) - posting.amountMinor }
        context.delete(entry); try context.save()
        let p = try await ImportWithdrawal.preview(receiptID: receiptID(c), container: c)
        XCTAssertEqual(p.blockers, [])
        XCTAssertEqual(p.alreadyRemovedCount, 1)
        try await ImportWithdrawal.withdraw(p, container: c)
        XCTAssertEqual(try ModelContext(c).fetchCount(FetchDescriptor<LedgerEntry>()), 0)
    }
    func testRetiredStructuralMigrationMarkerStillBlocksBatchWithdrawal() async throws {
        let (container, _, _) = try await imported()
        let context = ModelContext(container)
        let receipt = try XCTUnwrap(context.fetch(FetchDescriptor<ImportReceipt>()).first)
        receipt.verificationSummary += " ledger-split-v1:whole-import-withdrawal-disabled"
        try context.save()
        do {
            _ = try await ImportWithdrawal.preview(receiptID: receipt.id, container: container)
            XCTFail("历史结构变更安全标记必须继续阻止整批撤回")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("不能再"))
        }
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<LedgerEntry>()), 6)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<ImportReceipt>()).first?.statusRaw, "complete")
    }

    func testWithdrawalRestoresApprovedIconOnReusedCategoryWithoutDeletingIt() async throws {
        let c = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = c.mainContext
        let ledger = Ledger(name: "撤回图标", currencyCode: "CNY")
        let existing = LedgerCategory(sourceIdentifier: "prior-root", name: "食品酒水", kind: .expense,
                                      systemSymbol: "receipt", colorHex: "27C76F", sortOrder: 0, ledger: ledger)
        context.insert(ledger); context.insert(existing)
        try context.save()
        var source = try SuishoujiParser.parse(data: SuishoujiFixture.workbook(), fileName: "撤回.xlsx")
        for index in source.accounts.indices { source.accounts[index].confirmed = true }
        let proposals = try await SuishoujiImporter.proposals(source, ledgerID: ledger.id, container: c)
        XCTAssertEqual(proposals.map(\.id), [existing.id])
        let importResult = try await SuishoujiImporter.commit(source, ledgerID: ledger.id, container: c, approvedIcons: Set(proposals))
        XCTAssertEqual(importResult.updatedIcons, 1)
        XCTAssertEqual(try ModelContext(c).fetch(FetchDescriptor<LedgerCategory>()).first { $0.id == existing.id }?.systemSymbol, "asset:food_89")
        try await ImportWithdrawal.withdraw(ImportWithdrawal.preview(receiptID: receiptID(c), container: c), container: c)
        let fresh = ModelContext(c)
        let retained = try fresh.fetch(FetchDescriptor<LedgerCategory>())
        XCTAssertEqual(retained.map(\.id), [existing.id])
        XCTAssertEqual(retained.first?.systemSymbol, "receipt")
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
        let events = try fresh.fetch(FetchDescriptor<ChangeEvent>())
        XCTAssertTrue(events.contains { $0.entityID == existing.id && $0.op == .upsert })
        XCTAssertFalse(events.contains { $0.entityID == existing.id && $0.op == .delete })
    }

}
