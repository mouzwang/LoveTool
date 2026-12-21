import CryptoKit
import Foundation
import SwiftData

struct ImportWithdrawalPreview {
    struct AccountImpact: Identifiable {
        let id: UUID
        let name: String
        let before: Int64
        let after: Int64
        let willDelete: Bool
    }
    let receiptID: UUID
    let fingerprint: String
    let entryCount: Int
    let alreadyRemovedCount: Int
    let categoryCount: Int
    let retainedCategoryCount: Int
    let deletedLedgersCount: Int
    let accounts: [AccountImpact]
    let blockers: [String]
    var canWithdraw: Bool { blockers.isEmpty }
}

enum ImportWithdrawal {
    private struct Plan {
        let preview: ImportWithdrawalPreview
        let receipt: ImportReceipt
        let entries: [LedgerEntry]
        let accounts: [Account]
        let categories: [LedgerCategory]
        let ledgersToDelete: [Ledger]
        let ledgerCascadeCategories: [LedgerCategory]
        let iconRestorations: [(category: LedgerCategory, previous: String)]
    }

    @MainActor
    static func preview(receiptID: UUID, container: ModelContainer) async throws -> ImportWithdrawalPreview {
        try await Task.detached(priority: .userInitiated) {
            try plan(receiptID, in: ModelContext(container)).preview
        }.value
    }

