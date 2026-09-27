import SwiftData

enum LedgerSchemaV2: VersionedSchema {
    static var versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Ledger.self, Account.self, LedgerEntry.self, Posting.self, LedgerCategory.self, ImportReceipt.self]
    }
}

enum LedgerSchemaV3: VersionedSchema {
    static var versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            Ledger.self,
            Account.self,
            LedgerEntry.self,
            Posting.self,
            LedgerCategory.self,
            ImportReceipt.self,
            ChangeEvent.self,
            SyncPeer.self,
            SyncConflict.self,
            SyncClockState.self
        ]
    }
}

enum LedgerSchemaV4: VersionedSchema {
    static var versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            Ledger.self,
            Account.self,
            LedgerEntry.self,
            Posting.self,
            LedgerCategory.self,
            ImportReceipt.self,
            ChangeEvent.self,
            SyncPeer.self,
            SyncConflict.self,
            SyncClockState.self,
            RecurringRule.self
        ]
    }
}

enum LedgerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LedgerSchemaV2.self, LedgerSchemaV3.self, LedgerSchemaV4.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: LedgerSchemaV2.self, toVersion: LedgerSchemaV3.self),
            .lightweight(fromVersion: LedgerSchemaV3.self, toVersion: LedgerSchemaV4.self)
        ]
    }
}
