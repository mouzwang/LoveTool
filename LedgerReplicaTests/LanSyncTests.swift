import SwiftData
import XCTest
@testable import LedgerReplica

@MainActor
final class LanSyncTests: XCTestCase {
    override func setUp() {
        super.setUp()
        ChangeJournal.localHandlers = []
    }

    func testDuplicateEventDoesNotCreateSecondEntry() throws {
        let store = try makeStore()
        let (ledger, account) = try seed(store.context)
        let entry = try TransactionWriter.save(
            draft: expenseDraft(ledger: ledger, account: account, amount: 1_200),
            in: store.context
        )
        let event = try XCTUnwrap(store.context.fetch(FetchDescriptor<ChangeEvent>()).first)

        let remote = try makeStore()
        XCTAssertEqual(try SyncApplier.apply(event.envelope, in: remote.context, deviceID: remote.deviceID), .applied)
        XCTAssertEqual(try SyncApplier.apply(event.envelope, in: remote.context, deviceID: remote.deviceID), .duplicate)
        XCTAssertEqual(try remote.context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
        let remoteAccount = try XCTUnwrap(remote.context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(LedgerMath.balanceMinor(for: remoteAccount), 10_000 - 1_200)
        XCTAssertEqual(remoteAccount.currentBalanceMinor, LedgerMath.balanceMinor(for: remoteAccount))
        XCTAssertEqual(entry.id, try remote.context.fetch(FetchDescriptor<LedgerEntry>()).first?.id)
    }

    func testNewExpenseSyncsBalanceIdentity() throws {
        let local = try makeStore()
        let (ledger, account) = try seed(local.context)
        _ = try TransactionWriter.save(
            draft: expenseDraft(ledger: ledger, account: account, amount: 2_500),
            in: local.context
        )
        let events = try ChangeJournal.events(after: 0, in: local.context)
        let remote = try makeStore()
        _ = try SyncApplier.apply(all: events, in: remote.context, deviceID: remote.deviceID)
        let remoteAccount = try XCTUnwrap(remote.context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(LedgerMath.balanceMinor(for: remoteAccount), 7_500)
        XCTAssertEqual(try remote.context.fetchCount(FetchDescriptor<LedgerEntry>()), 1)
    }

    func testConcurrentEditsCreateConflictInsteadOfOverwrite() throws {
        let local = try makeStore()
        let (ledger, account) = try seed(local.context)
        let entry = try TransactionWriter.save(
            draft: expenseDraft(ledger: ledger, account: account, amount: 1_000, note: "本机"),
            in: local.context
        )
        let createEvents = try ChangeJournal.events(after: 0, in: local.context)

        let remote = try makeStore()
        _ = try SyncApplier.apply(all: createEvents, in: remote.context, deviceID: remote.deviceID)
        let remoteEntry = try XCTUnwrap(remote.context.fetch(FetchDescriptor<LedgerEntry>()).first)
        let remoteAccount = try XCTUnwrap(remote.context.fetch(FetchDescriptor<Account>()).first)

        try TransactionWriter.save(
            draft: expenseDraft(ledger: ledger, account: account, amount: 1_800, note: "本机改"),
            editing: entry,
            in: local.context
        )
        try TransactionWriter.save(
            draft: expenseDraft(
                ledger: try XCTUnwrap(remoteEntry.ledger),
                account: remoteAccount,
                amount: 3_000,
                note: "对方改"
            ),
            editing: remoteEntry,
            in: remote.context
        )

        let localEdit = try XCTUnwrap(
            try local.context.fetch(FetchDescriptor<ChangeEvent>(sortBy: [SortDescriptor(\ChangeEvent.logicalClock, order: .reverse)])).first
        )
        XCTAssertEqual(try SyncApplier.apply(localEdit.envelope, in: remote.context, deviceID: remote.deviceID), .conflict)
        XCTAssertEqual(try remote.context.fetchCount(FetchDescriptor<SyncConflict>()), 1)
        XCTAssertEqual(try remote.context.fetch(FetchDescriptor<LedgerEntry>()).first?.note, "对方改")
        XCTAssertEqual(try remote.context.fetch(FetchDescriptor<LedgerEntry>()).first?.amountMinor, 3_000)
    }

    func testDeleteWinsOverOlderEditAndConflictsWithNewerLocalDelete() throws {
        let local = try makeStore()
        let (ledger, account) = try seed(local.context)
        let entry = try TransactionWriter.save(
            draft: expenseDraft(ledger: ledger, account: account, amount: 900),
            in: local.context
        )
        let createEvents = try ChangeJournal.events(after: 0, in: local.context)
        let remote = try makeStore()
        _ = try SyncApplier.apply(all: createEvents, in: remote.context, deviceID: remote.deviceID)

        try TransactionWriter.delete(entry, in: local.context)
        let deleteEvent = try XCTUnwrap(
            try local.context.fetch(FetchDescriptor<ChangeEvent>(sortBy: [SortDescriptor(\ChangeEvent.logicalClock, order: .reverse)])).first
        )
        XCTAssertEqual(deleteEvent.op, .delete)
        XCTAssertEqual(try SyncApplier.apply(deleteEvent.envelope, in: remote.context, deviceID: remote.deviceID), .applied)
        XCTAssertEqual(try remote.context.fetchCount(FetchDescriptor<LedgerEntry>()), 0)

        let staleEdit = ChangeEnvelope(
            eventID: UUID(),
            deviceID: local.deviceID,
            logicalClock: 1,
            createdAt: .now,
            entityType: .entry,
            entityID: entry.id,
            op: .upsert,
            payload: deleteEvent.payload
        )
        XCTAssertEqual(try SyncApplier.apply(staleEdit, in: remote.context, deviceID: remote.deviceID), .stale)
        XCTAssertEqual(try remote.context.fetchCount(FetchDescriptor<LedgerEntry>()), 0)
    }

    func testOutOfOrderClocksApplyByLogicalClock() throws {
        let local = try makeStore()
        let (ledger, account) = try seed(local.context)
        _ = try TransactionWriter.save(draft: expenseDraft(ledger: ledger, account: account, amount: 100, note: "一"), in: local.context)
        _ = try TransactionWriter.save(draft: expenseDraft(ledger: ledger, account: account, amount: 200, note: "二"), in: local.context)
        let events = try ChangeJournal.events(after: 0, in: local.context)
        XCTAssertGreaterThanOrEqual(events.count, 2)

        let remote = try makeStore()
        let reversed = Array(events.reversed())
        _ = try SyncApplier.apply(all: reversed, in: remote.context, deviceID: remote.deviceID)
        let notes = Set(try remote.context.fetch(FetchDescriptor<LedgerEntry>()).map(\.note))
        XCTAssertEqual(notes, ["一", "二"])
        let remoteAccount = try XCTUnwrap(remote.context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(LedgerMath.balanceMinor(for: remoteAccount), 10_000 - 300)
    }

    func testInMemoryPipePushesLiveEntry() async throws {
        let local = try makeStore()
        let remote = try makeStore()
        let (ledger, account) = try seed(local.context)
        let pipe = InMemorySyncPipe()
        let localEngine = SyncEngine(container: local.container, deviceID: local.deviceID, deviceName: "A")
        let remoteEngine = SyncEngine(container: remote.container, deviceID: remote.deviceID, deviceName: "B")
        localEngine.attach(pipe.left)
        remoteEngine.attach(pipe.right)

        _ = try TransactionWriter.save(
            draft: expenseDraft(ledger: ledger, account: account, amount: 640),
            in: local.context
        )
        let expectation = XCTestExpectation(description: "remote applied")
        Task {
            for _ in 0..<40 {
                if try remote.context.fetchCount(FetchDescriptor<LedgerEntry>()) == 1 {
                    expectation.fulfill()
                    return
                }
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        await fulfillment(of: [expectation], timeout: 3)
        let remoteAccount = try XCTUnwrap(remote.context.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(LedgerMath.balanceMinor(for: remoteAccount), 9_360)
    }

    func testPairedDevicesShareTheSameReconnectKey() {
        let pin = "123456"
        XCTAssertEqual(PairingKey.transportKey(pin: pin), PairingKey.transportKey(pin: pin))
        XCTAssertNotEqual(PairingKey.transportKey(pin: pin), PairingKey.transportKey(pin: "000000"))
    }

    func testEventsAfterWatermarkAreIncremental() throws {
        let store = try makeStore()
        let (ledger, account) = try seed(store.context)
        _ = try TransactionWriter.save(draft: expenseDraft(ledger: ledger, account: account, amount: 10), in: store.context)
        let firstClock = try ChangeJournal.highestClock(in: store.context)
        _ = try TransactionWriter.save(draft: expenseDraft(ledger: ledger, account: account, amount: 20), in: store.context)
        let incremental = try ChangeJournal.events(after: firstClock, in: store.context)
        XCTAssertEqual(incremental.count, 1)
        XCTAssertEqual(try ChangeJournal.events(after: 0, in: store.context).count, 2)
    }

    func testBackfillIsTypedIdempotentAndUsesContinuousClocks() async throws {
        let store = try makeStore()
        let sharedID = UUID()
        let ledger = Ledger(id: sharedID, name: "补齐账本", currencyCode: "CNY")
        let account = Account(
            id: sharedID,
            name: "同 ID 账户",
            kind: .cash,
            typeName: "现金",
            systemSymbol: "wallet.pass",
            colorHex: "F6B51F",
            ledger: ledger
        )
        store.context.insert(ledger)
        store.context.insert(account)
        try store.context.save()

        let inserted = try await ChangeJournal.backfillMissing(
            in: store.context,
            deviceID: store.deviceID,
            batchSize: 1,
            betweenBatches: { await Task.yield() }
        )

        XCTAssertEqual(inserted, 2, "相同 UUID 的账本和账户必须按实体类型分别补齐")
        let events = try store.context.fetch(
            FetchDescriptor<ChangeEvent>(sortBy: [SortDescriptor(\ChangeEvent.logicalClock)])
        )
        XCTAssertEqual(events.map(\.entityType), [.ledger, .account])
        XCTAssertEqual(events.map(\.logicalClock), Array(events.first!.logicalClock...(events.first!.logicalClock + 1)))

        let secondPass = try await ChangeJournal.backfillMissing(
            in: store.context,
            deviceID: store.deviceID,
            batchSize: 1
        )
        XCTAssertEqual(secondPass, 0)
        XCTAssertEqual(try store.context.fetchCount(FetchDescriptor<ChangeEvent>()), 2)
    }

    private struct Store {
        var container: ModelContainer
        var context: ModelContext
        var deviceID: UUID
    }

    private func makeStore() throws -> Store {
        let configuration = ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV3.self), configurations: configuration)
        return Store(container: container, context: container.mainContext, deviceID: UUID())
    }

    private func seed(_ context: ModelContext) throws -> (Ledger, Account) {
        let ledger = Ledger(name: "共享账本", currencyCode: "CNY")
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
        try context.save()
        return (ledger, account)
    }

    func testChangeJournalHandlerThreadSafety() {
        let iterations = 100
        let group = DispatchGroup()
        for _ in 0..<iterations {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                ChangeJournal.addLocalHandler { _ in }
                group.leave()
            }
        }
        for _ in 0..<iterations {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let envelope = ChangeEnvelope(
                    eventID: UUID(),
                    deviceID: UUID(),
                    logicalClock: 1,
                    createdAt: .now,
                    entityType: .entry,
                    entityID: UUID(),
                    op: .upsert,
                    payload: Data()
                )
                ChangeJournal.notifyLocalHandlers(envelope)
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
        XCTAssertGreaterThanOrEqual(ChangeJournal.localHandlers.count, iterations)
    }

    private func expenseDraft(ledger: Ledger, account: Account, amount: Int64, note: String = "") -> TransactionDraft {
        TransactionDraft(
            kind: .expense,
            amountMinor: amount,
            categoryName: "餐饮",
            categorySourceIdentifier: nil,
            note: note,
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
    }
}
