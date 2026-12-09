import AppIntents
import Foundation
import SwiftData

enum QuickEntryPreferences {
    private static let defaultLedgerKey = "lovetool.quick-entry.default-ledger-id"

    static var defaultLedgerID: UUID? {
        get { UserDefaults.standard.string(forKey: defaultLedgerKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: defaultLedgerKey) }
    }

    @MainActor
    static func validDefaultLedgerID(in context: ModelContext) -> UUID? {
        guard let id = defaultLedgerID else { return nil }
        let ledgers = (try? context.fetch(FetchDescriptor<Ledger>())) ?? []
        guard ledgers.contains(where: { $0.id == id && !$0.isArchived }) else {
            defaultLedgerID = nil
            return nil
        }
        return id
    }
}

struct QuickReceiptPromptSnapshot: Codable {
    let candidates: [ReceiptAmountCandidate]
    let paymentMethod: String?
    var selectedAccountID: UUID?
}

enum QuickReceiptPromptStore {
    private static let key = "lovetool.quick-entry.pending-receipt"

    static var snapshot: QuickReceiptPromptSnapshot? {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(QuickReceiptPromptSnapshot.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
}

struct QuickReceiptChoice: Equatable {
    let title: String
    let id: UUID
}

enum QuickReceiptChoices {
    static let manualAmount = "手动输入其他金额"

    static func manualAmountMinor(from input: String) -> Int64? {
        let normalized = input
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "．", with: ".")
        guard let amount = MoneyValue.minorUnits(from: normalized), amount > 0 else { return nil }
        return amount
    }

    static func amountTitles(from candidates: [ReceiptAmountCandidate]) -> [String] {
        candidates.enumerated().map { index, candidate in
            "\(index == 0 ? "推荐 " : "")\(candidate.displayTitle)"
        } + [manualAmount]
    }

    static func amountMinor(for title: String, candidates: [ReceiptAmountCandidate]) -> Int64? {
        zip(amountTitles(from: candidates), candidates).first(where: { $0.0 == title })?.1.amountMinor
    }

    @MainActor
    static func accounts(in context: ModelContext, paymentMethod: String?) -> [QuickReceiptChoice] {
        let defaultID = QuickEntryPreferences.validDefaultLedgerID(in: context)
        let all = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let eligible = all.filter { account in
            guard let ledger = account.ledger, !ledger.isArchived, !account.isArchived, account.isSelectable else { return false }
            return defaultID == nil || ledger.id == defaultID
        }
        let ordered = eligible.sorted { lhs, rhs in
            let l = accountMatchScore(lhs, paymentMethod: paymentMethod)
            let r = accountMatchScore(rhs, paymentMethod: paymentMethod)
            return l == r ? lhs.sortOrder < rhs.sortOrder : l > r
        }
        let baseTitles = ordered.map { account in
            defaultID == nil ? "\(account.name) · \(account.ledger?.name ?? "")" : account.name
        }
        return ordered.enumerated().map { index, account in
            let base = baseTitles[index]
            let title = baseTitles.filter { $0 == base }.count > 1
                ? "\(base) (\(account.id.uuidString.prefix(4)))" : base
            return QuickReceiptChoice(title: title, id: account.id)
        }
    }

    @MainActor
    static func categories(in context: ModelContext, accountID: UUID) -> [QuickReceiptChoice] {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        guard let account = accounts.first(where: { $0.id == accountID }), let ledgerID = account.ledger?.id else { return [] }
        let all = (try? context.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let eligible = all.filter { $0.ledger?.id == ledgerID && !$0.isArchived && $0.kind == .expense }
        return eligible.map { category in
            let duplicates = eligible.filter { $0.name == category.name }.count
            return QuickReceiptChoice(
                title: duplicates > 1 ? "\(category.name) (\(category.id.uuidString.prefix(4)))" : category.name,
                id: category.id
            )
        }
    }

    private static func accountMatchScore(_ account: Account, paymentMethod: String?) -> Int {
        guard let paymentMethod else { return 0 }
        if paymentMethod.localizedCaseInsensitiveContains(account.name) { return 2 }
        if !account.typeName.isEmpty && paymentMethod.localizedCaseInsensitiveContains(account.typeName) { return 1 }
        return 0
    }
}

struct ReceiptAmountOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        QuickReceiptChoices.amountTitles(from: QuickReceiptPromptStore.snapshot?.candidates ?? [])
    }
}

struct ReceiptAccountOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        await MainActor.run {
            QuickReceiptChoices.accounts(
                in: DatabaseProvider.mainContext,
                paymentMethod: QuickReceiptPromptStore.snapshot?.paymentMethod
            ).map(\.title)
        }
    }
}

struct ReceiptCategoryOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        guard let id = QuickReceiptPromptStore.snapshot?.selectedAccountID else { return [] }
        return await MainActor.run {
            QuickReceiptChoices.categories(in: DatabaseProvider.mainContext, accountID: id).map(\.title)
        }
    }
}
