import Foundation

struct SuishoujiLedgerSpec: Codable, Sendable, Equatable, Identifiable {
    var id: String { key }
    let key: String
    let name: String
    let currencyCode: String
    let sortOrder: Int?

    init(key: String, name: String, currencyCode: String = "CNY", sortOrder: Int? = nil) {
        self.key = key
        self.name = name
        self.currencyCode = currencyCode
        self.sortOrder = sortOrder
    }
}

struct SuishoujiKeywordRule: Codable, Sendable, Equatable {
    let keyword: String
    let ledgerKey: String
}

struct SuishoujiGenericSplitRule: Codable, Sendable, Equatable {
    let accountNames: Set<String>
    let orderedNoteRules: [SuishoujiKeywordRule]
    let recorderToLedger: [String: String]
    let defaultLedgerKey: String
    let accountNamePattern: String
    let includesInNetWorth: Bool

    init(
        accountNames: Set<String>,
        orderedNoteRules: [SuishoujiKeywordRule] = [],
        recorderToLedger: [String: String] = [:],
        defaultLedgerKey: String,
        accountNamePattern: String = "{account}（{ledgerName}）",
        includesInNetWorth: Bool = false
    ) {
        self.accountNames = accountNames
        self.orderedNoteRules = orderedNoteRules
        self.recorderToLedger = recorderToLedger
        self.defaultLedgerKey = defaultLedgerKey
        self.accountNamePattern = accountNamePattern
        self.includesInNetWorth = includesInNetWorth
    }
}

enum SuishoujiMissingAccountPolicy: Codable, Sendable, Equatable {
    case reject
    case holdingAccountByRecorder(
        recorderToLedger: [String: String],
        defaultLedgerKey: String,
        accountNamePattern: String,
        includesInNetWorth: Bool
    )
}

/// Pure data-driven configuration for splitting one Suishouji export across multiple ledgers.
/// Contains zero personal identifiers or hardcoded account rules.
struct SuishoujiImportSplitConfig: Codable, Sendable, Equatable {
    let ledgers: [SuishoujiLedgerSpec]
    let defaultLedgerKey: String
    let accountAliases: [String: String]
    let accountExactLedger: [String: String]
    let accountKeywordRules: [SuishoujiKeywordRule]
    let genericAccountSplitRule: SuishoujiGenericSplitRule?
    let missingAccountPolicy: SuishoujiMissingAccountPolicy
    let accountGroupOverrides: [String: AccountGroup]
    let excludedFromNetWorthAccounts: Set<String>
    let targetBalancesMinor: [String: Int64]
    let calibrationNote: String?

    init(
        ledgers: [SuishoujiLedgerSpec],
        defaultLedgerKey: String,
        accountAliases: [String: String] = [:],
        accountExactLedger: [String: String] = [:],
        accountKeywordRules: [SuishoujiKeywordRule] = [],
        genericAccountSplitRule: SuishoujiGenericSplitRule? = nil,
        missingAccountPolicy: SuishoujiMissingAccountPolicy = .reject,
        accountGroupOverrides: [String: AccountGroup] = [:],
        excludedFromNetWorthAccounts: Set<String> = [],
        targetBalancesMinor: [String: Int64] = [:],
        calibrationNote: String? = "期初余额校准"
    ) {
        self.ledgers = ledgers
        self.defaultLedgerKey = defaultLedgerKey
        self.accountAliases = accountAliases
        self.accountExactLedger = accountExactLedger
        self.accountKeywordRules = accountKeywordRules
        self.genericAccountSplitRule = genericAccountSplitRule
        self.missingAccountPolicy = missingAccountPolicy
        self.accountGroupOverrides = accountGroupOverrides
        self.excludedFromNetWorthAccounts = excludedFromNetWorthAccounts
        self.targetBalancesMinor = targetBalancesMinor
        self.calibrationNote = calibrationNote
    }

