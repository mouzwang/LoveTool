import SwiftData
import SwiftUI

struct AIAssistantView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(TransactionCatalog.self) private var catalog
    let defaultAccountID: UUID?
    let defaultAccountName: String?
    @Bindable var manager: AIAssistantConversationManager
    @State private var editingEntry: LedgerEntry?
    @State private var cachedAccountNames: Set<String> = []
    @State private var cachedCategoryNames: Set<String> = []

    init(
        manager: AIAssistantConversationManager = .shared,
        defaultAccountID: UUID? = nil,
        defaultAccountName: String? = nil
    ) {
        self.manager = manager
        self.defaultAccountID = defaultAccountID
        self.defaultAccountName = defaultAccountName
    }

    init(session: AIAssistantSession, defaultAccountName: String? = nil) {
        self.manager = AIAssistantConversationManager(initialSession: session)
        self.defaultAccountID = nil
        self.defaultAccountName = defaultAccountName
    }

    private var session: AIAssistantSession {
        manager.activeSession
    }

    var body: some View {
        let activeSession = manager.activeSession
        NavigationStack {
            Group {
                if activeSession.isConfigured {
                    VStack(spacing: 0) {
                        if let defaultAccountName {
                            Text("当前账户：\(defaultAccountName)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                        }
                        AIMessageListView(
                            session: activeSession,
                            manager: manager,
                            selectableAccountNames: cachedAccountNames,
                            categoryNames: cachedCategoryNames,
                            onOpenEditor: openEditor(id:),
                            onCatalogRefresh: {
                                catalog.refresh(from: modelContext)
                                rebuildClarificationNameCache()
                            }
                        )
                        AIInputBarView(
                            session: activeSession,
                            manager: manager
                        )
                    }
                    .background(AppTheme.canvas)
                } else {
                    unconfiguredContent
                }
            }
            .navigationTitle("AI 记账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    historyMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editingEntry) { entry in
                TransactionEditorView(entry: entry, onDismiss: {
                    session.refreshCard(for: entry.id, context: modelContext)
                    editingEntry = nil
                    catalog.refresh(from: modelContext)
                    rebuildClarificationNameCache()
                })
            }
            .onAppear {
                session.reloadConfiguration()
                if !catalog.isReady {
                    catalog.refresh(from: modelContext)
                }
                rebuildClarificationNameCache()
            }
            .onChange(of: catalog.accounts) { _, _ in
                rebuildClarificationNameCache()
            }
        }
    }

    private func rebuildClarificationNameCache() {
        cachedAccountNames = Set(
            catalog.accounts
                .filter { !$0.isArchived && $0.isSelectable }
                .map(\.name)
        )
        let categories = (try? modelContext.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        cachedCategoryNames = Set(categories.filter { !$0.isArchived }.map(\.name))
    }

    private var historyMenu: some View {
        Menu {
            Section {
                Button {
                    HapticFeedback.tap()
                    _ = manager.createNewConversation(defaultAccountID: defaultAccountID)
                } label: {
                    Label("新建会话", systemImage: "plus.bubble")
                }
                .accessibilityIdentifier("ai-menu-new-conversation")
            }

            if !manager.conversations.isEmpty {
                Section("历史会话") {
                    ForEach(manager.conversations) { conv in
                        Button {
                            HapticFeedback.tap()
                            manager.switchConversation(to: conv.id)
                        } label: {
                            HStack {
                                Text(conv.title)
                                if conv.id == manager.activeConversationID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .accessibilityIdentifier("ai-conversation-\(conv.id.uuidString)")
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    HapticFeedback.tap()
                    manager.deleteConversation(id: manager.activeConversationID, defaultAccountID: defaultAccountID)
                } label: {
                    Label("删除当前会话", systemImage: "trash")
                }
                .accessibilityIdentifier("ai-menu-delete-conversation")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 13, weight: .medium))
                Text(manager.activeConversation.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: 100, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.12), in: Capsule())
        }
        .accessibilityIdentifier("ai-history-menu")
    }

    private func openEditor(id: UUID) {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.id == id }
        )
        editingEntry = try? modelContext.fetch(descriptor).first
    }

    private var unconfiguredContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 44))
                .foregroundStyle(AppTheme.secondaryText)
            Text("AI 记账还未配置")
                .font(.headline)
            Text("需要在设置中填写 OpenAI 兼容接口的地址、API Key 和模型名称才能使用。")
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
            NavigationLink("去设置") {
                AIAssistantSettingsView()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.canvas)
    }
}