    @MainActor
    static func withdraw(_ approved: ImportWithdrawalPreview, container: ModelContainer) async throws {
        let result = try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let current = try plan(approved.receiptID, in: context)
            guard current.preview.canWithdraw else { throw SuishoujiError.message(current.preview.blockers.joined(separator: "\n")) }
            guard current.preview.fingerprint == approved.fingerprint else { throw SuishoujiError.message("账本在预览后发生变化，请刷新影响范围后重新确认。") }
            var events: [ChangeEnvelope] = []
            do {
                let clock = try ChangeJournal.clockState(in: context, deviceID: LocalDeviceIdentity.id)
                func record(_ type: SyncEntityType, _ id: UUID, op: SyncOp, payload: Data = Data()) {
                    clock.lamport += 1
                    let event = ChangeEnvelope(eventID: UUID(), deviceID: LocalDeviceIdentity.id, logicalClock: clock.lamport, createdAt: .now, entityType: type, entityID: id, op: op, payload: payload)
                    context.insert(ChangeEvent(envelope: event, originRaw: "local"))
                    events.append(event)
                }
                for entry in current.entries {
                    record(.entry, entry.id, op: .delete)
                    context.delete(entry)
                }
                for account in current.accounts {
                    guard let impact = current.preview.accounts.first(where: { $0.id == account.id }) else { continue }
                    if impact.willDelete {
                        record(.account, account.id, op: .delete)
                        context.delete(account)
                    } else {
                        account.currentBalanceMinor = impact.after
                        account.updatedAt = .now
                        record(.account, account.id, op: .upsert, payload: try SyncJSON.encode(ChangeJournal.snapshot(for: account)))
                    }
                }
                for category in current.categories {
                    record(.category, category.id, op: .delete)
                    context.delete(category)
                }
                for category in current.ledgerCascadeCategories {
                    record(.category, category.id, op: .delete)
                    context.delete(category)
                }
                for ledger in current.ledgersToDelete {
                    record(.ledger, ledger.id, op: .delete)
                    context.delete(ledger)
                }
                for (category, previous) in current.iconRestorations {
                    category.systemSymbol = previous
                    record(.category, category.id, op: .upsert, payload: try SyncJSON.encode(ChangeJournal.snapshot(for: category)))
                }
                current.receipt.statusRaw = "withdrawn"
                let ledgerNote = current.ledgersToDelete.isEmpty ? "" : "；删除空新建账本 \(current.ledgersToDelete.count) 个"
                current.receipt.verificationSummary = "已撤回：\(Date.now.formatted())；删除 \(current.entries.count) 条流水\(ledgerNote)；保留后续使用或已修改的账户与分类。"
                try context.save()
                return (events, current.preview.accounts.filter(\.willDelete).map(\.id))
            } catch { context.rollback(); throw error }
        }.value
        for id in result.1 { AccountGroupStore.set(nil, for: id) }
        for event in result.0 { ChangeJournal.notifyLocalHandlers(event) }
        await GlobalSearchEngine.shared.invalidate()
    }

    private static func plan(_ receiptID: UUID, in context: ModelContext) throws -> Plan {
        guard let receipt = try context.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.id == receiptID })).first,
              ["suishouji.xlsx.v1", "suishouji.xlsx.v2", "suishouji.xlsx.v3"].contains(receipt.format), receipt.statusRaw == "complete" else {
            throw SuishoujiError.message("此导入记录不支持撤回，或已撤回。")
        }
        // Preserve the old structural-migration safety marker without shipping its personal rules.
        guard !receipt.verificationSummary.contains("ledger-split-v1:whole-import-withdrawal-disabled") else {
            throw SuishoujiError.message("账本已完成结构拆分，不能再按原导入批次整批撤回；请使用迁移前备份恢复。")
        }
        let usesReceiptID = receipt.format == "suishouji.xlsx.v2" || receipt.format == "suishouji.xlsx.v3"
        let prefix = "suishouji:\(receipt.archiveSHA256):" + (usesReceiptID ? receipt.id.uuidString + ":" : "")
        let journal = try context.fetch(FetchDescriptor<ChangeEvent>(sortBy: [SortDescriptor(\ChangeEvent.logicalClock)]))
        var originalEntries: [UUID: EntrySnapshot] = [:]
        var originalAccounts: [UUID: AccountSnapshot] = [:]
        var originalCategories: [UUID: CategorySnapshot] = [:]
        for event in journal where event.op == .upsert {
            switch event.entityType {
            case .entry:
                if originalEntries[event.entityID] == nil, let value = try? SyncJSON.decode(EntrySnapshot.self, from: event.payload), value.sourceIdentifier?.hasPrefix(prefix) == true { originalEntries[event.entityID] = value }
            case .account:
                if originalAccounts[event.entityID] == nil, let value = try? SyncJSON.decode(AccountSnapshot.self, from: event.payload), value.sourceIdentifier?.hasPrefix(prefix) == true { originalAccounts[event.entityID] = value }
            case .category:
                if originalCategories[event.entityID] == nil, let value = try? SyncJSON.decode(CategorySnapshot.self, from: event.payload), value.sourceIdentifier?.hasPrefix(prefix) == true { originalCategories[event.entityID] = value }
            default: break
            }
        }
        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let allAccounts = try context.fetch(FetchDescriptor<Account>())
        let allCategories = try context.fetch(FetchDescriptor<LedgerCategory>())
        let rules = try context.fetch(FetchDescriptor<RecurringRule>())
        let entries = allEntries.filter { originalEntries[$0.id] != nil || $0.sourceIdentifier?.hasPrefix(prefix) == true }
        let ids = Set(entries.map(\.id))
        let remaining = allEntries.filter { !ids.contains($0.id) }
        var blockers: [String] = []
        if originalEntries.count != receipt.importedEntryCount { blockers.append("导入时的校验记录不完整，无法安全确认撤回范围。") }
        var signature = Data(receipt.id.uuidString.utf8)
        func append<T: Encodable>(_ value: T) throws { signature.append(try SyncJSON.encode(value)) }
        let storedMetadataIDs = TransactionMetadataStore.storedEntryIDs()
        for entry in allEntries.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            let snapshot = normalized(ChangeJournal.snapshot(for: entry))
            try append(snapshot)
            let metadata = TransactionMetadataStore.load(for: entry.id)
            if let metadata { try append(metadata) }
            if ids.contains(entry.id) {
                if let original = originalEntries[entry.id], try normalizedRoundTrip(snapshot) == normalizedRoundTrip(normalized(original)) {
                    if let metadata, !metadata.isEmpty { blockers.append("「\(entry.categoryName)」已有标签、图片或关联信息，请先处理后续修改。") }
                } else { blockers.append("「\(entry.categoryName)」已被修改，不能直接撤回本批次。") }
            } else if let linked = metadata?.relatedEntryID, ids.contains(linked) {
                blockers.append("后续账目「\(entry.categoryName)」关联了本批次流水，请先处理关联退款或报销。")
            }
            if storedMetadataIDs.contains(entry.id), metadata == nil { blockers.append("存在无法读取的账目附加信息，请先修复后再撤回。") }
        }
        var impacts: [ImportWithdrawalPreview.AccountImpact] = []
        let accounts = allAccounts.filter { originalAccounts[$0.id] != nil || $0.sourceIdentifier?.hasPrefix(prefix) == true }
        for account in allAccounts.sorted(by: { $0.id.uuidString < $1.id.uuidString }) { try append(ChangeJournal.snapshot(for: account)) }
        for account in accounts {
            let keptPostings = account.postings.filter { !ids.contains($0.entryIdentifier ?? $0.entry?.id ?? UUID()) }
            let before = account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account)
            guard before == LedgerMath.balanceMinor(for: account) else { blockers.append("账户「\(account.name)」余额与流水不一致，请先核对。"); continue }
            let after = LedgerMath.balanceMinor(for: account, postings: keptPostings)
            var current = ChangeJournal.snapshot(for: account)
            var original = originalAccounts[account.id]
            current.currentBalanceMinor = nil; current.updatedAt = current.createdAt
            let originalCreatedAt = original?.createdAt ?? current.createdAt
            original?.currentBalanceMinor = nil; original?.updatedAt = originalCreatedAt
            // Reordering accounts in AccountSortView changes sortOrder without editing account data;
            // it must not leave empty zero-balance zombie accounts behind after withdrawal.
            if let originalSortOrder = original?.sortOrder { current.sortOrder = originalSortOrder }
            let unchanged = try original.map { try normalizedRoundTrip(current) == normalizedRoundTrip($0) } ?? false
            let usedByRule = rules.contains {
                $0.accountID == account.id || $0.destinationAccountID == account.id
                    || $0.accountName == account.name || $0.destinationAccountName == account.name
            }
            impacts.append(.init(id: account.id, name: account.name, before: before, after: after, willDelete: unchanged && keptPostings.isEmpty && !usedByRule))
        }
        var keepCategories = Set<String>()
        for entry in remaining {
            if let key = entry.categorySourceIdentifier, !key.isEmpty { keepCategories.insert(key) }
            else { for category in allCategories where category.ledger?.id == entry.ledger?.id && category.name == entry.categoryName { if let key = category.sourceIdentifier { keepCategories.insert(key) } } }
        }
        for rule in rules.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            try append([rule.id.uuidString, rule.accountID?.uuidString ?? "", rule.destinationAccountID?.uuidString ?? "", rule.accountName, rule.destinationAccountName ?? "", rule.categorySourceIdentifier ?? "", rule.categoryName, rule.ledger?.id.uuidString ?? ""])
            if let key = rule.categorySourceIdentifier, !key.isEmpty { keepCategories.insert(key) }
            else { for category in allCategories where category.ledger?.id == rule.ledger?.id && category.name == rule.categoryName { if let key = category.sourceIdentifier { keepCategories.insert(key) } } }
        }
        let iconChanges = try ImportCategoryIconChange.read(from: receipt)
        let changesByID = Dictionary(uniqueKeysWithValues: iconChanges.map { ($0.categoryID, $0) })
        let iconRestorations: [(LedgerCategory, String)] = allCategories.compactMap { category in
            guard let change = changesByID[category.id], category.systemSymbol == change.after else { return nil }
            return (category, change.before)
        }
        try append(iconChanges)
        let batchCategories = allCategories.filter { originalCategories[$0.id] != nil || $0.sourceIdentifier?.hasPrefix(prefix) == true }
        for category in allCategories.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            let current = ChangeJournal.snapshot(for: category)
            try append(current)
            let unchanged = originalCategories[category.id] == current
            if !unchanged, let key = category.sourceIdentifier { keepCategories.insert(key) }
        }
        var changed = true
        while changed {
            changed = false
            for category in allCategories where keepCategories.contains(category.sourceIdentifier ?? "") {
                if let parent = category.parentSourceIdentifier, keepCategories.insert(parent).inserted { changed = true }
            }
        }
        let categories = batchCategories.filter { !keepCategories.contains($0.sourceIdentifier ?? "") }
        let allLedgers = try context.fetch(FetchDescriptor<Ledger>())
        for ledger in allLedgers.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            try append(ChangeJournal.snapshot(for: ledger))
        }
        let deletingAccountIDs = Set(impacts.filter(\.willDelete).map(\.id))
        let remainingAccounts = allAccounts.filter { !deletingAccountIDs.contains($0.id) }
        var ledgersToDelete: [Ledger] = []
        let batchLedgers = allLedgers.filter { $0.sourceIdentifier?.hasPrefix(prefix) == true }
        for ledger in batchLedgers {
            let hasEntries = remaining.contains { $0.ledger?.id == ledger.id }
            let hasCrossTransfers = remaining.contains {
                LedgerScope.isCrossLedgerTransfer($0) && LedgerScope.contains($0, ledgerID: ledger.id)
            }
            let hasAccounts = remainingAccounts.contains { $0.ledger?.id == ledger.id }
            let hasRules = rules.contains { $0.ledger?.id == ledger.id }
            let wouldKeepAtLeastOne = (allLedgers.count - ledgersToDelete.count) > 1
            if !hasEntries && !hasCrossTransfers && !hasAccounts && !hasRules && wouldKeepAtLeastOne {
                ledgersToDelete.append(ledger)
            }
        }
        let deletingLedgerIDs = Set(ledgersToDelete.map(\.id))
        let deletingCategoryIDs = Set(categories.map(\.id))
        let ledgerCascadeCategories = allCategories.filter { cat in
            guard let lid = cat.ledger?.id, deletingLedgerIDs.contains(lid) else { return false }
            return !deletingCategoryIDs.contains(cat.id)
        }
        let fingerprint = SHA256.hash(data: signature).map { String(format: "%02x", $0) }.joined()
        let preview = ImportWithdrawalPreview(receiptID: receiptID, fingerprint: fingerprint, entryCount: entries.count, alreadyRemovedCount: max(0, receipt.importedEntryCount - entries.count), categoryCount: categories.count, retainedCategoryCount: batchCategories.count - categories.count, deletedLedgersCount: ledgersToDelete.count, accounts: impacts.sorted { $0.name < $1.name }, blockers: Array(Set(blockers)).sorted())
        return Plan(preview: preview, receipt: receipt, entries: entries, accounts: accounts, categories: categories, ledgersToDelete: ledgersToDelete, ledgerCascadeCategories: ledgerCascadeCategories, iconRestorations: iconRestorations)
    }

    private static func normalized(_ entry: EntrySnapshot) -> EntrySnapshot {
        var value = entry
        value.accounts = []; value.ledger = nil
        value.postings.sort { $0.id.uuidString < $1.id.uuidString }
        return value
    }
    private static func normalizedRoundTrip<T: Codable>(_ value: T) throws -> T {
        try SyncJSON.decode(T.self, from: SyncJSON.encode(value))
    }
}
