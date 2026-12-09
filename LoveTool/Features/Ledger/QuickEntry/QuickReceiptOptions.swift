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
        var descriptor = FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == id && !$0.isArchived })
        descriptor.fetchLimit = 1
        guard (try? context.fetch(descriptor).first) != nil else {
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
        let scores = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, accountMatchScore($0, paymentMethod: paymentMethod)) })
        let ordered = eligible.sorted { lhs, rhs in
            let left = scores[lhs.id, default: 0]
            let right = scores[rhs.id, default: 0]
            return left == right ? lhs.sortOrder < rhs.sortOrder : left > right
        }
        let baseTitles = ordered.map { account in
            defaultID == nil ? "\(account.name) · \(account.ledger?.name ?? "")" : account.name
        }
        let counts = baseTitles.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return ordered.enumerated().map { index, account in
            let base = baseTitles[index]
            let title = counts[base, default: 0] > 1
                ? "\(base) (\(account.id.uuidString.prefix(4)))" : base
            return QuickReceiptChoice(title: title, id: account.id)
        }
    }

    @MainActor
    static func categories(in context: ModelContext, accountID: UUID) -> [QuickReceiptChoice] {
        guard let account = account(id: accountID, in: context), let ledgerID = account.ledger?.id else { return [] }
        let all = (try? context.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let eligible = all.filter { $0.ledger?.id == ledgerID && !$0.isArchived && $0.kind == .expense }
        let counts = eligible.reduce(into: [String: Int]()) { $0[$1.name, default: 0] += 1 }
        return eligible.map { category in
            let duplicates = counts[category.name, default: 0]
            return QuickReceiptChoice(
                title: duplicates > 1 ? "\(category.name) (\(category.id.uuidString.prefix(4)))" : category.name,
                id: category.id
            )
        }
    }

    static func account(id: UUID, in context: ModelContext) -> Account? {
        var descriptor = FetchDescriptor<Account>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func category(id: UUID, in context: ModelContext) -> LedgerCategory? {
        var descriptor = FetchDescriptor<LedgerCategory>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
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