/// Observes only `session.entries` and `session.statusText` so typing in the input bar
/// never re-evaluates the message list or markdown bubbles.
private struct AIMessageListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog
    let session: AIAssistantSession
    let manager: AIAssistantConversationManager
    let selectableAccountNames: Set<String>
    let categoryNames: Set<String>
    let onOpenEditor: (UUID) -> Void
    let onCatalogRefresh: () -> Void

    private struct PromptSample: Identifiable {
        let id: String
        let icon: String
        let title: String
        let prompt: String
    }

    private static let samplePrompts: [PromptSample] = [
        PromptSample(id: "food", icon: "fork.knife", title: "记餐饮", prompt: "记一笔午饭 35 块，用支付宝，备注公司楼下"),
        PromptSample(id: "transport", icon: "car.fill", title: "记交通", prompt: "昨天打车回家花了 23，微信付的"),
        PromptSample(id: "query", icon: "chart.pie.fill", title: "查开销", prompt: "这个月吃饭一共花了多少？"),
        PromptSample(id: "edit", icon: "pencil.and.outline", title: "改账单", prompt: "把刚才那笔改成 40")
    ]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if session.entries.isEmpty {
                        welcomeHint
                    }
                    ForEach(session.entries) { entry in
                        entryView(entry)
                            .id(entry.id)
                    }
                    Color.clear
                        .frame(height: 4)
                        .id("bottom-anchor")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .onChange(of: session.entries.count) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: session.statusText) { _, _ in
                scrollToBottom(proxy)
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("bottom-anchor", anchor: .bottom)
        }
    }

    private var welcomeHint: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.blue)
                Text("试试这样说")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.blue)
                Text("（轻点直接发送）")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            VStack(spacing: 8) {
                ForEach(Array(Self.samplePrompts.enumerated()), id: \.element.id) { index, sample in
                    Button {
                        HapticFeedback.tap()
                        manager.updateTitleIfNeeded(for: manager.activeConversationID, fromUserMessage: sample.prompt)
                        session.send(text: sample.prompt, context: modelContext)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: sample.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.blue)
                                .frame(width: 32, height: 32)
                                .background(AppTheme.blue.opacity(0.1), in: Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(sample.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(sample.prompt)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(AppTheme.blue.opacity(0.7))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.tactile)
                    .accessibilityIdentifier("prompt-sample-\(index)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius))
        .padding(.top, 8)
    }

    @ViewBuilder
    private func entryView(_ entry: AIChatEntry) -> some View {
        switch entry {
        case .userMessage(_, let text):
            HStack {
                Spacer(minLength: 48)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppTheme.blue, in: RoundedRectangle(cornerRadius: 16))
            }
        case .assistantMessage(let entryID, let text, let thinking, let options):
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if let thinking, !thinking.summary.isEmpty || !thinking.rawText.isEmpty {
                        AIThinkingView(
                            thinking: thinking,
                            onToggleCollapse: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    session.toggleThinkingCollapsed(for: entryID)
                                }
                            }
                        )
                    }

                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if thinking == nil || thinking?.isFinished == true {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("AI 正在处理…")
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        }
                    } else {
                        AIMarkdownText(markdown: text)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    }

                    let clarificationKind = AIOptionExtractor.detectClarificationKind(
                        text: text,
                        options: options,
                        selectableAccountNames: selectableAccountNames,
                        categoryNames: categoryNames
                    )

                    if !options.isEmpty || clarificationKind != .none {
                        AIClarificationOptionsBar(
                            session: session,
                            options: options,
                            clarificationKind: clarificationKind
                        )
                    }
                }
                Spacer(minLength: 48)
            }
        case .transactionCard(let cardID, let snapshot, let action):
            HStack {
                AITransactionCardView(
                    snapshot: snapshot,
                    action: action,
                    onEdit: (action == .created || action == .updated) ? { onOpenEditor(snapshot.id) } : nil,
                    onUndo: undoCallback(cardID: cardID, snapshot: snapshot, action: action),
                    onSelectCategory: { name, sourceIdentifier in
                        HapticFeedback.tap()
                        session.updateEntryCategory(
                            cardEntryID: cardID,
                            snapshot: snapshot,
                            newCategoryName: name,
                            newCategorySourceIdentifier: sourceIdentifier,
                            context: modelContext
                        )
                        onCatalogRefresh()
                    },
                    onSelectAccount: { accountID in
                        HapticFeedback.tap()
                        session.updateEntryAccount(
                            cardEntryID: cardID,
                            snapshot: snapshot,
                            newAccountID: accountID,
                            context: modelContext
                        )
                        onCatalogRefresh()
                    },
                    rootCategories: catalog.roots(kind: snapshot.kind, ledgerID: snapshot.ledgerID),
                    childrenOfCategory: { catalog.children(of: $0) },
                    selectableAccounts: catalog.selectableAccounts(including: [snapshot.sourceAccountID])
                )
                Spacer(minLength: 20)
            }
        case .batchTransactionCard(let cardID, let snapshots, let action, let isExpanded):
            HStack {
                AIBatchTransactionCardView(
                    id: cardID,
                    snapshots: snapshots,
                    action: action,
                    isExpanded: isExpanded,
                    onToggleExpand: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            session.toggleBatchExpanded(for: cardID)
                        }
                    },
                    onUndo: {
                        HapticFeedback.tap()
                        if action == .deleted {
                            session.undoBatchDelete(cardEntryID: cardID, snapshots: snapshots, context: modelContext)
                        } else {
                            session.undoBatch(cardEntryID: cardID, snapshots: snapshots, context: modelContext)
                        }
                        onCatalogRefresh()
                    },
                    onEdit: { snapshot in
                        onOpenEditor(snapshot.id)
                    }
                )
                Spacer(minLength: 20)
            }
        case .statusMessage(_, let text):
            HStack(alignment: .center, spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
        case .errorMessage(_, let text):
            HStack {
                Label(text, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.expense)
                Spacer()
            }
            .padding(10)
            .background(AppTheme.expense.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func undoCallback(
        cardID: UUID,
        snapshot: AITransactionSnapshot,
        action: AITransactionCardAction
    ) -> (() -> Void)? {
        switch action {
        case .created:
            return { session.undoCreate(cardEntryID: cardID, snapshot: snapshot, context: modelContext) }
        case .deleted:
            return { session.undoDelete(cardEntryID: cardID, snapshot: snapshot, context: modelContext) }
        case .updated:
            return nil
        }
    }
}

private struct AIClarificationOptionsBar: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog
    let session: AIAssistantSession
    let options: [String]
    let clarificationKind: AIClarificationKind

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button {
                        HapticFeedback.tap()
                        session.send(text: option, context: modelContext)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "hand.tap")
                                .font(.system(size: 11, weight: .semibold))
                            Text(option)
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white)
                        .foregroundStyle(AppTheme.blue)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(AppTheme.blue.opacity(0.35), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
                    }
                    .buttonStyle(.tactile)
                    .disabled(session.isStreaming)
                    .accessibilityIdentifier("clarification-option-\(option)")
                }

                if clarificationKind == .account {
                    moreAccountsClarificationMenu
                } else if clarificationKind == .category {
                    moreCategoriesClarificationMenu
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var moreAccountsClarificationMenu: some View {
        let accounts = catalog.selectableAccounts(including: [])
        if !accounts.isEmpty {
            Menu {
                let grouped = Dictionary(grouping: accounts, by: \.typeName)
                ForEach(grouped.keys.sorted(), id: \.self) { typeName in
                    Section(typeName) {
                        ForEach(grouped[typeName] ?? []) { account in
                            Button {
                                HapticFeedback.tap()
                                session.send(text: account.name, context: modelContext)
                            } label: {
                                Text(account.name)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "creditcard")
                        .font(.system(size: 11, weight: .semibold))
                    Text("更多账户")
                        .font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white)
                .foregroundStyle(AppTheme.secondaryText)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.black.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
            }
            .buttonStyle(.tactile)
            .disabled(session.isStreaming)
            .accessibilityIdentifier("clarification-more-accounts")
        }
    }

    @ViewBuilder
    private var moreCategoriesClarificationMenu: some View {
        let roots = catalog.roots(kind: .expense, ledgerID: nil)
        if !roots.isEmpty {
            Menu {
                ForEach(roots) { root in
                    let children = catalog.children(of: root)
                    if children.isEmpty {
                        Button {
                            HapticFeedback.tap()
                            session.send(text: root.name, context: modelContext)
                        } label: {
                            Text(root.name)
                        }
                    } else {
                        Menu(root.name) {
                            Button("全部\(root.name)") {
                                HapticFeedback.tap()
                                session.send(text: root.name, context: modelContext)
                            }
                            ForEach(children) { child in
                                Button {
                                    HapticFeedback.tap()
                                    session.send(text: child.name, context: modelContext)
                                } label: {
                                    Text(child.name)
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "tag")
                        .font(.system(size: 11, weight: .semibold))
                    Text("更多分类")
                        .font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white)
                .foregroundStyle(AppTheme.secondaryText)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.black.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
            }
            .buttonStyle(.tactile)
            .disabled(session.isStreaming)
            .accessibilityIdentifier("clarification-more-categories")
        }
    }
}

/// Observes only `session.draftText`, `session.isStreaming`, and `voice`
/// so typing and voice recording never invalidate the message list.
private struct AIInputBarView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var session: AIAssistantSession
    let manager: AIAssistantConversationManager
    @State private var voice = AIVoiceInputController()
    @State private var draftBaseBeforeRecording = ""
    @FocusState private var isInputFocused: Bool

    private static let disabledSendColor = Color(hex: "C8CBD0")

    private var canSend: Bool {
        !session.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !session.isStreaming
            && !voice.isRecording
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                TextField("描述一笔流水，或提出查询…", text: $session.draftText, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(voice.isRecording ? AppTheme.expense : .clear, lineWidth: 1.5)
                    )
                    .focused($isInputFocused)
                    .onSubmit { submit() }
                    .accessibilityIdentifier("ai-input-field")

                micButton

                if session.isStreaming {
                    Button {
                        HapticFeedback.tap()
                        session.stop()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(AppTheme.expense)
                    }
                    .buttonStyle(.tactile)
                    .accessibilityLabel("停止生成")
                    .accessibilityIdentifier("ai-stop-button")
                } else {
                    Button(action: submit) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(canSend ? AppTheme.blue : Self.disabledSendColor)
                    }
                    .buttonStyle(.tactile)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                    .accessibilityIdentifier("ai-send-button")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.canvas)
        .onAppear {
            voice.onTranscriptChange = { transcript in
                let base = draftBaseBeforeRecording
                let targetSession = manager.activeSession
                if transcript.isEmpty {
                    targetSession.draftText = base
                } else if base.isEmpty {
                    targetSession.draftText = transcript
                } else {
                    targetSession.draftText = base + " " + transcript
                }
            }
        }
    }

    private var micButton: some View {
        Image(systemName: voice.isRecording ? "mic.fill" : "mic")
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(voice.isRecording ? AppTheme.expense : AppTheme.secondaryText)
            .frame(width: 40, height: 40)
            .background(
                voice.isRecording ? AppTheme.expense.opacity(0.12) : Color.white,
                in: Circle()
            )
            .onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity) {
            } onPressingChanged: { pressing in
                if pressing {
                    draftBaseBeforeRecording = session.draftText
                    voice.start()
                } else {
                    voice.stop()
                    isInputFocused = true
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("按住说话")
            .accessibilityIdentifier("ai-mic-button")
    }

    private func submit() {
        guard canSend else { return }
        isInputFocused = false
        let text = session.draftText
        manager.updateTitleIfNeeded(for: manager.activeConversationID, fromUserMessage: text)
        session.send(text: text, context: modelContext)
    }
}

private struct AIThinkingView: View {
    let thinking: AIThinkingProcess
    let onToggleCollapse: () -> Void

    var body: some View {
        if !thinking.isFinished {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(thinking.summary.isEmpty ? "正在深度思考…" : thinking.summary)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.blue)
                    .lineLimit(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppTheme.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("ai-thinking-streaming")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Button(action: onToggleCollapse) {
                    HStack(spacing: 5) {
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.secondaryText)
                        Text(thinking.isCollapsed ? "已完成思考 ▾" : "思考摘要 ▴")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.secondary.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ai-thinking-toggle")

                if !thinking.isCollapsed {
                    Text(thinking.summary)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("ai-thinking-expanded-summary")
                }
            }
        }
    }
}

private struct AITransactionCardView: View {
    let snapshot: AITransactionSnapshot
    let action: AITransactionCardAction
    var onEdit: (() -> Void)?
    var onUndo: (() -> Void)?
    var onSelectCategory: ((String, String?) -> Void)?
    var onSelectAccount: ((UUID) -> Void)?
    var rootCategories: [TransactionCategorySnapshot] = []
    var childrenOfCategory: ((TransactionCategorySnapshot) -> [TransactionCategorySnapshot])?
    var selectableAccounts: [TransactionAccountSnapshot] = []

    private var tint: Color {
        switch snapshot.kind {
        case .income, .refund: AppTheme.income
        case .transfer: AppTheme.transfer
        case .adjustment: AppTheme.secondaryText
        case .expense: AppTheme.expense
        }
    }

    private var signPrefix: String {
        switch snapshot.kind {
        case .expense: "-"
        case .income, .refund: "+"
        default: ""
        }
    }

    private var isInteractive: Bool {
        action == .created || action == .updated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: iconName)
                        .font(.caption.weight(.bold))
                    Text(action.title)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(action == .deleted ? AppTheme.secondaryText : tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((action == .deleted ? AppTheme.secondaryText : tint).opacity(0.1), in: Capsule())

                Spacer()

                Text(Self.dateFormatter.string(from: snapshot.occurredAt))
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            HStack(alignment: .center, spacing: 10) {
                TransactionCategoryIconView(
                    categoryName: snapshot.categoryName,
                    sourceIdentifier: snapshot.categorySourceIdentifier,
                    ledgerID: snapshot.ledgerID,
                    kind: snapshot.kind
                )
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.12), in: Circle())

                Text("\(signPrefix)\(MoneyValue.formatted(snapshot.amountMinor))")
                    .font(.custom("DINAlternate-Bold", size: 28, relativeTo: .title2))
                    .monospacedDigit()
                    .foregroundStyle(action == .deleted ? AppTheme.secondaryText : tint)
                    .lineLimit(1)
                    .accessibilityIdentifier("ai-card-amount")
            }

            HStack(spacing: 8) {
                categoryPickerPill
                accountPickerPill
            }

            if !snapshot.note.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "text.bubble")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                    Text(snapshot.note)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                }
            }

            if onEdit != nil || onUndo != nil {
                Divider()
                    .padding(.vertical, 2)

                HStack(spacing: 16) {
                    if let onEdit {
                        cardButton("编辑", systemImage: "pencil", action: onEdit)
                            .accessibilityIdentifier("ai-card-edit-button")
                    }
                    if let onUndo {
                        cardButton(
                            action == .deleted ? "撤销删除" : "撤销",
                            systemImage: "arrow.uturn.backward",
                            action: onUndo
                        )
                        .accessibilityIdentifier("ai-card-undo-button")
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: 320, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
        .opacity(action == .deleted ? 0.65 : 1)
    }

    @ViewBuilder
    private var categoryPickerPill: some View {
        if isInteractive && !rootCategories.isEmpty {
            Menu {
                ForEach(rootCategories) { root in
                    let children = childrenOfCategory?(root) ?? []
                    if children.isEmpty {
                        Button {
                            onSelectCategory?(root.name, root.sourceIdentifier)
                        } label: {
                            if root.name == snapshot.categoryName {
                                Label(root.name, systemImage: "checkmark")
                            } else {
                                Text(root.name)
                            }
                        }
                    } else {
                        Menu(root.name) {
                            Button {
                                onSelectCategory?(root.name, root.sourceIdentifier)
                            } label: {
                                if root.name == snapshot.categoryName {
                                    Label("全部 \(root.name)", systemImage: "checkmark")
                                } else {
                                    Text("全部 \(root.name)")
                                }
                            }
                            ForEach(children) { child in
                                Button {
                                    onSelectCategory?(child.name, child.sourceIdentifier)
                                } label: {
                                    if child.name == snapshot.categoryName {
                                        Label(child.name, systemImage: "checkmark")
                                    } else {
                                        Text(child.name)
                                    }
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(snapshot.categoryName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AppTheme.canvas, in: Capsule())
            }
            .accessibilityIdentifier("ai-card-category-picker")
        } else {
            pill(snapshot.categoryName)
        }
    }

    @ViewBuilder
    private var accountPickerPill: some View {
        if isInteractive && !selectableAccounts.isEmpty && snapshot.kind != .transfer {
            Menu {
                ForEach(selectableAccounts) { account in
                    Button {
                        onSelectAccount?(account.id)
                    } label: {
                        if account.id == snapshot.sourceAccountID || account.name == snapshot.accountDisplayText {
                            Label("\(account.name)（\(account.typeName)）", systemImage: "checkmark")
                        } else {
                            Text("\(account.name)（\(account.typeName)）")
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(AppTheme.secondaryText)
                    Text(snapshot.accountDisplayText)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AppTheme.canvas, in: Capsule())
            }
            .accessibilityIdentifier("ai-card-account-picker")
        } else {
            pill(snapshot.accountDisplayText)
        }
    }

    private var iconName: String {
        switch action {
        case .created: "plus.circle.fill"
        case .updated: "pencil.circle.fill"
        case .deleted: "trash.circle.fill"
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(AppTheme.canvas, in: Capsule())
            .lineLimit(1)
    }

    private func cardButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.blue)
        }
        .buttonStyle(.tactile)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()
}

struct AIMarkdownText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
    }

    private var blocks: [(isCode: Bool, lines: [String])] {
        var result: [(isCode: Bool, lines: [String])] = []
        var paragraph: [String] = []
        var codeLines: [String] = []
        var inCode = false

        func flushParagraph() {
            if !paragraph.isEmpty {
                result.append((false, paragraph))
                paragraph = []
            }
        }

        func flushCode() {
            if !codeLines.isEmpty {
                result.append((true, codeLines))
                codeLines = []
            }
        }

        for rawLine in markdown.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    flushCode()
                } else {
                    flushParagraph()
                }
                inCode.toggle()
                continue
            }
            if inCode {
                codeLines.append(rawLine)
            } else if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraph.append(rawLine)
            }
        }
        flushParagraph()
        flushCode()
        return result
    }

    @ViewBuilder
    private func blockView(_ block: (isCode: Bool, lines: [String])) -> some View {
        if block.isCode {
            AIMarkdownCodeBlockView(code: block.lines.joined(separator: "\n"))
                .equatable()
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(block.lines.enumerated()), id: \.offset) { _, line in
                    AIMarkdownLineView(line: line)
                        .equatable()
                }
            }
        }
    }
}

