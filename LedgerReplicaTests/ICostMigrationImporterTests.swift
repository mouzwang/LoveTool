import SwiftData
import XCTest
@testable import LedgerReplica

@MainActor
final class ICostMigrationImporterTests: XCTestCase {
    func testArchiveImportsExactlyOnceAndReconcilesAccountBalance() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("icost-import-fixture-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let archive: [String: Any] = [
            "format": "icost-migration-v1",
            "sourceBundleIdentifier": "com.gostraight.smallAccountBook",
            "sourceRealmSHA256": "fixture-realm-sha256",
            "objectTypes": [
                objectType("ICMutipleBookModel", records: []),
                objectType("ICRecordTypeModelV2", records: [[
                    "pKey": "category-food", "title": "餐饮", "type": 0,
                    "level": 0, "index": 0
                ]]),
                objectType("ICAssetModel", records: [[
                    "pKey": "account-bank", "accountName": "日常银行卡",
                    "classifyName": "储蓄卡", "currency": "CNY",
                    "price": "87.66", "status": 0
                ]]),
                objectType("ICRecordModel", records: [[
                    "pKey": "record-lunch", "type": 0, "status": 0,
                    "price": "12.34", "currency": "CNY",
                    "accountID": "account-bank", "typePkey": "category-food",
                    "typeIconTitle": "餐饮", "remark": "午餐",
                    "timestamp": 1_780_000_000_000,
                    "modifyTp": 1_780_000_000_000
                ], [
                    "pKey": "record-lunch-history", "type": 0, "status": 2,
                    "price": "12.34", "currency": "CNY",
                    "accountID": "account-bank", "typePkey": "category-food",
                    "typeIconTitle": "餐饮", "remark": "午餐",
                    "timestamp": 1_780_000_000_000,
                    "modifyTp": 1_780_000_000_000
                ]])
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: archive, options: [.sortedKeys])
        try data.write(to: archiveURL, options: .atomic)

        XCTAssertEqual(
            try ICostMigrationImporter.importArchive(at: archiveURL, in: context),
            .imported(entries: 2, accounts: 1, categories: 1)
        )

        let accounts = try context.fetch(FetchDescriptor<Account>())
        let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let postings = try context.fetch(FetchDescriptor<Posting>())
        let receipts = try context.fetch(FetchDescriptor<ImportReceipt>())

        XCTAssertEqual(accounts.count, 1)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(postings.count, 1)
        XCTAssertEqual(entries.filter { $0.status == .confirmed }.count, 1)
        XCTAssertEqual(entries.filter { $0.status == .voided }.count, 1)
        XCTAssertEqual(receipts.first?.statusRaw, "complete")
        XCTAssertEqual(accounts.first?.openingBalanceMinor, 10_000)
        XCTAssertEqual(LedgerMath.balanceMinor(for: accounts[0], postings: postings), 8_766)

        XCTAssertEqual(
            try ICostMigrationImporter.importArchive(at: archiveURL, in: context),
            .alreadyImported
        )
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LedgerEntry>()), 2)
    }

    func testIntegrityRepairRemovesImportedHistoryPostingsWithoutChangingCurrentBalance() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV3.self), configurations: configuration)
        let context = container.mainContext
        let ledger = Ledger(name: "测试账本", currencyCode: "CNY")
        let account = Account(
            sourceIdentifier: "account-bank",
            name: "日常银行卡",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "building.columns",
            colorHex: "4C7DF0",
            openingBalanceMinor: 13_702,
            currentBalanceMinor: 8_766,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)
        for status in [0, 2, 2, 2] {
            let entry = LedgerEntry(
                sourceIdentifier: UUID().uuidString,
                sourceStatus: status,
                kind: .expense,
                status: .confirmed,
                amountMinor: 1_234,
                categoryName: "餐饮",
                ledger: ledger
            )
            context.insert(entry)
            context.insert(Posting(amountMinor: -1_234, account: account, entry: entry))
        }
        try context.save()

        let suiteName = "transaction-integrity-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try AppBootstrapper.repairTransactionIntegrityIfNeeded(in: context, defaults: defaults)

        let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let postings = try context.fetch(FetchDescriptor<Posting>())
        XCTAssertEqual(entries.filter { $0.status == .confirmed }.count, 1)
        XCTAssertEqual(entries.filter { $0.status == .voided }.count, 3)
        XCTAssertEqual(postings.count, 1)
        XCTAssertEqual(account.currentBalanceMinor, 8_766)
        XCTAssertEqual(account.openingBalanceMinor, 10_000)
        XCTAssertEqual(postings.first?.accountIdentifier, account.id)
        XCTAssertEqual(postings.first?.entryStatusRaw, EntryStatus.confirmed.rawValue)
    }

    func testStatusOneAccountRemainsVisibleButIsExcludedFromNetWorth() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: LedgerSchemaV3.self),
            configurations: configuration
        )
        let context = container.mainContext
        let archiveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("icost-status-fixture-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let archive: [String: Any] = [
            "format": "icost-migration-v1",
            "sourceBundleIdentifier": "com.gostraight.smallAccountBook",
            "sourceRealmSHA256": "status-fixture-realm-sha256",
            "objectTypes": [
                objectType("ICMutipleBookModel", records: []),
                objectType("ICRecordTypeModelV2", records: []),
                objectType("ICAssetModel", records: [[
                    "pKey": "account-excluded", "accountName": "不计入资产账户",
                    "classifyName": "其他资产", "currency": "CNY",
                    "price": "100.00", "status": 1, "isArchieve": false
                ]]),
                objectType("ICRecordModel", records: [])
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: archive, options: [.sortedKeys])
        try data.write(to: archiveURL, options: .atomic)

        _ = try ICostMigrationImporter.importArchive(at: archiveURL, in: context)

        let account = try XCTUnwrap(context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertFalse(account.isArchived)
        XCTAssertFalse(account.includesInNetWorth)
        XCTAssertTrue(account.isSelectable)
    }

    private func objectType(_ name: String, records: [[String: Any]]) -> [String: Any] {
        ["name": name, "records": records]
    }
}
