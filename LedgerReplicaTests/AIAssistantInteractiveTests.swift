import SwiftData
import XCTest
@testable import LedgerReplica

@MainActor
final class AIAssistantInteractiveTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        let schema = Schema(versionedSchema: LedgerSchemaV3.self)
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [configuration])
        context = container.mainContext
    }

    override func tearDown() {
        container = nil
        context = nil
    }

    func testInPlaceCategoryUpdateModifiesEntryAndRefreshesCard() throws {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(
            name: "招商银行",
            kind: .debitCard,
            typeName: "储蓄卡",
            systemSymbol: "creditcard.fill",
            colorHex: "F6B51F",
            openingBalanceMinor: 10_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: 3_500,
            categoryName: "餐饮",
            categorySourceIdentifier: "cat-food",
            note: "午餐快餐",
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        let entry = try TransactionWriter.save(draft: draft, in: context)
        let initialSnapshot = AILedgerToolExecutor.snapshot(of: entry)

        let session = AIAssistantSession()
        let cardID = UUID()

        // Inject card directly into session entries
        session.appendCardForTesting(id: cardID, snapshot: initialSnapshot)
        XCTAssertEqual(entry.categoryName, "餐饮")

        // Update category in-place
        session.updateEntryCategory(
            cardEntryID: cardID,
            snapshot: initialSnapshot,
            newCategoryName: "交通",
            newCategorySourceIdentifier: "cat-transport",
            context: context
        )

        XCTAssertEqual(entry.categoryName, "交通")
        XCTAssertEqual(entry.categorySourceIdentifier, "cat-transport")

        // Check that session entry was updated to the new snapshot
        if case .transactionCard(_, let updatedSnapshot, let action) = session.entries.first {
            XCTAssertEqual(action, .updated)
            XCTAssertEqual(updatedSnapshot.categoryName, "交通")
        } else {
            XCTFail("Session entries should contain the updated transaction card")
        }
    }

    func testInPlaceAccountUpdateAdjustsDoubleEntryBalances() throws {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let alipay = Account(
            name: "支付宝",
            kind: .mobileWallet,
            typeName: "网络账户",
            systemSymbol: "wallet.pass.fill",
            colorHex: "087FF5",
            openingBalanceMinor: 100_000,
            ledger: ledger
        )
        let wechat = Account(
            name: "微信钱包",
            kind: .mobileWallet,
            typeName: "网络账户",
            systemSymbol: "wallet.pass.fill",
            colorHex: "27C76F",
            openingBalanceMinor: 50_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(alipay)
        context.insert(wechat)

        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: 4_000,
            categoryName: "咖啡",
            categorySourceIdentifier: "cat-coffee",
            note: "下午茶",
            occurredAt: .now,
            sourceAccount: alipay,
            destinationAccount: nil,
            ledger: ledger
        )
        let entry = try TransactionWriter.save(draft: draft, in: context)
        XCTAssertEqual(alipay.currentBalanceMinor, 96_000)
        XCTAssertEqual(wechat.currentBalanceMinor, 50_000)

        let snapshot = AILedgerToolExecutor.snapshot(of: entry)
        let session = AIAssistantSession()
        let cardID = UUID()

        // Inject card directly into session entries
        session.appendCardForTesting(id: cardID, snapshot: snapshot)

        // Perform in-place account switch from Alipay to WeChat
        session.updateEntryAccount(
            cardEntryID: cardID,
            snapshot: snapshot,
            newAccountID: wechat.id,
            context: context
        )

        // Double-entry verification
        XCTAssertEqual(entry.accountDisplayText, "微信钱包")
        XCTAssertEqual(alipay.currentBalanceMinor, 100_000, "Old account balance must be restored")
        XCTAssertEqual(wechat.currentBalanceMinor, 46_000, "New account balance must be debited by 4000")

        if case .transactionCard(_, let updatedSnapshot, let action) = session.entries.first {
            XCTAssertEqual(action, .updated)
            XCTAssertEqual(updatedSnapshot.accountDisplayText, "微信钱包")
        } else {
            XCTFail("Expected updated card in session")
        }
    }

    func testRefreshCardSynchronizesExternalEdits() throws {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(
            name: "现金",
            kind: .cash,
            typeName: "现金",
            systemSymbol: "banknote.fill",
            colorHex: "27C76F",
            openingBalanceMinor: 20_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        let draft = TransactionDraft(
            kind: .expense,
            amountMinor: 2_000,
            categoryName: "日用",
            categorySourceIdentifier: "cat-daily",
            note: "纸巾",
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        let entry = try TransactionWriter.save(draft: draft, in: context)
        let snapshot = AILedgerToolExecutor.snapshot(of: entry)
        let session = AIAssistantSession()
        let cardID = UUID()
        session.appendCardForTesting(id: cardID, snapshot: snapshot)

        // Simulate external editor modifying amount from 20 to 50
        let updatedDraft = TransactionDraft(
            kind: .expense,
            amountMinor: 5_000,
            categoryName: "日用",
            categorySourceIdentifier: "cat-daily",
            note: "纸巾与洗手液",
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        _ = try TransactionWriter.save(draft: updatedDraft, editing: entry, in: context)

        // Card still has 2000 minor units
        if case .transactionCard(_, let beforeRefresh, _) = session.entries.first {
            XCTAssertEqual(beforeRefresh.amountMinor, 2_000)
        }

        // Call refreshCard
        session.refreshCard(for: entry.id, context: context)

        // Card should now have 5000 minor units
        if case .transactionCard(_, let afterRefresh, let action) = session.entries.first {
            XCTAssertEqual(action, .updated)
            XCTAssertEqual(afterRefresh.amountMinor, 5_000)
            XCTAssertEqual(afterRefresh.note, "纸巾与洗手液")
        } else {
            XCTFail("Expected refreshed card in session entries")
        }
    }

    func testSessionStopTerminatesStreamingAndFinalizesEntries() {
        let session = AIAssistantSession()
        let streamingID = UUID()
        session.setStreamingForTesting(true)
        session.appendAssistantMessageForTesting(
            id: streamingID,
            text: "正在为您记录流水",
            thinking: AIThinkingProcess(rawText: "分析中", summary: "分析中", isFinished: false, isCollapsed: false)
        )

        XCTAssertTrue(session.isStreaming)

        // User triggers stop
        session.stop()

        XCTAssertFalse(session.isStreaming)
        XCTAssertNil(session.statusText)

        guard let entry = session.entries.first,
              case .assistantMessage(_, let text, let thinking, _) = entry else {
            XCTFail("Expected assistant message after stop")
            return
        }
        XCTAssertTrue(text.contains("*(已停止生成)*"))
        XCTAssertEqual(thinking?.isFinished, true)
        XCTAssertEqual(thinking?.isCollapsed, true)
    }

    func testThinkingProcessSummaryAndAutoCollapseToggle() {
        // 1. Test makeSummary
        let rawThinking = """
        <think>
        思考过程第一行：用户想要记一笔餐饮支出，金额为 35 元。
        正在核对支付宝账户余额与相关分类。
        </think>
        """
        let summary = AIThinkingProcess.makeSummary(from: rawThinking)
        XCTAssertTrue(summary.contains("正在核对支付宝账户余额"))

        // 2. Test toggleThinkingCollapsed
        let session = AIAssistantSession()
        let msgID = UUID()
        let initialThinking = AIThinkingProcess(
            rawText: rawThinking,
            summary: summary,
            isFinished: true,
            isCollapsed: true
        )
        session.appendAssistantMessageForTesting(id: msgID, text: "已为您完成记账。", thinking: initialThinking)

        // Initially collapsed
        if case .assistantMessage(_, _, let thinking, _) = session.entries.first {
            XCTAssertEqual(thinking?.isCollapsed, true)
        }

        // Toggle to expanded
        session.toggleThinkingCollapsed(for: msgID)
        if case .assistantMessage(_, _, let thinking, _) = session.entries.first {
            XCTAssertEqual(thinking?.isCollapsed, false)
        }

        // Toggle back to collapsed
        session.toggleThinkingCollapsed(for: msgID)
        if case .assistantMessage(_, _, let thinking, _) = session.entries.first {
            XCTAssertEqual(thinking?.isCollapsed, true)
        }
    }

    func testConversationManagerMultiSessionOperations() {
        let manager = AIAssistantConversationManager()
        XCTAssertEqual(manager.conversations.count, 1)
        let initialConvID = manager.activeConversationID

        // 1. Auto title update on first user message
        manager.updateTitleIfNeeded(for: initialConvID, fromUserMessage: "记一笔午饭 35 块，用支付宝")
        XCTAssertEqual(manager.activeConversation.title, "记一笔午饭 35 块，用支付…")

        // 2. Create new conversation
        let newConv = manager.createNewConversation()
        XCTAssertEqual(manager.conversations.count, 2)
        XCTAssertEqual(manager.activeConversationID, newConv.id)
        XCTAssertEqual(newConv.title, "新会话")

        // 3. Switch conversation
        manager.switchConversation(to: initialConvID)
        XCTAssertEqual(manager.activeConversationID, initialConvID)

        // 4. Delete conversation
        manager.deleteConversation(id: initialConvID)
        XCTAssertEqual(manager.conversations.count, 1)
        XCTAssertEqual(manager.activeConversationID, newConv.id)
    }

    func testVoiceInputControllerAccumulatesAcrossPauses() {
        let controller = AIVoiceInputController()
        var recordedTranscripts: [String] = []
        controller.onTranscriptChange = { text in
            recordedTranscripts.append(text)
        }

        // 1. Initial utterance streaming
        controller.processSegment("帮我记一笔", isFinal: false)
        XCTAssertEqual(controller.transcript, "帮我记一笔")

        controller.processSegment("帮我记一笔生活费", isFinal: false)
        XCTAssertEqual(controller.transcript, "帮我记一笔生活费")

        // 2. Pause: on-device recognizer resets buffer and emits new utterance "两百块"
        controller.processSegment("两百块", isFinal: false)
        XCTAssertEqual(controller.transcript, "帮我记一笔生活费两百块")

        controller.processSegment("两百块钱", isFinal: false)
        XCTAssertEqual(controller.transcript, "帮我记一笔生活费两百块钱")

        // 3. Second pause: recognizer resets buffer and emits "微信支付"
        controller.processSegment("微信支付", isFinal: false)
        XCTAssertEqual(controller.transcript, "帮我记一笔生活费两百块钱微信支付")

        // 4. Stop commits any trailing incoming segment
        controller.stop()
        XCTAssertEqual(controller.transcript, "帮我记一笔生活费两百块钱微信支付")
    }

    func testVoiceInputControllerContinuationAndCorrectionLogic() {
        // Prefix continuation
        XCTAssertTrue(AIVoiceInputController.isContinuation(last: "帮我记一笔", current: "帮我记一笔生活费"))
        XCTAssertTrue(AIVoiceInputController.isContinuation(last: "帮我记一笔生活费", current: "帮我记一笔"))

        // Phonetic correction of same phrase
        XCTAssertTrue(AIVoiceInputController.isContinuation(last: "记一笔生活废", current: "记一笔生活费"))

        // Distinct utterance after silence pause
        XCTAssertFalse(AIVoiceInputController.isContinuation(last: "记一笔生活费", current: "两百块"))
        XCTAssertFalse(AIVoiceInputController.isContinuation(last: "两百块", current: "微信支付"))

        // Phrase concatenation
        XCTAssertEqual(AIVoiceInputController.appendPhrase("生活费", "两百"), "生活费两百")
        XCTAssertEqual(AIVoiceInputController.appendPhrase("Apple", "Pay"), "Apple Pay")
        XCTAssertEqual(AIVoiceInputController.appendPhrase("", "今天花费"), "今天花费")
        XCTAssertEqual(AIVoiceInputController.appendPhrase("今天花费", ""), "今天花费")
    }

    func testAILedgerToolExecutorSystemPromptAndToolDefinitionIncludeNoteGuidance() {
        let executor = AILedgerToolExecutor(context: context)
        let prompt = executor.systemPrompt()

        // Verify system prompt enforces note extraction
        XCTAssertTrue(prompt.contains("备注提炼原则（重要）"))
        XCTAssertTrue(prompt.contains("生活费"))

        // Verify tool definition has explicit note extraction instructions
        let tools = AILedgerToolExecutor.toolDefinitions
        guard let createTool = tools.first(where: {
            ($0["function"] as? [String: Any])?["name"] as? String == "create_transaction"
        }),
        let functionDef = createTool["function"] as? [String: Any],
        let params = functionDef["parameters"] as? [String: Any],
        let props = params["properties"] as? [String: Any],
        let noteProp = props["note"] as? [String: Any],
        let description = noteProp["description"] as? String else {
            XCTFail("create_transaction note definition not found")
            return
        }

        XCTAssertTrue(description.contains("主动提炼"))
        XCTAssertTrue(description.contains("生活费"))
    }

    func testOptionExtractorBracketedAndAccountHeuristics() throws {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let wechat = Account(
            name: "微信钱包",
            kind: .mobileWallet,
            typeName: "网络账户",
            systemSymbol: "wallet.pass.fill",
            colorHex: "27C76F",
            openingBalanceMinor: 50_000,
            ledger: ledger
        )
        let alipay = Account(
            name: "支付宝",
            kind: .mobileWallet,
            typeName: "网络账户",
            systemSymbol: "wallet.pass.fill",
            colorHex: "087FF5",
            openingBalanceMinor: 100_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(wechat)
        context.insert(alipay)

        // 1. Bracketed options
        let bracketedText = "已为您准备好记账，请确认支付方式：[微信支付 | 支付宝 | 现金]"
        let bracketedOptions = AIOptionExtractor.extract(from: bracketedText, context: context)
        XCTAssertEqual(bracketedOptions, ["微信支付", "支付宝", "现金"])

        // 2. Account inquiry heuristic
        let accountQuestion = "请问这笔 35 元是使用微信钱包还是支付宝支付的？"
        let accountOptions = AIOptionExtractor.extract(from: accountQuestion, context: context)
        XCTAssertTrue(accountOptions.contains("微信钱包"))
        XCTAssertTrue(accountOptions.contains("支付宝"))

        // 3. Fallback accounts when question asks for account
        let generalAccountQuestion = "好的，请问应该记录在哪个账户呢？"
        let fallbackOptions = AIOptionExtractor.extract(from: generalAccountQuestion, context: context)
        XCTAssertFalse(fallbackOptions.isEmpty)
        XCTAssertTrue(fallbackOptions.contains(where: { $0 == "微信钱包" || $0 == "支付宝" }))
    }

    func testAskClarificationToolDefinitionAndExecution() {
        let tools = AILedgerToolExecutor.toolDefinitions
        guard let clarifyTool = tools.first(where: {
            ($0["function"] as? [String: Any])?["name"] as? String == "ask_clarification"
        }) else {
            XCTFail("ask_clarification tool not found in definitions")
            return
        }
        XCTAssertNotNil(clarifyTool)

        let executor = AILedgerToolExecutor(context: context)
        let argumentsJSON = """
        {"question": "请问这笔午餐是用微信还是支付宝支付？", "options": ["微信钱包", "支付宝"]}
        """
        let result = executor.execute(name: "ask_clarification", argumentsJSON: argumentsJSON)
        XCTAssertNil(result.snapshot)
        XCTAssertNil(result.action)

        let data = Data(result.payloadJSON.utf8)
        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        XCTAssertEqual(payload?["ok"] as? Bool, true)
        XCTAssertEqual(payload?["question"] as? String, "请问这笔午餐是用微信还是支付宝支付？")
        XCTAssertEqual(payload?["options"] as? [String], ["微信钱包", "支付宝"])
    }

    func testBatchTransactionCardAggregationAndUndoOperations() throws {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(
            name: "支付宝",
            kind: .mobileWallet,
            typeName: "网络账户",
            systemSymbol: "wallet.pass.fill",
            colorHex: "087FF5",
            openingBalanceMinor: 200_000,
            ledger: ledger
        )
        context.insert(ledger)
        context.insert(account)

        let draft1 = TransactionDraft(
            kind: .expense,
            amountMinor: 3_000,
            categoryName: "餐饮",
            categorySourceIdentifier: "cat-food",
            note: "午餐快餐",
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        let draft2 = TransactionDraft(
            kind: .expense,
            amountMinor: 1_800,
            categoryName: "咖啡",
            categorySourceIdentifier: "cat-coffee",
            note: "冰美式",
            occurredAt: .now,
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )
        let entry1 = try TransactionWriter.save(draft: draft1, in: context)
        let entry2 = try TransactionWriter.save(draft: draft2, in: context)

        let snapshot1 = AILedgerToolExecutor.snapshot(of: entry1)
        let snapshot2 = AILedgerToolExecutor.snapshot(of: entry2)

        let session = AIAssistantSession()
        let batchCardID = UUID()

        // 1. Append batch card
        session.appendBatchCardForTesting(
            id: batchCardID,
            snapshots: [snapshot1, snapshot2],
            action: .created,
            isExpanded: false
        )
        XCTAssertEqual(session.entries.count, 1)

        // 2. Toggle expand
        session.toggleBatchExpanded(for: batchCardID)
        if case .batchTransactionCard(_, _, _, let isExpanded) = session.entries.first {
            XCTAssertTrue(isExpanded)
        } else {
            XCTFail("Expected batch transaction card")
        }

        session.toggleBatchExpanded(for: batchCardID)
        if case .batchTransactionCard(_, _, _, let isExpanded) = session.entries.first {
            XCTAssertFalse(isExpanded)
        }

        // 3. Batch Undo: Deletes both transactions from database
        session.undoBatch(cardEntryID: batchCardID, snapshots: [snapshot1, snapshot2], context: context)
        if case .batchTransactionCard(_, _, let action, _) = session.entries.first {
            XCTAssertEqual(action, .deleted)
        }

        let targetId1 = entry1.id
        let targetId2 = entry2.id
        let desc1 = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == targetId1 })
        let desc2 = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == targetId2 })
        XCTAssertEqual(try context.fetch(desc1).count, 0)
        XCTAssertEqual(try context.fetch(desc2).count, 0)

        // 4. Batch Undo Delete: Restores transactions
        session.undoBatchDelete(cardEntryID: batchCardID, snapshots: [snapshot1, snapshot2], context: context)
        if case .batchTransactionCard(_, let restoredSnapshots, let action, _) = session.entries.first {
            XCTAssertEqual(action, .created)
            XCTAssertEqual(restoredSnapshots.count, 2)
        }
        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(allEntries.count, 2)
    }

    func testOptionExtractorUsageBasedSmartRanking() throws {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let accountA = Account(name: "冷门银行卡", kind: .debitCard, typeName: "储蓄卡", systemSymbol: "creditcard", colorHex: "333333", sortOrder: 0, ledger: ledger)
        let accountB = Account(name: "高频微信", kind: .mobileWallet, typeName: "网络账户", systemSymbol: "wallet.pass", colorHex: "27C76F", sortOrder: 1, ledger: ledger)
        let accountC = Account(name: "次频支付宝", kind: .mobileWallet, typeName: "网络账户", systemSymbol: "wallet.pass", colorHex: "087FF5", sortOrder: 2, ledger: ledger)
        context.insert(ledger)
        context.insert(accountA)
        context.insert(accountB)
        context.insert(accountC)

        // Insert recent ledger entries: 3 for accountB, 1 for accountC, 0 for accountA
        for i in 0..<3 {
            let entry = LedgerEntry(
                kind: .expense,
                amountMinor: 2000,
                categoryName: "餐饮",
                accountDisplayText: "高频微信",
                occurredAt: Date().addingTimeInterval(Double(-i * 100)),
                ledger: ledger
            )
            context.insert(entry)
        }
        let entryC = LedgerEntry(
            kind: .expense,
            amountMinor: 1500,
            categoryName: "日用",
            accountDisplayText: "次频支付宝",
            occurredAt: Date().addingTimeInterval(-500),
            ledger: ledger
        )
        context.insert(entryC)
        try context.save()

        // Verify rankAccountsByUsage
        let ranked = AIOptionExtractor.rankAccountsByUsage(accounts: [accountA, accountB, accountC], context: context)
        XCTAssertEqual(ranked.first?.name, "高频微信", "高频使用账户应排在第一位")
        XCTAssertEqual(ranked[1].name, "次频支付宝", "次频使用账户应排在第二位")
        XCTAssertEqual(ranked.last?.name, "冷门银行卡", "零使用账户应排在最后")

        // Verify extract fallback picks high frequency accounts first
        let options = AIOptionExtractor.extract(from: "请问应该记录在哪个账户呢？", context: context)
        XCTAssertEqual(options.first, "高频微信")
        XCTAssertTrue(options.contains("次频支付宝"))
    }

    func testOptionExtractorDetectClarificationKind() {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        let account = Account(name: "招商信用卡", kind: .creditCard, typeName: "信用卡", systemSymbol: "creditcard", colorHex: "E53935", sortOrder: 0, ledger: ledger)
        let category = LedgerCategory(name: "餐饮美食", kind: .expense, systemSymbol: "fork.knife", colorHex: "FF9500", sortOrder: 0, ledger: ledger)
        context.insert(ledger)
        context.insert(account)
        context.insert(category)

        // 1. Account detection by explicit option match
        let kind1 = AIOptionExtractor.detectClarificationKind(text: "请选择扣款渠道", options: ["招商信用卡", "其他"], context: context)
        XCTAssertEqual(kind1, .account)

        // 2. Account detection by inquiry keywords
        let kind2 = AIOptionExtractor.detectClarificationKind(text: "请问这笔支出是用哪个账户支付的？", options: [], context: context)
        XCTAssertEqual(kind2, .account)

        // 3. Category detection by explicit option match
        let kind3 = AIOptionExtractor.detectClarificationKind(text: "请确认分类", options: ["餐饮美食"], context: context)
        XCTAssertEqual(kind3, .category)

        // 4. Category detection by keywords
        let kind4 = AIOptionExtractor.detectClarificationKind(text: "请问这笔钱属于什么分类？", options: [], context: context)
        XCTAssertEqual(kind4, .category)

        // 5. Unrelated prompt
        let kind5 = AIOptionExtractor.detectClarificationKind(text: "确定要放弃修改吗？", options: ["确定", "取消"], context: context)
        XCTAssertEqual(kind5, .none)
    }

    func testTrimHistoryPreservesSystemAndToolCallIntegrity() {
        let messages: [AIAssistantMessage] = [
            .system("System instructions"),
            .user("Round 1"),
            .assistant(content: "Reply 1", toolCalls: nil),
            .user("Round 2"),
            .assistant(content: nil, toolCalls: [AIToolCall(id: "call_1", name: "query", argumentsJSON: "{}")]),
            .toolResult(id: "call_1", name: "query", payloadJSON: "{\"result\":1}"),
            .assistant(content: "Reply 2", toolCalls: nil),
            .user("Round 3"),
            .assistant(content: nil, toolCalls: [AIToolCall(id: "call_2", name: "save", argumentsJSON: "{}")]),
            .toolResult(id: "call_2", name: "save", payloadJSON: "{\"ok\":true}"),
            .assistant(content: "Reply 3", toolCalls: nil)
        ]

        let trimmed = AIAssistantSession.trimHistory(messages, maxMessages: 6)
        XCTAssertEqual(trimmed.first?.role, "system")
        XCTAssertEqual(trimmed[1].role, "user")
        XCTAssertEqual(trimmed[1].content, "Round 3")
        XCTAssertEqual(trimmed[2].role, "assistant")
        XCTAssertEqual(trimmed[2].toolCalls?.first?.id, "call_2")
        XCTAssertEqual(trimmed[3].role, "tool")
        XCTAssertEqual(trimmed[3].toolCallID, "call_2")
        XCTAssertEqual(trimmed[4].role, "assistant")
        XCTAssertEqual(trimmed[4].content, "Reply 3")
        XCTAssertEqual(trimmed.count, 5)
    }

    func testThinkTagStreamParserSplitsChunksAndBuffers() {
        var parser = ThinkTagStreamParser()
        let chunks = [
            "Hello, ",
            "<thi",
            "nk>Let me consider",
            " the options carefully.</th",
            "ink>Done!",
            " Additional message."
        ]

        var deltas: [ThinkTagStreamParser.Delta] = []
        for chunk in chunks {
            deltas.append(contentsOf: parser.process(chunk: chunk))
        }
        deltas.append(contentsOf: parser.finish())

        var contentText = ""
        var thinkingText = ""
        for delta in deltas {
            switch delta {
            case .content(let s): contentText += s
            case .thinking(let s): thinkingText += s
            }
        }

        XCTAssertEqual(contentText, "Hello, Done! Additional message.")
        XCTAssertEqual(thinkingText, "Let me consider the options carefully.")
        XCTAssertFalse(parser.isInsideThinkTag)
    }

    func testThinkTagStreamParserHandlesNonThinkAngleBrackets() {
        var parser = ThinkTagStreamParser()
        let chunks = ["This is < 5 and > 2", " and <this is not think> end"]
        var deltas: [ThinkTagStreamParser.Delta] = []
        for chunk in chunks {
            deltas.append(contentsOf: parser.process(chunk: chunk))
        }
        deltas.append(contentsOf: parser.finish())

        var contentText = ""
        var thinkingText = ""
        for delta in deltas {
            switch delta {
            case .content(let s): contentText += s
            case .thinking(let s): thinkingText += s
            }
        }

        XCTAssertEqual(contentText, "This is < 5 and > 2 and <this is not think> end")
        XCTAssertTrue(thinkingText.isEmpty)
    }
}