private struct AIMarkdownCodeBlockView: View, Equatable {
    let code: String
    private static let codeBackground = Color(hex: "202226").opacity(0.06)

    var body: some View {
        Text(code)
            .font(.caption.monospaced())
            .textSelection(.enabled)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.codeBackground, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct AIMarkdownLineView: View, Equatable {
    let line: String

    var body: some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                Self.inlineText(String(trimmed.dropFirst(2)))
            }
        } else if trimmed.hasPrefix("#") {
            Self.inlineText(trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))
                .font(.subheadline.weight(.semibold))
        } else {
            Self.inlineText(trimmed)
        }
    }

    private static func inlineText(_ text: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(text)
    }
}

private enum AIProviderEditorTarget: Identifiable {
    case new
    case existing(AIProviderProfile)

    var id: String {
        switch self {
        case .new: "new"
        case .existing(let profile): profile.id.uuidString
        }
    }

    var profile: AIProviderProfile? {
        switch self {
        case .new: nil
        case .existing(let profile): profile
        }
    }
}

struct AIAssistantSettingsView: View {
    @State private var profiles = AIProviderStore.loadProfiles()
    @State private var activeID = AIProviderStore.loadActiveID()
    @State private var editorTarget: AIProviderEditorTarget?

    var body: some View {
        List {
            Section {
                ForEach(profiles) { profile in
                    Button {
                        editorTarget = .existing(profile)
                    } label: {
                        providerRow(profile)
                    }
                }
                .onDelete(perform: deleteProfiles)
            } header: {
                Text("模型提供方")
            } footer: {
                Text("点击配置进入编辑，点击右侧圆圈切换生效，左滑删除。修改当前生效的配置后，重新打开 AI 弹窗即生效。")
            }
            Section {
                Button {
                    editorTarget = .new
                } label: {
                    Label("添加配置", systemImage: "plus.circle.fill")
                }
            }
        }
        .navigationTitle("AI 模型设置")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editorTarget) { target in
            NavigationStack {
                AIProviderEditorView(profile: target.profile, onSaved: reload)
            }
        }
    }

    private func providerRow(_ profile: AIProviderProfile) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name.isEmpty ? "未命名配置" : profile.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                Text("\(hostDisplay(profile.apiBaseURL)) · \(profile.modelName)")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                activeID = profile.id
                AIProviderStore.saveProfiles(profiles, activeID: activeID)
            } label: {
                Image(systemName: profile.id == activeID ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(profile.id == activeID ? AppTheme.blue : Color(hex: "C8CBD0"))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(profile.id == activeID ? "当前生效" : "设为生效")
        }
    }

    private func hostDisplay(_ urlString: String) -> String {
        URL(string: urlString)?.host ?? urlString
    }

    private func deleteProfiles(at offsets: IndexSet) {
        profiles.remove(atOffsets: offsets)
        if let activeID, !profiles.contains(where: { $0.id == activeID }) {
            self.activeID = profiles.first?.id
        }
        AIProviderStore.saveProfiles(profiles, activeID: activeID)
    }

    private func reload() {
        profiles = AIProviderStore.loadProfiles()
        activeID = AIProviderStore.loadActiveID() ?? profiles.first?.id
    }
}

