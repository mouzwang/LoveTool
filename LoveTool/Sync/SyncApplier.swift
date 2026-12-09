import Foundation
import SwiftData

enum SyncApplier {
    @discardableResult
    static func apply(
        _ envelope: ChangeEnvelope,
        in context: ModelContext,
        deviceID: UUID = LocalDeviceIdentity.id,
        persist: Bool = true
    ) throws -> SyncApplyResult {
        if try event(envelope.eventID, in: context) != nil {
            return .duplicate
        }

        try ChangeJournal.witness(envelope.logicalClock, in: context, deviceID: deviceID)

        let latest = try latestEvent(for: envelope.entityID, in: context)
        if let latest, latest.eventID != envelope.eventID {
            if latest.logicalClock > envelope.logicalClock {
                context.insert(ChangeEvent(envelope: envelope, originRaw: "remote"))
                if persist { try context.save() }
                return .stale
            }
            if latest.logicalClock == envelope.logicalClock {
                try recordConflict(local: latest, remote: envelope, in: context)
                context.insert(ChangeEvent(envelope: envelope, originRaw: "remote"))
                if persist { try context.save() }
                return .conflict
            }
            if latest.op == .delete && envelope.op == .upsert {
                try recordConflict(local: latest, remote: envelope, in: context)
                context.insert(ChangeEvent(envelope: envelope, originRaw: "remote"))
                if persist { try context.save() }
                return .conflict
            }
        }

        switch envelope.op {
        case .delete:
            try applyDelete(envelope, in: context)
        case .upsert:
            try applyUpsert(envelope, in: context)
        }

        context.insert(ChangeEvent(envelope: envelope, originRaw: "remote"))
        if persist { try context.save() }
        return .applied
    }

    static func apply(all envelopes: [ChangeEnvelope], in context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id, persistEach: Bool = true) throws -> [SyncApplyResult] {
        let ordered = envelopes.sorted {
            if $0.logicalClock == $1.logicalClock { return $0.createdAt < $1.createdAt }
            return $0.logicalClock < $1.logicalClock
        }
        var results: [SyncApplyResult] = []
        for envelope in ordered {
            results.append(try apply(envelope, in: context, deviceID: deviceID, persist: persistEach))
        }
        if !persistEach { try context.save() }
        return results
    }

    private static func applyUpsert(_ envelope: ChangeEnvelope, in context: ModelContext) throws {
        switch envelope.entityType {
        case .ledger:
            try upsertLedger(SyncJSON.decode(LedgerSnapshot.self, from: envelope.payload), in: context)
        case .account:
            try upsertAccount(SyncJSON.decode(AccountSnapshot.self, from: envelope.payload), in: context)
        case .category:
            try upsertCategory(SyncJSON.decode(CategorySnapshot.self, from: envelope.payload), in: context)
        case .entry:
            try upsertEntry(SyncJSON.decode(EntrySnapshot.self, from: envelope.payload), in: context)
        }
    }

    private static func applyDelete(_ envelope: ChangeEnvelope, in context: ModelContext) throws {
        switch envelope.entityType {
        case .entry:
            if let entry = try model(LedgerEntry.self, id: envelope.entityID, in: context) {
                let accounts = entry.postings.compactMap(\.account)
                context.delete(entry)
                try reconcileBalances(accounts, in: context)
            }
        case .account:
            if let account = try model(Account.self, id: envelope.entityID, in: context) {
                context.delete(account)
            }
        case .category:
            if let category = try model(LedgerCategory.self, id: envelope.entityID, in: context) {
                context.delete(category)
            }
        case .ledger:
            break
        }
    }

    private static func upsertLedger(_ snapshot: LedgerSnapshot, in context: ModelContext) throws {
        let ledger = try model(Ledger.self, id: snapshot.id, in: context) ?? {
            let created = Ledger(
                id: snapshot.id,
                sourceIdentifier: snapshot.sourceIdentifier,
                name: snapshot.name,
                currencyCode: snapshot.currencyCode,
                isArchived: snapshot.isArchived,
                sortOrder: snapshot.sortOrder,
                createdAt: snapshot.createdAt,
                updatedAt: snapshot.updatedAt
            )
            context.insert(created)
            return created
        }()
        ledger.sourceIdentifier = snapshot.sourceIdentifier
        ledger.name = snapshot.name
        ledger.currencyCode = snapshot.currencyCode
        ledger.isArchived = snapshot.isArchived
        ledger.sortOrder = snapshot.sortOrder
        ledger.createdAt = snapshot.createdAt
        ledger.updatedAt = snapshot.updatedAt
    }

