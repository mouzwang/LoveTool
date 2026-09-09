import SwiftData
import SwiftUI

@main
struct LedgerReplicaApp: App {
    @State private var catalog = TransactionCatalog()
    @State private var composer = TransactionComposer()
    @State private var syncEngine: SyncEngine
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer

    init() {
        let container: ModelContainer
        do {
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-reset") {
                try Self.resetPersistentStoreForUITesting()
            }
            container = try ModelContainer(
                for: Schema(versionedSchema: LedgerSchemaV3.self),
                migrationPlan: LedgerMigrationPlan.self
            )
            try PersistentStoreIntegrityRepair.runIfNeeded()
        } catch {
            fatalError("无法创建本地数据库：\(error.localizedDescription)")
        }
        modelContainer = container
        _syncEngine = State(initialValue: SyncEngine(container: container))
    }

    private static func resetPersistentStoreForUITesting() throws {
        let fileManager = FileManager.default
        guard let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        let storeURL = applicationSupport.appendingPathComponent("default.store")
        for suffix in ["", "-wal", "-shm"] {
            let url = URL(fileURLWithPath: storeURL.path + suffix)
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
        let metadataURL = applicationSupport.appendingPathComponent("LedgerMetadata", isDirectory: true)
        if fileManager.fileExists(atPath: metadataURL.path) {
            try fileManager.removeItem(at: metadataURL)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .buttonStyle(.tactile)
                .environment(catalog)
                .environment(composer)
                .environment(syncEngine)
                .task {
                    await AppBootstrapper.prepare(in: modelContainer.mainContext)
                    catalog.refresh(from: modelContainer.mainContext)
                    catalog.prewarmSymbols()
                    syncEngine.startAutoSync()
                    Task.detached(priority: .utility) {
                        await GlobalSearchEngine.shared.buildIndexIfNeeded(container: modelContainer)
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        syncEngine.startAutoSync()
                    } else if phase == .background {
                        syncEngine.enterBackground()
                    }
                }
        }
        .modelContainer(modelContainer)
    }
}
