import Foundation

struct GrowthQuickResult: Codable {
    var conversationID: UUID
    var question: String
    var points: [String]
    var needsClarification: Bool
    var failure: String?
    var text: String { failure ?? (points.isEmpty ? "回答已保存，请查看完整回答。" : points.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")) }
    var url: URL { URL(string: "ledgerreplica://growth?conversation=\(conversationID.uuidString)")! }
}

enum GrowthQuickFailure: LocalizedError {
    case busy, consent, empty, timeout, deleted
    var errorDescription: String? {
        switch self {
        case .busy: return "上一条语音问题正在分析，请稍后再试。"
        case .consent: return "请先在改进自己中启用在线处理。"
        case .empty: return "请提供问题，最多8,000字。"
        case .timeout: return "分析超过20秒，问题已保存。请查看完整回答并重试。"
        case .deleted: return "这次提问的会话已删除，结果不会恢复。"
        }
    }
}

/// Deadline returns promptly even if a third-party client does not cooperate with cancellation.
/// The abandoned task can only compute an answer; it never writes persistent results.
@MainActor private final class GrowthDeadline {
    var continuation: CheckedContinuation<GrowthAnswer, Error>?
    var operation: Task<Void, Never>?
    var timer: Task<Void, Never>?
    func settle(_ result: Result<GrowthAnswer, Error>) {
        guard let continuation else { return }
        self.continuation = nil; operation?.cancel(); timer?.cancel(); continuation.resume(with: result)
    }
    static func run(seconds: Double, operation: @escaping @MainActor () async throws -> GrowthAnswer) async throws -> GrowthAnswer {
        let state = GrowthDeadline()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                state.continuation = continuation
                state.operation = Task { do { state.settle(.success(try await operation())) } catch { state.settle(.failure(error)) } }
                state.timer = Task { do { try await Task.sleep(for: .seconds(seconds)); state.settle(.failure(GrowthQuickFailure.timeout)) } catch {} }
            }
        } onCancel: { Task { @MainActor in state.settle(.failure(CancellationError())) } }
    }
}

@MainActor final class GrowthQuickQuestions {
    private struct Record: Codable { var id: UUID; var result: GrowthQuickResult }
    private let store: GrowthStore
    private let client: any GrowthModelClient
    private let defaults: UserDefaults
    private let snapshots: GrowthWidgetSnapshotStore
    private let journalURL: URL
    private var active: UUID?
    private var task: Task<GrowthAnswer, Error>?
    init(store: GrowthStore, client: any GrowthModelClient, defaults: UserDefaults, snapshots: GrowthWidgetSnapshotStore = .shared) {
        self.store = store; self.client = client; self.defaults = defaults; self.snapshots = snapshots
        journalURL = store.directory.appendingPathComponent("quick-requests-v1.json")
    }
    var lastConversationID: UUID? { loadRecords().last?.result.conversationID }
    func conversationID(for requestID: UUID) -> UUID? {
        guard let id = loadRecords().first(where: { $0.id == requestID })?.result.conversationID,
              store.conversations.contains(where: { $0.id == id }) else { return nil }
        return id
    }
    func cancel() { task?.cancel() }
    func ask(_ question: String, requestID: UUID = UUID(), timeout: Double = 20) async throws -> GrowthQuickResult {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        try Task.checkCancellation()
        guard !question.isEmpty, question.count <= 8_000 else { throw GrowthQuickFailure.empty }
        guard defaults.bool(forKey: "growth.online-consent.v1") else { throw GrowthQuickFailure.consent }
        guard client.configured else { throw AIAssistantError.notConfigured }
        var records = loadRecords()
        if let previous = records.first(where: { $0.id == requestID }), store.conversations.contains(where: { $0.id == previous.result.conversationID }) {
            guard active != requestID else { throw GrowthQuickFailure.busy }
            var result = previous.result
            if store.messages.contains(where: { $0.conversationID == result.conversationID && $0.state == "已中断" }) { result.failure = "上次分析已中断，问题已保存。请打开会话重试。" }
            return result
        }
        guard active == nil else { throw GrowthQuickFailure.busy }
        active = requestID; defer { active = nil; task = nil }
        let conversation = try store.createConversation()
        var result = GrowthQuickResult(conversationID: conversation.id, question: String(question.prefix(24)), points: [], needsClarification: false, failure: "问题已保存，分析尚未完成。")
        do {
            records.append(Record(id: requestID, result: result)); try saveRecords(records)
        } catch { try? store.deleteConversation(conversation); throw error }
        _ = try store.addMessage(conversation: conversation, role: "user", text: question)
        let message = try store.addMessage(conversation: conversation, role: "assistant", text: "", state: "生成中")
        do {
            let pending = Task { try await GrowthDeadline.run(seconds: timeout) { [store, client] in
                try await GrowthQuestionRunner.answer(question: question, history: "", store: store, client: client, compact: true)
            } }
            task = pending
            let answer = try await withTaskCancellationHandler { try await pending.value } onCancel: { pending.cancel() }
            try Task.checkCancellation()
            guard store.conversations.contains(where: { $0.id == result.conversationID }) else { throw GrowthQuickFailure.deleted }
            guard defaults.bool(forKey: "growth.online-consent.v1") else { throw CancellationError() }
            message.text = answer.text; message.referencesData = try JSONEncoder().encode(answer.references); message.state = "完成"
            try store.commit()
            result.points = answer.points; result.needsClarification = answer.needsClarification; result.failure = nil
            if answer.degraded { message.text = "> 模型选文失败，已使用本地检索；召回可能不完整。\n\n" + message.text; try store.commit() }
            // Snapshot failure never discards a successfully saved answer.
            try? snapshots.write(GrowthWidgetSnapshot(conversationID: conversation.id, question: result.question, points: result.points, needsClarification: result.needsClarification, updatedAt: Date()))
        } catch {
            // History can be deleted while the background request is awaiting the model.
            // Never mutate a deleted SwiftData object or republish its widget snapshot.
            guard store.conversations.contains(where: { $0.id == result.conversationID }) else { throw GrowthQuickFailure.deleted }
            message.state = error is CancellationError ? "已停止" : "失败"
            result.failure = error is CancellationError ? "分析已停止，问题已保存。请打开会话重试。" : error.localizedDescription
            message.text = result.failure ?? "分析失败"; try store.commit()
        }
        if let index = records.firstIndex(where: { $0.id == requestID }) { records[index].result = result; try saveRecords(records) }
        return result
    }
    private func loadRecords() -> [Record] {
        guard let data = try? Data(contentsOf: journalURL), let records = try? JSONDecoder().decode([Record].self, from: data) else { return [] }
        return records
    }
    private func saveRecords(_ records: [Record]) throws {
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(records.suffix(100))).write(to: journalURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
