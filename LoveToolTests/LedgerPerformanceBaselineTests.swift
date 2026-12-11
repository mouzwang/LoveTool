import Foundation
import SwiftData
import UIKit
import XCTest
@testable import LoveTool

@MainActor
final class LedgerPerformanceBaselineTests: XCTestCase {
    private let importedTagID = UUID()

    func testNewEntryWithEmptyEditorMetadata() throws {
        let store = try makeStore()
        let account = makeAccount(in: store.mainContext)
        let entry = try TransactionWriter.save(draft: expense(on: account), metadata: TransactionMetadata(), in: store.mainContext)
        defer { try? TransactionMetadataStore.delete(for: entry.id) }
        XCTAssertTrue(TransactionMetadataStore.load(for: entry).isEmpty)
        XCTAssertNil(TransactionMetadataStore.loadStored(for: entry.id))
        XCTAssertEqual(entry.postings.map(\.amountMinor), [-1_150])
        XCTAssertEqual(account.currentBalanceMinor, -1_150)
    }

    func testCopyOfImportedEntryKeepsClearedTagsEmpty() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let original = try makeImportedEntry(on: account, in: context)
        var copiedMetadata = loadWithSyntheticImportedTags(original)
        XCTAssertEqual(copiedMetadata.tags, ["合成导入标签"])
        copiedMetadata.tags.removeAll()

