import Foundation

/// 统一定义流水的账本可见范围。普通流水只属于主账本；跨账本转账同时属于两端账户账本。
enum LedgerScope {
    static func contains(
        _ entry: LedgerEntry,
        ledgerID: UUID,
        includesLegacyEntries: Bool = false
    ) -> Bool {
        if entry.ledger?.id == ledgerID { return true }
        if includesLegacyEntries, entry.ledger == nil { return true }
        guard entry.kind == .transfer else { return false }
        return entry.postings.contains { $0.account?.ledger?.id == ledgerID }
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
