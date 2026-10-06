import SwiftUI
import UniformTypeIdentifiers

struct GrowthRootView: View {
    @State private var service: GrowthChatService?
    @State private var failure: String?
    var body: some View {
        Group {
            if let service { GrowthChatView(service: service) }
            else if let failure { ContentUnavailableView { Label("经验库暂时无法打开", systemImage: "externaldrive.badge.exclamationmark") } description: { Text(failure) } actions: { Button("重试", action: load) } }
            else { ProgressView("打开经验库…") }
        }.task { if service == nil { load() } }
    }
    private func load() {
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-growth-reset") {
                let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Growth")
                GrowthRuntime.resetForTesting()
                GrowthWidgetSnapshotStore.shared.clear()
                GrowthWidgetSnapshotStore.shared.hidden = false
                if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
                UserDefaults.standard.removeObject(forKey: "growth.online-consent.v1")
            }
            #endif
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-growth-files") {
                let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try Data("文件导入复盘：讨论分歧时，先确认彼此的需求。".utf8).write(to: directory.appendingPathComponent("成长导入测试.txt"), options: .atomic)
                try Data("# 长文经验\n".utf8).write(to: directory.appendingPathComponent("成长Markdown.md"), options: .atomic)
            }
            #endif
            service = try GrowthRuntime.service()
            service?.resumeIndexing(); failure = nil
        } catch { failure = error.localizedDescription }
    }
}

private struct GrowthDraft: Identifiable {
    let id = UUID()
    var sourceID: UUID?
    var title = ""
    var body = ""
    var date = Date()
    var category = "生活经验"
    var tags = ""
    init(item: GrowthExperience? = nil, body: String = "", category: String = "生活经验") {
        sourceID = item?.id; title = item?.title ?? ""; self.body = item?.body ?? body
        date = item?.date ?? Date(); self.category = item?.category ?? category; tags = item?.tags ?? ""
    }
}

