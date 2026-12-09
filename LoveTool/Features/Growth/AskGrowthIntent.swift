import AppIntents
import SwiftUI
import UIKit

struct AskGrowthIntent: AppIntent {
    static var title: LocalizedStringResource = "问问过去的我"
    static var description = IntentDescription("根据本机经验库回答已确认的问题，保存独立会话并更新桌面建议")
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "问题") var question: String
    @Parameter(title: "请求编号") var requestID: String?
    init() {}
    init(question: String, requestID: String? = nil) { self.question = question; self.requestID = requestID }
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ShowsSnippetView {
        guard UIApplication.shared.isProtectedDataAvailable else { throw GrowthIntentError("请解锁手机后再提问。") }
        let service: GrowthChatService
        #if DEBUG
        if requestID?.hasPrefix("qa-synthetic:") == true { service = try GrowthDeviceVerification.service() }
        else { service = try GrowthRuntime.service() }
        #else
        service = try GrowthRuntime.service()
        #endif
        let result = try await service.quickQuestions.ask(question, requestID: requestID.flatMap(UUID.init(uuidString:)) ?? UUID())
        return .result(value: result.text) { GrowthQuickSnippet(result: result) }
    }
}
struct GrowthIntentError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct GrowthQuickSnippet: View {
    let result: GrowthQuickResult
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(result.failure == nil ? "问问过去的我" : "问题已保存", systemImage: "leaf.fill").font(.headline).foregroundStyle(AppTheme.expense)
            Text(result.question).font(.subheadline.bold())
            if result.needsClarification { Text("需要补充的信息").font(.caption).foregroundStyle(.secondary) }
            Text(result.text).font(.subheadline)
            Link("查看完整回答", destination: result.url).font(.subheadline.bold())
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct OpenLatestGrowthAnswerIntent: AppIntent {
    static var title: LocalizedStringResource = "查看成长回答"
    static var openAppWhenRun = true
    @Parameter(title: "请求编号") var requestID: String?
    init() {}
    @MainActor func perform() async throws -> some IntentResult {
        let service = try GrowthRuntime.service()
        let id = requestID.flatMap(UUID.init(uuidString:)).flatMap { service.quickQuestions.conversationID(for: $0) }
            ?? (requestID == nil ? service.quickQuestions.lastConversationID : nil)
        guard let id else { throw GrowthIntentError("这条历史回答不存在或已删除。") }
        GrowthRoute.shared.open(URL(string: "ledgerreplica://growth?conversation=\(id.uuidString)")!)
        return .result()
    }
}
/// Generate one stable ID per workflow execution for both retries and the exact result navigation.
struct NewGrowthRequestIntent: AppIntent {
    static var title: LocalizedStringResource = "生成提问编号"
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult & ReturnsValue<String> { .result(value: UUID().uuidString) }
}
