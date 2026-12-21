import SwiftData
import SwiftUI
import os
import UserNotifications

@main
struct LoveToolApp: App {
    @State private var catalog = TransactionCatalog()
    @State private var composer = TransactionComposer()
    @State private var syncEngine: SyncEngine
    @State private var ledgerManager = ActiveLedgerManager.shared
    @State private var quickEntryRouter = QuickEntryRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer

    init() {
        PerformanceTrace.markLaunchStarted()
        UNUserNotificationCenter.current().delegate = RecurringNotificationRouter.shared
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
        if let splitFixture = ProcessInfo.processInfo.environment["SUISHOUJI_UI_SPLIT_CONFIG"], let data = Data(base64Encoded: splitFixture) {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            let target = documents.appendingPathComponent("随手记拆分配置.json")
            try? FileManager.default.removeItem(at: target)
            try? data.write(to: target)
        }
        #endif
        _syncEngine = State(initialValue: SyncEngine(container: container))
    }

    private var allowsAutomaticSync: Bool {
        #if DEBUG
        // Reset-based UI fixtures must not exchange data with other running simulators.
        return !ProcessInfo.processInfo.arguments.contains("-ui-testing-reset")
        #else
        return true
        #endif
    }

    private static func resetPersistentStoreForUITesting() throws {
        UserDefaults.standard.removeObject(forKey: "lovetool.change-journal-backfill.v2")
        QuickEntryPreferences.defaultLedgerID = nil
        QuickReceiptPromptStore.snapshot = nil
        AccountGroupStore.invalidateCache()
        let fileManager = FileManager.default
        guard let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        // Resolve SwiftData's configured URL; App Group entitlements can affect its default.
        let storeURL = ModelConfiguration(schema: Schema(versionedSchema: LedgerSchemaV4.self)).url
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
        TransactionMetadataStore.resetCachesForTesting()
    }

    #if DEBUG
    @MainActor
    private static func seedCategoryFixture(in context: ModelContext, ledger: Ledger) throws {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-ui-testing-reset") else { return }
        if arguments.contains("-ui-testing-category-flow"), !ledger.accounts.contains(where: { $0.name == "图标测试账户" }) {
            context.insert(Account(name: "图标测试账户", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass",
                                   colorHex: "568BFF", openingBalanceMinor: 0, ledger: ledger))
        }
        if arguments.contains("-ui-testing-import-icon-fixture"),
           let lunch = ledger.categories.first(where: { $0.name == "午餐" && $0.kind == .expense }) {
            lunch.systemSymbol = "tag"
        }
        if context.hasChanges { try context.save() }
    }

    @MainActor
    private static func seedRecurringFixture(in context: ModelContext) throws {
        guard try context.fetch(FetchDescriptor<RecurringRule>()).isEmpty,
              let ledger = try context.fetch(FetchDescriptor<Ledger>()).first else { return }
        let account = Account(name: "周期测试卡", kind: .cash, typeName: "现金", systemSymbol: "wallet.pass", colorHex: "F6B51F", openingBalanceMinor: 10_000, ledger: ledger)
        context.insert(account)
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1))!
        let end = calendar.date(from: DateComponents(year: 2020, month: 2, day: 16))!
        context.insert(RecurringRule(name: "待确认房租", amountMinor: 1_000, categoryName: "住房", accountName: account.name, accountID: account.id, frequency: .monthly, frequencyValue: 15, startDate: start, endDate: end, isAutoCommit: false, notificationEnabled: false, ledger: ledger))
        try context.save()
    }
    #endif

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
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-ui-testing-recurring-fixture") {
                        try? Self.seedRecurringFixture(in: modelContainer.mainContext)
                    }
                    #endif
                    try? RecurringRuleEngine.catchUp(in: modelContainer.mainContext)
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-ui-testing-open-recurring") {
                        RecurringNotificationRouter.shared.showsRules = true
                    }
                    #endif
                    let ledger = ledgerManager.resolveActiveLedger(in: modelContainer.mainContext)
                    #if DEBUG
                    try? Self.seedCategoryFixture(in: modelContainer.mainContext, ledger: ledger)
                    #endif
                    catalog.refresh(from: modelContainer.mainContext)
                    catalog.prewarmSymbols()
                    Task { await TransactionMetadataStore.prepareRefundIndex() }
                    if allowsAutomaticSync { syncEngine.startAutoSync() }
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
                        if allowsAutomaticSync { syncEngine.startAutoSync() }
                    } else if phase == .background {
                        syncEngine.enterBackground()
                    }
                }
                .onOpenURL { url in
                    print("DEBUG_QUICK_ENTRY: onOpenURL called with \(url.absoluteString), scheme: \(url.scheme ?? "nil"), host: \(url.host ?? "nil")")
                    guard url.scheme == "lovetool" else { return }
                    if url.host == "growth" { GrowthRoute.shared.open(url) }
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
        subsystem: Bundle.main.bundleIdentifier ?? "com.yusir.lovetool",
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

    struct Interval {
        fileprivate let name: StaticString
        fileprivate let id: OSSignpostID

        func end() {
            os_signpost(.end, log: PerformanceTrace.log, name: name, signpostID: id)
        }
    }

    static func begin(_ name: StaticString) -> Interval {
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        return Interval(name: name, id: id)
    }

    // Carries a UI interval across callbacks without publishing view changes.
    final class PendingInterval {
        private var interval: Interval?

        func begin(_ name: StaticString) {
            end()
            interval = PerformanceTrace.begin(name)
        }

        func end() {
            interval?.end()
            interval = nil
        }
    }
}
