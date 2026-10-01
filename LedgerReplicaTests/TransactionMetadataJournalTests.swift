import SwiftData
import UIKit
import XCTest
@testable import LedgerReplica

@MainActor
final class TransactionMetadataJournalTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var ids: [UUID] = []

    override func setUpWithError() throws {
        container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        context = container.mainContext
        context.autosaveEnabled = false
    }

    override func tearDownWithError() throws {
        for id in ids {
            try? TransactionMetadataJournal.recover(entryID: id, in: context)
            try? TransactionMetadataStore.delete(for: id)
        }
        context = nil
        container = nil
    }

    private func entry() throws -> LedgerEntry {
        let ledger = Ledger(name: "元数据测试", currencyCode: "CNY")
        let account = Account(name: "现金", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "333333", openingBalanceMinor: 10_000, ledger: ledger)
        context.insert(ledger); context.insert(account)
        let entry = try TransactionWriter.save(draft: TransactionDraft(kind: .expense, amountMinor: 1000, categoryName: "餐饮", categorySourceIdentifier: nil, note: "", occurredAt: .now, sourceAccount: account, destinationAccount: nil, ledger: ledger), in: context)
        ids.append(entry.id)
        return entry
    }

    func testRecoveryCompletesMetadataAfterDatabaseCommitAndIsIdempotent() throws {
        let entry = try entry()
        let expected = entry.updatedAt.addingTimeInterval(1)
        var metadata = TransactionMetadata()
        metadata.tags = ["恢复标签"]
        metadata.isReimbursable = true
        _ = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: expected, metadata: metadata)
        entry.updatedAt = expected
        try context.save()
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), metadata)
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        XCTAssertEqual(TransactionMetadataStore.loadStored(for: entry.id), metadata)
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(entry.postings.first?.account?.currentBalanceMinor, 9_000)
    }

    func testCommittedIntentSurvivesMaterializationFailureAndLaterDatabaseUpdate() throws {
        let entry = try entry()
        var metadata = TransactionMetadata()
        metadata.tags = ["持久化待恢复"]
        let record = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: entry.updatedAt, metadata: metadata)
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LedgerMetadata/Records/\(entry.id.uuidString).json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Simulates a file-system failure after a successful database commit.
        TransactionMetadataJournal.finishCommitted(record)
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), metadata)
        entry.updatedAt = entry.updatedAt.addingTimeInterval(1)
        entry.note = "后续数据库更新"
        try context.save()
        try FileManager.default.removeItem(at: directory)
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        XCTAssertEqual(TransactionMetadataStore.loadStored(for: entry.id), metadata)
        XCTAssertEqual(entry.note, "后续数据库更新")
    }

    func testUncommittedEditKeepsPreviousMetadataAndRemovesOnlyCopiedAttachment() throws {
        let entry = try entry()
        var previous = TransactionMetadata()
        previous.tags = ["原标签"]
        _ = try TransactionMetadataStore.save(previous, for: entry.id)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { renderer in
            UIColor.red.setFill(); renderer.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let temporary = try TransactionMetadataStore.stageImage(XCTUnwrap(image.pngData()))
        defer { TransactionMetadataStore.removeImage(at: temporary) }
        var replacement = TransactionMetadata()
        replacement.tags = ["不应提交"]
        replacement.imagePaths = [temporary]
        let intent = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: entry.updatedAt.addingTimeInterval(1), metadata: replacement)
        let copy = try XCTUnwrap(intent.copiedImagePaths.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(TransactionMetadataStore.imageURL(for: copy)).path))
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), previous)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(TransactionMetadataStore.imageURL(for: copy)).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(TransactionMetadataStore.imageURL(for: temporary)).path))
    }

    func testDeleteIntentOnlyRemovesMetadataAfterEntryDeletionCommits() throws {
        let entry = try entry()
        var metadata = TransactionMetadata()
        metadata.tags = ["保留"]
        _ = try TransactionMetadataStore.save(metadata, for: entry.id)
        _ = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: nil, metadata: nil)
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), metadata)
        _ = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: nil, metadata: nil)
        let id = entry.id
        context.delete(entry)
        try context.save()
        try TransactionMetadataJournal.recover(entryID: id, in: context)
        XCTAssertNil(TransactionMetadataStore.load(for: id))
    }

    func testAttachmentFailureRollsBackEntryBalanceAndChangeEvent() throws {
        let existing = try entry()
        let account = try XCTUnwrap(existing.postings.first?.account)
        let eventsBefore = try context.fetchCount(FetchDescriptor<ChangeEvent>())
        var metadata = TransactionMetadata()
        metadata.imagePaths = ["Temporary/missing-\(UUID()).jpg"]
        XCTAssertThrowsError(try TransactionWriter.save(draft: TransactionDraft(kind: .expense, amountMinor: 2000, categoryName: "购物", categorySourceIdentifier: nil, note: "失败", occurredAt: .now, sourceAccount: account, destinationAccount: nil, ledger: account.ledger), metadata: metadata, in: context))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ChangeEvent>()), eventsBefore)
    }

    func testDatabaseFailureRestoresEditedEntryBalanceMetadataAndDoesNotBroadcast() throws {
        let entry = try entry()
        let account = try XCTUnwrap(entry.postings.first?.account)
        let oldUpdatedAt = entry.updatedAt
        let originalPosting = try XCTUnwrap(entry.postings.first).id
        var previous = TransactionMetadata()
        previous.tags = ["原标签"]
        _ = try TransactionMetadataStore.save(previous, for: entry.id)
        var replacement = TransactionMetadata()
        replacement.tags = ["失败标签"]
        let oldHandlers = ChangeJournal.localHandlers
        defer { ChangeJournal.localHandlers = oldHandlers }
        var broadcasts = 0
        ChangeJournal.localHandlers = [{ _ in broadcasts += 1 }]
        let failedPersistence: (ModelContext) throws -> Void = { _ in throw NSError(domain: "DiskFull", code: 1) }
        XCTAssertThrowsError(try TransactionWriter.save(draft: TransactionDraft(kind: .expense, amountMinor: 2500, categoryName: "购物", categorySourceIdentifier: nil, note: "失败编辑", occurredAt: entry.occurredAt, sourceAccount: account, destinationAccount: nil, ledger: account.ledger), editing: entry, metadata: replacement, in: context, persist: failedPersistence))
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
        XCTAssertEqual(entry.amountMinor, 1000)
        XCTAssertEqual(entry.note, "")
        XCTAssertEqual(entry.updatedAt, oldUpdatedAt)
        XCTAssertEqual(entry.postings.first?.id, originalPosting)
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), previous)
        XCTAssertEqual(broadcasts, 0)
        XCTAssertThrowsError(try TransactionWriter.save(draft: TransactionDraft(kind: .expense, amountMinor: 3000, categoryName: "购物", categorySourceIdentifier: nil, note: "失败新建", occurredAt: .now, sourceAccount: account, destinationAccount: nil, ledger: account.ledger), metadata: replacement, in: context, persist: failedPersistence))
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Posting>()), 1)
        XCTAssertThrowsError(try TransactionWriter.delete(entry, in: context, persist: failedPersistence))
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), previous)
        XCTAssertEqual(broadcasts, 0)
        XCTAssertThrowsError(try TransactionWriter.hide(entry, in: context, persist: failedPersistence))
        XCTAssertEqual(entry.status, .confirmed)
        XCTAssertEqual(entry.postings.first?.entryStatusRaw, EntryStatus.confirmed.rawValue)
        XCTAssertEqual(account.currentBalanceMinor, 9_000)
        XCTAssertEqual(broadcasts, 0)
        try context.save()
    }

    func testWriterSavesAndDeletesMetadataWithLedgerEntry() throws {
        let entry = try entry()
        let account = try XCTUnwrap(entry.postings.first?.account)
        var metadata = TransactionMetadata()
        metadata.tags = ["编辑标签"]
        _ = try TransactionWriter.save(draft: TransactionDraft(kind: .expense, amountMinor: 1200, categoryName: "餐饮", categorySourceIdentifier: nil, note: "编辑", occurredAt: entry.occurredAt, sourceAccount: account, destinationAccount: nil, ledger: account.ledger), editing: entry, metadata: metadata, in: context)
        XCTAssertEqual(TransactionMetadataStore.load(for: entry), metadata)
        XCTAssertEqual(account.currentBalanceMinor, 8_800)
        try TransactionWriter.delete(entry, in: context)
        XCTAssertNil(TransactionMetadataStore.load(for: ids[0]))
        XCTAssertEqual(account.currentBalanceMinor, 10_000)
    }
}
