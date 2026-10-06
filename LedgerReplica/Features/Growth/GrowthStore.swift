import Foundation
import SwiftData
import CryptoKit
import CoreFoundation

@MainActor @Observable final class GrowthStore {
    let directory: URL
    let container: ModelContainer
    private let context: ModelContext
    private(set) var experiences: [GrowthExperience] = []
    private(set) var conversations: [GrowthConversation] = []
    private(set) var messages: [GrowthMessage] = []
    var widgetSnapshots: GrowthWidgetSnapshotStore = .shared
    var beforeSave: (() throws -> Void)?

    init(root: URL? = nil, inMemory: Bool = false) throws {
        let directory = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Growth")
        self.directory = directory
        if !inMemory { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        let schema = Schema(versionedSchema: GrowthSchemaV1.self)
        let config = inMemory ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true) : ModelConfiguration("Growth", schema: schema, url: directory.appendingPathComponent("growth.store"), cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, migrationPlan: GrowthMigrationPlan.self, configurations: config)
        context = ModelContext(container); context.autosaveEnabled = false
        try reload()
        for item in experiences where item.indexState == "整理中" { item.indexState = "待整理" }
        for message in messages where message.state == "生成中" { message.state = "已中断" }
        try commit()
    }
    func reload() throws {
        experiences = try context.fetch(FetchDescriptor<GrowthExperience>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
        conversations = try context.fetch(FetchDescriptor<GrowthConversation>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
        messages = try context.fetch(FetchDescriptor<GrowthMessage>(sortBy: [SortDescriptor(\.createdAt)]))
    }
    func commit() throws {
        do { try beforeSave?(); try context.save(); try reload() }
        catch { context.rollback(); try? reload(); throw error }
    }
    static func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }
    @discardableResult func save(id: UUID? = nil, title: String, body: String, date: Date, category: String, tags: String) throws -> GrowthExperience {
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, body.count <= 50_000 else { throw GrowthFailure.invalidText }
        let hash = Self.hash(body)
        guard !experiences.contains(where: { $0.contentHash == hash && $0.id != id }) else { throw GrowthFailure.duplicate }
        let existing = experiences.first { $0.id == id }
        let item = existing ?? GrowthExperience(title: title, body: body, date: date, category: category, tags: tags)
        if existing == nil { context.insert(item) } else { item.version += 1 }
        item.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(body.prefix(24)) : title
        item.body = body; item.date = date; item.category = category; item.tags = tags; item.contentHash = hash
        item.summary = ""; item.indexState = "待整理"; item.updatedAt = Date()
        item.chunksData = try JSONEncoder().encode(GrowthIndexer.chunks(body))
        try commit(); return item
    }
    func updateIndex(id: UUID, version: Int, summary: String, state: String) throws {
        guard let item = experiences.first(where: { $0.id == id && $0.version == version }) else { return }
        item.summary = String(summary.prefix(200)); item.indexState = state; try commit()
    }
    func delete(_ item: GrowthExperience) throws { context.delete(item); try commit() }
    func createConversation() throws -> GrowthConversation {
        let item = GrowthConversation(); context.insert(item); try commit(); return item
    }
    func deleteConversation(_ item: GrowthConversation) throws {
        for message in messages where message.conversationID == item.id { context.delete(message) }
        context.delete(item); try commit()
        widgetSnapshots.clear(conversationID: item.id)
    }
    func addMessage(conversation: GrowthConversation, role: String, text: String, state: String = "完成") throws -> GrowthMessage {
        let item = GrowthMessage(conversationID: conversation.id, role: role, text: text, state: state)
        context.insert(item); conversation.updatedAt = Date()
        if role == "user", conversation.title == "新对话" { conversation.title = String(text.prefix(24)) }
        try commit(); return item
    }
    func referenceStatus(_ reference: GrowthReference) -> String {
        guard let source = experiences.first(where: { $0.id == reference.documentID }) else { return "来源已删除" }
        return source.version == reference.version ? "原文" : "来源已更新"
    }
    func exportData() throws -> Data { try JSONEncoder().encode(GrowthBackup(documents: experiences.map(\.snapshot))) }
    func restore(_ data: Data) throws -> Int {
        guard data.count <= 30_000_000, let backup = try? JSONDecoder().decode(GrowthBackup.self, from: data), backup.formatVersion == 1,
              backup.documents.allSatisfy({ !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.body.count <= 50_000 }) else { throw GrowthFailure.invalidBackup }
        var hashes = Set(experiences.map(\.contentHash)); var ids = Set(experiences.map(\.id)); var count = 0
        for doc in backup.documents {
            let hash = Self.hash(doc.body)
            guard hashes.insert(hash).inserted else { continue }
            // Restore merges by content and never overwrites a newer local document or its citations.
            let id = ids.contains(doc.id) ? UUID() : doc.id
            ids.insert(id)
            let item = GrowthExperience(id: id, title: doc.title, body: doc.body, date: doc.date, category: doc.category, tags: doc.tags)
            item.contentHash = hash; item.chunksData = try JSONEncoder().encode(GrowthIndexer.chunks(doc.body))
            context.insert(item); count += 1
        }
        try commit(); return count
    }
    static func decodeText(_ data: Data) throws -> String {
        guard data.count <= 2_000_000 else { throw GrowthFailure.invalidFile }
        let bytes = [UInt8](data.prefix(3))
        let utf16 = bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF])
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let text = utf16 ? String(data: data, encoding: .utf16) : (String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb))
        guard let text, !text.contains("\0") else { throw GrowthFailure.invalidFile }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 50_000 else { throw GrowthFailure.invalidText }
        return text
    }
}