        let copy = try TransactionWriter.save(draft: expense(on: account), metadata: copiedMetadata, in: context)
        defer { try? TransactionMetadataStore.delete(for: copy.id) }
        XCTAssertNotEqual(copy.id, original.id)
        XCTAssertEqual(copy.tagSourceIdentifiersJSON, "[]")
        XCTAssertNil(TransactionMetadataStore.loadStored(for: copy.id))
        XCTAssertTrue(loadWithSyntheticImportedTags(copy).tags.isEmpty)
        XCTAssertEqual(loadWithSyntheticImportedTags(original).tags, ["合成导入标签"])
    }

    func testEditingImportedEntryWithClearedTagsOverridesFallback() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let entry = try makeImportedEntry(on: account, in: context)
        var metadata = loadWithSyntheticImportedTags(entry)
        XCTAssertEqual(metadata.tags, ["合成导入标签"])
        metadata.tags.removeAll()

        try TransactionWriter.save(draft: expense(on: account), editing: entry, metadata: metadata, in: context)
        defer { try? TransactionMetadataStore.delete(for: entry.id) }
        XCTAssertNotEqual(entry.tagSourceIdentifiersJSON, "[]")
        XCTAssertEqual(TransactionMetadataStore.loadStored(for: entry.id), TransactionMetadata())
        XCTAssertTrue(loadWithSyntheticImportedTags(entry).tags.isEmpty)
    }

    func testReplayingCommittedTagClearMatchesOrdinarySave() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let entry = try makeImportedEntry(on: account, in: context)
        let edited = try makeImportedEntry(on: account, in: context)
        defer {
            for item in [entry, edited] {
                try? TransactionMetadataJournal.recover(entryID: item.id, in: context)
                try? TransactionMetadataStore.delete(for: item.id)
            }
        }
        let timestamp = entry.updatedAt.addingTimeInterval(1)
        _ = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: timestamp, metadata: TransactionMetadata())
        XCTAssertEqual(loadWithSyntheticImportedTags(entry).tags, ["合成导入标签"])
        entry.updatedAt = timestamp
        try context.save()
        XCTAssertTrue(loadWithSyntheticImportedTags(entry).tags.isEmpty)

        try TransactionWriter.save(draft: expense(on: account), editing: edited, metadata: TransactionMetadata(), in: context)
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        XCTAssertEqual(TransactionMetadataStore.loadStored(for: entry.id), TransactionMetadataStore.loadStored(for: edited.id))
        XCTAssertTrue(loadWithSyntheticImportedTags(entry).tags.isEmpty)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 2)
        XCTAssertEqual(account.currentBalanceMinor, -2_300)
    }

    func testRefundSaveIsImmediatelyVisibleWithColdIndex() throws {
        TransactionMetadataStore.resetRefundIndexForTesting()
        try assertRefundSaveImmediatelyUpdatesIndex()
    }

    func testRefundSaveIsImmediatelyVisibleWithReadyIndex() async throws {
        await TransactionMetadataStore.prepareRefundIndex(force: true)
        try assertRefundSaveImmediatelyUpdatesIndex()
    }

    func testReassigningAndDeletingRefundNotifyAndUpdateBothTotals() async throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let first = try TransactionWriter.save(draft: expense(on: account), in: context)
        let second = try TransactionWriter.save(draft: expense(on: account), in: context)
        let refund = try TransactionWriter.refund(from: first, amountMinor: 225, note: "", in: context)
        let refundID = refund.id
        defer { try? TransactionMetadataStore.delete(for: refundID) }

        // Drain the initial refund's queued notification before observing edits.
        await TransactionMetadataStore.prepareRefundIndex(force: true)
        let changed = expectation(forNotification: TransactionMetadataStore.refundIndexDidChange, object: nil)
        var metadata = try XCTUnwrap(TransactionMetadataStore.load(for: refundID))
        metadata.relatedEntryID = second.id
        let draft = TransactionDraft(
            kind: .refund, amountMinor: 225, categoryName: "退款", categorySourceIdentifier: nil,
            note: "", occurredAt: refund.occurredAt, sourceAccount: account, destinationAccount: nil, ledger: account.ledger
        )
        try TransactionWriter.save(draft: draft, editing: refund, metadata: metadata, in: context)
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: first.id), 0)
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: second.id), 225)
        await fulfillment(of: [changed], timeout: 2)

        let deleted = expectation(forNotification: TransactionMetadataStore.refundIndexDidChange, object: nil)
        try TransactionWriter.delete(refund, in: context)
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: second.id), 0)
        await fulfillment(of: [deleted], timeout: 2)
    }

    func testMonthProjectionKeepsTieOrderAndSeparatesMidnight() {
        let calendar = Calendar.current
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 6, day: 2))!
        let previousDay = calendar.startOfDay(for: midnight.addingTimeInterval(-60))
        let prior = LedgerEntry(kind: .income, amountMinor: 700, occurredAt: midnight.addingTimeInterval(-60))
        let firstTie = LedgerEntry(kind: .expense, amountMinor: 190, occurredAt: midnight)
        let secondTie = LedgerEntry(kind: .expense, amountMinor: 240, occurredAt: midnight)
        let thirdTie = LedgerEntry(kind: .refund, amountMinor: 110, occurredAt: midnight)
        let projection = LedgerMonthProjection(entries: [prior, secondTie, thirdTie, firstTie], calendar: calendar)

        XCTAssertEqual(projection.dayGroups.map(\.date), [midnight, previousDay])
        XCTAssertEqual(projection.dayGroups.map { $0.entries.map(\.id) }, [[secondTie.id, thirdTie.id, firstTie.id], [prior.id]])
        XCTAssertEqual(projection.dayGroups.map(\.summaryText), [
            "支 \(MoneyValue.formatted(430))  收 \(MoneyValue.formatted(110))",
            "支 \(MoneyValue.formatted(0))  收 \(MoneyValue.formatted(700))"
        ])
        XCTAssertEqual(projection.summary, LedgerMonthSummary(expenseMinor: 430, incomeMinor: 810))
        XCTAssertEqual(projection.items.map(\.id), [
            .dayHeader(midnight), .entry(secondTie.id), .entry(thirdTie.id), .entry(firstTie.id), .daySpacing(midnight),
            .dayHeader(previousDay), .entry(prior.id), .daySpacing(previousDay)
        ])
        XCTAssertEqual(projection.items.compactMap { item -> Bool? in
            if case .entry(_, let isLast) = item { return isLast }
            return nil
        }, [false, false, true, true])
    }

    func testVisibleCountsMatchLedgerScopeForLegacyAndTransferEntries() throws {
        let store = try makeStore()
        let context = store.mainContext
        let a = makeAccount(in: context, defaultLedger: true)
        let b = makeAccount(in: context)
        let c = makeAccount(in: context)
        let a2 = makeAccount(in: context, ledger: a.ledger)
        let legacy = LedgerEntry(kind: .expense, amountMinor: 310)
        let local = try TransactionWriter.save(draft: expense(on: b), in: context)
        let cross = try TransactionWriter.save(draft: transfer(from: a, to: b), in: context)
        let sameLedger = try TransactionWriter.save(draft: transfer(from: a, to: a2), in: context)
        let entries = [legacy, local, cross, sameLedger]
        let expected = [[legacy.id, cross.id, sameLedger.id], [local.id, cross.id], []]

        for (account, ids) in zip([a, b, c], expected) {
            let ledger = try XCTUnwrap(account.ledger)
            let visible = entries.filter {
                LedgerScope.contains($0, ledgerID: ledger.id, includesLegacyEntries: ledger.isDefault)
            }
            XCTAssertEqual(visible.map(\.id), ids)
            XCTAssertEqual(LedgerManagementView.visibleEntryCount(for: ledger, in: entries), visible.count)
        }
        context.insert(legacy)
        try context.save()
        let ledgers = try [a, b, c].map { try XCTUnwrap($0.ledger) }
        let accountMap = try Dictionary(uniqueKeysWithValues: [a, a2, b, c].map { ($0.id, try XCTUnwrap($0.ledger?.id)) })
        let counts = LedgerScope.visibleEntryCounts(entries: entries, ledgers: ledgers, accountLedgerByID: accountMap)
        for (ledger, ids) in zip(ledgers, expected) {
            XCTAssertEqual(counts[ledger.id], ids.count)
            XCTAssertEqual(try LedgerScope.fetchVisibleEntryCount(for: ledger, in: context, accountLedgerByID: accountMap), ids.count)
        }
    }

    func testBankLetterGroupsMatchEveryPublicBank() {
        let banks = BankOption.allBanks
        // Reference the original transliteration rule independently of the catalog's stored initial.
        let delimiters = CharacterSet(charactersIn: " -(")
        let expected = banks.map { bank in
            let source = bank.pinyin.isEmpty ? bank.name : bank.pinyin
            let latin = source.applyingTransform(.toLatin, reverse: false) ?? source
            let folded = latin.folding(options: .diacriticInsensitive, locale: .current)
            return folded.components(separatedBy: delimiters).first { !$0.isEmpty }?.first.map {
                String($0).uppercased()
            } ?? "#"
        }
        XCTAssertEqual(banks.map(\.firstLetter), expected)
        XCTAssertEqual(BankOption.common.map(\.id), banks.prefix(11).map(\.id))
        let sections = BankOption.groupedByLetter
        let groupedBanks = Array(zip(banks.dropFirst(11), expected.dropFirst(11)))
        XCTAssertEqual(sections.map(\.letter), Set(expected.dropFirst(11)).sorted())
        for section in sections {
            XCTAssertEqual(section.banks.map(\.id), groupedBanks.filter { $0.1 == section.letter }.map { $0.0.id })
        }
        XCTAssertEqual(BankOption(id: "fixture", name: "合成银行", pinyin: "-É x", colorHex: "000000").firstLetter, "E")
        XCTAssertEqual(BankOption(id: "fixture", name: " -(", pinyin: "", colorHex: "000000").firstLetter, "#")
    }

    func testAccountIconResolutionUsesStrictPriority() throws {
        // Public catalog entries exercise real lookups without using any personal account names.
        let bank = try XCTUnwrap(BankOption.allBanks.first)
        let type = try XCTUnwrap(AccountTypeOption.all.first)
        let stored = "account-type-synthetic"
        XCTAssertEqual(LedgerAccountIconResolver.assetName(name: bank.name, typeName: type.name, systemSymbol: stored), bank.brandAssetName)
        XCTAssertEqual(LedgerAccountIconResolver.assetName(name: "合成账户", typeName: type.name, systemSymbol: stored), type.brandAssetName)
        XCTAssertEqual(LedgerAccountIconResolver.assetName(name: "合成账户", typeName: bank.name, systemSymbol: stored), bank.brandAssetName)
        XCTAssertEqual(LedgerAccountIconResolver.assetName(name: "合成账户", typeName: "合成类型", systemSymbol: stored), stored)
        XCTAssertNil(LedgerAccountIconResolver.assetName(name: "合成账户", typeName: "合成类型", systemSymbol: "wallet.pass"))
    }

    func testMonthSearchPreservesExactTextAndAmountSemanticsAfterAccountRename() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context, name: "SyntheticOld")
        let first = LedgerEntry(
            kind: .expense, amountMinor: 150, categoryName: "FixtureCategory",
            accountDisplayText: account.name, note: "MiXeD ＦＵＬＬ"
        )
        let second = LedgerEntry(kind: .adjustment, amountMinor: -1_200)
        let third = LedgerEntry(kind: .expense, amountMinor: 1_100)
        for entry in [first, second, third] { context.insert(entry) }
        context.insert(Posting(amountMinor: -150, account: account, entry: first))
        context.insert(Posting(amountMinor: -1_200, account: account, entry: second))
        try context.save()
        let entries = [first, second, third]
        func matched(_ query: String) -> [UUID] {
            LedgerMonthSearch.matches(in: entries, searchText: query).map(\.id)
        }
        XCTAssertEqual(matched(""), entries.map(\.id))
        XCTAssertEqual(matched(" \t "), [])
        XCTAssertEqual(matched("."), entries.map(\.id))
        XCTAssertEqual(matched("-"), [second.id])
        XCTAssertEqual(matched("1.5"), [first.id])
        XCTAssertEqual(matched("1.50"), [])
        XCTAssertEqual(matched("-12.0"), [second.id])
        XCTAssertEqual(matched("11"), [third.id])
        XCTAssertEqual(matched(" MIXED "), [first.id])
        XCTAssertEqual(matched("fixturecategory"), [first.id])
        XCTAssertEqual(matched("ｆｕｌｌ"), [first.id])
        XCTAssertEqual(matched("full"), [])
        XCTAssertEqual(matched("１．５"), [])
        XCTAssertEqual(matched("syntheticold"), [first.id, second.id])
        account.name = "SyntheticNew"
        try context.save()
        XCTAssertEqual(matched("syntheticold"), [first.id])
        XCTAssertEqual(matched("syntheticnew"), [first.id, second.id])

        let importedAmount = try XCTUnwrap(MoneyValue.minorUnits(from: "12345678901234567.89"))
        let imported = LedgerEntry(kind: .expense, amountMinor: importedAmount)
        // The decimal text uses scientific notation here, so the full integer query requires the integer string.
        XCTAssertEqual(LedgerMonthSearch.matches(in: [imported], searchText: "e+16").map(\.id), [imported.id])
        XCTAssertEqual(LedgerMonthSearch.matches(in: [imported], searchText: "12345678901234567").map(\.id), [imported.id])
    }

    func testRecurringCatchUpClaimsLegacyEntryOnceAndLeavesManualRulePending() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let rules = [makeRule(on: account), makeRule(on: account)]
        let manual = makeRule(on: account, auto: false)
        for rule in rules + [manual] { context.insert(rule) }
        let now = recurringDate(day: 16)
        let dates = RecurringRuleEngine.calculateDueDates(rule: rules[0], to: now)
        XCTAssertEqual(dates.count, 1)
        let due = try XCTUnwrap(dates.first)
        let legacy = try TransactionWriter.save(
            draft: expense(on: account, amount: rules[0].amountMinor, date: due, note: rules[0].formattedEntryNote()), in: context
        )
        let legacyID = legacy.id
        XCTAssertNil(legacy.sourceIdentifier)

        // The current return value counts the legacy claim as well as the newly inserted entry.
        XCTAssertEqual(try RecurringRuleEngine.catchUp(in: context, now: now), 2)
        let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entries.count, 2)
        XCTAssertTrue(entries.contains { $0.id == legacyID })
        XCTAssertEqual(Set(entries.compactMap(\.sourceIdentifier)), Set(rules.map {
            RecurringRuleEngine.occurrenceIdentifier(rule: $0, dueDate: due)
        }))
        XCTAssertEqual(account.currentBalanceMinor, -2 * rules[0].amountMinor)
        XCTAssertNil(manual.lastExecutedAt)
        XCTAssertEqual(RecurringRuleEngine.pendingOccurrences(rules: [manual], now: now).first?.remainingCount, 1)
        XCTAssertEqual(try RecurringRuleEngine.catchUp(in: context, now: now), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 2)
    }

    func testRecurringCatchUpStopsAtUnavailableAccount() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        for _ in 0..<3 { context.insert(makeRule(on: account)) }
        try context.save()
        // The current engine uses SwiftData's unsorted fetch order.
        let rules = try context.fetch(FetchDescriptor<RecurringRule>())
        rules[1].accountID = UUID()
        try context.save()
        let now = recurringDate(day: 16)
        XCTAssertThrowsError(try RecurringRuleEngine.catchUp(in: context, now: now)) { error in
            guard case .unavailableAccount? = error as? RecurringExecutionError else { return XCTFail("\(error)") }
        }
        XCTAssertNotNil(rules[0].lastExecutedAt)
        XCTAssertNil(rules[1].lastExecutedAt)
        XCTAssertNil(rules[2].lastExecutedAt)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
    }

    private func assertRefundSaveImmediatelyUpdatesIndex() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let expense = try TransactionWriter.save(draft: expense(on: account), in: context)
        let refund = try TransactionWriter.refund(from: expense, amountMinor: 375, note: "", in: context)
        defer { try? TransactionMetadataStore.delete(for: refund.id) }
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: expense.id), 375)
        XCTAssertThrowsError(try TransactionWriter.refund(from: expense, amountMinor: 776, note: "", in: context)) { error in
            XCTAssertEqual(error as? TransactionWriteError, .refundExceedsRemaining)
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 2)
    }

    private func makeStore(at url: URL? = nil) throws -> ModelContainer {
        let configuration = url.map { ModelConfiguration(url: $0) } ?? ModelConfiguration(isStoredInMemoryOnly: true)
        let store = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: configuration)
        store.mainContext.autosaveEnabled = false
        return store
    }

    private func makeAccount(in context: ModelContext, ledger: Ledger? = nil, defaultLedger: Bool = false, name: String = "合成测试账户") -> Account {
        let owner = ledger ?? Ledger(sourceIdentifier: defaultLedger ? "lovetool:default" : nil, name: "合成测试账本", currencyCode: "CNY")
        if ledger == nil { context.insert(owner) }
        let account = Account(name: name, kind: .cash, typeName: "合成类型", systemSymbol: "wallet.pass", colorHex: "333333", ledger: owner)
        context.insert(account)
        return account
    }

    private func expense(on account: Account, amount: Int64 = 1_150, date: Date = LedgerPerformanceFixture.month, note: String = "") -> TransactionDraft {
        TransactionDraft(
            kind: .expense, amountMinor: amount, categoryName: "合成类别", categorySourceIdentifier: nil,
            note: note, occurredAt: date, sourceAccount: account, destinationAccount: nil, ledger: account.ledger
        )
    }

    private func transfer(from source: Account, to destination: Account) -> TransactionDraft {
        TransactionDraft(
            kind: .transfer, amountMinor: 205, categoryName: "账户转账", categorySourceIdentifier: nil,
            note: "", occurredAt: LedgerPerformanceFixture.month, sourceAccount: source, destinationAccount: destination, ledger: source.ledger
        )
    }

    private func makeImportedEntry(on account: Account, in context: ModelContext) throws -> LedgerEntry {
        let entry = try TransactionWriter.save(draft: expense(on: account), in: context)
        entry.tagSourceIdentifiersJSON = "[\"\(importedTagID.uuidString)\"]"
        try context.save()
        return entry
    }

    private func loadWithSyntheticImportedTags(_ entry: LedgerEntry) -> TransactionMetadata {
        TransactionMetadataStore.load(for: entry, importedTags: [importedTagID.uuidString: "合成导入标签"])
    }

    private func recurringDate(day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: day))!
    }

    private func makeRule(on account: Account, auto: Bool = true) -> RecurringRule {
        RecurringRule(
            name: "合成周期规则", amountMinor: 675, categoryName: "合成类别",
            accountName: account.name, accountID: account.id, note: "合成周期备注",
            frequency: .monthly, startDate: recurringDate(day: 1),
            isAutoCommit: auto, notificationEnabled: false, ledger: account.ledger
        )
    }
}

