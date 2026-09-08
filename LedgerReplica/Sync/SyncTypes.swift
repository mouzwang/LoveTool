#if canImport(UIKit)
import UIKit
#endif
import Foundation

enum SyncEntityType: String, Codable, Sendable {
    case ledger
    case account
    case category
    case entry
}

enum SyncOp: String, Codable, Sendable {
    case upsert
    case delete
}

struct ChangeEnvelope: Codable, Hashable, Sendable {
    var eventID: UUID
    var deviceID: UUID
    var logicalClock: UInt64
    var createdAt: Date
    var entityType: SyncEntityType
    var entityID: UUID
    var op: SyncOp
    var payload: Data
}

struct LedgerSnapshot: Codable, Hashable, Sendable {
    var id: UUID
    var sourceIdentifier: String?
    var name: String
    var currencyCode: String
    var isArchived: Bool
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
}

struct AccountSnapshot: Codable, Hashable, Sendable {
    var id: UUID
    var sourceIdentifier: String?
    var sourceStatus: Int
    var name: String
    var note: String
    var kindRaw: String
    var groupRaw: String?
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
    var ledgerID: UUID?
}

struct CategorySnapshot: Codable, Hashable, Sendable {
    var id: UUID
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
    var ledgerID: UUID?
}

struct PostingSnapshot: Codable, Hashable, Sendable {
    var id: UUID
    var amountMinor: Int64
    var currencyCode: String
    var createdAt: Date
    var accountID: UUID?
    var entryStatusRaw: String?
    var entryKindRaw: String?
    var entryCategoryName: String?
    var occurredAt: Date?
}

struct EntrySnapshot: Codable, Hashable, Sendable {
    var id: UUID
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
    var ledgerID: UUID?
    var postings: [PostingSnapshot]
    var accounts: [AccountSnapshot]
    var ledger: LedgerSnapshot?
}

enum SyncWireMessage: Codable, Sendable {
    case hello(deviceID: UUID, deviceName: String)
    case pairRequest(deviceID: UUID, deviceName: String, pin: String)
    case pairAccepted(deviceID: UUID, deviceName: String)
    case pairRejected
    case pullSince(clock: UInt64)
    case events([ChangeEnvelope])
    case ack(highestClock: UInt64)
}

enum SyncApplyResult: Equatable, Sendable {
    case applied
    case duplicate
    case stale
    case conflict
}

enum SyncJSON {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }()

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder.decode(type, from: data)
    }
}

enum LocalDeviceIdentity {
    private static let idKey = "ledgerreplica.sync.device-id"
    private static let nameKey = "ledgerreplica.sync.device-name"

    static var id: UUID {
        if let raw = UserDefaults.standard.string(forKey: idKey), let value = UUID(uuidString: raw) {
            return value
        }
        let value = UUID()
        UserDefaults.standard.set(value.uuidString, forKey: idKey)
        return value
    }

    static var name: String {
        if let stored = UserDefaults.standard.string(forKey: nameKey), !stored.isEmpty {
            return stored
        }
        #if os(iOS)
        return UIDevice.current.name
        #else
        return "LedgerReplica"
        #endif
    }

    static func replaceForTesting(id: UUID, name: String) {
        UserDefaults.standard.set(id.uuidString, forKey: idKey)
        UserDefaults.standard.set(name, forKey: nameKey)
    }
}