struct AIProviderEditorView: View {
    let profile: AIProviderProfile?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var apiBaseURL = ""
    @State private var apiKey = ""
    @State private var modelName = ""
    @State private var isTesting = false
    @State private var testResult = ""
    @State private var didLoad = false
    @State private var showValidationNotice = false

    var body: some View {
        Form {
            Section {
                TextField("名称（如 OpenRouter）", text: $name)
                TextField("API 地址（如 https://openrouter.ai/api/v1）", text: $apiBaseURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("模型名称", text: $modelName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("OpenAI 兼容接口")
            } footer: {
                Text("API 地址填到版本号即可，不要带 /chat/completions；填了也会自动纠正。Key 需完整粘贴。")
            }
            Section {
                Button(isTesting ? "测试中…" : "测试连接") {
                    runConnectionTest()
                }
                .disabled(isTesting)
                if !testResult.isEmpty {
                    Text(testResult)
                        .font(.caption.monospaced())
                        .foregroundStyle(AppTheme.secondaryText)
                        .textSelection(.enabled)
                }
            }
            Section {
                Button("保存") { save() }
            }
        }
        .navigationTitle(profile == nil ? "添加配置" : "编辑配置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") { dismiss() }
            }
        }
        .onAppear(perform: populateIfNeeded)
        .alert("地址、Key 和模型名称不能为空", isPresented: $showValidationNotice) {
            Button("好", role: .cancel) {}
        }
    }

