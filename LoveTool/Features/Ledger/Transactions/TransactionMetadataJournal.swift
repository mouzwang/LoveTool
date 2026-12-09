import Foundation
import SwiftData
import os

/// Write-ahead intents bridge SwiftData and the file-based attachment/metadata store.
/// A crash before database commit discards only newly copied images; a crash after
/// commit replays the metadata write. No SwiftData schema change is required.
enum TransactionMetadataJournal {
    struct Record: Codable {
        let entryID: UUID
        let expectedUpdatedAt: Date?
        let metadata: TransactionMetadata?
        let copiedImagePaths: [String]
        var stagedImagePaths: [String]?
        var committed = false
    }

    private static let lock = NSRecursiveLock()
    private static var committedCache: [UUID: Record] = [:]
    private static let logger = Logger(subsystem: "com.yusir.lovetool", category: "MetadataJournal")

    static func synchronized<Result>(_ operation: () throws -> Result) rethrows -> Result {
        try lock.withLock(operation)
    }

    static func prepare(entryID: UUID, expectedUpdatedAt: Date?, metadata: TransactionMetadata?) throws -> Record {
        lock.lock()
        defer { lock.unlock() }
        guard !FileManager.default.fileExists(atPath: fileURL(entryID).path) else {
            throw JournalError.pendingWrite
        }
        var normalized = metadata
        var copies: [String] = []
        do {
            if let metadata {
                normalized?.imagePaths = try metadata.imagePaths.map { path in
                    let persisted = try TransactionMetadataStore.persistImage(at: path, for: entryID)
                    if path.hasPrefix("Temporary/") { copies.append(persisted) }
                    return persisted
                }
            }
            let record = Record(entryID: entryID, expectedUpdatedAt: expectedUpdatedAt, metadata: normalized, copiedImagePaths: copies, stagedImagePaths: metadata?.imagePaths.filter { $0.hasPrefix("Temporary/") })
            try write(record)
            return record
        } catch {
            copies.forEach(TransactionMetadataStore.removeImage)
            throw error
        }
    }

    static func metadata(for entry: LedgerEntry) -> TransactionMetadata? {
        lock.lock()
        defer { lock.unlock() }
        guard let record = try? read(entry.id), record.expectedUpdatedAt == entry.updatedAt else { return nil }
        return record.metadata
    }

    static func committedMetadata(for id: UUID) -> TransactionMetadata? {
        lock.lock()
        defer { lock.unlock() }
        let record = committedCache[id] ?? (try? read(id))
        return record?.committed == true ? record?.metadata : nil
    }

    static func committedRecords() -> [Record] {
        lock.lock()
        defer { lock.unlock() }
        var records = (try? allRecords()) ?? []
        for record in committedCache.values {
            records.removeAll { $0.entryID == record.entryID }
            records.append(record)
        }
        return records.filter(\.committed)
    }

    static func finishCommitted(_ intent: Record) {
        lock.lock()
        defer { lock.unlock() }
        var record = intent
        record.committed = true
        committedCache[record.entryID] = record
        record.stagedImagePaths?.forEach(TransactionMetadataStore.removeImage)
        // The original intent is already durable. Failure here still recovers from
        // the database commit marker on the next launch.
        do {
            try write(record)
            try materialize(record)
        } catch {
            TransactionMetadataStore.updateRefundIndex(entryID: record.entryID, previous: TransactionMetadataStore.loadStored(for: record.entryID), current: record.metadata)
            logger.error("Metadata write retained for recovery: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func recover(in context: ModelContext) throws {
        lock.lock()
        defer { lock.unlock() }
        for record in try allRecords() { try recover(record, in: context) }
    }

    static func recover(entryID: UUID, in context: ModelContext) throws {
        lock.lock()
        defer { lock.unlock() }
        if let record = try committedCache[entryID] ?? read(entryID) { try recover(record, in: context) }
    }

    private static func recover(_ record: Record, in context: ModelContext) throws {
        let id = record.entryID
        var descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        let entry = try context.fetch(descriptor).first
        // Once commit was acknowledged durably, unrelated later database changes
        // must not discard metadata that has yet to reach the Records directory.
        let didCommit = record.expectedUpdatedAt.map {
            entry != nil && (record.committed || entry?.updatedAt == $0)
        } ?? (entry == nil)
        if didCommit {
            var committed = record
            committed.committed = true
            committedCache[id] = committed
            try write(committed)
            try materialize(committed)
        } else {
            try discard(record)
        }
    }

    private static func materialize(_ record: Record) throws {
        if let metadata = record.metadata {
            _ = try TransactionMetadataStore.save(metadata, for: record.entryID)
        } else {
            try TransactionMetadataStore.delete(for: record.entryID)
        }
        record.stagedImagePaths?.forEach(TransactionMetadataStore.removeImage)
        try FileManager.default.removeItem(at: fileURL(record.entryID))
        committedCache.removeValue(forKey: record.entryID)
    }

    static func discard(_ record: Record) throws {
        lock.lock()
        defer { lock.unlock() }
        // Remove intent first; an interrupted cleanup can only leave unused images.
        let url = fileURL(record.entryID)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        committedCache.removeValue(forKey: record.entryID)
        TransactionMetadataStore.invalidateStoredRecord(record.entryID)
        record.copiedImagePaths.forEach(TransactionMetadataStore.removeImage)
    }

    private static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LedgerMetadata/WriteIntents", isDirectory: true)

    private static func fileURL(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }
    private static func read(_ id: UUID) throws -> Record? {
        let url = fileURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(Record.self, from: Data(contentsOf: url))
    }
    private static func allRecords() throws -> [Record] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .map { try JSONDecoder().decode(Record.self, from: Data(contentsOf: $0)) }
    }
    private static func write(_ record: Record) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: fileURL(record.entryID), options: .atomic)
    }
    enum JournalError: LocalizedError {
        case pendingWrite
        var errorDescription: String? { "这笔账目的附件仍在恢复中，请稍后重试" }
    }
}
