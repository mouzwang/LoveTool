import SwiftData
import SwiftUI
import os

@main
struct LedgerReplicaApp: App {
    @State private var catalog = TransactionCatalog()
    @State private var composer = TransactionComposer()
    @State private var syncEngine: SyncEngine
    @State private var ledgerManager = ActiveLedgerManager.shared
    @State private var quickEntryRouter = QuickEntryRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer

    init() {
        PerformanceTrace.markLaunchStarted()
        let container: ModelContainer
        do {
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-reset") {
                try Self.resetPersistentStoreForUITesting()
            }
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-ai-mock") {
                let mockProfile = AIProviderProfile(
                    name: "测试模型",
                    apiBaseURL: "https://api.openai.com/v1",
                    apiKey: "sk-mock-key-for-ui-testing",
                    modelName: "gpt-4o-mini"
                )
                AIProviderStore.saveProfiles([mockProfile], activeID: mockProfile.id)
            }
            container = DatabaseProvider.sharedContainer
        } catch {
            fatalError("无法创建本地数据库：\(error.localizedDescription)")
        }
        modelContainer = container
        #if DEBUG && targetEnvironment(simulator)
        if let fixture = ProcessInfo.processInfo.environment["SUISHOUJI_UI_FIXTURE"], let data = Data(base64Encoded: fixture) {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            let target = documents.appendingPathComponent("随手记测试.xlsx")
            try? FileManager.default.removeItem(at: target)
            try? data.write(to: target)
        }
        #endif
        _syncEngine = State(initialValue: SyncEngine(container: container))
    }

    private static func resetPersistentStoreForUITesting() throws {
        UserDefaults.standard.removeObject(forKey: "icost.change-journal-backfill.v2")
        QuickEntryPreferences.defaultLedgerID = nil
        QuickReceiptPromptStore.snapshot = nil
        AccountGroupStore.invalidateCache()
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
                .environment(ledgerManager)
                .task {
                    await AppBootstrapper.prepare(in: modelContainer)
                    _ = ledgerManager.resolveActiveLedger(in: modelContainer.mainContext)
                    catalog.refresh(from: modelContainer.mainContext)
                    catalog.prewarmSymbols()
                    Task { await TransactionMetadataStore.prepareRefundIndex() }
                    if !ProcessInfo.processInfo.arguments.contains("-ui-testing-ledger-split-fixture") {
                        syncEngine.startAutoSync()
                    }
                    Task.detached(priority: .utility) {
                        await GlobalSearchEngine.shared.buildIndexIfNeeded(container: modelContainer)
                    }
                    if ProcessInfo.processInfo.arguments.contains("-ui-testing-quick-entry") {
                        quickEntryRouter.trigger()
                    }
                }
                .environment(quickEntryRouter)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        if !ProcessInfo.processInfo.arguments.contains("-ui-testing-ledger-split-fixture") {
                            syncEngine.startAutoSync()
                        }
                    } else if phase == .background {
                        syncEngine.enterBackground()
                    }
                }
                .onOpenURL { url in
                    print("DEBUG_QUICK_ENTRY: onOpenURL called with \(url.absoluteString), scheme: \(url.scheme ?? "nil"), host: \(url.host ?? "nil")")
                    guard url.scheme == "ledgerreplica" else { return }
                    if url.host == "quick-entry" {
                        print("DEBUG_QUICK_ENTRY: triggering quickEntryRouter")
                        quickEntryRouter.trigger()
                    }
                }
        }
        .modelContainer(modelContainer)
    }
}

enum PerformanceTrace {
    private static let log = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.yusir.ledgerreplica",
        category: .pointsOfInterest
    )
    private static let lock = NSLock()
    private static var didStartLaunch = false
    private static var didFinishLaunch = false

    static func markLaunchStarted() {
        lock.lock()
        guard !didStartLaunch else { lock.unlock(); return }
        didStartLaunch = true
        lock.unlock()
        os_signpost(.begin, log: log, name: "ColdLaunchToInteractive")
    }

    static func markLaunchInteractive() {
        lock.lock()
        guard didStartLaunch, !didFinishLaunch else { lock.unlock(); return }
        didFinishLaunch = true
        lock.unlock()
        os_signpost(.end, log: log, name: "ColdLaunchToInteractive")
    }

    static func beginComposerOpen() {
        os_signpost(.begin, log: log, name: "ComposerOpen")
    }

    static func endComposerOpen() {
        os_signpost(.end, log: log, name: "ComposerOpen")
    }

    static func beginMonthProjection(count: Int) {
        os_signpost(.begin, log: log, name: "MonthProjection", "entries=%{public}d", count)
    }

    static func endMonthProjection(count: Int) {
        os_signpost(.end, log: log, name: "MonthProjection", "items=%{public}d", count)
    }

    static func beginJournalBackfill() {
        os_signpost(.begin, log: log, name: "JournalBackfill")
    }

    static func journalBackfillBatch(total: Int) {
        os_signpost(.event, log: log, name: "JournalBackfillBatch", "total=%{public}d", total)
    }

    static func endJournalBackfill(total: Int) {
        os_signpost(.end, log: log, name: "JournalBackfill", "inserted=%{public}d", total)
    }
}