extension LedgerPerformanceBaselineTests {
    func testCommittedJournalRemovesTemporaryImageAndKeepsAttachmentReadable() throws {
        TransactionMetadataStore.resetCachesForTesting()
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 6, height: 6)).image { renderer in
            UIColor.blue.setFill()
            renderer.fill(CGRect(x: 0, y: 0, width: 6, height: 6))
        }
        var metadata = TransactionMetadata()
        let staged = try TransactionMetadataStore.stageImage(XCTUnwrap(image.pngData()))
        let stagedURL = try XCTUnwrap(TransactionMetadataStore.imageURL(for: staged))
        let temporary = stagedURL.deletingLastPathComponent()
        let previousFiles = Set(try FileManager.default.contentsOfDirectory(atPath: temporary.path))
            .subtracting([stagedURL.lastPathComponent])
        defer { TransactionMetadataStore.removeImage(at: staged) }
        metadata.imagePaths = [staged]
        let entry = try TransactionWriter.save(draft: expense(on: account), metadata: metadata, in: context)
        defer { try? TransactionMetadataStore.delete(for: entry.id) }
        let stored = try XCTUnwrap(TransactionMetadataStore.load(for: entry.id)?.imagePaths.first)
        let imageURL = try XCTUnwrap(TransactionMetadataStore.imageURL(for: stored))
        XCTAssertTrue(stored.hasPrefix("Attachments/"))
        XCTAssertNil(try FileManager.default.contentsOfDirectory(atPath: temporary.path).first { !previousFiles.contains($0) })
        XCTAssertNotNil(UIImage(data: try Data(contentsOf: imageURL)))
    }

    func testLocalImportedTagsFallbackAndEmptyRecordOverride() throws {
        let base = try XCTUnwrap(TransactionMetadataStore.imageURL(for: "imported-tag-map.json"))
        let fileManager = FileManager.default
        let previous = try? Data(contentsOf: base)
        defer {
            if let previous { try? previous.write(to: base, options: .atomic) }
            else { try? fileManager.removeItem(at: base) }
            TransactionMetadataStore.resetCachesForTesting()
        }
        if previous != nil { try fileManager.removeItem(at: base) }
        TransactionMetadataStore.resetCachesForTesting()
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let entry = try makeImportedEntry(on: account, in: context)
        defer { try? TransactionMetadataStore.delete(for: entry.id) }
        XCTAssertTrue(TransactionMetadataStore.load(for: entry).tags.isEmpty)
        try fileManager.createDirectory(at: base.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([importedTagID.uuidString: "FixtureImportedTag"]).write(to: base, options: .atomic)
        TransactionMetadataStore.resetCachesForTesting()
        XCTAssertEqual(TransactionMetadataStore.load(for: entry).tags, ["FixtureImportedTag"])
        XCTAssertFalse(TransactionMetadataStore.availableTags().contains("FixtureImportedTag"))
        try TransactionWriter.save(draft: expense(on: account), editing: entry, metadata: TransactionMetadata(), in: context)
        XCTAssertEqual(TransactionMetadataStore.loadStored(for: entry.id), TransactionMetadata())
        XCTAssertTrue(TransactionMetadataStore.load(for: entry).tags.isEmpty)
    }

    func testColdIndexCountsPersistedRefundBeforeValidatingAnotherRefund() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let entry = try TransactionWriter.save(draft: expense(on: account), in: context)
        let refund = try TransactionWriter.refund(from: entry, amountMinor: 900, note: "", in: context)
        defer { try? TransactionMetadataStore.delete(for: refund.id) }
        TransactionMetadataStore.resetCachesForTesting()
        XCTAssertThrowsError(try TransactionWriter.refund(from: entry, amountMinor: 251, note: "", in: context)) {
            XCTAssertEqual($0 as? TransactionWriteError, .refundExceedsRemaining)
        }
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: entry.id), 900)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 2)
    }

    func testOrdinaryMetadataWritesDoNotNotifyRefundObservers() async throws {
        await TransactionMetadataStore.prepareRefundIndex(force: true)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        let notification = expectation(forNotification: TransactionMetadataStore.refundIndexDidChange, object: nil)
        notification.isInverted = true
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let entry = try TransactionWriter.save(draft: expense(on: account), metadata: TransactionMetadata(), in: context)
        try TransactionWriter.save(draft: expense(on: account), editing: entry, metadata: TransactionMetadata(), in: context)
        try TransactionWriter.delete(entry, in: context)
        await fulfillment(of: [notification], timeout: 0.15)
    }

    func testRefundRebuildAndWritePublishSameTotal() async throws {
        let sourceID = UUID()
        let refundID = UUID()
        TransactionMetadataStore.resetCachesForTesting()
        defer { try? TransactionMetadataStore.delete(for: refundID) }
        var metadata = TransactionMetadata()
        metadata.relatedEntryID = sourceID
        metadata.relatedAmountMinor = 275
        let rebuilding = Task { await TransactionMetadataStore.prepareRefundIndex(force: true) }
        try TransactionMetadataStore.save(metadata, for: refundID)
        await rebuilding.value
        XCTAssertEqual(TransactionMetadataStore.refundedMinor(for: sourceID), 275)
    }

    func testFirstGlobalSearchAwaitsSharedIndexBuild() async throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let entry = try TransactionWriter.save(draft: expense(on: account, note: "FixtureGlobalSearch"), in: context)
        let engine = GlobalSearchEngine()
        async let first = engine.searchAfterIndexing(query: "FixtureGlobalSearch", filter: .all, container: store)
        async let second = engine.searchAfterIndexing(query: "FixtureGlobalSearch", filter: .all, container: store)
        let results = await [first, second]
        XCTAssertEqual(results.map(\.totalCount), [1, 1])
        XCTAssertEqual(results[0].sections.first?.items.first?.id, entry.id)
    }

    func testQuickEntryResolvesDefaultsWithUninitializedCatalog() throws {
        let manager = ActiveLedgerManager()
        let previous = manager.activeLedgerID
        defer { manager.activeLedgerID = previous }
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context, defaultLedger: true)
        LedgerCategorySeeder.seedDefaultCategories(for: try XCTUnwrap(account.ledger), in: context)
        try context.save()
        let catalog = TransactionCatalog()
        XCTAssertFalse(catalog.isReady)
        let defaults = QuickEntrySheet.defaults(kind: .expense, catalog: catalog, ledgerManager: manager, in: context)
        XCTAssertEqual(defaults.accountID, account.id)
        XCTAssertEqual(defaults.category?.name, "食品酒水")
    }

    func testAIQueryPreservesLedgerStatusDateAndTimestampTieOrder() throws {
        let store = try makeStore()
        let context = store.mainContext
        let main = makeAccount(in: context, defaultLedger: true, name: "Fixture Main Account")
        let other = makeAccount(in: context, name: "Fixture Other Account")
        let ledger = try XCTUnwrap(main.ledger)
        let manager = ActiveLedgerManager.shared
        let prior = manager.activeLedgerID
        manager.switchTo(ledger: ledger)
        defer {
            manager.activeLedgerID = prior
            manager.invalidateCache()
        }
        let first = try TransactionWriter.save(draft: expense(on: main, note: "FixtureQuery"), in: context)
        let crossLedger = try TransactionWriter.save(draft: transfer(from: other, to: main), in: context)
        let legacy = LedgerEntry(kind: .expense, amountMinor: 100, note: "FixtureQuery", occurredAt: first.occurredAt)
        let draft = LedgerEntry(kind: .expense, status: .draft, amountMinor: 100, occurredAt: first.occurredAt, ledger: ledger)
        let later = LedgerEntry(kind: .expense, amountMinor: 100, occurredAt: first.occurredAt.addingTimeInterval(60), ledger: ledger)
        legacy.statusRaw = "fixture-legacy-status"
        for entry in [legacy, draft, later] { context.insert(entry) }
        try context.save()
        let bound = ISO8601DateFormatter().string(from: first.occurredAt)
        let ai = AILedgerToolExecutor(context: context)
        let query = "{\"date_from\":\"\(bound)\",\"date_to\":\"\(bound)\",\"limit\":2}"
        let result = ai.execute(name: "query_transactions", argumentsJSON: query)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.payloadJSON.utf8)) as? [String: Any])
        let transactions = try XCTUnwrap(payload["transactions"] as? [[String: Any]])
        let originalOrder = try context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.occurredAt, order: .reverse)]))
            .filter { $0.status == .confirmed && $0.occurredAt == first.occurredAt && LedgerScope.contains($0, ledgerID: ledger.id, includesLegacyEntries: true) }
        XCTAssertEqual(Set(originalOrder.map(\.id)), Set([first.id, crossLedger.id, legacy.id]))
        XCTAssertEqual(payload["total_matched"] as? Int, 3)
        XCTAssertEqual(transactions.compactMap { $0["transaction_id"] as? String }, originalOrder.prefix(2).map { $0.id.uuidString })

        let accountQuery = ai.execute(name: "query_transactions", argumentsJSON: #"{"account_name":"fixture other"}"#)
        let accountPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(accountQuery.payloadJSON.utf8)) as? [String: Any])
        XCTAssertEqual(accountPayload["total_matched"] as? Int, 1)
    }

    func testCatalogBalanceRefreshOnlyUpdatesAffectedAccounts() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context)
        let other = makeAccount(in: context)
        try context.save()
        let catalog = TransactionCatalog()
        catalog.refresh(from: context)
        account.currentBalanceMinor = 400
        other.currentBalanceMinor = 500
        try context.save()
        catalog.refreshAccountBalances(affectedIDs: [account.id], in: context)
        XCTAssertEqual(catalog.accounts.first { $0.id == account.id }?.balanceMinor, 400)
        XCTAssertEqual(catalog.accounts.first { $0.id == other.id }?.balanceMinor, 0)
    }

    func testMonthSearchCacheMatchesUncachedAndInvalidatesOnRenameAndEdit() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context, name: "CacheOldAccount")
        let first = LedgerEntry(
            kind: .expense, amountMinor: 150, categoryName: "FixtureCategory",
            accountDisplayText: account.name, note: "MiXeD ＦＵＬＬ"
        )
        let second = LedgerEntry(kind: .adjustment, amountMinor: -1_200, note: "OriginalNote")
        for entry in [first, second] { context.insert(entry) }
        context.insert(Posting(amountMinor: -150, account: account, entry: first))
        context.insert(Posting(amountMinor: -1_200, account: account, entry: second))
        try context.save()

        let entries = [first, second]
        let cache = LedgerMonthSearchCache()
        for query in ["", " \t ", ".", "-", "1.5", "1.50", "-12.0", " MIXED ", "ｆｕｌｌ", "full", "cacheoldaccount"] {
            XCTAssertEqual(
                cache.matches(in: entries, searchText: query).map(\.id),
                LedgerMonthSearch.matches(in: entries, searchText: query).map(\.id),
                "Query mismatch: \(query)"
            )
        }

        account.name = "CacheNewAccount"
        try context.save()
        XCTAssertEqual(cache.matches(in: entries, searchText: "cachenewaccount").map(\.id), [first.id, second.id])
        XCTAssertEqual(cache.matches(in: entries, searchText: "cacheoldaccount").map(\.id), [first.id])

        second.note = "UpdatedNoteKeyword"
        second.updatedAt = second.updatedAt.addingTimeInterval(5)
        try context.save()
        XCTAssertEqual(cache.matches(in: entries, searchText: "updatednotekeyword").map(\.id), [second.id])
        XCTAssertEqual(cache.matches(in: entries, searchText: "originalnote").map(\.id), [])
    }

    func testAccountPostingsSectionBuilderInvalidatesOnFieldEditAndPrunesDeleted() throws {
        let store = try makeStore()
        let context = store.mainContext
        let source = makeAccount(in: context, name: "SourceAcc")
        let dest = makeAccount(in: context, ledger: source.ledger, name: "DestAcc")
        let expenseEntry = try TransactionWriter.save(
            draft: expense(on: source, amount: 500, note: "BeforeNote"),
            in: context
        )
        let transferEntry = try TransactionWriter.save(
            draft: transfer(from: source, to: dest),
            in: context
        )
        let accountID = source.id
        var descriptor = FetchDescriptor<Posting>(
            predicate: #Predicate { $0.accountIdentifier == accountID && $0.entryStatusRaw == "confirmed" },
            sortBy: [SortDescriptor(\Posting.createdAt, order: .reverse)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\Posting.entry]
        let postings = try context.fetch(descriptor)
        XCTAssertEqual(postings.count, 2)

        var cache: [UUID: AccountPostingItem] = [:]
        let initial = AccountPostingsSectionBuilder.build(
            postings: postings,
            currentBalanceMinor: source.currentBalanceMinor ?? 0,
            currencyCode: source.currencyCode,
            itemCache: &cache,
            in: context
        )
        let initialItems = initial.flatMap(\.daySections).flatMap(\.items)
        XCTAssertEqual(cache.count, 2)
        XCTAssertEqual(initialItems.first(where: { $0.posting.entry?.id == expenseEntry.id })?.note, "BeforeNote")
        XCTAssertEqual(initialItems.first(where: { $0.posting.entry?.id == transferEntry.id })?.transferRoute, "SourceAcc → DestAcc")

        expenseEntry.note = "AfterNote"
        expenseEntry.updatedAt = expenseEntry.updatedAt.addingTimeInterval(10)
        dest.name = "RenamedDestAcc"
        try context.save()

        let updated = AccountPostingsSectionBuilder.build(
            postings: postings,
            currentBalanceMinor: source.currentBalanceMinor ?? 0,
            currencyCode: source.currencyCode,
            itemCache: &cache,
            in: context
        )
        let updatedItems = updated.flatMap(\.daySections).flatMap(\.items)
        XCTAssertEqual(updatedItems.first(where: { $0.posting.entry?.id == expenseEntry.id })?.note, "AfterNote")
        XCTAssertEqual(updatedItems.first(where: { $0.posting.entry?.id == transferEntry.id })?.transferRoute, "SourceAcc → RenamedDestAcc")

        // Prune removed posting from cache
        let singlePosting = [try XCTUnwrap(postings.first)]
        _ = AccountPostingsSectionBuilder.build(
            postings: singlePosting,
            currentBalanceMinor: source.currentBalanceMinor ?? 0,
            currencyCode: source.currencyCode,
            itemCache: &cache,
            in: context
        )
        XCTAssertEqual(Set(cache.keys), Set(singlePosting.map(\.id)))
    }

    func testAISystemPromptPreservesArchivedParentCategoryPath() throws {
        let store = try makeStore()
        let context = store.mainContext
        let account = makeAccount(in: context, defaultLedger: true)
        let ledger = try XCTUnwrap(account.ledger)
        let otherLedger = Ledger(name: "其他账本", currencyCode: "CNY")
        context.insert(otherLedger)

        let archivedParent = LedgerCategory(
            sourceIdentifier: "fixture:parent",
            sourceLevel: 0,
            name: "已归档父类",
            kind: .expense,
            systemSymbol: "tag",
            colorHex: "27C76F",
            sortOrder: 0,
            isArchived: true,
            ledger: ledger
        )
        let activeChild = LedgerCategory(
            sourceIdentifier: "fixture:child",
            parentSourceIdentifier: "fixture:parent",
            sourceLevel: 1,
            name: "活跃子类",
            kind: .expense,
            systemSymbol: "tag",
            colorHex: "27C76F",
            sortOrder: 1,
            isArchived: false,
            ledger: ledger
        )
        let otherCategory = LedgerCategory(
            sourceIdentifier: "fixture:other",
            sourceLevel: 0,
            name: "其他账本分类",
            kind: .expense,
            systemSymbol: "tag",
            colorHex: "27C76F",
            sortOrder: 0,
            isArchived: false,
            ledger: otherLedger
        )
        for cat in [archivedParent, activeChild, otherCategory] { context.insert(cat) }
        try context.save()

        let manager = ActiveLedgerManager.shared
        let prior = manager.activeLedgerID
        manager.switchTo(ledger: ledger)
        defer {
            manager.activeLedgerID = prior
            manager.invalidateCache()
        }

        let prompt = AILedgerToolExecutor(context: context).systemPrompt()
        XCTAssertTrue(prompt.contains("已归档父类/活跃子类"))
        XCTAssertFalse(prompt.contains("其他账本分类"))
    }

    func testPerformanceBaselines() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = try makeStore(at: directory.appendingPathComponent("dataset.store"))
        let context = store.mainContext
        let data = try LedgerPerformanceFixture.populate(in: context)
        defer { for id in data.refundIDs { try? TransactionMetadataStore.delete(for: id) } }
        let entries = try context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.occurredAt, order: .reverse)]))
        let ledger = try XCTUnwrap(data.ledgers.first)
        let month = LedgerPerformanceFixture.month
        let monthEnd = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 1, to: month))
        let monthEntries = entries.filter {
            $0.occurredAt >= month && $0.occurredAt < monthEnd
                && LedgerScope.contains($0, ledgerID: ledger.id, includesLegacyEntries: true)
        }
        XCTAssertEqual(entries.count, LedgerPerformanceFixture.entryCount)
        XCTAssertEqual(monthEntries.count, LedgerPerformanceFixture.monthEntryCount)
        XCTAssertEqual(data.ledgers.count, 3)
        XCTAssertEqual(data.accounts.count, LedgerPerformanceFixture.accountCount)
        XCTAssertEqual(Set(data.accounts.map(\.group)), Set(AccountGroup.allCases))
        XCTAssertEqual(Set(data.accounts.map(\.currencyCode)), ["CNY", "USD", "HKD"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerCategory>()), 486)
        XCTAssertGreaterThan(data.busyAccount.postings.count, 2_000)

        let monthDescription = "\(monthEntries.count) confirmed entries"
        try measureBaseline("MonthProjection", dataset: monthDescription) {
            LedgerMonthProjection(entries: monthEntries)
        } verify: {
            XCTAssertEqual($0.dayGroups.reduce(0) { $0 + $1.entries.count }, monthEntries.count)
        }
        try measureBaseline("MonthSummary", dataset: monthDescription) {
            LedgerMath.monthSummary(entries: monthEntries, containing: month)
        } verify: {
            XCTAssertGreaterThan($0.expenseMinor, 0)
            XCTAssertGreaterThan($0.incomeMinor, 0)
        }
        for (query, expected) in [("ALPHA", 72), ("no synthetic match", 0)] {
            let matchType = expected > 0 ? "hit" : "miss"
            try measureBaseline("MonthSearch.\(matchType)", dataset: monthDescription) {
                LedgerMonthSearch.matches(in: monthEntries, searchText: query)
            } verify: {
                XCTAssertEqual($0.count, expected)
            }
        }
        let searchCache = LedgerMonthSearchCache()
        _ = searchCache.matches(in: monthEntries, searchText: "ALPHA")
        for (query, expected) in [("ALPHA", 72), ("no synthetic match", 0)] {
            let matchType = expected > 0 ? "hit" : "miss"
            try measureBaseline("MonthSearchCached.\(matchType)", dataset: monthDescription) {
                searchCache.matches(in: monthEntries, searchText: query)
            } verify: {
                XCTAssertEqual($0.count, expected)
            }
        }
        try measureBaseline("LedgerVisibleCounts", dataset: "3 ledgers × \(entries.count) entries, cross-ledger transfers") {
            LedgerScope.visibleEntryCounts(entries: entries, ledgers: data.ledgers)
        } verify: {
            XCTAssertGreaterThan($0.values.reduce(0, +), entries.count)
        }
        let catalog = TransactionCatalog()
        try measureBaseline("CatalogRefresh", dataset: "3 ledgers, 40 accounts, 486 categories") {
            catalog.refresh(from: context)
        } verify: { _ in
            XCTAssertEqual(catalog.accounts.count, data.accounts.count)
            XCTAssertEqual(catalog.roots(kind: .expense, ledgerID: ledger.id).count, 14)
        }
        let busyAccountID = data.busyAccount.id
        let originalBusyBalance = data.busyAccount.currentBalanceMinor ?? data.busyAccount.openingBalanceMinor
        var balanceToggle: Int64 = 1
        defer {
            data.busyAccount.currentBalanceMinor = originalBusyBalance
            try? context.save()
        }
        try measureBaseline("CatalogRefreshAccountBalances", dataset: "1 affected account out of 40", prepare: {
            balanceToggle = -balanceToggle
            data.busyAccount.currentBalanceMinor = originalBusyBalance + balanceToggle
        }) {
            catalog.refreshAccountBalances(affectedIDs: [busyAccountID], in: context)
        } verify: { _ in
            XCTAssertEqual(catalog.accounts.first { $0.id == busyAccountID }?.balanceMinor, originalBusyBalance + balanceToggle)
        }
        data.busyAccount.currentBalanceMinor = originalBusyBalance
        try context.save()

        var busyPostingDescriptor = FetchDescriptor<Posting>(
            predicate: #Predicate<Posting> { posting in
                posting.accountIdentifier == busyAccountID && posting.entryStatusRaw == "confirmed"
            },
            sortBy: [SortDescriptor(\Posting.createdAt, order: .reverse)]
        )
        busyPostingDescriptor.fetchLimit = 500
        busyPostingDescriptor.relationshipKeyPathsForPrefetching = [\Posting.entry]
        let busyPostings500 = try context.fetch(busyPostingDescriptor)
        XCTAssertEqual(busyPostings500.count, 500)
        var detailItemCache: [UUID: AccountPostingItem] = [:]
        try measureBaseline("AccountDetailUpdateSections500", dataset: "500 confirmed postings, cold cache", prepare: {
            detailItemCache = [:]
        }) {
            AccountPostingsSectionBuilder.build(
                postings: busyPostings500,
                currentBalanceMinor: originalBusyBalance,
                currencyCode: data.busyAccount.currencyCode,
                itemCache: &detailItemCache,
                in: context
            )
        } verify: { sections in
            let total = sections.flatMap(\.daySections).reduce(0) { $0 + $1.items.count }
            XCTAssertEqual(total, 500)
        }
        try measureBaseline("AccountIconLookupBatch", dataset: "40 accounts × 10 passes") {
            (0..<10).flatMap { _ in data.accounts.map { LedgerAccountIconResolver.assetName(for: $0) } }
        } verify: {
            XCTAssertEqual($0.compactMap { $0 }.count, 400)
        }

        let activeManager = ActiveLedgerManager.shared
        let priorLedgerID = activeManager.activeLedgerID
        activeManager.switchTo(ledger: ledger)
        defer {
            activeManager.activeLedgerID = priorLedgerID
            activeManager.invalidateCache()
        }
        let ai = AILedgerToolExecutor(context: context)
        try measureBaseline("AIQueryTransactions", dataset: "\(entries.count) entries, first 20 results") {
            ai.execute(name: "query_transactions", argumentsJSON: #"{"limit":20}"#)
        } verify: { result in
            let response = try JSONSerialization.jsonObject(with: Data(result.payloadJSON.utf8)) as? [String: Any]
            XCTAssertEqual(response?["returned"] as? Int, 20)
        }
        try measureBaseline("AISystemPrompt", dataset: "3 ledgers, 40 accounts, 486 categories") {
            ai.systemPrompt()
        } verify: {
            XCTAssertTrue($0.contains(data.busyAccount.name))
        }

        let saveStore = try makeStore(at: directory.appendingPathComponent("writes.store"))
        let saveContext = saveStore.mainContext
        let sparseAccount = makeAccount(in: saveContext)
        try saveContext.save()
        var metadata = TransactionMetadata()
        metadata.isReimbursable = true
        metadata.reimbursementNote = "Synthetic reimbursement"
        for (label, details) in [("EmptyMetadata", TransactionMetadata()), ("WithMetadata", metadata)] {
            let draft = expense(on: sparseAccount)
            try measureBaseline("TransactionSave\(label)", dataset: "one expense, account starts with 0 postings") {
                try TransactionWriter.save(draft: draft, metadata: details, in: saveContext)
            } verify: { entry in
                XCTAssertEqual(TransactionMetadataStore.load(for: entry), details)
                try TransactionWriter.delete(entry, in: saveContext)
            }
        }
        let busyDraft = expense(on: data.busyAccount)
        let startingPostings = data.busyAccount.postings.count
        try measureBaseline("TransactionSaveBusyAccount2000Postings", dataset: "one expense, account starts with \(startingPostings) postings") {
            try TransactionWriter.save(draft: busyDraft, metadata: TransactionMetadata(), in: context)
        } verify: { entry in
            XCTAssertEqual(data.busyAccount.postings.count, startingPostings + 1)
            try TransactionWriter.delete(entry, in: context)
        }

        let recurringStart = recurringDate(day: 1)
        let recurringEnd = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 5, to: recurringDate(day: 16)))
        var recurringStore = try makeStore()
        try measureBaseline("RecurringCatchUp", dataset: "8 automatic monthly rules × 6 due dates", prepare: {
            recurringStore = try makeStore()
            let account = makeAccount(in: recurringStore.mainContext)
            for number in 1...8 {
                recurringStore.mainContext.insert(RecurringRule(
                    name: "合成周期规则 \(number)", amountMinor: 600, categoryName: "合成类别", accountName: account.name,
                    accountID: account.id, frequency: .monthly, startDate: recurringStart,
                    notificationEnabled: false, ledger: account.ledger
                ))
            }
            try recurringStore.mainContext.save()
        }) {
            try RecurringRuleEngine.catchUp(in: recurringStore.mainContext, now: recurringEnd)
        } verify: {
            XCTAssertEqual($0, 48)
        }
    }

    private func measureBaseline<Value>(
        _ metric: String, dataset: String, prepare: () throws -> Void = {},
        operation: () throws -> Value, verify: (Value) throws -> Void
    ) throws {
        let runs = 20
        var milliseconds: [Double] = []
        for run in 0...runs {
            try prepare()
            let start = DispatchTime.now().uptimeNanoseconds
            let result = try operation()
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            if run > 0 { milliseconds.append(Double(elapsed) / 1_000_000) }
            try verify(result)
        }
        milliseconds.sort()
        let median = (milliseconds[runs / 2 - 1] + milliseconds[runs / 2]) / 2
        let p95 = milliseconds[Int(ceil(Double(runs) * 0.95)) - 1]
        let locale = Locale(identifier: "en_US_POSIX")
        let medianText = String(format: "%.3f", locale: locale, median)
        let p95Text = String(format: "%.3f", locale: locale, p95)
        print("[PERF_BASELINE] \(metric) | dataset=\(dataset) | runs=\(runs) | median_ms=\(medianText) | p95_ms=\(p95Text)")
    }
}
