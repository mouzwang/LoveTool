import Foundation
import SwiftData

@Model
final class Ledger {
    @Attribute(.unique) var id: UUID
    var sourceIdentifier: String?
    var name: String
    var currencyCode: String
    var isArchived: Bool
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Account.ledger)
    var accounts: [Account] = []

    @Relationship(deleteRule: .cascade, inverse: \LedgerEntry.ledger)
    var entries: [LedgerEntry] = []

    @Relationship(deleteRule: .cascade, inverse: \LedgerCategory.ledger)
    var categories: [LedgerCategory] = []

    init(
        id: UUID = UUID(),
        sourceIdentifier: String? = nil,
        name: String,
        currencyCode: String,
        isArchived: Bool = false,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.sourceIdentifier = sourceIdentifier
        self.name = name
        self.currencyCode = currencyCode
        self.isArchived = isArchived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var sourceIdentifier: String?
    var sourceStatus: Int
    var name: String
    var note: String
    var kindRaw: String
    var groupRaw: String? {
        get { AccountGroupStore.rawValue(for: id) }
        set { AccountGroupStore.set(newValue, for: id) }
    }
    var typeName: String
    var systemSymbol: String
    var colorHex: String
    var currencyCode: String
    var openingBalanceMinor: Int64
    var currentBalanceMinor: Int64?
    var includesInNetWorth: Bool
    var isSelectable: Bool
    var isArchived: Bool
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    var ledger: Ledger?

    @Relationship(deleteRule: .cascade, inverse: \Posting.account)
    var postings: [Posting] = []

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .custom }
        set { kindRaw = newValue.rawValue }
    }

    var group: AccountGroup {
        get { AccountGroup(rawValue: groupRaw ?? "") ?? AccountGroup.recommended(name: name, typeName: typeName) }
        set { groupRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        sourceIdentifier: String? = nil,
        sourceStatus: Int = 0,
        name: String,
        note: String = "",
        kind: AccountKind,
        group: AccountGroup? = nil,
        typeName: String,
        systemSymbol: String,
        colorHex: String,
        currencyCode: String = "CNY",
        openingBalanceMinor: Int64 = 0,
        currentBalanceMinor: Int64? = nil,
        includesInNetWorth: Bool = true,
        isSelectable: Bool = true,
        isArchived: Bool = false,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        ledger: Ledger? = nil
    ) {
        self.id = id
        self.sourceIdentifier = sourceIdentifier
        self.sourceStatus = sourceStatus
        self.name = name
        self.note = note
        self.kindRaw = kind.rawValue
        self.typeName = typeName
        self.systemSymbol = systemSymbol
        self.colorHex = colorHex
        self.currencyCode = currencyCode
        self.openingBalanceMinor = openingBalanceMinor
        self.currentBalanceMinor = currentBalanceMinor ?? openingBalanceMinor
        self.includesInNetWorth = includesInNetWorth
        self.isSelectable = isSelectable
        self.isArchived = isArchived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.ledger = ledger
        self.groupRaw = group?.rawValue
    }
}

@Model
final class LedgerEntry {
    @Attribute(.unique) var id: UUID
    var sourceIdentifier: String?
    var sourceStatus: Int
    var sourceType: Int
    var categorySourceIdentifier: String?
    var tagSourceIdentifiersJSON: String
    var kindRaw: String
    var statusRaw: String
    var amountMinor: Int64
    var originalAmountMinor: Int64?
    var discountMinor: Int64?
    var currencyCode: String
    var categoryName: String
    var accountDisplayText: String?
    var note: String
    var occurredAt: Date
    var createdAt: Date
    var updatedAt: Date
    var ledger: Ledger?

