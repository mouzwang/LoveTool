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
    private var client: AILLMClient
    private let maxToolRounds = 8
    private let maxHistoryMessages = 60

    private var streamingEntryID: UUID?
    private var processingEntryID: UUID?
    private var generationTask: Task<Void, Never>?

    init(configuration: AIAssistantConfiguration = .load(), defaultAccountID: UUID? = nil) {
        self.defaultAccountID = defaultAccountID
        self.client = AILLMClient(configuration: configuration)
    }

    func reloadConfiguration(configuration: AIAssistantConfiguration = .load()) {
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
        generationTask = Task { [weak self] in
            await self?.runConversationLoop(context: context)
        }
    }

    func stop() {
        guard isStreaming else { return }
        generationTask?.cancel()
        generationTask = nil
        isStreaming = false
        statusText = nil

        if let streamingEntryID {
            finalizeStreamingEntryOnStop(id: streamingEntryID)
            self.streamingEntryID = nil
        } else if let lastIndex = entries.indices.last,
                  case .assistantMessage(let id, _, _, _) = entries[lastIndex] {
            finalizeStreamingEntryOnStop(id: id)
        }
        if let processingEntryID {
            removeEntry(id: processingEntryID)
            self.processingEntryID = nil
        }
        HapticFeedback.tap()
    }

    private func finalizeStreamingEntryOnStop(id: UUID) {
        guard let index = entries.firstIndex(where: {
            if case .assistantMessage(let entryID, _, _, _) = $0 { return entryID == id } else { return false }
        }) else { return }

        if case .assistantMessage(let entryID, let text, var thinking, let options) = entries[index] {
            if var process = thinking {
                process.isFinished = true
                process.isCollapsed = true
                thinking = process
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalText = trimmed.isEmpty ? "*(已停止生成)*" : text + "\n\n*(已停止生成)*"
            entries[index] = .assistantMessage(id: entryID, text: finalText, thinking: thinking, options: options)
        }
    }

    private func runConversationLoop(context: ModelContext) async {
        isStreaming = true
        var fallbackResponse = ""
        defer {
            generationTask = nil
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
            if Task.isCancelled { break }
            let streamingID = UUID()
            streamingEntryID = streamingID
            entries.append(.assistantMessage(id: streamingID, text: "", thinking: nil, options: []))

            let result: AILLMStreamResult
            do {
                result = try await client.stream(
                    messages: trimmedAPIHistory(),
                    tools: AILedgerToolExecutor.toolDefinitions
                ) { [weak self] delta in
                    guard let self else { return }
                    switch delta {
                    case .thinking(let chunk):
                        await self.appendThinkingDelta(to: streamingID, delta: chunk)
                    case .content(let chunk):
                        await self.appendContentDelta(to: streamingID, delta: chunk)
                    }
                }
            } catch {
                if Task.isCancelled {
                    finalizeStreamingEntryOnStop(id: streamingID)
                    return
                }
                removeEntry(id: streamingID)
                entries.append(.errorMessage(id: UUID(), text: error.localizedDescription))
                return
            }

            if Task.isCancelled {
                finalizeStreamingEntryOnStop(id: streamingID)
                return
            }

            if result.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && result.toolCalls.isEmpty {
                removeEntry(id: streamingID)
                if fallbackResponse.isEmpty {
                    entries.append(.errorMessage(id: UUID(), text: AIAssistantError.invalidResponse.localizedDescription))
                } else {
                    entries.append(.assistantMessage(id: UUID(), text: fallbackResponse, thinking: nil, options: []))
                }
                return
            }

            apiMessages.append(.assistant(content: result.content, toolCalls: result.toolCalls.isEmpty ? nil : result.toolCalls))

            guard !result.toolCalls.isEmpty else {
                finalizeStreamingEntry(id: streamingID, content: result.content, reasoning: result.reasoningContent, context: context)
                streamingEntryID = nil
                return
            }

            removeEntry(id: streamingID)
            if !result.content.isEmpty {
                let thinking = result.reasoningContent.isEmpty ? nil : AIThinkingProcess(
                    rawText: result.reasoningContent,
                    summary: AIThinkingProcess.makeSummary(from: result.reasoningContent),
                    isFinished: true,
                    isCollapsed: true
                )
                let options = AIOptionExtractor.extract(from: result.content, context: context)
                entries.append(.assistantMessage(id: UUID(), text: result.content, thinking: thinking, options: options))
            }

            var batchSnapshots: [AITransactionSnapshot] = []
            var batchAction: AITransactionCardAction?

            for call in result.toolCalls {
                if Task.isCancelled { break }

                if call.name == "ask_clarification" {
                    let payload = (try? JSONSerialization.jsonObject(with: Data(call.argumentsJSON.utf8))) as? [String: Any] ?? [:]
                    let question = payload["question"] as? String ?? result.content
                    let options = payload["options"] as? [String] ?? []
                    apiMessages.append(.toolResult(id: call.id, name: call.name, payloadJSON: "{\"ok\":true}"))
                    let thinking = result.reasoningContent.isEmpty ? nil : AIThinkingProcess(
                        rawText: result.reasoningContent,
                        summary: AIThinkingProcess.makeSummary(from: result.reasoningContent),
                        isFinished: true,
                        isCollapsed: true
                    )
                    entries.append(.assistantMessage(id: UUID(), text: question.isEmpty ? "请选择：" : question, thinking: thinking, options: options))
                    statusText = nil
                    if let processingEntryID {
                        removeEntry(id: processingEntryID)
                        self.processingEntryID = nil
                    }
                    return
                }

                setProcessingStatus(Self.statusLabel(for: call.name))
                let execution = executor.execute(name: call.name, argumentsJSON: call.argumentsJSON)
                apiMessages.append(.toolResult(id: call.id, name: call.name, payloadJSON: execution.payloadJSON))

                if let snapshot = execution.snapshot, let action = execution.action {
                    batchSnapshots.append(snapshot)
                    batchAction = action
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

            if !batchSnapshots.isEmpty, let action = batchAction {
                if batchSnapshots.count == 1 {
                    entries.append(.transactionCard(id: UUID(), snapshot: batchSnapshots[0], action: action))
                } else {
                    entries.append(.batchTransactionCard(id: UUID(), snapshots: batchSnapshots, action: action, isExpanded: false))
                }
            }
            statusText = nil
            if let processingEntryID {
                removeEntry(id: processingEntryID)
                self.processingEntryID = nil
            }
        }
        if !Task.isCancelled && streamingEntryID != nil {
            entries.append(.errorMessage(id: UUID(), text: AIAssistantError.toolLoopExceeded.localizedDescription))
        }
    }

    private static func successText(for action: AITransactionCardAction) -> String {
        switch action {
        case .created: "已创建流水。"
        case .updated: "已更新流水。"
        case .deleted: "已删除流水。"
        }
    }

    func trimmedAPIHistory() -> [AIAssistantMessage] {
        Self.trimHistory(apiMessages, maxMessages: maxHistoryMessages)
    }

    static func trimHistory(_ messages: [AIAssistantMessage], maxMessages: Int) -> [AIAssistantMessage] {
        guard messages.count > maxMessages else { return messages }
        let system = messages.first { $0.role == "system" }
        let nonSystem = messages.filter { $0.role != "system" }

        let maxNonSystem = max(1, maxMessages - (system != nil ? 1 : 0))
        guard nonSystem.count > maxNonSystem else {
            var result: [AIAssistantMessage] = []
            if let system { result.append(system) }
            result.append(contentsOf: nonSystem)
            return result
        }

        // Locate all user message indices
        let userIndices = nonSystem.indices.filter { nonSystem[$0].role == "user" }

        // Find the earliest user index such that nonSystem[userIndex...] fits within maxNonSystem
        var chosenStartIndex: Int?
        for idx in userIndices {
            if (nonSystem.count - idx) <= maxNonSystem {
                chosenStartIndex = idx
                break
            }
        }

        // Fallback: If no single turn fits or no user message found, take latest user boundary or suffix
        let startIndex = chosenStartIndex ?? userIndices.last ?? (nonSystem.count - maxNonSystem)
        var sliced = Array(nonSystem[startIndex...])

        // Safeguard: Drop any leading tool messages (orphaned tool results)
        while let first = sliced.first, first.role == "tool" {
            sliced.removeFirst()
        }

        var result: [AIAssistantMessage] = []
        if let system { result.append(system) }
        result.append(contentsOf: sliced)
        return result
    }

    private func appendThinkingDelta(to id: UUID, delta: String) {
        guard let index = entries.lastIndex(where: {
            if case .assistantMessage(let entryID, _, _, _) = $0 { return entryID == id } else { return false }
        }) else { return }

        if case .assistantMessage(let entryID, let text, var thinking, let options) = entries[index] {
            var process = thinking ?? AIThinkingProcess(rawText: "", summary: "", isFinished: false, isCollapsed: false)
            process.rawText += delta
            process.summary = AIThinkingProcess.makeSummary(from: process.rawText)
            entries[index] = .assistantMessage(id: entryID, text: text, thinking: process, options: options)
        }
    }

    private func appendContentDelta(to id: UUID, delta: String) {
        guard let index = entries.lastIndex(where: {
            if case .assistantMessage(let entryID, _, _, _) = $0 { return entryID == id } else { return false }
        }) else { return }

        if case .assistantMessage(let entryID, var text, var thinking, let options) = entries[index] {
            if var process = thinking, !process.isFinished {
                process.isFinished = true
                process.isCollapsed = true
                thinking = process
            }
            text += delta
            entries[index] = .assistantMessage(id: entryID, text: text, thinking: thinking, options: options)
        }
    }

    private func finalizeStreamingEntry(id: UUID, content: String, reasoning: String, context: ModelContext) {
        guard let index = entries.firstIndex(where: {
            if case .assistantMessage(let entryID, _, _, _) = $0 { return entryID == id } else { return false }
        }) else { return }

        if case .assistantMessage(let entryID, _, var thinking, _) = entries[index] {
            if !reasoning.isEmpty || thinking != nil {
                var process = thinking ?? AIThinkingProcess()
                if !reasoning.isEmpty {
                    process.rawText = reasoning
                    process.summary = AIThinkingProcess.makeSummary(from: reasoning)
                }
                process.isFinished = true
                process.isCollapsed = true
                thinking = process
            }
            let options = AIOptionExtractor.extract(from: content, context: context)
            entries[index] = .assistantMessage(id: entryID, text: content, thinking: thinking, options: options)
        }
    }

    func toggleThinkingCollapsed(for entryID: UUID) {
        guard let index = entries.firstIndex(where: {
            if case .assistantMessage(let id, _, _, _) = $0 { return id == entryID } else { return false }
        }) else { return }

        if case .assistantMessage(let id, let text, var thinking, let options) = entries[index], var process = thinking {
            process.isCollapsed.toggle()
            entries[index] = .assistantMessage(id: id, text: text, thinking: process, options: options)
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
            } else {
                ledger = ActiveLedgerManager.shared.resolveActiveLedger(in: context)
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

    func updateEntryCategory(
        cardEntryID: UUID,
        snapshot: AITransactionSnapshot,
        newCategoryName: String,
        newCategorySourceIdentifier: String?,
        context: ModelContext
    ) {
        do {
            let id = snapshot.id
            let descriptor = FetchDescriptor<LedgerEntry>(
                predicate: #Predicate { $0.id == id }
            )
            guard let entry = try context.fetch(descriptor).first else {
                throw AIToolError("流水已不存在")
            }
            entry.categoryName = newCategoryName
            entry.categorySourceIdentifier = newCategorySourceIdentifier
            entry.updatedAt = .now
            try context.save()
            let newSnapshot = AILedgerToolExecutor.snapshot(of: entry)
            replaceCard(entryID: cardEntryID, snapshot: newSnapshot, action: .updated)
        } catch {
            entries.append(.errorMessage(id: UUID(), text: "修改分类失败：\(error.localizedDescription)"))
        }
    }

    func updateEntryAccount(
        cardEntryID: UUID,
        snapshot: AITransactionSnapshot,
        newAccountID: UUID,
        context: ModelContext
    ) {
        do {
            let id = snapshot.id
            let descriptor = FetchDescriptor<LedgerEntry>(
                predicate: #Predicate { $0.id == id }
            )
            guard let entry = try context.fetch(descriptor).first else {
                throw AIToolError("流水已不存在")
            }
            let source = try Self.fetchAccount(id: newAccountID, context: context)
            var destination: Account?
            if let destinationID = snapshot.destinationAccountID {
                destination = try? Self.fetchAccount(id: destinationID, context: context)
            }
            var ledger: Ledger?
            if let ledgerID = snapshot.ledgerID {
                ledger = try? Self.fetchLedger(id: ledgerID, context: context)
            }
            let draft = TransactionDraft(
                kind: entry.kind,
                amountMinor: entry.amountMinor,
                categoryName: entry.categoryName,
                categorySourceIdentifier: entry.categorySourceIdentifier,
                note: entry.note,
                occurredAt: entry.occurredAt,
                sourceAccount: source,
                destinationAccount: destination,
                ledger: ledger ?? source.ledger
            )
            let updated = try TransactionWriter.save(draft: draft, editing: entry, in: context)
            let newSnapshot = AILedgerToolExecutor.snapshot(of: updated)
            replaceCard(entryID: cardEntryID, snapshot: newSnapshot, action: .updated)
        } catch {
            entries.append(.errorMessage(id: UUID(), text: "修改账户失败：\(error.localizedDescription)"))
        }
    }

    func refreshCard(for entryID: UUID, context: ModelContext) {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.id == entryID }
        )
        guard let entry = try? context.fetch(descriptor).first else { return }
        let updatedSnapshot = AILedgerToolExecutor.snapshot(of: entry)
        guard let index = entries.firstIndex(where: {
            if case .transactionCard(_, let snapshot, _) = $0 { return snapshot.id == entryID } else { return false }
        }) else { return }
        if case .transactionCard(let cardID, _, _) = entries[index] {
            entries[index] = .transactionCard(id: cardID, snapshot: updatedSnapshot, action: .updated)
        }
    }

    func appendCardForTesting(id: UUID, snapshot: AITransactionSnapshot, action: AITransactionCardAction = .created) {
        entries.append(.transactionCard(id: id, snapshot: snapshot, action: action))
    }

    func appendBatchCardForTesting(id: UUID, snapshots: [AITransactionSnapshot], action: AITransactionCardAction = .created, isExpanded: Bool = false) {
        entries.append(.batchTransactionCard(id: id, snapshots: snapshots, action: action, isExpanded: isExpanded))
    }

    func appendAssistantMessageForTesting(id: UUID, text: String, thinking: AIThinkingProcess? = nil, options: [String] = []) {
        entries.append(.assistantMessage(id: id, text: text, thinking: thinking, options: options))
    }

    func toggleBatchExpanded(for cardEntryID: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == cardEntryID }) else { return }
        if case .batchTransactionCard(let id, let snapshots, let action, let isExpanded) = entries[index] {
            entries[index] = .batchTransactionCard(id: id, snapshots: snapshots, action: action, isExpanded: !isExpanded)
        }
    }

    func undoBatch(cardEntryID: UUID, snapshots: [AITransactionSnapshot], context: ModelContext) {
        do {
            for snapshot in snapshots {
                let id = snapshot.id
                let descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == id })
                if let entry = try context.fetch(descriptor).first {
                    try TransactionWriter.delete(entry, in: context)
                }
            }
            replaceBatchCardAction(entryID: cardEntryID, action: .deleted)
        } catch {
            entries.append(.errorMessage(id: UUID(), text: "批量撤销失败：\(error.localizedDescription)"))
        }
    }

    func undoBatchDelete(cardEntryID: UUID, snapshots: [AITransactionSnapshot], context: ModelContext) {
        do {
            var restored: [AITransactionSnapshot] = []
            for snapshot in snapshots {
                guard let sourceID = snapshot.sourceAccountID else { continue }
                let source = try Self.fetchAccount(id: sourceID, context: context)
                var destination: Account?
                if let destinationID = snapshot.destinationAccountID {
                    destination = try Self.fetchAccount(id: destinationID, context: context)
                }
                var ledger: Ledger?
                if let ledgerID = snapshot.ledgerID {
                    ledger = try Self.fetchLedger(id: ledgerID, context: context)
                } else {
                    ledger = ActiveLedgerManager.shared.resolveActiveLedger(in: context)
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
                restored.append(AILedgerToolExecutor.snapshot(of: entry))
            }
            replaceBatchCard(entryID: cardEntryID, snapshots: restored, action: .created)
        } catch {
            entries.append(.errorMessage(id: UUID(), text: "恢复流水失败：\(error.localizedDescription)"))
        }
    }

    func refreshBatchCard(cardEntryID: UUID, context: ModelContext) {
        guard let index = entries.firstIndex(where: { $0.id == cardEntryID }) else { return }
        if case .batchTransactionCard(let id, let snapshots, let action, let isExpanded) = entries[index] {
            var updatedSnapshots: [AITransactionSnapshot] = []
            for snapshot in snapshots {
                let sID = snapshot.id
                let descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == sID })
                if let entry = try? context.fetch(descriptor).first {
                    updatedSnapshots.append(AILedgerToolExecutor.snapshot(of: entry))
                } else {
                    updatedSnapshots.append(snapshot)
                }
            }
            entries[index] = .batchTransactionCard(id: id, snapshots: updatedSnapshots, action: action, isExpanded: isExpanded)
        }
    }

    private func replaceBatchCardAction(entryID: UUID, action: AITransactionCardAction) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        if case .batchTransactionCard(let id, let snapshots, _, let isExpanded) = entries[index] {
            entries[index] = .batchTransactionCard(id: id, snapshots: snapshots, action: action, isExpanded: isExpanded)
        }
    }

    private func replaceBatchCard(entryID: UUID, snapshots: [AITransactionSnapshot], action: AITransactionCardAction) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        if case .batchTransactionCard(let id, _, _, let isExpanded) = entries[index] {
            entries[index] = .batchTransactionCard(id: id, snapshots: snapshots, action: action, isExpanded: isExpanded)
        }
    }

    func setStreamingForTesting(_ streaming: Bool) {
        self.isStreaming = streaming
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
