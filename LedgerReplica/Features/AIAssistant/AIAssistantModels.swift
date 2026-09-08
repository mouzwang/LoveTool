import Foundation

struct AIAssistantConfiguration {
    var apiBaseURL: String
    var apiKey: String
    var modelName: String

    static func load(defaults: UserDefaults = .standard) -> AIAssistantConfiguration {
        guard let profile = AIProviderStore.activeProfile(defaults: defaults) else {
            return AIAssistantConfiguration(apiBaseURL: "", apiKey: "", modelName: "")
        }
        return AIAssistantConfiguration(
            apiBaseURL: profile.apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: sanitizedKey(profile.apiKey),
            modelName: profile.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    // API keys are ASCII printable only. Pasted line breaks and zero-width
    // characters make URLSession silently drop the Authorization header.
    private static func sanitizedKey(_ key: String) -> String {
        String(key.unicodeScalars.filter { (33...126).contains($0.value) })
    }

    var isConfigured: Bool {
        !apiBaseURL.isEmpty && !apiKey.isEmpty && !modelName.isEmpty
    }
}

struct AIProviderProfile: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var apiBaseURL: String
    var apiKey: String
    var modelName: String
}

enum AIProviderStore {
    private static let profilesKey = "ai.assistant.profiles.v1"
    private static let activeIDKey = "ai.assistant.active-profile-id.v1"
    private static let legacyBaseURLKey = "ai.assistant.api-base-url"
    private static let legacyAPIKeyKey = "ai.assistant.api-key"
    private static let legacyModelNameKey = "ai.assistant.model-name"

    static func loadProfiles(defaults: UserDefaults = .standard) -> [AIProviderProfile] {
        if let data = defaults.data(forKey: profilesKey),
           let profiles = try? JSONDecoder().decode([AIProviderProfile].self, from: data),
           !profiles.isEmpty {
            return profiles
        }
        migrateLegacyConfigurationIfNeeded(defaults: defaults)
        if let data = defaults.data(forKey: profilesKey),
           let profiles = try? JSONDecoder().decode([AIProviderProfile].self, from: data) {
            return profiles
        }
        return []
    }

    static func saveProfiles(
        _ profiles: [AIProviderProfile],
        activeID: UUID?,
        defaults: UserDefaults = .standard
    ) {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: profilesKey)
        }
        defaults.set(activeID?.uuidString, forKey: activeIDKey)
    }

    static func loadActiveID(defaults: UserDefaults = .standard) -> UUID? {
        defaults.string(forKey: activeIDKey).flatMap(UUID.init(uuidString:))
    }

    static func activeProfile(defaults: UserDefaults = .standard) -> AIProviderProfile? {
        let profiles = loadProfiles(defaults: defaults)
        if let activeID = loadActiveID(defaults: defaults),
           let match = profiles.first(where: { $0.id == activeID }) {
            return match
        }
        return profiles.first
    }

    // One-time migration from the single-configuration era.
    private static func migrateLegacyConfigurationIfNeeded(defaults: UserDefaults) {
        let baseURL = (defaults.string(forKey: legacyBaseURLKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = defaults.string(forKey: legacyAPIKeyKey) ?? ""
        guard !baseURL.isEmpty, !apiKey.isEmpty else { return }
        let profile = AIProviderProfile(
            name: "默认配置",
            apiBaseURL: baseURL,
            apiKey: apiKey,
            modelName: (defaults.string(forKey: legacyModelNameKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )
        saveProfiles([profile], activeID: profile.id, defaults: defaults)
    }
}

enum AIChatMessageRole: String {
    case user
    case assistant
}

struct AITransactionSnapshot: Identifiable, Equatable {
    let id: UUID
    let kind: EntryKind
    let amountMinor: Int64
    let categoryName: String
    let accountDisplayText: String
    let note: String
    let occurredAt: Date
    let sourceAccountID: UUID?
    let destinationAccountID: UUID?
    let ledgerID: UUID?
    let categorySourceIdentifier: String?

    var formattedAmount: String {
        let value = Decimal(amountMinor) / 100
        let sign = kind == .expense ? "-" : ""
        return "\(sign)\(value)"
    }
}

enum AIChatEntry: Identifiable {
    case userMessage(id: UUID, text: String)
    case assistantMessage(id: UUID, text: String)
    case transactionCard(id: UUID, snapshot: AITransactionSnapshot, action: AITransactionCardAction)
    case statusMessage(id: UUID, text: String)
    case errorMessage(id: UUID, text: String)

    var id: UUID {
        switch self {
        case .userMessage(let id, _), .assistantMessage(let id, _),
             .transactionCard(let id, _, _), .statusMessage(let id, _),
             .errorMessage(let id, _):
            id
        }
    }
}

enum AITransactionCardAction: Equatable {
    case created
    case updated
    case deleted

    var title: String {
        switch self {
        case .created: "已创建"
        case .updated: "已更新"
        case .deleted: "已删除"
        }
    }
}

struct AIToolCall: Equatable {
    let id: String
    let name: String
    let argumentsJSON: String
}

struct AIAssistantMessage: Equatable {
    var role: String
    var content: String?
    var toolCalls: [AIToolCall]?
    var toolCallID: String?
    var toolName: String?

    static func system(_ text: String) -> AIAssistantMessage {
        AIAssistantMessage(role: "system", content: text)
    }

    static func user(_ text: String) -> AIAssistantMessage {
        AIAssistantMessage(role: "user", content: text)
    }

    static func assistant(content: String?, toolCalls: [AIToolCall]?) -> AIAssistantMessage {
        AIAssistantMessage(role: "assistant", content: content, toolCalls: toolCalls)
    }

    static func toolResult(id: String, name: String, payloadJSON: String) -> AIAssistantMessage {
        AIAssistantMessage(role: "tool", content: payloadJSON, toolCallID: id, toolName: name)
    }
}

enum AIAssistantError: LocalizedError {
    case notConfigured
    case invalidBaseURL
    case httpStatus(Int, requestURL: String, authLength: Int, body: String)
    case invalidResponse
    case toolLoopExceeded

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "请先在设置中配置 AI 记账的 API Key"
        case .invalidBaseURL:
            "API 地址无效，请检查设置"
        case .httpStatus(let code, let requestURL, let authLength, let body):
            """
            AI 服务请求失败（\(code)）：\(body)
            请求地址：\(requestURL)
            认证头长度：\(authLength)
            """
        case .invalidResponse:
            "AI 服务返回了无法解析的响应"
        case .toolLoopExceeded:
            "本次请求的连续工具调用次数过多，已中止"
        }
    }
}