    @Relationship(deleteRule: .cascade, inverse: \Posting.entry)
    var postings: [Posting] = []

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var status: EntryStatus {
        get { EntryStatus(rawValue: statusRaw) ?? .confirmed }
        set { statusRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        sourceIdentifier: String? = nil,
        sourceStatus: Int = 0,
        sourceType: Int = 0,
        categorySourceIdentifier: String? = nil,
        tagSourceIdentifiersJSON: String = "[]",
        kind: EntryKind,
        status: EntryStatus = .confirmed,
        amountMinor: Int64,
        originalAmountMinor: Int64? = nil,
        discountMinor: Int64? = nil,
        currencyCode: String = "CNY",
        categoryName: String = "",
        accountDisplayText: String? = nil,
        note: String = "",
        occurredAt: Date = .now,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        ledger: Ledger? = nil
    ) {
        self.id = id
        self.sourceIdentifier = sourceIdentifier
        self.sourceStatus = sourceStatus
        self.sourceType = sourceType
        self.categorySourceIdentifier = categorySourceIdentifier
        self.tagSourceIdentifiersJSON = tagSourceIdentifiersJSON
        self.kindRaw = kind.rawValue
        self.statusRaw = status.rawValue
        self.amountMinor = amountMinor
        self.originalAmountMinor = originalAmountMinor
        self.discountMinor = discountMinor
        self.currencyCode = currencyCode
        self.categoryName = categoryName
        self.accountDisplayText = accountDisplayText
        self.note = note
        self.occurredAt = occurredAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.ledger = ledger
    }
}

@Model
final class Posting {
    @Attribute(.unique) var id: UUID
    var amountMinor: Int64
    var currencyCode: String
    var createdAt: Date
    var accountIdentifier: UUID?
    var entryIdentifier: UUID?
    var entryStatusRaw: String?
    var entryKindRaw: String?
    var entryCategoryName: String?
    var occurredAt: Date?
    var account: Account?
    var entry: LedgerEntry?

    init(
        id: UUID = UUID(),
        amountMinor: Int64,
        currencyCode: String = "CNY",
        createdAt: Date = .now,
        accountIdentifier: UUID? = nil,
        entryIdentifier: UUID? = nil,
        entryStatusRaw: String? = nil,
        entryKindRaw: String? = nil,
        entryCategoryName: String? = nil,
        occurredAt: Date? = nil,
        account: Account? = nil,
        entry: LedgerEntry? = nil
    ) {
        self.id = id
        self.amountMinor = amountMinor
        self.currencyCode = currencyCode
        self.createdAt = createdAt
        self.accountIdentifier = accountIdentifier ?? account?.id
        self.entryIdentifier = entryIdentifier ?? entry?.id
        self.entryStatusRaw = entryStatusRaw ?? entry?.statusRaw
        self.entryKindRaw = entryKindRaw ?? entry?.kindRaw
        self.entryCategoryName = entryCategoryName ?? entry?.categoryName
        self.occurredAt = occurredAt ?? entry?.occurredAt ?? createdAt
        self.account = account
        self.entry = entry
    }
}

@Model
final class LedgerCategory {
    @Attribute(.unique) var id: UUID
    var sourceIdentifier: String?
    var parentSourceIdentifier: String?
    var sourceType: Int
    var sourceLevel: Int
    var name: String
    var kindRaw: String
    var systemSymbol: String
    var colorHex: String
    var sortOrder: Int
    var isArchived: Bool
    var ledger: Ledger?

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        sourceIdentifier: String? = nil,
        parentSourceIdentifier: String? = nil,
        sourceType: Int = 0,
        sourceLevel: Int = 0,
        name: String,
        kind: EntryKind,
        systemSymbol: String,
        colorHex: String,
        sortOrder: Int,
        isArchived: Bool = false,
        ledger: Ledger? = nil
    ) {
        self.id = id
        self.sourceIdentifier = sourceIdentifier
        self.parentSourceIdentifier = parentSourceIdentifier
        self.sourceType = sourceType
        self.sourceLevel = sourceLevel
        self.name = name
        self.kindRaw = kind.rawValue
        self.systemSymbol = systemSymbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.ledger = ledger
    }
}

@Model
final class ImportReceipt {
    @Attribute(.unique) var id: UUID
    var sourceBundleIdentifier: String
    var sourceRealmSHA256: String
    var archiveSHA256: String
    var archiveFileName: String
    var format: String
    var statusRaw: String
    var sourceRecordCount: Int
    var importedEntryCount: Int
    var importedAccountCount: Int
    var importedCategoryCount: Int
    var importedAt: Date
    var verificationSummary: String