    private static func upsertAccount(_ snapshot: AccountSnapshot, in context: ModelContext) throws {
        if let ledgerID = snapshot.ledgerID, try model(Ledger.self, id: ledgerID, in: context) == nil {
            throw SyncApplyError.missingLedger
        }
        let account = try model(Account.self, id: snapshot.id, in: context) ?? {
            let created = Account(
                id: snapshot.id,
                sourceIdentifier: snapshot.sourceIdentifier,
                sourceStatus: snapshot.sourceStatus,
                name: snapshot.name,
                note: snapshot.note,
                kind: AccountKind(rawValue: snapshot.kindRaw) ?? .custom,
                group: snapshot.groupRaw.flatMap(AccountGroup.init(rawValue:)),
                typeName: snapshot.typeName,
                systemSymbol: snapshot.systemSymbol,
                colorHex: snapshot.colorHex,
                currencyCode: snapshot.currencyCode,
                openingBalanceMinor: snapshot.openingBalanceMinor,
                currentBalanceMinor: snapshot.currentBalanceMinor,
                includesInNetWorth: snapshot.includesInNetWorth,
                isSelectable: snapshot.isSelectable,
                isArchived: snapshot.isArchived,
                sortOrder: snapshot.sortOrder,
                createdAt: snapshot.createdAt,
                updatedAt: snapshot.updatedAt
            )
            context.insert(created)
            return created
        }()
        account.sourceIdentifier = snapshot.sourceIdentifier
        account.sourceStatus = snapshot.sourceStatus
        account.name = snapshot.name
        account.note = snapshot.note
        account.kindRaw = snapshot.kindRaw
        account.groupRaw = snapshot.groupRaw
        account.typeName = snapshot.typeName
        account.systemSymbol = snapshot.systemSymbol
        account.colorHex = snapshot.colorHex
        account.currencyCode = snapshot.currencyCode
        account.openingBalanceMinor = snapshot.openingBalanceMinor
        account.includesInNetWorth = snapshot.includesInNetWorth
        account.isSelectable = snapshot.isSelectable
        account.isArchived = snapshot.isArchived
        account.sortOrder = snapshot.sortOrder
        account.createdAt = snapshot.createdAt
        account.updatedAt = snapshot.updatedAt
        if let ledgerID = snapshot.ledgerID {
            account.ledger = try model(Ledger.self, id: ledgerID, in: context)
        }
        account.currentBalanceMinor = LedgerMath.balanceMinor(for: account)
    }

    private static func upsertCategory(_ snapshot: CategorySnapshot, in context: ModelContext) throws {
        let category = try model(LedgerCategory.self, id: snapshot.id, in: context) ?? {
            let created = LedgerCategory(
                id: snapshot.id,
                sourceIdentifier: snapshot.sourceIdentifier,
                parentSourceIdentifier: snapshot.parentSourceIdentifier,
                sourceType: snapshot.sourceType,
                sourceLevel: snapshot.sourceLevel,
                name: snapshot.name,
                kind: EntryKind(rawValue: snapshot.kindRaw) ?? .expense,
                systemSymbol: snapshot.systemSymbol,
                colorHex: snapshot.colorHex,
                sortOrder: snapshot.sortOrder,
                isArchived: snapshot.isArchived
            )
            context.insert(created)
            return created
        }()
        category.sourceIdentifier = snapshot.sourceIdentifier
        category.parentSourceIdentifier = snapshot.parentSourceIdentifier
        category.sourceType = snapshot.sourceType
        category.sourceLevel = snapshot.sourceLevel
        category.name = snapshot.name
        category.kindRaw = snapshot.kindRaw
        category.systemSymbol = snapshot.systemSymbol
        category.colorHex = snapshot.colorHex
        category.sortOrder = snapshot.sortOrder
        category.isArchived = snapshot.isArchived
        if let ledgerID = snapshot.ledgerID {
            category.ledger = try model(Ledger.self, id: ledgerID, in: context)
        }
    }

