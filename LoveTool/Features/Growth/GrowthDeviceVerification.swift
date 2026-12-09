#if DEBUG
import Foundation

/// Explicitly selected synthetic device QA; never reads the user's real growth database or model configuration.
@MainActor enum GrowthDeviceVerification {
    static var cached: GrowthChatService?
    static var root: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("GrowthShortcutQA") }
    static func service() throws -> GrowthChatService {
        if let cached { return cached }
        let defaults = UserDefaults(suiteName: "growth.synthetic-device-qa")!
        defaults.set(true, forKey: "growth.online-consent.v1")
        let store = try GrowthStore(root: root)
        if store.experiences.isEmpty {
            _ = try store.save(title: "合成沟通经验", body: "合成验收素材：遇到分歧时先暂停十分钟，确认彼此需求，再表达感受。", date: Date(), category: "复盘", tags: "合成测试")
        }
        let backup = root.appendingPathComponent("previous-widget.json")
        if !FileManager.default.fileExists(atPath: backup.path) {
            let previous = GrowthWidgetSnapshotStore.shared.read()
            try (previous.map { try JSONEncoder().encode($0) } ?? Data()).write(to: backup, options: .atomic)
        }
        let service = GrowthChatService(store: store, client: GrowthMockClient(), defaults: defaults)
        cached = service; return service
    }
    static func cleanup() throws {
        cached?.stop(); cached?.quickQuestions.cancel(); cached = nil
        let previous = try? Data(contentsOf: root.appendingPathComponent("previous-widget.json"))
        if let previous, let snapshot = try? JSONDecoder().decode(GrowthWidgetSnapshot.self, from: previous) { try GrowthWidgetSnapshotStore.shared.write(snapshot) }
        else { GrowthWidgetSnapshotStore.shared.clear() }
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
        UserDefaults.standard.removePersistentDomain(forName: "growth.synthetic-device-qa")
    }
}
#endif
