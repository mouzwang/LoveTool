import SwiftData
import XCTest
@testable import LedgerReplica

@MainActor
final class BootstrapPrivacyTests: XCTestCase {
    func testRepeatedStartupPreservesUserDefinedLedgerRelationshipsAndBalances() async throws {
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let ledgerA = Ledger(name: "合成账本甲", currencyCode: "CNY")
        let ledgerB = Ledger(name: "合成账本乙", currencyCode: "CNY")
        let source = Account(name: "合成信用账户", kind: .creditCard, typeName: "信用卡", systemSymbol: "creditcard", colorHex: "FF0000", openingBalanceMinor: -10_000, ledger: ledgerA)
        let destination = Account(name: "合成投资账户", kind: .investment, typeName: "投资账户", systemSymbol: "chart.line.uptrend.xyaxis", colorHex: "00FF00", openingBalanceMinor: 20_000, ledger: ledgerB)
        context.insert(ledgerA); context.insert(ledgerB)
        context.insert(source); context.insert(destination)
        let entry = try TransactionWriter.save(draft: TransactionDraft(kind: .transfer, amountMinor: 500, categoryName: "账户转账", categorySourceIdentifier: nil, note: "合成测试", occurredAt: .now, sourceAccount: source, destinationAccount: destination, ledger: ledgerA), in: context)
        let entryID = entry.id
        let postingIDs = Set(entry.postings.map(\.id))
        let sourceID = source.id, destinationID = destination.id
        let ledgerAID = ledgerA.id, ledgerBID = ledgerB.id
        try context.save()
        // Never inspect a developer's pending archive when exercising startup.
        await AppBootstrapper.prepare(in: container, importPendingArchives: false)
        await AppBootstrapper.prepare(in: container, importPendingArchives: false)
        let fresh = ModelContext(container)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Ledger>()), 2)
        let accounts = try fresh.fetch(FetchDescriptor<Account>())
        let persistedSource = try XCTUnwrap(accounts.first { $0.id == sourceID })
        let persistedDestination = try XCTUnwrap(accounts.first { $0.id == destinationID })
        XCTAssertEqual(persistedSource.ledger?.id, ledgerAID)
        XCTAssertEqual(persistedDestination.ledger?.id, ledgerBID)
        XCTAssertEqual(persistedSource.openingBalanceMinor, -10_000)
        XCTAssertEqual(persistedDestination.openingBalanceMinor, 20_000)
        XCTAssertEqual(persistedSource.currentBalanceMinor, -10_500)
        XCTAssertEqual(persistedDestination.currentBalanceMinor, 20_500)
        let entries = try fresh.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.id, entryID)
        XCTAssertEqual(entries.first?.ledger?.id, ledgerAID)
        XCTAssertEqual(Set(entries.flatMap(\.postings).map(\.id)), postingIDs)
        XCTAssertTrue(LedgerScope.contains(try XCTUnwrap(entries.first), ledgerID: ledgerBID))
    }

    func testIconResolutionUsesPublicTypeOrPersistedIconForArbitraryNames() {
        XCTAssertEqual(LedgerAccountIconResolver.assetName(name: "合成账户甲", typeName: "支付宝", systemSymbol: "iphone"), "account-type-alipay")
        XCTAssertEqual(LedgerAccountIconResolver.assetName(name: "合成账户乙", typeName: "自定义", systemSymbol: "account-type-cash-wallet"), "account-type-cash-wallet")
        XCTAssertNil(LedgerAccountIconResolver.assetName(name: "合成账户丙", typeName: "自定义", systemSymbol: "star"))
        XCTAssertEqual(AccountGroup.recommended(name: "合成账户", typeName: "信用卡"), .credit)
        XCTAssertEqual(AccountGroup.recommended(name: "合成账户", typeName: "投资账户"), .investment)
    }
}
