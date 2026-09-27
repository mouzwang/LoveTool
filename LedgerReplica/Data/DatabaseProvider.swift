import Foundation
import SwiftData

@MainActor
enum DatabaseProvider {
    static let sharedContainer: ModelContainer = {
        do {
            let container = try ModelContainer(
                for: Schema(versionedSchema: LedgerSchemaV4.self),
                migrationPlan: LedgerMigrationPlan.self
            )
            try PersistentStoreIntegrityRepair.runIfNeeded()
            return container
        } catch {
            fatalError("无法创建本地数据库：\(error.localizedDescription)")
        }
    }()

    static var mainContext: ModelContext {
        sharedContainer.mainContext
    }
}
