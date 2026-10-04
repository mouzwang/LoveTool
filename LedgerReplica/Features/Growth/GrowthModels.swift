import Foundation
import SwiftData

@Model final class GrowthExperience {
    @Attribute(.unique) var id: UUID
    var title: String
    var body: String
    var date: Date
    var category: String
    var tags: String
    var version: Int
    var contentHash: String
    var summary: String
    var indexState: String
    var updatedAt: Date
    var chunksData: Data
    init(id: UUID = UUID(), title: String, body: String, date: Date, category: String, tags: String) {
        self.id = id; self.title = title; self.body = body; self.date = date; self.category = category; self.tags = tags
        version = 1; contentHash = ""; summary = ""; indexState = "待整理"; updatedAt = Date(); chunksData = Data()
    }
    var chunks: [GrowthChunk] { (try? JSONDecoder().decode([GrowthChunk].self, from: chunksData)) ?? [] }
    var snapshot: GrowthDocument { GrowthDocument(id: id, title: title, body: body, date: date, category: category, tags: tags, version: version, summary: summary, chunks: chunks) }
}

@Model final class GrowthConversation {
    @Attribute(.unique) var id: UUID
    var title: String
    var updatedAt: Date
    init(title: String = "新对话") { id = UUID(); self.title = title; updatedAt = Date() }
}

@Model final class GrowthMessage {
    @Attribute(.unique) var id: UUID
    var conversationID: UUID
    var role: String
    var text: String
    var createdAt: Date
    var state: String
    var referencesData: Data
    init(conversationID: UUID, role: String, text: String, state: String = "完成") {
        id = UUID(); self.conversationID = conversationID; self.role = role; self.text = text
        createdAt = Date(); self.state = state; referencesData = Data()
    }
    var references: [GrowthReference] { (try? JSONDecoder().decode([GrowthReference].self, from: referencesData)) ?? [] }
}

enum GrowthSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [GrowthExperience.self, GrowthConversation.self, GrowthMessage.self] }
}
enum GrowthMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [GrowthSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
struct GrowthChunk: Codable, Equatable, Sendable {
    var index: Int
    var offset: Int
    var text: String
}
struct GrowthDocument: Codable, Sendable {
    var id: UUID
    var title: String
    var body: String
    var date: Date
    var category: String
    var tags: String
    var version: Int
    var summary: String
    var chunks: [GrowthChunk]
}
struct GrowthReference: Codable, Identifiable, Sendable {
    var id: String
    var documentID: UUID
    var version: Int
    var title: String
    var offset: Int
    var quote: String
}
struct GrowthBackup: Codable {
    var formatVersion = 1
    var documents: [GrowthDocument]
}
enum GrowthFailure: LocalizedError {
    case invalidText, duplicate, invalidFile, invalidBackup, invalidResponse, storage
    var errorDescription: String? {
        switch self {
        case .invalidText: return "请输入正文，每篇最多 50,000 字。"
        case .duplicate: return "正文与已有经验相同，已跳过。"
        case .invalidFile: return "文件无法解码或超过大小限制，请使用 TXT 或 Markdown 文本。"
        case .invalidBackup: return "备份格式无效或版本不受支持。"
        case .invalidResponse: return "模型未返回有效内容，请重试。"
        case .storage: return "保存失败，请检查存储空间后重试。"
        }
    }
}