    var allowsMissingAccounts: Bool {
        if case .holdingAccountByRecorder = missingAccountPolicy { return true }
        return false
    }

    var effectiveCalibrationNote: String {
        let trimmed = calibrationNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "期初余额校准" : trimmed
    }

    static func load(from url: URL) throws -> SuishoujiImportSplitConfig {
        let data = try Data(contentsOf: url)
        return try load(from: data)
    }

    static func load(from data: Data) throws -> SuishoujiImportSplitConfig {
        let decoder = JSONDecoder()
        let config = try decoder.decode(SuishoujiImportSplitConfig.self, from: data)
        try config.validate()
        return config
    }

    func validate() throws {
        guard !ledgers.isEmpty else {
            throw SuishoujiError.message("拆分配置至少需要 1 个目标账本。")
        }
        let keys = ledgers.map(\.key)
        guard Set(keys).count == keys.count else {
            throw SuishoujiError.message("拆分配置包含重复的账本标识。")
        }
        let names = ledgers.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard names.allSatisfy({ !$0.isEmpty }), Set(names).count == names.count else {
            throw SuishoujiError.message("拆分配置中的账本名称不能为空或重复。")
        }
        let keySet = Set(keys)
        guard keySet.contains(defaultLedgerKey) else {
            throw SuishoujiError.message("默认账本标识「\(defaultLedgerKey)」未在目标账本列表中定义。")
        }
        for (name, key) in accountExactLedger where !keySet.contains(key) {
            throw SuishoujiError.message("账户「\(name)」指向了未定义的账本标识「\(key)」。")
        }
        for rule in accountKeywordRules where !keySet.contains(rule.ledgerKey) {
            throw SuishoujiError.message("关键字「\(rule.keyword)」指向了未定义的账本标识「\(rule.ledgerKey)」。")
        }
        if let generic = genericAccountSplitRule {
            guard keySet.contains(generic.defaultLedgerKey) else {
                throw SuishoujiError.message("通用账户拆分默认账本「\(generic.defaultLedgerKey)」未定义。")
            }
            for rule in generic.orderedNoteRules where !keySet.contains(rule.ledgerKey) {
                throw SuishoujiError.message("通用账户备注规则「\(rule.keyword)」指向了未定义账本「\(rule.ledgerKey)」。")
            }
            for (rec, key) in generic.recorderToLedger where !keySet.contains(key) {
                throw SuishoujiError.message("通用账户记账人规则「\(rec)」指向了未定义账本「\(key)」。")
            }
        }
        if case let .holdingAccountByRecorder(recorderToLedger, fallbackKey, pattern, _) = missingAccountPolicy {
            guard keySet.contains(fallbackKey) else {
                throw SuishoujiError.message("缺失账户兜底账本「\(fallbackKey)」未定义。")
            }
            guard !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SuishoujiError.message("缺失账户待核对命名模板不能为空。")
            }
            for (rec, key) in recorderToLedger where !keySet.contains(key) {
                throw SuishoujiError.message("缺失账户记账人规则「\(rec)」指向了未定义账本「\(key)」。")
            }
        }
    }

    func ledgerSpec(for key: String) -> SuishoujiLedgerSpec? {
        ledgers.first { $0.key == key }
    }

    struct ResolvedAccount: Equatable, Hashable, Sendable {
        let ledgerKey: String
        let ledgerName: String
        let accountName: String
        let includesInNetWorth: Bool
        let isHoldingAccount: Bool
        let isGenericSplitAccount: Bool
    }

    struct AccountKey: Hashable, Sendable {
        let ledgerKey: String
        let accountName: String
    }

    func resolve(rawAccountName: String, row: SuishoujiRow) throws -> ResolvedAccount {
        let trimmed = rawAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            guard case let .holdingAccountByRecorder(recorderToLedger, fallbackKey, pattern, includesInNetWorth) = missingAccountPolicy else {
                throw SuishoujiError.message("\(row.id)：账户缺失，且当前配置不允许归入待核对账户。")
            }
            let ledgerKey = recorderToLedger[row.recorder] ?? fallbackKey
            let ledgerName = ledgerSpec(for: ledgerKey)?.name ?? ledgerKey
            let finalName = pattern
                .replacingOccurrences(of: "{ledgerKey}", with: ledgerKey)
                .replacingOccurrences(of: "{ledgerName}", with: ledgerName)
            let finalIncluded = includesInNetWorth && !excludedFromNetWorthAccounts.contains(finalName)
            return ResolvedAccount(
                ledgerKey: ledgerKey,
                ledgerName: ledgerName,
                accountName: finalName,
                includesInNetWorth: finalIncluded,
                isHoldingAccount: true,
                isGenericSplitAccount: false
            )
        }

        let aliased = accountAliases[trimmed] ?? trimmed

        if let generic = genericAccountSplitRule, generic.accountNames.contains(aliased) {
            let matchedNoteKey = generic.orderedNoteRules.first { rule in
                !rule.keyword.isEmpty && row.rawNote.contains(rule.keyword)
            }?.ledgerKey
            let ledgerKey = matchedNoteKey
                ?? generic.recorderToLedger[row.recorder]
                ?? generic.defaultLedgerKey
            let ledgerName = ledgerSpec(for: ledgerKey)?.name ?? ledgerKey
            let finalName = generic.accountNamePattern
                .replacingOccurrences(of: "{account}", with: aliased)
                .replacingOccurrences(of: "{ledgerKey}", with: ledgerKey)
                .replacingOccurrences(of: "{ledgerName}", with: ledgerName)
            let finalIncluded = generic.includesInNetWorth && !excludedFromNetWorthAccounts.contains(finalName)
            return ResolvedAccount(
                ledgerKey: ledgerKey,
                ledgerName: ledgerName,
                accountName: finalName,
                includesInNetWorth: finalIncluded,
                isHoldingAccount: false,
                isGenericSplitAccount: true
            )
        }

        let exactKey = accountExactLedger[aliased]
        let keywordKey = accountKeywordRules.first { !($0.keyword.isEmpty) && aliased.contains($0.keyword) }?.ledgerKey
        let ledgerKey = exactKey ?? keywordKey ?? defaultLedgerKey
        let ledgerName = ledgerSpec(for: ledgerKey)?.name ?? ledgerKey
        let finalIncluded = !excludedFromNetWorthAccounts.contains(aliased)
        return ResolvedAccount(
            ledgerKey: ledgerKey,
            ledgerName: ledgerName,
            accountName: aliased,
            includesInNetWorth: finalIncluded,
            isHoldingAccount: false,
            isGenericSplitAccount: false
        )
    }

    func targetBalanceMinor(for ledgerKey: String, accountName: String) -> Int64? {
        if let keyed = targetBalancesMinor["\(ledgerKey):\(accountName)"] {
            return keyed
        }
        return targetBalancesMinor[accountName]
    }

    func group(for ledgerKey: String, accountName: String) -> AccountGroup {
        if let keyed = accountGroupOverrides["\(ledgerKey):\(accountName)"] {
            return keyed
        }
        if let override = accountGroupOverrides[accountName] {
            return override
        }
        return AccountGroup.recommended(name: accountName)
    }
}

