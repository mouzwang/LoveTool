import Foundation
import SwiftData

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

struct AIThinkingProcess: Equatable {
    var rawText: String = ""
    var summary: String = ""
    var isFinished: Bool = false
    var isCollapsed: Bool = true

    static func makeSummary(from text: String) -> String {
        var end = text.endIndex
        while end > text.startIndex {
            let separator = text[..<end].lastIndex(where: \.isNewline)
            let start = separator.map { text.index(after: $0) } ?? text.startIndex
            let clean = text[start..<end].replacingOccurrences(of: "<think>", with: "")
                .replacingOccurrences(of: "</think>", with: "")
                .trimmingCharacters(in: .whitespaces)
            if !clean.isEmpty {
                let prefix = clean.prefix(46)
                return prefix.count == 46 ? String(prefix.prefix(45)) + "…" : clean
            }
            end = separator ?? text.startIndex
        }
        return "正在思考…"
    }
}

enum AIChatEntry: Identifiable {
    case userMessage(id: UUID, text: String)
    case assistantMessage(id: UUID, text: String, thinking: AIThinkingProcess? = nil, options: [String] = [])
    case transactionCard(id: UUID, snapshot: AITransactionSnapshot, action: AITransactionCardAction)
    case batchTransactionCard(id: UUID, snapshots: [AITransactionSnapshot], action: AITransactionCardAction, isExpanded: Bool = false)
    case statusMessage(id: UUID, text: String)
    case errorMessage(id: UUID, text: String)

    var id: UUID {
        switch self {
        case .userMessage(let id, _),
             .assistantMessage(let id, _, _, _),
             .transactionCard(let id, _, _),
             .batchTransactionCard(let id, _, _, _),
             .statusMessage(let id, _),
             .errorMessage(let id, _):
            id
        }
    }
}

enum AIClarificationKind: String, Codable, Equatable {
    case none
    case account
    case category
}

