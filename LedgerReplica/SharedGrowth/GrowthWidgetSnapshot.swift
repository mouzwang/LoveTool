import Foundation
import WidgetKit

struct GrowthWidgetSnapshot: Codable, Equatable {
    var formatVersion = 1
    var conversationID: UUID
    var question: String
    var points: [String]
    var needsClarification: Bool
    var updatedAt: Date
    var deepLink: URL { URL(string: "ledgerreplica://growth?conversation=\(conversationID.uuidString)")! }
}

/// Only display snapshots cross into the extension; database and credentials stay in the app.
final class GrowthWidgetSnapshotStore {
    static let groupID = "group.com.yusir.ledgerreplica.growth"
    static let kind = "GrowthAdviceWidget"
    static let shortcutName = "问问过去的我"
    static var voiceURL: URL {
        var components = URLComponents(string: "shortcuts://run-shortcut")!
        components.queryItems = [URLQueryItem(name: "name", value: shortcutName)]
        return components.url!
    }
    static let shared = GrowthWidgetSnapshotStore()
    private let root: URL?
    private let defaults: UserDefaults
    init(root: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID), defaults: UserDefaults? = nil) {
        self.root = root
        self.defaults = defaults ?? UserDefaults(suiteName: Self.groupID) ?? .standard
    }
    var hidden: Bool {
        get { defaults.bool(forKey: "growth.widget.hidden") }
        set { defaults.set(newValue, forKey: "growth.widget.hidden"); refresh() }
    }
    func read() -> GrowthWidgetSnapshot? {
        guard let root, let data = try? Data(contentsOf: root.appendingPathComponent("growth-result-v1.json")),
              data.count <= 8_000, let result = try? JSONDecoder().decode(GrowthWidgetSnapshot.self, from: data),
              result.formatVersion == 1 else { return nil }
        return result
    }
    func write(_ snapshot: GrowthWidgetSnapshot) throws {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: root.appendingPathComponent("growth-result-v1.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        refresh()
    }
    func clear(conversationID: UUID? = nil) {
        guard conversationID == nil || read()?.conversationID == conversationID, let root else { return }
        try? FileManager.default.removeItem(at: root.appendingPathComponent("growth-result-v1.json")); refresh()
    }
    func refresh() { WidgetCenter.shared.reloadTimelines(ofKind: Self.kind) }
}
