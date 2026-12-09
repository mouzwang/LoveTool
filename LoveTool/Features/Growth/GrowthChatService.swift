import Foundation

@MainActor @Observable final class GrowthChatService {
    let store: GrowthStore
    let client: any GrowthModelClient
    var conversationID: UUID?
    var busy = false
    var error: String?
    var notice: String?
    private var answerTask: Task<Void, Never>?
    private var indexTasks: [UUID: Task<Void, Never>] = [:]
    private var indexTail: Task<Void, Never>?
    private var indexGenerations: [UUID: UUID] = [:]
    private(set) var onlineEnabled: Bool
    private let defaults: UserDefaults
    @ObservationIgnored lazy var quickQuestions = GrowthQuickQuestions(store: store, client: client, defaults: defaults)
    init(store: GrowthStore, client: (any GrowthModelClient)? = nil, defaults: UserDefaults = .standard) {
        self.store = store; self.client = client ?? GrowthLiveClient(); self.defaults = defaults
        onlineEnabled = defaults.bool(forKey: "growth.online-consent.v1")
        conversationID = store.conversations.first?.id
    }
    var messages: [GrowthMessage] { store.messages.filter { $0.conversationID == conversationID } }
    func enableOnline(_ enabled: Bool) {
        onlineEnabled = enabled; defaults.set(enabled, forKey: "growth.online-consent.v1")
        if enabled { resumeIndexing() } else {
            stop(); quickQuestions.cancel(); indexTasks.values.forEach { $0.cancel() }; indexTasks.removeAll(); indexGenerations.removeAll()
            for item in store.experiences where item.indexState == "整理中" {
                do { try store.updateIndex(id: item.id, version: item.version, summary: "", state: "待整理") }
                catch { self.error = error.localizedDescription }
            }
        }
    }
    func resumeIndexing() { if onlineEnabled { for doc in store.experiences where doc.indexState == "待整理" { index(doc) } } }
    func index(_ item: GrowthExperience) {
        indexTasks[item.id]?.cancel()
        guard onlineEnabled else { return }
        let doc = item.snapshot; let generation = UUID(); indexGenerations[doc.id] = generation
        let previous = indexTail
        indexTasks[doc.id] = Task { [weak self] in
            guard let self else { return }
            defer { if indexGenerations[doc.id] == generation { indexTasks.removeValue(forKey: doc.id); indexGenerations.removeValue(forKey: doc.id) } }
            do {
                await previous?.value
                try Task.checkCancellation()
                try store.updateIndex(id: doc.id, version: doc.version, summary: "", state: "整理中")
                let summary = try await GrowthIndexer.summarize(doc, client: client)
                try Task.checkCancellation()
                try store.updateIndex(id: doc.id, version: doc.version, summary: summary, state: "可用")
            } catch {
                guard indexGenerations[doc.id] == generation else { return }
                do { try store.updateIndex(id: doc.id, version: doc.version, summary: "", state: Task.isCancelled ? "待整理" : "整理失败") }
                catch { self.error = error.localizedDescription }
            }
        }
        indexTail = indexTasks[doc.id]
    }
    func delete(_ item: GrowthExperience) {
        do { try store.delete(item); indexTasks[item.id]?.cancel(); indexTasks.removeValue(forKey: item.id); indexGenerations.removeValue(forKey: item.id) }
        catch { self.error = error.localizedDescription }
    }
    func newConversation() {
        guard !busy else { return }
        do { conversationID = try store.createConversation().id; error = nil; notice = nil } catch { self.error = error.localizedDescription }
    }
    func stop() { answerTask?.cancel() }
    func send(_ question: String, retry: Bool = false) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !question.isEmpty else { return }
        guard onlineEnabled else { error = "请先启用在线处理。"; return }
        guard question.count <= 8_000 else { error = "问题请控制在 8,000 字以内。"; return }
        do {
            let conversation = try store.conversations.first(where: { $0.id == conversationID }) ?? store.createConversation()
            conversationID = conversation.id
            let history = messages.filter { $0.state == "完成" }.suffix(6).map { "\($0.role): \($0.text.prefix(1500))" }.joined(separator: "\n")
            if !retry || messages.last(where: { $0.role == "user" })?.text != question { _ = try store.addMessage(conversation: conversation, role: "user", text: question) }
            let message = try store.addMessage(conversation: conversation, role: "assistant", text: "", state: "生成中")
            busy = true; error = nil; notice = nil
            answerTask = Task { [weak self] in
                guard let self else { return }
                defer { busy = false; answerTask = nil }
                do {
                    let answer = try await GrowthQuestionRunner.answer(question: question, history: history, store: store, client: client, onText: { [weak message] text in message?.text += text })
                    if answer.degraded { notice = "模型选文失败，已使用本地检索；召回可能不完整。" }
                    message.text = answer.text; message.referencesData = try JSONEncoder().encode(answer.references); message.state = "完成"
                    try store.commit()
                    try? GrowthWidgetSnapshotStore.shared.write(GrowthWidgetSnapshot(conversationID: conversation.id, question: String(question.prefix(24)), points: answer.points, needsClarification: answer.needsClarification, updatedAt: Date()))
                } catch {
                    message.state = Task.isCancelled ? "已停止" : "失败"
                    if !Task.isCancelled { self.error = error.localizedDescription }
                    do { try store.commit() } catch { self.error = error.localizedDescription }
                }
            }
        } catch { self.error = error.localizedDescription }
    }
}