struct GrowthChatView: View {
    @Bindable var service: GrowthChatService
    @State private var question = ""
    @State private var library = false
    @State private var history = false
    @State private var settings = false
    @State private var shortcuts = false
    @State private var route = GrowthRoute.shared
    @State private var privacy = false
    @State private var reference: GrowthReference?
    @State private var draft: GrowthDraft?
    @FocusState private var typing: Bool
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !service.onlineEnabled {
                    Button("启用在线整理与回答") { privacy = true }
                        .padding(12).accessibilityIdentifier("growth_enable")
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if service.messages.isEmpty {
                                VStack(alignment: .leading, spacing: 14) {
                                    Image(systemName: "leaf.fill").font(.largeTitle).foregroundStyle(AppTheme.expense)
                                    Text("让过去的经验，帮助现在的自己").font(.title2.bold())
                                    Text("先在经验库记录经历，再聊聊你现在遇到的问题。回答会附上可核对的原文依据。")
                                        .foregroundStyle(.secondary)
                                    Button("添加第一篇经验") { library = true }
                                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(service.messages) { message in messageBubble(message) }
                            if let notice = service.notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                            if let error = service.error { Text(error).font(.footnote).foregroundStyle(AppTheme.destructive).accessibilityIdentifier("growth_error") }
                            Color.clear.frame(height: 4).id("bottom")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    }.scrollDismissesKeyboard(.interactively)
                        .onChange(of: service.messages.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                        .onChange(of: service.messages.last?.text.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                }
                VStack(spacing: 8) {
                    HStack(alignment: .bottom, spacing: 10) {
                        TextField("说说现在遇到的问题…", text: $question, axis: .vertical)
                            .font(.subheadline)
                            .lineLimit(1...4)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(.white, in: RoundedRectangle(cornerRadius: 18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18)
                                    .strokeBorder(.clear, lineWidth: 1.5)
                            )
                            .focused($typing)
                            .onSubmit {
                                if !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !service.busy {
                                    typing = false
                                    service.send(question)
                                    if service.error == nil { question = "" }
                                }
                            }
                            .accessibilityIdentifier("growth_input")

                        if service.busy {
                            Button { service.stop() } label: {
                                Image(systemName: "stop.circle.fill")
                                    .font(.system(size: 30))
                                    .foregroundStyle(AppTheme.expense)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("停止生成")
                            .accessibilityIdentifier("growth_stop")
                        } else {
                            let canSend = !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            Button {
                                typing = false
                                service.send(question)
                                if service.error == nil { question = "" }
                            } label: {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 30))
                                    .foregroundStyle(canSend ? AppTheme.blue : Color(white: 0.8))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSend)
                            .accessibilityLabel("发送")
                            .accessibilityIdentifier("growth_send")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(AppTheme.canvas)
            }
            .background(AppTheme.canvas).navigationTitle("改进自己").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { library = true } label: { Image(systemName: "books.vertical") }.accessibilityLabel("经验库")
                    Button { history = true } label: { Image(systemName: "clock") }.accessibilityLabel("历史对话")
                    Button { shortcuts = true } label: { Image(systemName: "mic.circle") }.accessibilityLabel("语音快捷入口")
                    Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("模型设置")
                }
            }
            .sheet(isPresented: $library) { GrowthLibraryView(service: service) }
            .sheet(isPresented: $settings) {
                NavigationStack { AIAssistantSettingsView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { settings = false } } } }
            }
            .sheet(isPresented: $history) { historyView }
            .sheet(isPresented: $shortcuts) { GrowthShortcutSettingsView() }
            .sheet(item: $reference) { ref in
                NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 18) {
                    Text(service.store.referenceStatus(ref)).font(.caption).foregroundStyle(.secondary)
                    Text("引用时的原文 · 第 \(ref.offset + 1) 字起").font(.footnote)
                    Text(ref.quote).textSelection(.enabled).accessibilityIdentifier("growth_quote")
                    if let item = service.store.experiences.first(where: { $0.id == ref.documentID }) {
                        Divider(); Text("当前完整原文").font(.headline); Text(item.body).textSelection(.enabled)
                    }
                }.padding() }.navigationTitle(ref.title).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { reference = nil } } } }
            }
            .sheet(item: $draft) { GrowthEditorView(service: service, draft: $0) }
            .alert("在线处理说明", isPresented: $privacy) {
                Button("启用在线处理") { service.enableOnline(true) }
                Button("暂不开启", role: .cancel) {}
            } message: { Text("原文保存在手机。整理时，原文分段会发送给当前模型服务商；问答时会发送问题、必要对话、摘要及召回片段。你可以随时在经验库关闭。未启用时仍可导入和本地搜索。") }
        }
        .onChange(of: route.revision, initial: true) { _, _ in applyRoute() }
        .onChange(of: service.busy) { _, busy in if !busy { applyRoute() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { try? service.store.reload(); applyRoute() } }
    }
    @Environment(\.scenePhase) private var scenePhase
    private func applyRoute() {
        guard let id = route.conversationID, !service.busy else { return }
        guard service.store.conversations.contains(where: { $0.id == id }) else { service.error = "这条历史对话已删除。"; route.conversationID = nil; return }
        shortcuts = false; history = false; library = false; settings = false
        service.conversationID = id; route.conversationID = nil
    }
    @ViewBuilder
    private func messageBubble(_ message: GrowthMessage) -> some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppTheme.blue, in: RoundedRectangle(cornerRadius: 16))
            }
            .id(message.id)
            .accessibilityIdentifier("growth_question")
        } else {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    if message.text.isEmpty {
                        if message.state == "生成中" {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在查找相关经历…")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        } else {
                            Text("本次没有生成内容。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        }
                    } else {
                        AIMarkdownText(markdown: message.text)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityIdentifier("growth_answer")
                    }

                    if !message.references.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(message.references) { ref in
                                Button { reference = ref } label: {
                                    Label("[\(ref.id)] \(ref.title) · \(service.store.referenceStatus(ref))", systemImage: "doc.text")
                                        .font(.footnote).multilineTextAlignment(.leading)
                                }.accessibilityIdentifier("growth_reference_\(ref.id)")
                            }
                        }
                        .padding(.horizontal, 4)
                    }

                    if message.state == "完成" {
                        Button("存为复盘") { draft = GrowthDraft(body: "当前问题：\n\(precedingQuestion(message))\n\n参考建议（待验证）：\n\(message.text)\n\n实际行动与结果：\n", category: "复盘") }
                            .font(.footnote).accessibilityIdentifier("growth_save_review")
                            .padding(.horizontal, 4)
                    } else if message.state != "生成中" {
                        HStack {
                            Text(message.state).font(.caption).foregroundStyle(.secondary)
                            Button("重试回答") { service.send(precedingQuestion(message), retry: true) }.disabled(service.busy)
                        }
                        .padding(.horizontal, 4)
                    }
                }
                Spacer(minLength: 24)
            }
            .id(message.id)
        }
    }
    private func precedingQuestion(_ message: GrowthMessage) -> String {
        service.messages.last(where: { $0.role == "user" && $0.createdAt < message.createdAt })?.text ?? ""
    }
    private var historyView: some View {
        NavigationStack { List {
            Button("新建对话") { service.newConversation(); history = false }.disabled(service.busy)
            ForEach(service.store.conversations) { conversation in
                Button(conversation.title) { service.conversationID = conversation.id; history = false }.disabled(service.busy)
                    .swipeActions { Button("删除", role: .destructive) {
                        do { try service.store.deleteConversation(conversation); if service.conversationID == conversation.id { service.conversationID = nil } }
                        catch { service.error = error.localizedDescription }
                    }.disabled(service.busy) }
            }
        }.navigationTitle("历史对话").toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { history = false } } } }
    }
}

