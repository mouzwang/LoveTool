import XCTest
import AppIntents
@testable import LedgerReplica

@MainActor final class GrowthQuickTests: XCTestCase {
    private var store: GrowthStore!
    private var root: URL!
    private var defaults: UserDefaults!
    private var snapshots: GrowthWidgetSnapshotStore!
    private var suite: String!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("QuickGrowth-\(UUID())")
        suite = "QuickGrowth-\(UUID())"; defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: "growth.online-consent.v1")
        store = try GrowthStore(root: root)
        snapshots = GrowthWidgetSnapshotStore(root: root.appendingPathComponent("Shared"), defaults: defaults)
        store.widgetSnapshots = snapshots
    }
    override func tearDownWithError() throws { store = nil; try? FileManager.default.removeItem(at: root); defaults.removePersistentDomain(forName: suite) }
    private func coordinator(_ client: any GrowthModelClient) -> GrowthQuickQuestions { GrowthQuickQuestions(store: store, client: client, defaults: defaults, snapshots: snapshots) }
    func testIntentPerformsWithOnlySyntheticDeviceMaterials() async throws {
        #if DEBUG
        defer { try? GrowthDeviceVerification.cleanup() }
        let result = try await AskGrowthIntent(question: "合成测试：又发生分歧，怎样沟通？", requestID: "qa-synthetic:" + UUID().uuidString).perform()
        XCTAssertTrue(result.value?.contains("先冷静，再确认双方的需求") == true)
        let service = try GrowthDeviceVerification.service()
        XCTAssertEqual(service.store.messages.last?.state, "完成")
        XCTAssertEqual(GrowthWidgetSnapshotStore.shared.read()?.conversationID, service.store.messages.last?.conversationID)
        let request = try await NewGrowthRequestIntent().perform()
        XCTAssertNotNil(request.value.flatMap(UUID.init(uuidString:)))
        #endif
    }
    func testIndependentQuestionsSnapshotAndDedupAfterRestart() async throws {
        let model = QuickModel(); let quick = coordinator(model); let request = UUID()
        let first = try await quick.ask("第一个问题", requestID: request)
        let repeated = try await quick.ask("第一个问题", requestID: request)
        XCTAssertEqual(first.conversationID, repeated.conversationID); XCTAssertEqual(store.conversations.count, 1)
        let second = try await quick.ask("第二个问题")
        XCTAssertNotEqual(first.conversationID, second.conversationID); XCTAssertEqual(store.conversations.count, 2)
        XCTAssertEqual(quick.conversationID(for: request), first.conversationID)
        XCTAssertEqual(snapshots.read()?.conversationID, second.conversationID)
        XCTAssertFalse(model.prompts.last!.contains("第一个问题"))
        let reloaded = try GrowthStore(root: root)
        let replay = GrowthQuickQuestions(store: reloaded, client: model, defaults: defaults, snapshots: snapshots)
        let replayed = try await replay.ask("第一个问题", requestID: request)
        XCTAssertEqual(replayed.conversationID, first.conversationID)
        XCTAssertEqual(replay.conversationID(for: request), first.conversationID)
        try reloaded.deleteConversation(reloaded.conversations.first(where: { $0.id == first.conversationID })!)
        XCTAssertNil(replay.conversationID(for: request))
    }
    func testEmptyConsentConfigurationAndCancellationDoNotSend() async {
        let model = QuickModel(); let quick = coordinator(model)
        do { _ = try await quick.ask("  "); XCTFail() } catch {}
        defaults.set(false, forKey: "growth.online-consent.v1")
        do { _ = try await quick.ask("有问题"); XCTFail() } catch {}
        defaults.set(true, forKey: "growth.online-consent.v1"); model.configured = false
        do { _ = try await quick.ask("有问题"); XCTFail() } catch {}
        model.configured = true
        let task = Task { try Task.checkCancellation(); return try await quick.ask("已取消") }; task.cancel()
        do { _ = try await task.value; XCTFail() } catch {}
        XCTAssertTrue(model.prompts.isEmpty); XCTAssertTrue(store.conversations.isEmpty)
    }
    func testBusyAndLateTimeoutDoNotOverwriteSnapshot() async throws {
        let quick = coordinator(QuickModel()); let successful = try await quick.ask("成功问题")
        let model = QuickModel(); model.delay = 0.3
        let delayed = coordinator(model)
        let task = Task { try await delayed.ask("迟到问题", timeout: 0.03) }
        try await Task.sleep(for: .milliseconds(10))
        do { _ = try await delayed.ask("重复触发"); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("正在分析")) }
        let failed = try await task.value
        XCTAssertNotNil(failed.failure); XCTAssertEqual(snapshots.read()?.conversationID, successful.conversationID)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(snapshots.read()?.conversationID, successful.conversationID)
        XCTAssertEqual(store.messages.last?.state, "失败")
    }
    func testFailureAndStopSaveHistoryAndKeepPreviousResult() async throws {
        let model = QuickModel(); let quick = coordinator(model)
        let first = try await quick.ask("成功")
        for error in [URLError(.notConnectedToInternet), URLError(.timedOut)] {
            model.error = error; let result = try await quick.ask("失败")
            XCTAssertNotNil(result.failure); XCTAssertEqual(snapshots.read()?.conversationID, first.conversationID)
        }
        model.error = nil; model.delay = 1
        let task = Task { try await quick.ask("停止") }
        try await Task.sleep(for: .milliseconds(10)); quick.cancel()
        let stopped = try await task.value
        XCTAssertNotNil(stopped.failure)
        XCTAssertEqual(store.messages.last?.state, "已停止")
    }
    func testDeletedPendingConversationCannotReturnOrRepublish() async throws {
        let model = QuickModel(); let quick = coordinator(model)
        let previous = try await quick.ask("上次成功的回答")
        model.delay = 0.1
        let request = UUID()
        let pending = Task { try await quick.ask("生成时删除", requestID: request) }
        while quick.conversationID(for: request) == nil { await Task.yield() }
        let id = try XCTUnwrap(quick.conversationID(for: request))
        try store.deleteConversation(try XCTUnwrap(store.conversations.first(where: { $0.id == id })))
        do { _ = try await pending.value; XCTFail("删除后不可发布回答") }
        catch { XCTAssertTrue(error.localizedDescription.contains("会话已删除")) }
        XCTAssertNil(quick.conversationID(for: request))
        XCTAssertEqual(store.conversations.count, 1)
        XCTAssertFalse(store.messages.contains(where: { $0.conversationID == id }))
        XCTAssertEqual(snapshots.read()?.conversationID, previous.conversationID)
        let reloaded = try GrowthStore(root: root)
        XCTAssertFalse(reloaded.conversations.contains(where: { $0.id == id }))
    }
    func testCompactParsingLimitsAndIllegalCitations() async throws {
        let model = QuickModel(); model.answer = "{\"answer\":\"无原文。[S99]\",\"points\":[\"" + String(repeating: "长", count: 120) + "\",\"第二条\",\"第三条\",\"第四条\"],\"needsClarification\":true}"
        let result = try await coordinator(model).ask("需要补充")
        XCTAssertTrue(result.needsClarification); XCTAssertEqual(result.points.count, 3)
        XCTAssertLessThanOrEqual(result.points.joined().count, 90)
        XCTAssertTrue(store.messages.last!.text.contains("引用无效")); XCTAssertTrue(store.messages.last!.references.isEmpty)
        model.answer = "格式不正确的普通回答"
        let fallback = try await coordinator(model).ask("格式异常")
        XCTAssertTrue(fallback.points.isEmpty); XCTAssertTrue(fallback.text.contains("查看完整回答"))
    }
    func testWidgetSnapshotVersionPrivacyAndDeletion() throws {
        let conversation = try store.createConversation()
        let snapshot = GrowthWidgetSnapshot(conversationID: conversation.id, question: "问题", points: ["建议"], needsClarification: false, updatedAt: Date())
        try snapshots.write(snapshot); XCTAssertEqual(snapshots.read(), snapshot)
        snapshots.hidden = true; XCTAssertTrue(snapshots.hidden)
        snapshots.clear(conversationID: UUID()); XCTAssertNotNil(snapshots.read())
        try store.deleteConversation(conversation); XCTAssertNil(snapshots.read())
        var unsupported = snapshot; unsupported.formatVersion = 2
        try snapshots.write(unsupported); XCTAssertNil(snapshots.read())
    }
    func testNormalChatStreamsAndSummaryUsesSameRequest() async throws {
        let model = QuickModel(); model.answer = "完整回答<GROWTH_SUMMARY>{\"points\":[\"重点\"],\"needsClarification\":false}</GROWTH_SUMMARY>"
        var streamed = ""
        let result = try await GrowthQuestionRunner.answer(question: "问题", history: "", store: store, client: model, onText: { streamed += $0 })
        XCTAssertEqual(result.text, "完整回答"); XCTAssertEqual(streamed, "完整回答")
        XCTAssertEqual(result.points, ["重点"]); XCTAssertEqual(model.prompts.count, 1)
    }
    func testForegroundChatConcurrentWithIndependentQuickQuestion() async throws {
        let model = QuickModel(); model.delay = 0.1
        let service = GrowthChatService(store: store, client: model, defaults: defaults)
        service.send("App里的问题")
        let selected = service.conversationID
        _ = try await coordinator(model).ask("快捷问题")
        while service.busy { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(service.conversationID, selected); XCTAssertEqual(store.conversations.count, 2)
        XCTAssertEqual(store.messages.filter { $0.state == "完成" }.count, 4)
    }
}
@MainActor private final class QuickModel: GrowthModelClient {
    var configured = true
    var delay = 0.0
    var error: Error?
    var prompts: [String] = []
    var answer = "{\"answer\":\"当前异同：请补充背景。建议步骤：先确认需求。\",\"points\":[\"先确认需求\",\"表达自己的感受\"],\"needsClarification\":false}"
    func complete(system: String, user: String, onText: @escaping @MainActor (String) -> Void) async throws -> String {
        prompts.append(user)
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        if let error { throw error }
        onText(answer); return answer
    }
}