@MainActor
enum AIOptionExtractor {
    static func extract(from text: String, context: ModelContext) -> [String] {
        var options: [String] = []

        // 1. Bracketed options: [微信支付 | 支付宝 | 现金] or [微信支付, 支付宝]
        if let bracketRegex = try? NSRegularExpression(pattern: "\\[([^\\]]+)\\]") {
            let nsText = text as NSString
            let matches = bracketRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
            for match in matches {
                let inner = nsText.substring(with: match.range(at: 1))
                let parts = inner.components(separatedBy: CharacterSet(charactersIn: "|/、,"))
                for part in parts {
                    let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty && trimmed.count <= 16 && !options.contains(trimmed) {
                        options.append(trimmed)
                    }
                }
            }
        }
        if !options.isEmpty { return Array(options.prefix(4)) }

        // 2. Account query heuristic: explicit account names mentioned or generic account question
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let selectable = accounts.filter { !$0.isArchived && $0.isSelectable }
        for account in selectable {
            if text.localizedCaseInsensitiveContains(account.name) && !options.contains(account.name) {
                options.append(account.name)
            }
        }
        if !options.isEmpty { return Array(options.prefix(4)) }

        let askingAccount = text.contains("账户") || text.contains("哪个卡") || text.contains("哪张卡") ||
                            text.contains("支付") || text.contains("付款") || text.contains("扣款") ||
                            text.contains("钱包")
        if askingAccount {
            let ranked = rankAccountsByUsage(accounts: selectable, context: context)
            options = Array(ranked.prefix(3).map(\.name))
            if !options.isEmpty { return Array(options.prefix(4)) }
        }

        // 3. Category query heuristic: explicit category names mentioned or generic category question
        let categories = (try? context.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let unarchived = categories.filter { !$0.isArchived }
        for category in unarchived {
            if text.localizedCaseInsensitiveContains(category.name) && !options.contains(category.name) {
                options.append(category.name)
            }
        }
        if !options.isEmpty { return Array(options.prefix(4)) }

        let askingCategory = text.contains("分类") || text.contains("哪个类型") || text.contains("属于") || text.contains("类目")
        if askingCategory {
            let ranked = rankCategoriesByUsage(categories: unarchived, context: context)
            options = Array(ranked.prefix(3).map(\.name))
            if !options.isEmpty { return Array(options.prefix(4)) }
        }

        return []
    }

    static func rankAccountsByUsage(accounts: [Account], context: ModelContext) -> [Account] {
        guard !accounts.isEmpty else { return [] }
        var descriptor = FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.occurredAt, order: .reverse)])
        descriptor.fetchLimit = 100
        descriptor.propertiesToFetch = [\.id, \.accountDisplayText]
        descriptor.relationshipKeyPathsForPrefetching = [\.postings]
        let recentEntries = (try? context.fetch(descriptor)) ?? []

        var usageCount: [String: Int] = [:]
        var recencyIndex: [String: Int] = [:]
        var usageCountByID: [UUID: Int] = [:]
        var recencyIndexByID: [UUID: Int] = [:]

        for (index, entry) in recentEntries.enumerated() {
            if let name = entry.accountDisplayText, !name.isEmpty {
                usageCount[name, default: 0] += 1
                if recencyIndex[name] == nil { recencyIndex[name] = index }
            }
            for posting in entry.postings {
                guard let id = posting.accountIdentifier ?? posting.account?.id else { continue }
                usageCountByID[id, default: 0] += 1
                recencyIndexByID[id] = min(recencyIndexByID[id] ?? index, index)
            }
        }

        return accounts.sorted { a, b in
            let countA = max(usageCount[a.name, default: 0], usageCountByID[a.id, default: 0])
            let countB = max(usageCount[b.name, default: 0], usageCountByID[b.id, default: 0])
            if countA != countB {
                return countA > countB
            }
            let recA = min(recencyIndex[a.name] ?? 999, recencyIndexByID[a.id] ?? 999)
            let recB = min(recencyIndex[b.name] ?? 999, recencyIndexByID[b.id] ?? 999)
            if recA != recB {
                return recA < recB
            }
            return a.sortOrder < b.sortOrder
        }
    }

    static func rankCategoriesByUsage(categories: [LedgerCategory], context: ModelContext) -> [LedgerCategory] {
        var descriptor = FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.occurredAt, order: .reverse)])
        descriptor.fetchLimit = 100
        let recentEntries = (try? context.fetch(descriptor)) ?? []

        var usageCount: [String: Int] = [:]
        var recencyIndex: [String: Int] = [:]

        for (idx, entry) in recentEntries.enumerated() {
            if !entry.categoryName.isEmpty {
                usageCount[entry.categoryName, default: 0] += 1
                if recencyIndex[entry.categoryName] == nil {
                    recencyIndex[entry.categoryName] = idx
                }
            }
        }

        return categories.sorted { a, b in
            let countA = usageCount[a.name, default: 0]
            let countB = usageCount[b.name, default: 0]
            if countA != countB {
                return countA > countB
            }
            let recA = recencyIndex[a.name] ?? 999
            let recB = recencyIndex[b.name] ?? 999
            if recA != recB {
                return recA < recB
            }
            return a.sortOrder < b.sortOrder
        }
    }

    static func detectClarificationKind(text: String, options: [String], context: ModelContext) -> AIClarificationKind {
        var selectableAccountNames: Set<String> = []
        var categoryNames: Set<String> = []
        if !options.isEmpty {
            let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
            selectableAccountNames = Set(accounts.filter { !$0.isArchived && $0.isSelectable }.map(\.name))
            if options.contains(where: { selectableAccountNames.contains($0) }) { return .account }

            let categories = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
            categoryNames = Set(categories.filter { !$0.isArchived }.map(\.name))
        }
        return detectClarificationKind(
            text: text,
            options: options,
            selectableAccountNames: selectableAccountNames,
            categoryNames: categoryNames
        )
    }

    static func detectClarificationKind(
        text: String,
        options: [String],
        selectableAccountNames: Set<String>,
        categoryNames: Set<String>
    ) -> AIClarificationKind {
        if !options.isEmpty {
            if options.contains(where: { selectableAccountNames.contains($0) }) { return .account }
            if options.contains(where: { categoryNames.contains($0) }) { return .category }
        }

        let askingAccount = text.contains("账户") || text.contains("哪个卡") || text.contains("哪张卡") ||
                            text.contains("支付") || text.contains("付款") || text.contains("扣款") ||
                            text.contains("钱包")
        if askingAccount {
            return .account
        }

        let askingCategory = text.contains("分类") || text.contains("哪个类型") || text.contains("属于") || text.contains("类目")
        if askingCategory {
            return .category
        }

        return .none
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