private struct GrowthEditorView: View {
    let service: GrowthChatService
    @State var draft: GrowthDraft
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                TextField("标题", text: $draft.title).accessibilityIdentifier("growth_title")
                Picker("类型", selection: $draft.category) { ForEach(["生活经验", "问题与坑", "复盘"], id: \.self) { Text($0) } }
                DatePicker("经历日期", selection: $draft.date, displayedComponents: .date)
                TextField("标签，用逗号分隔", text: $draft.tags)
                Section("原文 · 可直接粘贴") {
                    TextEditor(text: $draft.body).frame(minHeight: 250).accessibilityIdentifier("growth_body")
                    Text("\(draft.body.count) / 50,000 字").font(.caption).foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(AppTheme.destructive) }
            }.scrollDismissesKeyboard(.interactively).navigationTitle(draft.sourceID == nil ? "添加经验" : "编辑经验").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("保存") {
                        do {
                            let item = try service.store.save(id: draft.sourceID, title: draft.title, body: draft.body, date: draft.date, category: draft.category, tags: draft.tags)
                            service.index(item); dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.accessibilityIdentifier("growth_save") }
                }
        }
    }
}

private struct GrowthJSONFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct GrowthLibraryView: View {
    @Bindable var service: GrowthChatService
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var draft: GrowthDraft?
    @State private var importer = false
    @State private var restoring = false
    @State private var exporting = false
    @State private var exportFile = GrowthJSONFile(data: Data())
    @State private var report: String?
    @State private var deletion: GrowthExperience?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("添加经验") { draft = GrowthDraft() }.accessibilityIdentifier("growth_add")
                    Button("导入 TXT / Markdown") { restoring = false; importer = true }.accessibilityIdentifier("growth_import")
                    if service.onlineEnabled { Button("关闭在线处理") { service.enableOnline(false) } }
                    Text(service.onlineEnabled ? "已启用在线整理，原文分段将发往当前模型服务商。" : "仅本地存储与搜索，在线处理尚未启用。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(service.store.experiences.filter { search.isEmpty || ($0.title + $0.body + $0.tags).localizedCaseInsensitiveContains(search) }) { item in
                    NavigationLink {
                        ScrollView { VStack(alignment: .leading, spacing: 16) {
                            Text(item.category + " · " + item.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                            if !item.tags.isEmpty { Text(item.tags).font(.footnote) }
                            Text(item.body).textSelection(.enabled).accessibilityIdentifier("growth_original")
                            Divider(); Text("检索摘要 · \(item.indexState)").font(.headline)
                            Text(item.summary.isEmpty ? "摘要仅用于查找，回答依据原文。" : item.summary)
                            if service.onlineEnabled { Button("重新整理") { service.index(item) } }
                            Button("编辑经验") { draft = GrowthDraft(item: item) }
                            Button("删除经验", role: .destructive) { deletion = item }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding() }.navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
                    } label: { VStack(alignment: .leading, spacing: 6) { Text(item.title); Text(item.category + " · " + item.indexState).font(.caption).foregroundStyle(.secondary) } }
                }
                if service.store.experiences.isEmpty { Text("还没有经验，记录一件让你有所收获的事吧。").foregroundStyle(.secondary) }
            }.searchable(text: $search, prompt: "搜索标题、原文和标签").navigationTitle("经验库")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) { Menu {
                        Button("导出 JSON 备份") { do { exportFile = GrowthJSONFile(data: try service.store.exportData()); exporting = true } catch { report = error.localizedDescription } }
                        Button("恢复 JSON 备份") { restoring = true; importer = true }
                    } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("经验库备份") }
                }
                .sheet(item: $draft) { GrowthEditorView(service: service, draft: $0) }
                .fileImporter(isPresented: $importer, allowedContentTypes: restoring ? [.json] : [.plainText, UTType(filenameExtension: "md") ?? .text], allowsMultipleSelection: !restoring) { result in
                    switch result {
                    case .failure(let error): report = error.localizedDescription
                    case .success(let urls): importFiles(urls)
                    }
                }
                .fileExporter(isPresented: $exporting, document: exportFile, contentType: .json, defaultFilename: "成长经验备份") { result in if case .failure(let error) = result { report = error.localizedDescription } }
                .alert("处理结果", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) { Button("好的") { report = nil } } message: { Text(report ?? "") }
                .alert("删除这篇经验？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })) {
                    Button("删除", role: .destructive) { if let deletion { service.delete(deletion) }; deletion = nil }
                    Button("取消", role: .cancel) { deletion = nil }
                } message: { Text("将移除原文和检索摘要。历史对话中的引用快照会保留，并标记来源已删除。") }
        }
    }
    private func importFiles(_ urls: [URL]) {
        var results: [String] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= (restoring ? 30_000_000 : 2_000_000) else { throw GrowthFailure.invalidFile }
                let data = try Data(contentsOf: url)
                if restoring { let count = try service.store.restore(data); results.append("恢复 \(count) 篇经验"); service.resumeIndexing() }
                else {
                    let body = try GrowthStore.decodeText(data)
                    let item = try service.store.save(title: url.deletingPathExtension().lastPathComponent, body: body, date: Date(), category: "生活经验", tags: "")
                    service.index(item); results.append("\(url.lastPathComponent)：已导入")
                }
            } catch { results.append("\(url.lastPathComponent)：\(error.localizedDescription)") }
        }
        report = results.joined(separator: "\n")
    }
}
