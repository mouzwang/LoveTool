import Foundation
import SwiftData

enum ChangeJournal {
    private static let handlersLock = NSLock()
    private static var _localHandlers: [(ChangeEnvelope) -> Void] = []

    static var localHandlers: [(ChangeEnvelope) -> Void] {
        get {
            handlersLock.lock()
            defer { handlersLock.unlock() }
            return _localHandlers
        }
        set {
            handlersLock.lock()
            defer { handlersLock.unlock() }
            _localHandlers = newValue
        }
    }

    static func addLocalHandler(_ handler: @escaping (ChangeEnvelope) -> Void) {
        handlersLock.lock()
        defer { handlersLock.unlock() }
        _localHandlers.append(handler)
    }

    static func notifyLocalHandlers(_ envelope: ChangeEnvelope) {
        let handlers: [(ChangeEnvelope) -> Void]
        handlersLock.lock()
        handlers = _localHandlers
        handlersLock.unlock()
        for handler in handlers {
            handler(envelope)
        }
    }

    @discardableResult
    static func recordEntry(_ entry: LedgerEntry, op: SyncOp, in context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id, notify: Bool = true) throws -> ChangeEnvelope {
        let payload: Data
        if op == .delete {
            payload = Data()
        } else {
            payload = try SyncJSON.encode(snapshot(for: entry))
        }
        return try append(
            entityType: .entry,
            entityID: entry.id,
            op: op,
            payload: payload,
            in: context,
            deviceID: deviceID,
            notify: notify
        )
    }

    @discardableResult
    static func recordAccount(_ account: Account, op: SyncOp, in context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id) throws -> ChangeEnvelope {
        let payload = op == .delete ? Data() : try SyncJSON.encode(snapshot(for: account))
        return try append(
            entityType: .account,
            entityID: account.id,
            op: op,
            payload: payload,
            in: context,
            deviceID: deviceID
        )
    }

    @discardableResult
    static func recordLedger(_ ledger: Ledger, op: SyncOp = .upsert, in context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id) throws -> ChangeEnvelope {
        let payload = try SyncJSON.encode(snapshot(for: ledger))
        return try append(
            entityType: .ledger,
            entityID: ledger.id,
            op: op,
            payload: payload,
            in: context,
            deviceID: deviceID
        )
    }

    @discardableResult
    static func recordCategory(_ category: LedgerCategory, op: SyncOp = .upsert, in context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id, notify: Bool = true) throws -> ChangeEnvelope {
        let payload = op == .delete ? Data() : try SyncJSON.encode(snapshot(for: category))
        return try append(
            entityType: .category,
            entityID: category.id,
            op: op,
            payload: payload,
            in: context,
            deviceID: deviceID,
            notify: notify
        )
    }

    static func saveCategories(_ categories: [LedgerCategory], deleting: [LedgerCategory] = [], in context: ModelContext) throws {
        do {
            var events = try categories.map { try recordCategory($0, in: context, notify: false) }
            for category in deleting {
                events.append(try recordCategory(category, op: .delete, in: context, notify: false))
                context.delete(category)
            }
            try context.save()
            events.forEach(notifyLocalHandlers)
        } catch {
            context.rollback()
            throw error
        }
    }

    static func snapshotExistingStore(in context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id) throws {
        for ledger in try context.fetch(FetchDescriptor<Ledger>()) {
            try recordLedger(ledger, in: context, deviceID: deviceID)
        }
        for account in try context.fetch(FetchDescriptor<Account>()) {
            try recordAccount(account, op: .upsert, in: context, deviceID: deviceID)
        }
        for category in try context.fetch(FetchDescriptor<LedgerCategory>()) {
            try recordCategory(category, in: context, deviceID: deviceID)
        }
        for entry in try context.fetch(FetchDescriptor<LedgerEntry>()) {
            try recordEntry(entry, op: .upsert, in: context, deviceID: deviceID)
        }
        try context.save()
    }