    private func populateIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        guard let profile else { return }
        name = profile.name
        apiBaseURL = profile.apiBaseURL
        apiKey = profile.apiKey
        modelName = profile.modelName
    }

    private func save() {
        let trimmedURL = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty, !trimmedKey.isEmpty, !trimmedModel.isEmpty else {
            showValidationNotice = true
            return
        }
        var profiles = AIProviderStore.loadProfiles()
        var activeID = AIProviderStore.loadActiveID()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = profile {
            guard let index = profiles.firstIndex(where: { $0.id == existing.id }) else { return }
            profiles[index].name = trimmedName.isEmpty ? profiles[index].name : trimmedName
            profiles[index].apiBaseURL = trimmedURL
            profiles[index].apiKey = trimmedKey
            profiles[index].modelName = trimmedModel
        } else {
            let newProfile = AIProviderProfile(
                name: trimmedName.isEmpty ? trimmedModel : trimmedName,
                apiBaseURL: trimmedURL,
                apiKey: trimmedKey,
                modelName: trimmedModel
            )
            profiles.append(newProfile)
            if activeID == nil { activeID = newProfile.id }
        }
        AIProviderStore.saveProfiles(profiles, activeID: activeID)
        onSaved()
        dismiss()
    }

    private func runConnectionTest() {
        isTesting = true
        testResult = ""
        let configuration = AIAssistantConfiguration(
            apiBaseURL: apiBaseURL,
            apiKey: apiKey,
            modelName: modelName
        )
        Task {
            let client = AILLMClient(configuration: configuration)
            let result = await client.testConnection()
            await MainActor.run {
                testResult = result
                isTesting = false
            }
        }
    }
}