struct SuishoujiSplitTypeSummary: Codable, Sendable, Equatable, Identifiable {
    var id: String { sourceType }
    let sourceType: String
    let sourceCount: Int
    let importedCount: Int
    let sourceAmountMinor: Int64
    let importedAmountMinor: Int64

    var isBalanced: Bool {
        sourceCount == importedCount && sourceAmountMinor == importedAmountMinor
    }
}

struct SuishoujiSplitAccountPlan: Sendable, Equatable, Identifiable {
    var id: String { "\(ledgerKey):\(name)" }
    let ledgerKey: String
    let ledgerName: String
    let name: String
    let group: AccountGroup
    let includesInNetWorth: Bool
    let historicalCount: Int
    let historicalMovementMinor: Int64
    let targetBalanceMinor: Int64?
    let calibrationMinor: Int64
    let closingMinor: Int64
    let isHoldingAccount: Bool
    let isGenericSplitAccount: Bool
}

struct SuishoujiSplitPreview: Sendable {
    let fileName: String
    let digest: String
    let config: SuishoujiImportSplitConfig
    let rows: [SuishoujiRow]
    let issues: [String]
    let accountPlans: [SuishoujiSplitAccountPlan]
    let existingLedgerNames: Set<String>
    let createdLedgerNames: [String]
    let crossLedgerTransferCount: Int
    let crossLedgerTransferAmountMinor: Int64
    let genericSplitRowCount: Int
    let missingAccountRowCount: Int
    let typeCounts: [String: Int]
    let typeAmountsMinor: [String: Int64]
    let conflictingAccountNames: [String]