    init(
        id: UUID = UUID(),
        sourceBundleIdentifier: String,
        sourceRealmSHA256: String,
        archiveSHA256: String,
        archiveFileName: String,
        format: String,
        statusRaw: String,
        sourceRecordCount: Int,
        importedEntryCount: Int = 0,
        importedAccountCount: Int = 0,
        importedCategoryCount: Int = 0,
        importedAt: Date = .now,
        verificationSummary: String = ""
    ) {
        self.id = id
        self.sourceBundleIdentifier = sourceBundleIdentifier
        self.sourceRealmSHA256 = sourceRealmSHA256
        self.archiveSHA256 = archiveSHA256
        self.archiveFileName = archiveFileName
        self.format = format
        self.statusRaw = statusRaw
        self.sourceRecordCount = sourceRecordCount
        self.importedEntryCount = importedEntryCount
        self.importedAccountCount = importedAccountCount
        self.importedCategoryCount = importedCategoryCount
        self.importedAt = importedAt
        self.verificationSummary = verificationSummary
    }
}

@Model
final class ChangeEvent {
    @Attribute(.unique) var eventID: UUID
    var deviceID: UUID
    var logicalClock: UInt64
    var createdAt: Date
    var entityTypeRaw: String
    var entityID: UUID
    var opRaw: String
    var payload: Data
    var originRaw: String

    var entityType: SyncEntityType {
        get { SyncEntityType(rawValue: entityTypeRaw) ?? .entry }
        set { entityTypeRaw = newValue.rawValue }
    }

    var op: SyncOp {
        get { SyncOp(rawValue: opRaw) ?? .upsert }
        set { opRaw = newValue.rawValue }
    }

    var envelope: ChangeEnvelope {
        ChangeEnvelope(
            eventID: eventID,
            deviceID: deviceID,
            logicalClock: logicalClock,
            createdAt: createdAt,
            entityType: entityType,
            entityID: entityID,
            op: op,
            payload: payload
        )
    }

    init(envelope: ChangeEnvelope, originRaw: String) {
        self.eventID = envelope.eventID
        self.deviceID = envelope.deviceID
        self.logicalClock = envelope.logicalClock
        self.createdAt = envelope.createdAt
        self.entityTypeRaw = envelope.entityType.rawValue
        self.entityID = envelope.entityID
        self.opRaw = envelope.op.rawValue
        self.payload = envelope.payload
        self.originRaw = originRaw
    }
}

@Model
final class SyncPeer {
    @Attribute(.unique) var deviceID: UUID
    var deviceName: String
    var pairedAt: Date
    var lastSeenClock: UInt64
    var sharedKey: Data

    init(
        deviceID: UUID,
        deviceName: String,
        pairedAt: Date = .now,
        lastSeenClock: UInt64 = 0,
        sharedKey: Data
    ) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.pairedAt = pairedAt
        self.lastSeenClock = lastSeenClock
        self.sharedKey = sharedKey
    }
}

@Model
final class SyncConflict {
    @Attribute(.unique) var id: UUID
    var entityTypeRaw: String
    var entityID: UUID
    var localEventID: UUID
    var remoteEventID: UUID
    var localClock: UInt64
    var remoteClock: UInt64
    var localPayload: Data
    var remotePayload: Data
    var createdAt: Date
    var resolutionRaw: String

    init(
        id: UUID = UUID(),
        entityType: SyncEntityType,
        entityID: UUID,
        localEventID: UUID,
        remoteEventID: UUID,
        localClock: UInt64,
        remoteClock: UInt64,
        localPayload: Data,
        remotePayload: Data,
        createdAt: Date = .now,
        resolutionRaw: String = "pending"
    ) {
        self.id = id
        self.entityTypeRaw = entityType.rawValue
        self.entityID = entityID
        self.localEventID = localEventID
        self.remoteEventID = remoteEventID
        self.localClock = localClock
        self.remoteClock = remoteClock
        self.localPayload = localPayload
        self.remotePayload = remotePayload
        self.createdAt = createdAt
        self.resolutionRaw = resolutionRaw
    }
}

@Model
final class SyncClockState {
    @Attribute(.unique) var id: String
    var deviceID: UUID
    var lamport: UInt64

    init(id: String = "local", deviceID: UUID, lamport: UInt64 = 0) {
        self.id = id
        self.deviceID = deviceID
        self.lamport = lamport
    }
}