private struct AIBatchTransactionCardView: View {
    let id: UUID
    let snapshots: [AITransactionSnapshot]
    let action: AITransactionCardAction
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onUndo: () -> Void
    let onEdit: (AITransactionSnapshot) -> Void

    private var totalExpenseMinor: Int64 {
        snapshots.reduce(into: Int64.zero) { sum, item in
            if item.kind == .expense { sum += item.amountMinor }
            else if item.kind == .refund { sum -= item.amountMinor }
        }
    }
    private var totalIncomeMinor: Int64 {
        snapshots.filter { $0.kind == .income }.reduce(0) { $0 + $1.amountMinor }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: action == .deleted ? "trash.fill" : "square.stack.3d.up.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(action == .deleted ? AppTheme.secondaryText : AppTheme.blue)
                    Text(action == .deleted ? "已批量撤销" : "批量记账")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(action == .deleted ? AppTheme.secondaryText : AppTheme.blue)
                    Text("共 \(snapshots.count) 笔")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((action == .deleted ? AppTheme.secondaryText : AppTheme.blue).opacity(0.1), in: Capsule())

                Spacer()

                Button(action: onToggleExpand) {
                    HStack(spacing: 3) {
                        Text(isExpanded ? "收起" : "展开明细")
                            .font(.caption.weight(.medium))
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(AppTheme.blue)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("batch-card-toggle-expand")
            }

            // Summary metrics
            HStack(spacing: 12) {
                if totalExpenseMinor != 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("支出")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text(totalExpenseMinor > 0 ? "-\(MoneyValue.formatted(totalExpenseMinor))" : "+\(MoneyValue.formatted(-totalExpenseMinor))")
                            .font(.custom("DINAlternate-Bold", size: 20))
                            .foregroundStyle(action == .deleted ? AppTheme.secondaryText : (totalExpenseMinor > 0 ? AppTheme.expense : AppTheme.income))
                    }
                }
                if totalIncomeMinor > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("收入")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.secondaryText)
                        Text("+\(MoneyValue.formatted(totalIncomeMinor))")
                            .font(.custom("DINAlternate-Bold", size: 20))
                            .foregroundStyle(action == .deleted ? AppTheme.secondaryText : AppTheme.income)
                    }
                }
            }

            Divider()

            // Transactions list
            let displayItems = isExpanded ? snapshots : Array(snapshots.prefix(2))
            VStack(spacing: 8) {
                ForEach(displayItems) { snapshot in
                    HStack(spacing: 8) {
                        TransactionCategoryIconView(
                            categoryName: snapshot.categoryName,
                            sourceIdentifier: snapshot.categorySourceIdentifier,
                            ledgerID: snapshot.ledgerID,
                            kind: snapshot.kind
                        )
                        .frame(width: 26, height: 26)
                        .background((snapshot.kind == .expense ? AppTheme.expense : AppTheme.income).opacity(0.12), in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(snapshot.categoryName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                if !snapshot.accountDisplayText.isEmpty {
                                    Text(snapshot.accountDisplayText)
                                        .font(.system(size: 10))
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color(hex: "F2F2F7"), in: Capsule())
                                }
                            }
                            if !snapshot.note.isEmpty {
                                Text(snapshot.note)
                                    .font(.system(size: 11))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()

                        Text(snapshot.formattedAmount)
                            .font(.custom("DINAlternate-Bold", size: 15))
                            .foregroundStyle(action == .deleted ? AppTheme.secondaryText : (snapshot.kind == .expense ? AppTheme.expense : AppTheme.income))

                        if isExpanded && action != .deleted {
                            Button {
                                onEdit(snapshot)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }

                if !isExpanded && snapshots.count > 2 {
                    Button(action: onToggleExpand) {
                        Text("还有 \(snapshots.count - 2) 笔流水，点击展开…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.blue)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // Bottom action row
            HStack {
                Text(action.title)
                    .font(.caption2)
                    .foregroundStyle(action == .deleted ? AppTheme.secondaryText : AppTheme.blue)

                Spacer()

                Button(action: onUndo) {
                    HStack(spacing: 4) {
                        Image(systemName: action == .deleted ? "arrow.uturn.forward" : "arrow.uturn.backward")
                            .font(.system(size: 10, weight: .bold))
                        Text(action == .deleted ? "恢复入账" : "全部撤销")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(action == .deleted ? AppTheme.blue : AppTheme.destructive)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        (action == .deleted ? AppTheme.blue : AppTheme.destructive).opacity(0.08),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("batch-card-undo-button")
            }
        }
        .padding(14)
        .frame(maxWidth: 320, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
        .accessibilityIdentifier("batch-transaction-card")
    }
}
