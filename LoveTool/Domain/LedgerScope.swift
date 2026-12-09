import Foundation
import SwiftData

/// 统一定义流水的账本可见范围。普通流水只属于主账本；跨账本转账同时属于两端账户账本。
enum LedgerScope {
    static func contains(
        _ entry: LedgerEntry,
        ledgerID: UUID,
        includesLegacyEntries: Bool = false,
        accountLedgerByID: [UUID: UUID]? = nil
    ) -> Bool {
        if entry.ledger?.id == ledgerID { return true }
        if includesLegacyEntries, entry.ledger == nil { return true }
        guard entry.kind == .transfer else { return false }
        return entry.postings.contains { accountLedgerID(for: $0, accountLedgerByID: accountLedgerByID) == ledgerID }
    }

    static func visibleEntryCounts(
        entries: [LedgerEntry], ledgers: [Ledger], accountLedgerByID: [UUID: UUID]? = nil
    ) -> [UUID: Int] {
        var counts = Dictionary(uniqueKeysWithValues: ledgers.map { ($0.id, 0) })
        let defaultIDs = Set(ledgers.filter(\.isDefault).map(\.id))
        for entry in entries {
            let primaryID = entry.ledger?.id
            if let primaryID { counts[primaryID]? += 1 }
            else { for id in defaultIDs { counts[id]? += 1 } }

            guard entry.kind == .transfer else { continue }
            var extraIDs = Set<UUID>()
            for posting in entry.postings {
                guard let id = accountLedgerID(for: posting, accountLedgerByID: accountLedgerByID),
                      id != primaryID, primaryID != nil || !defaultIDs.contains(id),
                      extraIDs.insert(id).inserted else { continue }
                counts[id]? += 1
            }
        }
        return counts
    }

    static func primaryLedgerPredicate(_ id: UUID, includesLegacyEntries: Bool) -> Predicate<LedgerEntry> {
        #Predicate { $0.ledger?.id == id || (includesLegacyEntries && $0.ledger == nil) }
    }

    static func fetchVisibleEntryCount(
        for ledger: Ledger, in context: ModelContext, accountLedgerByID: [UUID: UUID]? = nil
    ) throws -> Int {
        let id = ledger.id
        let includesLegacy = ledger.isDefault
        let primary = try context.fetchCount(FetchDescriptor<LedgerEntry>(
            predicate: primaryLedgerPredicate(id, includesLegacyEntries: includesLegacy)
        ))
        let transfer = EntryKind.transfer.rawValue
        let outside = try context.fetch(FetchDescriptor<LedgerEntry>(predicate: #Predicate {
            $0.kindRaw == transfer && ($0.ledger?.id != id || $0.ledger == nil)
                && (!includesLegacy || $0.ledger != nil)
        }))
        return primary + outside.filter {
            $0.postings.contains { accountLedgerID(for: $0, accountLedgerByID: accountLedgerByID) == id }
        }.count
    }

    static func accountLedgerID(for posting: Posting, accountLedgerByID: [UUID: UUID]?) -> UUID? {
        // A denormalized account identifier alone does not make an orphaned posting visible.
        guard let account = posting.account else { return nil }
        return accountLedgerByID?[account.id] ?? account.ledger?.id
    }

    static func ledgerIDs(for entry: LedgerEntry) -> Set<UUID> {
        var identifiers = Set(entry.postings.compactMap { $0.account?.ledger?.id })
        if let primary = entry.ledger?.id { identifiers.insert(primary) }
        return identifiers
    }

    static func isCrossLedgerTransfer(_ entry: LedgerEntry) -> Bool {
        entry.kind == .transfer && ledgerIDs(for: entry).count > 1
    }

    static func sourceLedgerID(for entry: LedgerEntry) -> UUID? {
        entry.postings.first(where: { $0.amountMinor < 0 })?.account?.ledger?.id ?? entry.ledger?.id
    }

    static func destinationLedgerID(for entry: LedgerEntry) -> UUID? {
        entry.postings.first(where: { $0.amountMinor > 0 })?.account?.ledger?.id
    }
}
