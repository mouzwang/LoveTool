import XCTest
import SwiftData
import CoreFoundation
@testable import LedgerReplica

@MainActor final class GrowthTests: XCTestCase {
    private var root: URL!
    private var store: GrowthStore!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("GrowthTests-\(UUID())")
        store = try GrowthStore(root: root)
    }
    override func tearDownWithError() throws { store = nil; try? FileManager.default.removeItem(at: root) }
    @discardableResult private func save(_ body: String = "发生分歧时先冷静，听完对方的想法，再表达自己的感受。", title: String = "沟通复盘") throws -> GrowthExperience {
        try store.save(title: title, body: body, date: Date(), category: "复盘", tags: "关系,沟通")
    }
    func testPersistenceDuplicateEditAndDeletedCitations() throws {
        let item = try save(); let id = item.id
        let reference = GrowthReference(id: "S1", documentID: id, version: 1, title: item.title, offset: 0, quote: item.body)
        XCTAssertThrowsError(try save())
        store = nil; store = try GrowthStore(root: root)
        XCTAssertEqual(store.experiences.count, 1)
        let edited = try store.save(id: id, title: "新的理解", body: "先问清楚具体需求，再表达不同意见。", date: Date(), category: "复盘", tags: "")
        XCTAssertEqual(edited.version, 2); XCTAssertEqual(edited.summary, "")
        try store.updateIndex(id: id, version: 1, summary: "过期摘要", state: "可用")
        XCTAssertEqual(edited.summary, ""); XCTAssertEqual(store.referenceStatus(reference), "来源已更新")
        try store.delete(edited)
        try store.updateIndex(id: id, version: 2, summary: "删除后的迟到结果", state: "可用")
        XCTAssertTrue(store.experiences.isEmpty); XCTAssertEqual(store.referenceStatus(reference), "来源已删除")
    }
    func testSaveFailureRollbackAndBackupRoundTrip() throws {
        try save()
        let data = try store.exportData()
        store.beforeSave = { throw GrowthFailure.storage }
        XCTAssertThrowsError(try save("不应该保存的第二篇"))
        XCTAssertEqual(store.experiences.count, 1)
        store.beforeSave = nil
        let target = try GrowthStore(inMemory: true)
        XCTAssertEqual(try target.restore(data), 1)
        XCTAssertEqual(try target.restore(data), 0)
        XCTAssertEqual(target.experiences.first?.body, store.experiences.first?.body)
        XCTAssertFalse(try XCTUnwrap(target.experiences.first).chunks.isEmpty)
        XCTAssertThrowsError(try target.restore(Data("{}".utf8)))
    }
    func testEncodingAndChunkOffsets() throws {
        let text = "过去的复盘\n先冷静，再沟通。"
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        for encoding in [String.Encoding.utf8, .utf16, gb] { XCTAssertEqual(try GrowthStore.decodeText(XCTUnwrap(text.data(using: encoding))), text) }
        XCTAssertThrowsError(try GrowthStore.decodeText(Data()))
        XCTAssertThrowsError(try GrowthStore.decodeText(Data([0, 1, 2])))
        XCTAssertThrowsError(try save(String(repeating: "文", count: 50_001)))
        let body = String(repeating: "这是一个分段测试。\n", count: 800)
        let chunks = GrowthIndexer.chunks(body); let chars = Array(body)
        XCTAssertGreaterThan(chunks.count, 5)
        for chunk in chunks { XCTAssertLessThanOrEqual(chunk.text.count, 1200); XCTAssertEqual(chunk.text, String(chars[chunk.offset..<(chunk.offset + chunk.text.count)])) }
        XCTAssertEqual(chunks.last!.offset + chunks.last!.text.count, body.count)
        for index in 1..<chunks.count { XCTAssertEqual(chunks[index-1].offset + chunks[index-1].text.count - chunks[index].offset, 100) }
    }
    func testSemanticSelectionAndContradictoryEvidence() async throws {
        let first = try save("争执时我暂停了讨论，第二天情绪缓和后重新沟通。", title: "暂停争论")
        let second = try save("上次拖延沟通让对方以为我不在乎，应说明何时恢复交流。", title: "暂停前说清楚")
        _ = try save("旅行前检查行李和航班。", title: "出行")
        let client = FixedGrowthClient(response: "{\"ids\":[\"\(first.id)\",\"\(second.id)\"],\"terms\":[\"交流\"]}")
        let result = try await GrowthRetriever.retrieve(question: "双方火气都很大，我该怎么办？", history: "", documents: store.experiences.map(\.snapshot), client: client)
        XCTAssertTrue(result.references.contains { $0.documentID == first.id })
        XCTAssertTrue(result.references.contains { $0.documentID == second.id })
        XCTAssertLessThanOrEqual(Set(result.references.map(\.documentID)).count, 5)
        XCTAssertLessThanOrEqual(result.references.count, 12)
        XCTAssertLessThanOrEqual(result.references.reduce(0) { $0 + $1.quote.count }, 12000)
        let (answer, refs) = GrowthRetriever.validateCitations("先暂停[S1]，假的来源[S999]", references: result.references)
        XCTAssertFalse(answer.contains("[S999]")); XCTAssertEqual(refs.count, 1)
    }
    func testUnrelatedAndMalformedSelectionFallback() async throws {
        try save("沟通中先听对方说完。")
        let noMatch = try await GrowthRetriever.retrieve(question: "火星轨道半径", history: "", documents: store.experiences.map(\.snapshot), client: FixedGrowthClient(response: "{\"ids\":[\"\(UUID())\"],\"terms\":[]}"))
        XCTAssertTrue(noMatch.references.isEmpty)
        let fallback = try await GrowthRetriever.retrieve(question: "沟通", history: "", documents: store.experiences.map(\.snapshot), client: FixedGrowthClient(response: "bad JSON"))
        XCTAssertTrue(fallback.degraded); XCTAssertFalse(fallback.references.isEmpty)
        let empty = GrowthRetriever.validateCitations("编造[S1]", references: [])
        XCTAssertEqual(empty.0, "编造[引用无效]"); XCTAssertTrue(empty.1.isEmpty)
    }
    func testChatConsentFailureRetryStopAndRestart() async throws {
        let defaults = UserDefaults(suiteName: "growth.test.\(UUID())")!
        let client = ControlledGrowthClient()
        let service = GrowthChatService(store: store, client: client, defaults: defaults)
        service.send("我应该怎么做")
        XCTAssertNotNil(service.error); XCTAssertTrue(store.messages.isEmpty)
        service.enableOnline(true)
        for failure in [AIAssistantError.notConfigured, .invalidResponse, .httpStatus(401, requestURL: "https://example.invalid", authLength: 0, body: "denied")] {
            client.failure = failure
            service.send("问题")
            while service.busy { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(service.messages.last?.state, "失败")
        }
        client.failure = URLError(.timedOut); service.send("问题", retry: true)
        while service.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(service.messages.last?.state, "失败")
        client.failure = URLError(.notConnectedToInternet); service.send("问题", retry: true)
        while service.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(service.messages.last?.state, "失败")
        client.failure = nil; client.delay = .milliseconds(10)
        let userCount = service.messages.filter { $0.role == "user" }.count
        service.send("问题", retry: true)
        while service.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(service.messages.last?.state, "完成")
        XCTAssertEqual(service.messages.filter { $0.role == "user" }.count, userCount)
        client.delay = .seconds(5); service.send("下一次问题"); service.stop()
        while service.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(service.messages.last?.state, "已停止")
        let reopened = try GrowthStore(root: root)
        XCTAssertEqual(reopened.messages.count, store.messages.count)
        XCTAssertEqual(reopened.messages.last?.state, "已停止")
    }
    func testIndexCancellationConsentAndDeletion() async throws {
        let item = try save()
        let defaults = UserDefaults(suiteName: "growth.index.\(UUID())")!
        let client = ControlledGrowthClient(); client.delay = .milliseconds(100)
        let service = GrowthChatService(store: store, client: client, defaults: defaults)
        service.enableOnline(true)
        try await Task.sleep(for: .milliseconds(20))
        service.enableOnline(false)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(item.indexState, "待整理"); XCTAssertTrue(item.summary.isEmpty)
        service.enableOnline(true)
        try await Task.sleep(for: .milliseconds(20)); service.delete(item)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(store.experiences.isEmpty)
    }
    func testRestoreDuplicateIDsAndFailedEditRollback() throws {
        let item = try save(); let original = item.body
        store.beforeSave = { throw GrowthFailure.storage }
        XCTAssertThrowsError(try store.save(id: item.id, title: "不应生效", body: "改动失败", date: Date(), category: "复盘", tags: ""))
        store.beforeSave = nil
        XCTAssertEqual(store.experiences.first?.body, original)
        XCTAssertEqual(store.experiences.first?.version, 1)
        let reopened = try GrowthStore(root: root)
        XCTAssertEqual(reopened.experiences.first?.body, original)
        var first = item.snapshot; first.id = UUID()
        var second = first; second.body = "相同ID不同正文"
        let backup = try JSONEncoder().encode(GrowthBackup(documents: [first, second]))
        let target = try GrowthStore(inMemory: true)
        XCTAssertEqual(try target.restore(backup), 2)
        XCTAssertEqual(Set(target.experiences.map(\.id)).count, 2)
    }
    func testInterruptedMessagesRecovered() throws {
        let conversation = try store.createConversation()
        _ = try store.addMessage(conversation: conversation, role: "assistant", text: "", state: "生成中")
        store = nil; store = try GrowthStore(root: root)
        XCTAssertEqual(store.messages.first?.state, "已中断")
    }
}

@MainActor private struct FixedGrowthClient: GrowthModelClient {
    let response: String
    func complete(system: String, user: String, onText: @escaping @MainActor (String) -> Void) async throws -> String { response }
}
@MainActor private final class ControlledGrowthClient: GrowthModelClient {
    var failure: Error?
    var delay: Duration = .milliseconds(1)
    func complete(system: String, user: String, onText: @escaping @MainActor (String) -> Void) async throws -> String {
        try await Task.sleep(for: delay)
        if let failure { throw failure }
        onText("没有足够的历史依据，请补充背景。"); return "没有足够的历史依据，请补充背景。"
    }
}
