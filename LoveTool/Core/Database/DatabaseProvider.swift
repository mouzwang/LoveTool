import Foundation
import SwiftData

@MainActor
enum DatabaseProvider {
    static let sharedContainer: ModelContainer = {
        do {
            // Legacy SQLite maintenance must finish before SwiftData opens/caches the store.
            try PersistentStoreIntegrityRepair.runIfNeeded()
            let container = try ModelContainer(
                for: Schema(versionedSchema: LedgerSchemaV4.self),
                migrationPlan: LedgerMigrationPlan.self
            )
            let recoveryContext = ModelContext(container)
            recoveryContext.autosaveEnabled = false
            try TransactionMetadataJournal.recover(in: recoveryContext)
            return container
        } catch {
            fatalError("无法创建本地数据库：\(error.localizedDescription)")
        }
    }()

    static var mainContext: ModelContext {
        sharedContainer.mainContext
    }
}