    var calibrationEntryCount: Int {
        accountPlans.filter { $0.calibrationMinor != 0 }.count
    }

    var isReady: Bool {
        !rows.isEmpty && issues.isEmpty && conflictingAccountNames.isEmpty
    }
}

struct SuishoujiReconciliationReport: Codable, Sendable, Equatable {
    struct AccountCheck: Codable, Sendable, Equatable, Identifiable {
        var id: String { "\(ledgerKey):\(accountName)" }
        let ledgerKey: String
        let ledgerName: String
        let accountName: String
        let groupRaw: String
        let includesInNetWorth: Bool
        let historicalMovementMinor: Int64
        let calibrationMinor: Int64
        let targetBalanceMinor: Int64?
        let actualBalanceMinor: Int64
        let diffMinor: Int64?

        var isMatched: Bool {
            guard let diffMinor else { return true }
            return diffMinor == 0
        }
    }

    struct LedgerNetWorthSummary: Codable, Sendable, Equatable, Identifiable {
        var id: String { ledgerKey }
        let ledgerKey: String
        let ledgerName: String
        let accountCount: Int
        let includedAssetsMinor: Int64
        let includedLiabilitiesMinor: Int64
        let includedNetWorthMinor: Int64
        let allSignedNetWorthMinor: Int64
    }

    let parsedRowCount: Int
    let importedOriginalRowCount: Int
    let calibrationEntryCount: Int
    let totalImportedEntryCount: Int
    let typeSummaries: [SuishoujiSplitTypeSummary]
    let crossLedgerTransferCount: Int
    let crossLedgerTransferAmountMinor: Int64
    let transferPostingSumMinor: Int64
    let allPostingsNetDeltaMinor: Int64
    let allAccountBalancesMatchPostings: Bool
    let isDoubleEntryBalanced: Bool
    let accountChecks: [AccountCheck]
    let mismatchedAccounts: [String]
    let ledgerSummaries: [LedgerNetWorthSummary]
    let globalIncludedAssetsMinor: Int64
    let globalIncludedLiabilitiesMinor: Int64
    let globalIncludedNetWorthMinor: Int64
    let globalAllSignedNetWorthMinor: Int64

    var isRowCountMatched: Bool {
        parsedRowCount == importedOriginalRowCount
            && totalImportedEntryCount == importedOriginalRowCount + calibrationEntryCount
    }

    var areAllTypesBalanced: Bool {
        typeSummaries.allSatisfy(\.isBalanced)
    }

    var isZeroDiff: Bool {
        isRowCountMatched
            && areAllTypesBalanced
            && isDoubleEntryBalanced
            && mismatchedAccounts.isEmpty
    }
}

struct SuishoujiSplitImportResult: Sendable {
    let receiptID: UUID
    let summary: SuishoujiImportSummary
    let report: SuishoujiReconciliationReport
}