    private static func upsertEntry(_ snapshot: EntrySnapshot, in context: ModelContext) throws {
        if let ledger = snapshot.ledger {
            try upsertLedger(ledger, in: context)
        }
        for account in snapshot.accounts {
            try upsertAccount(account, in: context)
        }

        let entry = try model(LedgerEntry.self, id: snapshot.id, in: context) ?? {
            let created = LedgerEntry(
                id: snapshot.id,
                sourceIdentifier: snapshot.sourceIdentifier,
                sourceStatus: snapshot.sourceStatus,
                sourceType: snapshot.sourceType,
                categorySourceIdentifier: snapshot.categorySourceIdentifier,
                tagSourceIdentifiersJSON: snapshot.tagSourceIdentifiersJSON,
                kind: EntryKind(rawValue: snapshot.kindRaw) ?? .expense,
                status: EntryStatus(rawValue: snapshot.statusRaw) ?? .confirmed,
                amountMinor: snapshot.amountMinor,
                originalAmountMinor: snapshot.originalAmountMinor,
                discountMinor: snapshot.discountMinor,
                currencyCode: snapshot.currencyCode,
                categoryName: snapshot.categoryName,
                accountDisplayText: snapshot.accountDisplayText,
                note: snapshot.note,
                occurredAt: snapshot.occurredAt,
                createdAt: snapshot.createdAt,
                updatedAt: snapshot.updatedAt
            )
            context.insert(created)
            return created
        }()
        entry.sourceIdentifier = snapshot.sourceIdentifier
        entry.sourceStatus = snapshot.sourceStatus
        entry.sourceType = snapshot.sourceType
        entry.categorySourceIdentifier = snapshot.categorySourceIdentifier
        entry.tagSourceIdentifiersJSON = snapshot.tagSourceIdentifiersJSON
        entry.kindRaw = snapshot.kindRaw
        entry.statusRaw = snapshot.statusRaw
        entry.amountMinor = snapshot.amountMinor
        entry.originalAmountMinor = snapshot.originalAmountMinor
        entry.discountMinor = snapshot.discountMinor
        entry.currencyCode = snapshot.currencyCode
        entry.categoryName = snapshot.categoryName
        entry.accountDisplayText = snapshot.accountDisplayText
        entry.note = snapshot.note
        entry.occurredAt = snapshot.occurredAt
        entry.createdAt = snapshot.createdAt
        entry.updatedAt = snapshot.updatedAt
        if let ledgerID = snapshot.ledgerID {
            entry.ledger = try model(Ledger.self, id: ledgerID, in: context)
        }

        var affected: [Account] = []
        for posting in entry.postings {
            if let account = posting.account { affected.append(account) }
            context.delete(posting)
        }
        for posting in snapshot.postings {
            let account = try posting.accountID.flatMap { try model(Account.self, id: $0, in: context) }
            if let account { affected.append(account) }
            context.insert(
                Posting(
                    id: posting.id,
                    amountMinor: posting.amountMinor,
                    currencyCode: posting.currencyCode,
                    createdAt: posting.createdAt,
                    accountIdentifier: posting.accountID,
                    entryIdentifier: snapshot.id,
                    entryStatusRaw: posting.entryStatusRaw,
                    entryKindRaw: posting.entryKindRaw,
                    entryCategoryName: posting.entryCategoryName,
                    occurredAt: posting.occurredAt,
                    account: account,
                    entry: entry
                )
            )
        }
        try reconcileBalances(affected, in: context)
    }

    private static func reconcileBalances(_ accounts: [Account], in context: ModelContext) throws {
        let unique = Dictionary(grouping: accounts, by: \.id).compactMap(\.value.first)
        for account in unique {
            let computed = LedgerMath.balanceMinor(for: account)
            account.currentBalanceMinor = computed
        }
    }

    private static func recordConflict(local: ChangeEvent, remote: ChangeEnvelope, in context: ModelContext) throws {
        context.insert(
            SyncConflict(
                entityType: remote.entityType,
                entityID: remote.entityID,
                localEventID: local.eventID,
                remoteEventID: remote.eventID,
                localClock: local.logicalClock,
                remoteClock: remote.logicalClock,
                localPayload: local.payload,
                remotePayload: remote.payload
            )
        )
    }

    private static func event(_ eventID: UUID, in context: ModelContext) throws -> ChangeEvent? {
        var descriptor = FetchDescriptor<ChangeEvent>(predicate: #Predicate { $0.eventID == eventID })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func latestEvent(for entityID: UUID, in context: ModelContext) throws -> ChangeEvent? {
        var descriptor = FetchDescriptor<ChangeEvent>(
            predicate: #Predicate { $0.entityID == entityID },
            sortBy: [SortDescriptor(\ChangeEvent.logicalClock, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func model<T: PersistentModel>(_ type: T.Type, id: UUID, in context: ModelContext) throws -> T? {
        switch type {
        case is Ledger.Type:
            var descriptor = FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            return try context.fetch(descriptor).first as? T
        case is Account.Type:
            var descriptor = FetchDescriptor<Account>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            return try context.fetch(descriptor).first as? T
        case is LedgerEntry.Type:
            var descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            return try context.fetch(descriptor).first as? T
        case is LedgerCategory.Type:
            var descriptor = FetchDescriptor<LedgerCategory>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            return try context.fetch(descriptor).first as? T
        default:
            return nil
        }
    }
}

enum SyncApplyError: LocalizedError {
    case missingLedger

    var errorDescription: String? {
        switch self {
        case .missingLedger:
            return "同步账户时缺少账本"
        }
    }
}
