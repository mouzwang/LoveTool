import CryptoKit
import Foundation
import SwiftData

enum ICostMigrationImportResult: Equatable {
    case noArchive
    case imported(entries: Int, accounts: Int, categories: Int)
    case alreadyImported
}

@MainActor
enum ICostMigrationImporter {
    static let archiveFileName = "icost-migration-v1.json"

    static func importPendingArchive(in context: ModelContext) throws -> ICostMigrationImportResult {
        let fileManager = FileManager.default
        guard let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return .noArchive
        }

        let pendingURL = documentsURL.appendingPathComponent(archiveFileName)
        guard fileManager.fileExists(atPath: pendingURL.path) else {
            return .noArchive
        }

        return try importArchive(at: pendingURL, in: context, removeAfterSuccess: true)
    }

    static func importArchive(
        at archiveSourceURL: URL,
        in context: ModelContext,
        removeAfterSuccess: Bool = false
    ) throws -> ICostMigrationImportResult {
        let fileManager = FileManager.default

        let archiveData = try Data(contentsOf: archiveSourceURL, options: .mappedIfSafe)
        guard let archive = try JSONSerialization.jsonObject(with: archiveData) as? [String: Any],
              string(in: archive, key: "format") == "icost-migration-v1",
              let sourceRealmSHA256 = string(in: archive, key: "sourceRealmSHA256"),
              let objectTypes = archive["objectTypes"] as? [[String: Any]] else {
            throw ICostMigrationError.invalidArchive
        }

        let existingReceipts = try context.fetch(FetchDescriptor<ImportReceipt>())
        if existingReceipts.contains(where: {
            $0.sourceRealmSHA256 == sourceRealmSHA256 && $0.statusRaw != "inProgress"
        }) {
            if removeAfterSuccess {
                try? fileManager.removeItem(at: archiveSourceURL)
            }
            return .alreadyImported
        }

        if existingReceipts.contains(where: {
            $0.sourceRealmSHA256 == sourceRealmSHA256 && $0.statusRaw == "inProgress"
        }) {
            try removeInterruptedImport(in: context, sourceRealmSHA256: sourceRealmSHA256)
        }

        let typedRecords: [(String, [[String: Any]])] = objectTypes.compactMap { objectType in
            guard let name = string(in: objectType, key: "name"),
                  let records = objectType["records"] as? [[String: Any]] else {
                return nil
            }
            return (name, records)
        }
        let recordsByType: [String: [[String: Any]]] = Dictionary(uniqueKeysWithValues: typedRecords)

        let sourceRecords = recordsByType["ICRecordModel"] ?? []
        let sourceAccounts = recordsByType["ICAssetModel"] ?? []
        let sourceCategories = recordsByType["ICRecordTypeModelV2"] ?? []
        let sourceBooks = recordsByType["ICMutipleBookModel"] ?? []

        let archiveSHA256 = SHA256.hash(data: archiveData).map { String(format: "%02x", $0) }.joined()
        let archiveURL = try preserveArchive(
            archiveData: archiveData,
            sourceRealmSHA256: sourceRealmSHA256
        )

        let receipt = ImportReceipt(
            sourceBundleIdentifier: string(in: archive, key: "sourceBundleIdentifier") ?? "com.gostraight.smallAccountBook",
            sourceRealmSHA256: sourceRealmSHA256,
            archiveSHA256: archiveSHA256,
            archiveFileName: archiveURL.lastPathComponent,
            format: "icost-migration-v1",
            statusRaw: "inProgress",
            sourceRecordCount: sourceRecords.count
        )
        context.insert(receipt)
        try context.save()

        let ledgerMap = importLedgers(sourceBooks, into: context)
        guard let defaultLedger = ledgerMap["icost:default"] ?? ledgerMap.values.first else {
            throw ICostMigrationError.missingDefaultLedger
        }

        let categoryCount = importCategories(
            sourceCategories,
            ledgerMap: ledgerMap,
            defaultLedger: defaultLedger,
            into: context
        )

        let accountResult = importAccounts(
            sourceAccounts,
            ledgerMap: ledgerMap,
            defaultLedger: defaultLedger,
            into: context
        )
        try context.save()

        let entryResult = try importEntries(
            sourceRecords,
            accounts: accountResult.accounts,
            ledgerMap: ledgerMap,
            defaultLedger: defaultLedger,
            into: context
        )

        for (sourceIdentifier, account) in accountResult.accounts {
            let currentBalance = accountResult.currentBalances[sourceIdentifier] ?? 0
            let postingDelta = entryResult.postingDeltas[sourceIdentifier] ?? 0
            account.openingBalanceMinor = currentBalance - postingDelta
            account.currentBalanceMinor = currentBalance
        }

        receipt.importedEntryCount = entryResult.entryCount
        receipt.importedAccountCount = accountResult.accounts.count
        receipt.importedCategoryCount = categoryCount
        receipt.importedAt = Date.now
        receipt.verificationSummary = verificationSummary(
            sourceRecords: sourceRecords.count,
            importedEntries: entryResult.entryCount,
            sourceAccounts: sourceAccounts.count,
            importedAccounts: accountResult.accounts.count,
            sourceCategories: sourceCategories.count,
            importedCategories: categoryCount,
            unresolvedAccountReferences: entryResult.unresolvedAccountReferences
        )
        receipt.statusRaw = entryResult.unresolvedAccountReferences == 0 ? "complete" : "needsReview"
        try context.save()

        if receipt.statusRaw == "complete", removeAfterSuccess {
            try? fileManager.removeItem(at: archiveSourceURL)
        }

        return .imported(
            entries: entryResult.entryCount,
            accounts: accountResult.accounts.count,
            categories: categoryCount
        )
    }

    private static func importLedgers(
        _ records: [[String: Any]],
        into context: ModelContext
    ) -> [String: Ledger] {
        var result: [String: Ledger] = [:]

        for (index, record) in records.enumerated() {
            guard let sourceIdentifier = string(in: record, key: "pKey") else { continue }
            let ledger = Ledger(
                sourceIdentifier: sourceIdentifier,
                name: nonEmptyString(in: record, key: "title") ?? "账本 \(index + 1)",
                currencyCode: nonEmptyString(in: record, key: "currency") ?? "CNY",
                isArchived: bool(in: record, key: "isArchived"),
                sortOrder: index,
                createdAt: dateFromMilliseconds(double(in: record, key: "timestamp")),
                updatedAt: dateFromMilliseconds(double(in: record, key: "modifyTp"))
            )
            context.insert(ledger)
            result[sourceIdentifier] = ledger
        }

        if result.isEmpty {
            let ledger = Ledger(
                sourceIdentifier: "icost:default",
                name: "默认账本",
                currencyCode: "CNY"
            )
            context.insert(ledger)
            result["icost:default"] = ledger
        } else if let defaultSourceID = records.first(where: { bool(in: $0, key: "isDefault") })
            .flatMap({ string(in: $0, key: "pKey") }),
                  let defaultLedger = result[defaultSourceID] {
            result["icost:default"] = defaultLedger
        } else if let first = result.values.first {
            result["icost:default"] = first
        }

        return result
    }

    private static func importCategories(
        _ records: [[String: Any]],
        ledgerMap: [String: Ledger],
        defaultLedger: Ledger,
        into context: ModelContext
    ) -> Int {
        var count = 0
        for (index, record) in records.enumerated() {
            guard let sourceIdentifier = string(in: record, key: "pKey") else { continue }
            let sourceType = int(in: record, key: "type")
            let ledger = string(in: record, key: "bookId").flatMap { ledgerMap[$0] } ?? defaultLedger
            let category = LedgerCategory(
                sourceIdentifier: sourceIdentifier,
                parentSourceIdentifier: string(in: record, key: "releatedTypePkey"),
                sourceType: sourceType,
                sourceLevel: int(in: record, key: "level"),
                name: nonEmptyString(in: record, key: "title") ?? "未命名分类",
                kind: sourceType == 1 ? .income : .expense,
                systemSymbol: symbol(forSourceIcon: string(in: record, key: "imageName"), kind: sourceType == 1 ? .income : .expense),
                colorHex: normalizedColor(string(in: record, key: "iconColorHex"), fallback: sourceType == 1 ? "F66052" : "27C76F"),
                sortOrder: int(in: record, key: "index", fallback: index),
                isArchived: bool(in: record, key: "isArchived") || bool(in: record, key: "isDeleted"),
                ledger: ledger
            )
            context.insert(category)
            count += 1
        }
        return count
    }

    private static func importAccounts(
        _ records: [[String: Any]],
        ledgerMap: [String: Ledger],
        defaultLedger: Ledger,
        into context: ModelContext
    ) -> (accounts: [String: Account], currentBalances: [String: Int64]) {
        var accounts: [String: Account] = [:]
        var currentBalances: [String: Int64] = [:]

        for (index, record) in records.enumerated() {
            guard let sourceIdentifier = string(in: record, key: "pKey") else { continue }
            let name = nonEmptyString(in: record, key: "accountName") ?? "未命名账户"
            let typeName = nonEmptyString(in: record, key: "classifyName") ?? "自定义账户"
            let kind = accountKind(name: name, typeName: typeName)
            let ledger = string(in: record, key: "preferBookKey").flatMap { ledgerMap[$0] } ?? defaultLedger
            let balance = signedMinorUnits(from: string(in: record, key: "price")) ?? 0
            let sourceStatus = int(in: record, key: "status")
            let account = Account(
                sourceIdentifier: sourceIdentifier,
                sourceStatus: sourceStatus,
                name: name,
                note: string(in: record, key: "remark") ?? "",
                kind: kind,
                group: AccountGroup.recommended(name: name, typeName: typeName),
                typeName: typeName,
                systemSymbol: symbol(for: kind),
                colorHex: normalizedColor(string(in: record, key: "iconColorHex"), fallback: "4C7DF0"),
                currencyCode: nonEmptyString(in: record, key: "currency") ?? ledger.currencyCode,
                openingBalanceMinor: balance,
                includesInNetWorth: sourceStatus != 1
                    && !bool(in: record, key: "isNoCount")
                    && !bool(in: record, key: "isHiddenCount"),
                isSelectable: !bool(in: record, key: "noUsedToRecord"),
                isArchived: bool(in: record, key: "isArchieve"),
                sortOrder: index,
                createdAt: dateFromMilliseconds(double(in: record, key: "timestamp")),
                updatedAt: dateFromMilliseconds(double(in: record, key: "modifyTp")),
                ledger: ledger
            )
            context.insert(account)
            accounts[sourceIdentifier] = account
            currentBalances[sourceIdentifier] = balance
        }

        return (accounts, currentBalances)
    }

    private static func importEntries(
        _ records: [[String: Any]],
        accounts: [String: Account],
        ledgerMap: [String: Ledger],
        defaultLedger: Ledger,
        into context: ModelContext
    ) throws -> (entryCount: Int, postingDeltas: [String: Int64], unresolvedAccountReferences: Int) {
        var postingDeltas: [String: Int64] = [:]
        var unresolvedAccountReferences = 0
        var entryCount = 0

        for (index, record) in records.enumerated() {
            guard let sourceIdentifier = string(in: record, key: "pKey") else { continue }
            let sourceType = int(in: record, key: "type")
            let kind = entryKind(sourceType)
            let sourceStatus = int(in: record, key: "status")
            let amount = abs(signedMinorUnits(from: string(in: record, key: "price")) ?? 0)
            let discount = abs(signedMinorUnits(from: string(in: record, key: "discountPrice")) ?? 0)
            let accountID = string(in: record, key: "accountID")
            let fromAccountID = string(in: record, key: "fromAccountID")
            let toAccountID = string(in: record, key: "toAccountID")
            let relatedAccount = accountID.flatMap { accounts[$0] }
                ?? fromAccountID.flatMap { accounts[$0] }
                ?? toAccountID.flatMap { accounts[$0] }
            let ledger = string(in: record, key: "mutipleBookPkey").flatMap { ledgerMap[$0] }
                ?? relatedAccount?.ledger
                ?? defaultLedger
            let accountDisplayText: String?
            if kind == .transfer {
                let sourceName = fromAccountID.flatMap { accounts[$0]?.name } ?? "未知账户"
                let destinationName = toAccountID.flatMap { accounts[$0]?.name } ?? "未知账户"
                accountDisplayText = "\(sourceName) → \(destinationName)"
            } else {
                accountDisplayText = relatedAccount?.name
            }
            let entry = LedgerEntry(
                sourceIdentifier: sourceIdentifier,
                sourceStatus: sourceStatus,
                sourceType: sourceType,
                categorySourceIdentifier: string(in: record, key: "typePkey"),
                tagSourceIdentifiersJSON: normalizedIDListJSON(string(in: record, key: "tagKeys")),
                kind: kind,
                status: sourceStatus == 0 ? .confirmed : .voided,
                amountMinor: amount,
                originalAmountMinor: discount > 0 ? amount + discount : nil,
                discountMinor: discount > 0 ? discount : nil,
                currencyCode: nonEmptyString(in: record, key: "currency") ?? ledger.currencyCode,
                categoryName: nonEmptyString(in: record, key: "typeIconTitle") ?? "",
                accountDisplayText: accountDisplayText,
                note: string(in: record, key: "remark") ?? "",
                occurredAt: dateFromMilliseconds(double(in: record, key: "timestamp")),
                createdAt: dateFromMilliseconds(double(in: record, key: "timestamp")),
                updatedAt: dateFromMilliseconds(double(in: record, key: "modifyTp")),
                ledger: ledger
            )
            context.insert(entry)
            entryCount += 1

            guard sourceStatus == 0, !bool(in: record, key: "isNotCountAsset") else { continue }

            switch kind {
            case .expense:
                unresolvedAccountReferences += insertPosting(
                    accountID: accountID,
                    amountMinor: -amount,
                    currencyCode: entry.currencyCode,
                    entry: entry,
                    accounts: accounts,
                    postingDeltas: &postingDeltas,
                    into: context
                )
            case .income, .refund:
                unresolvedAccountReferences += insertPosting(
                    accountID: accountID,
                    amountMinor: amount,
                    currencyCode: entry.currencyCode,
                    entry: entry,
                    accounts: accounts,
                    postingDeltas: &postingDeltas,
                    into: context
                )
            case .transfer:
                unresolvedAccountReferences += insertPosting(
                    accountID: fromAccountID,
                    amountMinor: -amount,
                    currencyCode: entry.currencyCode,
                    entry: entry,
                    accounts: accounts,
                    postingDeltas: &postingDeltas,
                    into: context
                )
                unresolvedAccountReferences += insertPosting(
                    accountID: toAccountID,
                    amountMinor: amount,
                    currencyCode: entry.currencyCode,
                    entry: entry,
                    accounts: accounts,
                    postingDeltas: &postingDeltas,
                    into: context
                )
            case .adjustment:
                unresolvedAccountReferences += insertPosting(
                    accountID: accountID,
                    amountMinor: amount,
                    currencyCode: entry.currencyCode,
                    entry: entry,
                    accounts: accounts,
                    postingDeltas: &postingDeltas,
                    into: context
                )
            }

            if index > 0, index.isMultiple(of: 1_000) {
                try context.save()
            }
        }

        return (entryCount, postingDeltas, unresolvedAccountReferences)
    }

    private static func insertPosting(
        accountID: String?,
        amountMinor: Int64,
        currencyCode: String,
        entry: LedgerEntry,
        accounts: [String: Account],
        postingDeltas: inout [String: Int64],
        into context: ModelContext
    ) -> Int {
        guard let accountID, let account = accounts[accountID] else { return accountID == nil ? 0 : 1 }
        let posting = Posting(
            amountMinor: amountMinor,
            currencyCode: currencyCode,
            createdAt: entry.createdAt,
            account: account,
            entry: entry
        )
        context.insert(posting)
        postingDeltas[accountID, default: 0] += amountMinor
        return 0
    }

    private static func preserveArchive(
        archiveData: Data,
        sourceRealmSHA256: String
    ) throws -> URL {
        let fileManager = FileManager.default
        guard let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw ICostMigrationError.missingApplicationSupport
        }
        let directory = applicationSupport.appendingPathComponent("MigrationArchives", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("icost-\(sourceRealmSHA256).json")
        if !fileManager.fileExists(atPath: destination.path) {
            try archiveData.write(to: destination, options: .atomic)
        }
        return destination
    }

    private static func removeInterruptedImport(
        in context: ModelContext,
        sourceRealmSHA256: String
    ) throws {
        for entry in try context.fetch(FetchDescriptor<LedgerEntry>()) where entry.sourceIdentifier != nil {
            context.delete(entry)
        }
        for account in try context.fetch(FetchDescriptor<Account>()) where account.sourceIdentifier != nil {
            context.delete(account)
        }
        for category in try context.fetch(FetchDescriptor<LedgerCategory>()) where category.sourceIdentifier != nil {
            context.delete(category)
        }
        for ledger in try context.fetch(FetchDescriptor<Ledger>()) where ledger.sourceIdentifier != nil {
            context.delete(ledger)
        }
        for receipt in try context.fetch(FetchDescriptor<ImportReceipt>())
        where receipt.sourceRealmSHA256 == sourceRealmSHA256 && receipt.statusRaw == "inProgress" {
            context.delete(receipt)
        }
        try context.save()
    }

    private static func verificationSummary(
        sourceRecords: Int,
        importedEntries: Int,
        sourceAccounts: Int,
        importedAccounts: Int,
        sourceCategories: Int,
        importedCategories: Int,
        unresolvedAccountReferences: Int
    ) -> String {
        let summary: [String: Int] = [
            "sourceRecords": sourceRecords,
            "importedEntries": importedEntries,
            "sourceAccounts": sourceAccounts,
            "importedAccounts": importedAccounts,
            "sourceCategories": sourceCategories,
            "importedCategories": importedCategories,
            "unresolvedAccountReferences": unresolvedAccountReferences
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]),
              let value = String(data: data, encoding: .utf8) else {
            return ""
        }
        return value
    }

    private static func entryKind(_ sourceType: Int) -> EntryKind {
        switch sourceType {
        case 0: .expense
        case 1: .income
        case 3: .transfer
        default: .adjustment
        }
    }

    private static func accountKind(name: String, typeName: String) -> AccountKind {
        let value = "\(typeName) \(name)".lowercased()
        if value.contains("信用") || value.contains("credit") { return .creditCard }
        if value.contains("现金") || value.contains("cash") { return .cash }
        if value.contains("支付宝") || value.contains("微信") || value.contains("钱包") || value.contains("wallet") {
            return .mobileWallet
        }
        if value.contains("基金") || value.contains("股票") || value.contains("投资") || value.contains("理财") {
            return .investment
        }
        if value.contains("储蓄") || value.contains("银行") || value.contains("debit") { return .debitCard }
        if value.contains("存款") || value.contains("saving") { return .savings }
        return .custom
    }

    private static func symbol(for kind: AccountKind) -> String {
        switch kind {
        case .cash: "wallet.pass"
        case .debitCard: "building.columns"
        case .creditCard: "creditcard"
        case .mobileWallet: "iphone"
        case .investment: "chart.line.uptrend.xyaxis"
        case .savings: "lockbox"
        case .custom: "wallet.pass"
        }
    }

    private static func symbol(forSourceIcon value: String?, kind: EntryKind) -> String {
        guard let value = value?.lowercased() else {
            return kind == .income ? "arrow.down.circle" : "receipt"
        }
        if value.contains("food") || value.contains("eat") { return "fork.knife" }
        if value.contains("car") || value.contains("traffic") { return "car" }
        if value.contains("home") || value.contains("house") { return "house" }
        if value.contains("shop") || value.contains("bag") { return "bag" }
        if value.contains("medical") || value.contains("health") { return "cross.case" }
        return kind == .income ? "arrow.down.circle" : "receipt"
    }

    private static func normalizedColor(_ value: String?, fallback: String) -> String {
        let normalized = value?
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .uppercased()
        guard let normalized, normalized.count == 6 || normalized.count == 8 else { return fallback }
        return String(normalized.prefix(6))
    }

    private static func normalizedIDListJSON(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "[]" }
        if let data = value.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) is [Any] {
            return value
        }
        let values = value
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "|" })
            .map(String.init)
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let result = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return result
    }

    private static func signedMinorUnits(from value: String?) -> Int64? {
        guard let value else { return nil }
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        guard let decimal = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        var source = decimal
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 2, .plain)
        let number = NSDecimalNumber(decimal: rounded * 100)
        guard number != .notANumber else { return nil }
        return number.int64Value
    }

    private static func dateFromMilliseconds(_ value: Double) -> Date {
        guard value > 0 else { return .now }
        return Date(timeIntervalSince1970: value / 1_000)
    }

    private static func string(in dictionary: [String: Any], key: String) -> String? {
        let value = dictionary[key]
        return value is NSNull ? nil : value as? String
    }

    private static func nonEmptyString(in dictionary: [String: Any], key: String) -> String? {
        guard let value = string(in: dictionary, key: key), !value.isEmpty else { return nil }
        return value
    }

    private static func int(in dictionary: [String: Any], key: String, fallback: Int = 0) -> Int {
        (dictionary[key] as? NSNumber)?.intValue ?? fallback
    }

    private static func double(in dictionary: [String: Any], key: String) -> Double {
        (dictionary[key] as? NSNumber)?.doubleValue ?? 0
    }

    private static func bool(in dictionary: [String: Any], key: String) -> Bool {
        (dictionary[key] as? NSNumber)?.boolValue ?? false
    }
}

enum ICostMigrationError: LocalizedError {
    case invalidArchive
    case missingDefaultLedger
    case missingApplicationSupport

    var errorDescription: String? {
        switch self {
        case .invalidArchive: "iCost 迁移文件格式无效"
        case .missingDefaultLedger: "无法创建默认账本"
        case .missingApplicationSupport: "无法访问应用支持目录"
        }
    }
}