    static func backfillMissing(
        in context: ModelContext,
        deviceID: UUID = LocalDeviceIdentity.id,
        batchSize: Int = 500,
        betweenBatches: @escaping @Sendable () async -> Void = { await Task.yield() }
    ) async throws -> Int {
        struct EntityKey: Hashable {
            let typeRaw: String
            let id: UUID
        }

        var existingKeys = Set(try context.fetch(FetchDescriptor<ChangeEvent>()).map {
            EntityKey(typeRaw: $0.entityTypeRaw, id: $0.entityID)
        })
        let clockState = try clockState(in: context, deviceID: deviceID)
        var nextClock = clockState.lamport
        var insertedCount = 0
        let safeBatchSize = max(1, batchSize)

        func appendBackfill(
            entityType: SyncEntityType,
            entityID: UUID,
            payload: Data
        ) {
            nextClock += 1
            clockState.lamport = nextClock
            let envelope = ChangeEnvelope(
                eventID: UUID(),
                deviceID: deviceID,
                logicalClock: nextClock,
                createdAt: .now,
                entityType: entityType,
                entityID: entityID,
                op: .upsert,
                payload: payload
            )
            context.insert(ChangeEvent(envelope: envelope, originRaw: "local"))
            existingKeys.insert(EntityKey(typeRaw: entityType.rawValue, id: entityID))
            insertedCount += 1
        }

        func checkpoint() async throws {
            try context.save()
            PerformanceTrace.journalBackfillBatch(total: insertedCount)
            await betweenBatches()
        }

        var ledgerOffset = 0
        while true {
            var descriptor = FetchDescriptor<Ledger>(sortBy: [SortDescriptor(\.createdAt)])
            descriptor.fetchLimit = safeBatchSize
            descriptor.fetchOffset = ledgerOffset
            let models = try context.fetch(descriptor)
            if models.isEmpty { break }
            for model in models {
                let key = EntityKey(typeRaw: SyncEntityType.ledger.rawValue, id: model.id)
                guard !existingKeys.contains(key) else { continue }
                appendBackfill(entityType: .ledger, entityID: model.id, payload: try SyncJSON.encode(snapshot(for: model)))
            }
            ledgerOffset += models.count
            try await checkpoint()
        }

        var accountOffset = 0
        while true {
            var descriptor = FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)])
            descriptor.fetchLimit = safeBatchSize
            descriptor.fetchOffset = accountOffset
            let models = try context.fetch(descriptor)
            if models.isEmpty { break }
            for model in models {
                let key = EntityKey(typeRaw: SyncEntityType.account.rawValue, id: model.id)
                guard !existingKeys.contains(key) else { continue }
                appendBackfill(entityType: .account, entityID: model.id, payload: try SyncJSON.encode(snapshot(for: model)))
            }
            accountOffset += models.count
            try await checkpoint()
        }

        var categoryOffset = 0
        while true {
            var descriptor = FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)])
            descriptor.fetchLimit = safeBatchSize
            descriptor.fetchOffset = categoryOffset
            let models = try context.fetch(descriptor)
            if models.isEmpty { break }
            for model in models {
                let key = EntityKey(typeRaw: SyncEntityType.category.rawValue, id: model.id)
                guard !existingKeys.contains(key) else { continue }
                appendBackfill(entityType: .category, entityID: model.id, payload: try SyncJSON.encode(snapshot(for: model)))
            }
            categoryOffset += models.count
            try await checkpoint()
        }

        var entryOffset = 0
        while true {
            var descriptor = FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.createdAt)])
            descriptor.fetchLimit = safeBatchSize
            descriptor.fetchOffset = entryOffset
            let models = try context.fetch(descriptor)
            if models.isEmpty { break }
            for model in models {
                let key = EntityKey(typeRaw: SyncEntityType.entry.rawValue, id: model.id)
                guard !existingKeys.contains(key) else { continue }
                appendBackfill(entityType: .entry, entityID: model.id, payload: try SyncJSON.encode(snapshot(for: model)))
            }
            entryOffset += models.count
            try await checkpoint()
        }

        if context.hasChanges { try context.save() }
        return insertedCount
    }

    static func events(after clock: UInt64, in context: ModelContext) throws -> [ChangeEnvelope] {
        var descriptor = FetchDescriptor<ChangeEvent>(
            predicate: #Predicate { $0.logicalClock > clock },
            sortBy: [SortDescriptor(\ChangeEvent.logicalClock)]
        )
        return try context.fetch(descriptor).map(\.envelope)
    }

    static func highestClock(in context: ModelContext) throws -> UInt64 {
        var descriptor = FetchDescriptor<ChangeEvent>(sortBy: [SortDescriptor(\ChangeEvent.logicalClock, order: .reverse)])
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.logicalClock ?? 0
    }

    private static func append(
        entityType: SyncEntityType,
        entityID: UUID,
        op: SyncOp,
        payload: Data,
        in context: ModelContext,
        deviceID: UUID,
        notify: Bool = true
    ) throws -> ChangeEnvelope {
        let clock = try nextClock(in: context, deviceID: deviceID)
        let envelope = ChangeEnvelope(
            eventID: UUID(),
            deviceID: deviceID,
            logicalClock: clock,
            createdAt: .now,
            entityType: entityType,
            entityID: entityID,
            op: op,
            payload: payload
        )
        context.insert(ChangeEvent(envelope: envelope, originRaw: "local"))
        if notify { notifyLocalHandlers(envelope) }
        return envelope
    }

    private static func nextClock(in context: ModelContext, deviceID: UUID) throws -> UInt64 {
        let state = try clockState(in: context, deviceID: deviceID)
        state.lamport += 1
        return state.lamport
    }

    static func clockState(in context: ModelContext, deviceID: UUID) throws -> SyncClockState {
        var descriptor = FetchDescriptor<SyncClockState>(predicate: #Predicate { $0.id == "local" })
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let created = SyncClockState(deviceID: deviceID)
        context.insert(created)
        return created
    }

    static func witness(_ remoteClock: UInt64, in context: ModelContext, deviceID: UUID) throws {
        let state = try clockState(in: context, deviceID: deviceID)
        state.lamport = max(state.lamport, remoteClock)
    }

    static func snapshot(for ledger: Ledger) -> LedgerSnapshot {
        LedgerSnapshot(
            id: ledger.id,
            sourceIdentifier: ledger.sourceIdentifier,
            name: ledger.name,
            currencyCode: ledger.currencyCode,
            isArchived: ledger.isArchived,
            sortOrder: ledger.sortOrder,
            createdAt: ledger.createdAt,
            updatedAt: ledger.updatedAt
        )
    }

    static func snapshot(for account: Account) -> AccountSnapshot {
        AccountSnapshot(
            id: account.id,
            sourceIdentifier: account.sourceIdentifier,
            sourceStatus: account.sourceStatus,
            name: account.name,
            note: account.note,
            kindRaw: account.kindRaw,
            groupRaw: account.groupRaw,
            typeName: account.typeName,
            systemSymbol: account.systemSymbol,
            colorHex: account.colorHex,
            currencyCode: account.currencyCode,
            openingBalanceMinor: account.openingBalanceMinor,
            currentBalanceMinor: account.currentBalanceMinor,
            includesInNetWorth: account.includesInNetWorth,
            isSelectable: account.isSelectable,
            isArchived: account.isArchived,
            sortOrder: account.sortOrder,
            createdAt: account.createdAt,
            updatedAt: account.updatedAt,
            ledgerID: account.ledger?.id
        )
    }

    static func snapshot(for category: LedgerCategory) -> CategorySnapshot {
        CategorySnapshot(
            id: category.id,
            sourceIdentifier: category.sourceIdentifier,
            parentSourceIdentifier: category.parentSourceIdentifier,
            sourceType: category.sourceType,
            sourceLevel: category.sourceLevel,
            name: category.name,
            kindRaw: category.kindRaw,
            systemSymbol: category.systemSymbol,
            colorHex: category.colorHex,
            sortOrder: category.sortOrder,
            isArchived: category.isArchived,
            ledgerID: category.ledger?.id
        )
    }

    static func snapshot(for entry: LedgerEntry) -> EntrySnapshot {
        let accounts = Dictionary(grouping: entry.postings.compactMap(\.account), by: \.id).compactMap(\.value.first)
        return EntrySnapshot(
            id: entry.id,
            sourceIdentifier: entry.sourceIdentifier,
            sourceStatus: entry.sourceStatus,
            sourceType: entry.sourceType,
            categorySourceIdentifier: entry.categorySourceIdentifier,
            tagSourceIdentifiersJSON: entry.tagSourceIdentifiersJSON,
            kindRaw: entry.kindRaw,
            statusRaw: entry.statusRaw,
            amountMinor: entry.amountMinor,
            originalAmountMinor: entry.originalAmountMinor,
            discountMinor: entry.discountMinor,
            currencyCode: entry.currencyCode,
            categoryName: entry.categoryName,
            accountDisplayText: entry.accountDisplayText,
            note: entry.note,
            occurredAt: entry.occurredAt,
            createdAt: entry.createdAt,
            updatedAt: entry.updatedAt,
            ledgerID: entry.ledger?.id,
            postings: entry.postings.map { posting in
                PostingSnapshot(
                    id: posting.id,
                    amountMinor: posting.amountMinor,
                    currencyCode: posting.currencyCode,
                    createdAt: posting.createdAt,
                    accountID: posting.account?.id ?? posting.accountIdentifier,
                    entryStatusRaw: posting.entryStatusRaw,
                    entryKindRaw: posting.entryKindRaw,
                    entryCategoryName: posting.entryCategoryName,
                    occurredAt: posting.occurredAt
                )
            },
            accounts: accounts.map(snapshot(for:)),
            ledger: entry.ledger.map(snapshot(for:))
        )
    }
}
