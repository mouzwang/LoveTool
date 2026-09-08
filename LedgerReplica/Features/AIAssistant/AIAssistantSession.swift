import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class AIAssistantSession {
    private(set) var entries: [AIChatEntry] = []
    var draftText = ""
    var isStreaming = false
    private(set) var statusText: String?

    private var apiMessages: [AIAssistantMessage] = []
    private let defaultAccountID: UUID?
    private let client: AILLMClient
    private let maxToolRounds = 8
    private let maxHistoryMessages = 60

    private var streamingEntryID: UUID?
    private var processingEntryID: UUID?

    init(configuration: AIAssistantConfiguration = .load(), defaultAccountID: UUID? = nil) {
        self.defaultAccountID = defaultAccountID
        self.client = AILLMClient(configuration: configuration)
    }

    var isConfigured: Bool {
        client.configuration.isConfigured
    }

    func send(text: String, context: ModelContext) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        draftText = ""
        entries.append(.userMessage(id: UUID(), text: trimmed))
        apiMessages.append(.user(trimmed))
        Task {
            await runConversationLoop(context: context)
        }
    }

    private func runConversationLoop(context: ModelContext) async {
        isStreaming = true
        var fallbackResponse = ""
        defer {
            isStreaming = false
            statusText = nil
            streamingEntryID = nil
            if let processingEntryID {
                removeEntry(id: processingEntryID)
                self.processingEntryID = nil
            }
        }

        let executor = AILedgerToolExecutor(context: context)
        if apiMessages.first?.role != "system" {
            apiMessages.insert(.system(executor.systemPrompt(defaultAccountID: defaultAccountID)), at: 0)
        } else {
            apiMessages[0] = .system(executor.systemPrompt(defaultAccountID: defaultAccountID))
        }

        for _ in 0..<maxToolRounds {
            let streamingID = UUID()
            streamingEntryID = streamingID
            entries.append(.assistantMessage(id: streamingID, text: ""))

            let result: AILLMStreamResult
            do {
                result = try await client.stream(
                    messages: trimmedAPIHistory(),
                    tools: AILedgerToolExecutor.toolDefinitions
                ) { [weak self] delta in
                    guard let self else { return }
                    await self.appendDelta(to: streamingID, delta: delta)
                }
            } catch {
                removeEntry(id: streamingID)
                entries.append(.errorMessage(id: UUID(), text: error.localizedDescription))
                return
            }

            if result.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && result.toolCalls.isEmpty {
                removeEntry(id: streamingID)
                if fallbackResponse.isEmpty {
                    entries.append(.errorMessage(id: UUID(), text: AIAssistantError.invalidResponse.localizedDescription))
                } else {
                    entries.append(.assistantMessage(id: UUID(), text: fallbackResponse))
                }
                return
            }

            apiMessages.append(.assistant(content: result.content, toolCalls: result.toolCalls.isEmpty ? nil : result.toolCalls))

            guard !result.toolCalls.isEmpty else {
                updateStreamingEntry(id: streamingID, text: result.content)
                streamingEntryID = nil
                return
            }

            removeEntry(id: streamingID)
            if !result.content.isEmpty {
                entries.append(.assistantMessage(id: UUID(), text: result.content))
            }

            for call in result.toolCalls {
                setProcessingStatus(Self.statusLabel(for: call.name))
                let execution = executor.execute(name: call.name, argumentsJSON: call.argumentsJSON)
                apiMessages.append(.toolResult(id: call.id, name: call.name, payloadJSON: execution.payloadJSON))

                if let snapshot = execution.snapshot, let action = execution.action {
                    entries.append(.transactionCard(id: UUID(), snapshot: snapshot, action: action))
                    fallbackResponse = Self.successText(for: action)
                }
                if execution.action == nil,
                   let payload = execution.payloadJSON.data(using: .utf8),
                   let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                   object["ok"] as? Bool == false,
                   let message = object["error"] as? String {
                    entries.append(.errorMessage(id: UUID(), text: message))
                }
            }
            statusText = nil
            if let processingEntryID {
                removeEntry(id: processingEntryID)
                self.processingEntryID = nil
            }
        }
        entries.append(.errorMessage(id: UUID(), text: AIAssistantError.toolLoopExceeded.localizedDescription))
    }

    private static func successText(for action: AITransactionCardAction) -> String {
        switch action {
        case .created: "已创建流水。"
        case .updated: "已更新流水。"
        case .deleted: "已删除流水。"
        }
    }

    private func trimmedAPIHistory() -> [AIAssistantMessage] {
        guard apiMessages.count > maxHistoryMessages else { return apiMessages }
        let system = apiMessages.first { $0.role == "system" }
        let recent = apiMessages.suffix(maxHistoryMessages - 1)
        var result: [AIAssistantMessage] = []
        if let system { result.append(system) }
        result.append(contentsOf: recent)
        return result
    }

    private func appendDelta(to id: UUID, delta: String) {
        guard let index = entries.firstIndex(where: {
            if case .assistantMessage(let entryID, _) = $0 { return entryID == id } else { return false }
        }) else { return }
        if case .assistantMessage(let entryID, let text) = entries[index] {
            entries[index] = .assistantMessage(id: entryID, text: text + delta)
        }
    }

    private func updateStreamingEntry(id: UUID, text: String) {
        guard let index = entries.firstIndex(where: {
            if case .assistantMessage(let entryID, _) = $0 { return entryID == id } else { return false }
        }) else { return }
        if case .assistantMessage(let entryID, _) = entries[index] {
            entries[index] = .assistantMessage(id: entryID, text: text)
        }
    }

    private func removeEntry(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    private func setProcessingStatus(_ text: String) {
        statusText = text
        if let processingEntryID,
           let index = entries.firstIndex(where: { $0.id == processingEntryID }) {
            entries[index] = .statusMessage(id: processingEntryID, text: text)
        } else {
            let id = UUID()
            processingEntryID = id
            entries.append(.statusMessage(id: id, text: text))
        }
    }

    // MARK: - Undo

    func undoCreate(cardEntryID: UUID, snapshot: AITransactionSnapshot, context: ModelContext) {
        do {
            let id = snapshot.id
            let descriptor = FetchDescriptor<LedgerEntry>(
                predicate: #Predicate { $0.id == id }
            )
            guard let entry = try context.fetch(descriptor).first else {
                throw AIToolError("流水已不存在")
            }
            try TransactionWriter.delete(entry, in: context)
            replaceCard(entryID: cardEntryID, snapshot: snapshot, action: .deleted)
        } catch {
            entries.append(.errorMessage(id: UUID(), text: "撤销失败：\(error.localizedDescription)"))
        }
    }

    func undoDelete(cardEntryID: UUID, snapshot: AITransactionSnapshot, context: ModelContext) {
        do {
            guard let sourceID = snapshot.sourceAccountID else {
                throw AIToolError("缺少账户信息，无法撤销删除")
            }
            let source = try Self.fetchAccount(id: sourceID, context: context)
            var destination: Account?
            if let destinationID = snapshot.destinationAccountID {
                destination = try Self.fetchAccount(id: destinationID, context: context)
            }
            var ledger: Ledger?
            if let ledgerID = snapshot.ledgerID {
                ledger = try Self.fetchLedger(id: ledgerID, context: context)
            }
            let draft = TransactionDraft(
                kind: snapshot.kind,
                amountMinor: snapshot.amountMinor,
                categoryName: snapshot.categoryName,
                categorySourceIdentifier: snapshot.categorySourceIdentifier,
                note: snapshot.note,
                occurredAt: snapshot.occurredAt,
                sourceAccount: source,
                destinationAccount: destination,
                ledger: ledger
            )
            let entry = try TransactionWriter.save(draft: draft, in: context)
            replaceCard(
                entryID: cardEntryID,
                snapshot: AILedgerToolExecutor.snapshot(of: entry),
                action: .created
            )
        } catch {
            entries.append(.errorMessage(id: UUID(), text: "撤销失败：\(error.localizedDescription)"))
        }
    }

    private func replaceCard(entryID: UUID, snapshot: AITransactionSnapshot, action: AITransactionCardAction) {
        guard let index = entries.firstIndex(where: {
            if case .transactionCard(let id, _, _) = $0 { return id == entryID } else { return false }
        }) else { return }
        entries[index] = .transactionCard(id: entryID, snapshot: snapshot, action: action)
    }

    private static func fetchAccount(id: UUID, context: ModelContext) throws -> Account {
        let descriptor = FetchDescriptor<Account>(predicate: #Predicate { $0.id == id })
        guard let account = try context.fetch(descriptor).first else {
            throw AIToolError("找不到对应的账户")
        }
        return account
    }

    private static func fetchLedger(id: UUID, context: ModelContext) throws -> Ledger {
        let descriptor = FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == id })
        guard let ledger = try context.fetch(descriptor).first else {
            throw AIToolError("找不到对应的账本")
        }
        return ledger
    }

    private static func statusLabel(for toolName: String) -> String {
        switch toolName {
        case "create_transaction": "正在创建流水…"
        case "update_transaction": "正在修改流水…"
        case "delete_transaction": "正在删除流水…"
        case "query_transactions": "正在查询流水…"
        case "list_accounts": "正在获取账户…"
        case "list_categories": "正在获取分类…"
        default: "正在处理…"
        }
    }
}
