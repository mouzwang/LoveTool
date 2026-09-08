import SwiftData
import SwiftUI

struct AIAssistantView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(TransactionCatalog.self) private var catalog
    let defaultAccountName: String?
    @Bindable var session: AIAssistantSession
    @State private var voice = AIVoiceInputController()
    @State private var editingEntry: LedgerEntry?
    @State private var draftBaseBeforeRecording = ""
    @FocusState private var isInputFocused: Bool

    init(session: AIAssistantSession, defaultAccountName: String? = nil) {
        self.defaultAccountName = defaultAccountName
        self.session = session
    }

    var body: some View {
        NavigationStack {
            Group {
                if session.isConfigured {
                    conversationContent
                } else {
                    unconfiguredContent
                }
            }
            .navigationTitle("AI 记账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editingEntry) { entry in
                TransactionEditorView(entry: entry, onDismiss: {
                    editingEntry = nil
                    catalog.refresh(from: modelContext)
                })
            }
            .onAppear {
                voice.onTranscriptChange = { transcript in
                    let base = draftBaseBeforeRecording
                    if transcript.isEmpty {
                        session.draftText = base
                    } else if base.isEmpty {
                        session.draftText = transcript
                    } else {
                        session.draftText = base + " " + transcript
                    }
                }
            }
        }
    }

    private var conversationContent: some View {
        VStack(spacing: 0) {
            if let defaultAccountName {
                Text("当前账户：\(defaultAccountName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            messageList
            inputBar
        }
        .background(AppTheme.canvas)
    }

    private var messageList: some View {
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
        VStack(alignment: .leading, spacing: 10) {
            Label("试试这样说", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.blue)
            ForEach([
                "记一笔午饭 35 块，用支付宝，备注公司楼下",
                "昨天打车回家花了 23，微信付的",
                "这个月吃饭一共花了多少？",
                "把刚才那笔改成 40"
            ], id: \.self) { sample in
                Text(sample)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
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
        case .assistantMessage(_, let text):
            HStack(alignment: .bottom) {
                Group {
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("AI 正在处理…")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    } else {
                        AIMarkdownText(markdown: text)
                    }
                }
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                Spacer(minLength: 48)
            }
        case .transactionCard(let cardID, let snapshot, let action):
            HStack {
                AITransactionCardView(
                    snapshot: snapshot,
                    action: action,
                    onEdit: (action == .created || action == .updated) ? { openEditor(id: snapshot.id) } : nil,
                    onUndo: undoCallback(cardID: cardID, snapshot: snapshot, action: action)
                )
                Spacer(minLength: 24)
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

    private var inputBar: some View {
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

                micButton

                Button(action: submit) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(canSend ? AppTheme.blue : Color(hex: "C8CBD0"))
                }
                .buttonStyle(.tactile)
                .disabled(!canSend)
                .accessibilityLabel("发送")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.canvas)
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
            .accessibilityLabel("按住说话")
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

    private func openEditor(id: UUID) {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.id == id }
        )
        editingEntry = try? modelContext.fetch(descriptor).first
    }

    private var canSend: Bool {
        !session.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !session.isStreaming
            && !voice.isRecording
    }

    private func submit() {
        guard canSend else { return }
        isInputFocused = false
        session.send(text: session.draftText, context: modelContext)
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

private struct AITransactionCardView: View {
    let snapshot: AITransactionSnapshot
    let action: AITransactionCardAction
    var onEdit: (() -> Void)?
    var onUndo: (() -> Void)?

    private var tint: Color {
        switch snapshot.kind {
        case .income, .refund: AppTheme.income
        case .transfer: AppTheme.transfer
        case .adjustment: AppTheme.secondaryText
        case .expense: AppTheme.expense
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(action.title, systemImage: iconName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(action == .deleted ? AppTheme.secondaryText : tint)
                Spacer()
                Text(Self.dateFormatter.string(from: snapshot.occurredAt))
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Text(snapshot.formattedAmount)
                .font(.custom("DINAlternate-Bold", size: 26, relativeTo: .title2))
                .foregroundStyle(action == .deleted ? AppTheme.secondaryText : tint)
            HStack(spacing: 8) {
                pill(snapshot.categoryName)
                pill(snapshot.accountDisplayText)
            }
            if !snapshot.note.isEmpty {
                Text(snapshot.note)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            if onEdit != nil || onUndo != nil {
                HStack(spacing: 16) {
                    if let onEdit {
                        cardButton("编辑", systemImage: "pencil", action: onEdit)
                    }
                    if let onUndo {
                        cardButton(
                            action == .deleted ? "撤销删除" : "撤销",
                            systemImage: "arrow.uturn.backward",
                            action: onUndo
                        )
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 240, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius))
        .opacity(action == .deleted ? 0.65 : 1)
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
            .padding(.vertical, 3)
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
            Text(block.lines.joined(separator: "\n"))
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: "202226").opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(block.lines.enumerated()), id: \.offset) { _, line in
                    lineView(line)
                }
            }
        }
    }

    @ViewBuilder
    private func lineView(_ line: String) -> some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                inlineText(String(trimmed.dropFirst(2)))
            }
        } else if trimmed.hasPrefix("#") {
            inlineText(trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))
                .font(.subheadline.weight(.semibold))
        } else {
            inlineText(trimmed)
        }
    }

    private func inlineText(_ text: String) -> Text {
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
        .navigationTitle("AI 记账设置")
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
