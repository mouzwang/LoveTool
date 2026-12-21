import CryptoKit
import Foundation
import SwiftData

enum SuishoujiError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}

struct SuishoujiRow: Identifiable, Sendable {
    let id: String
    let sourceType: String
    let date: Date
    let parent: String
    let category: String
    let account: String
    let destination: String?
    let amount: Int64
    let note: String
    let recorder: String
    let rawNote: String
    let isMissingAccount1: Bool
    let isMissingDestination: Bool

    init(
        id: String,
        sourceType: String,
        date: Date,
        parent: String,
        category: String,
        account: String,
        destination: String?,
        amount: Int64,
        note: String,
        recorder: String = "",
        rawNote: String = "",
        isMissingAccount1: Bool = false,
        isMissingDestination: Bool = false
    ) {
        self.id = id
        self.sourceType = sourceType
        self.date = date
        self.parent = parent
        self.category = category
        self.account = account
        self.destination = destination
        self.amount = amount
        self.note = note
        self.recorder = recorder
        self.rawNote = rawNote
        self.isMissingAccount1 = isMissingAccount1
        self.isMissingDestination = isMissingDestination
    }

    var kind: EntryKind {
        switch sourceType {
        case "支出": .expense
        case "收入": .income
        case "转账": .transfer
        case "退款": .refund
        default: .adjustment
        }
    }
    var delta: Int64 {
        switch sourceType {
        case "支出", "转账", "负债变更": -amount
        default: amount
        }
    }
}

struct SuishoujiAccountReview: Identifiable {
    var id: String { sourceName }
    let sourceName: String
    let count: Int
    let movement: Int64
    var name: String
    var group: AccountGroup
    var opening = "0.00"
    var confirmed = false
    var openingMinor: Int64? { SuishoujiParser.money(opening) }
    var closingMinor: Int64? {
        guard let openingMinor else { return nil }
        let result = openingMinor.addingReportingOverflow(movement)
        return result.overflow ? nil : result.partialValue
    }
}

struct SuishoujiPreview {
    let fileName: String
    let digest: String
    let rows: [SuishoujiRow]
    let issues: [String]
    var accounts: [SuishoujiAccountReview]
    var isReady: Bool {
        !rows.isEmpty && issues.isEmpty && accounts.allSatisfy { $0.confirmed && $0.closingMinor != nil && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && Set(accounts.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }).count == accounts.count
    }
}

enum SuishoujiParser {
    static let supportedTypes: [String] = ["支出", "收入", "转账", "退款", "余额变更", "负债变更", "债权变更"]

    static func parse(data: Data, fileName: String, allowMissingAccounts: Bool = false) throws -> SuishoujiPreview {
        try parse(
            sheets: XLSXReader.read(data),
            fileName: fileName,
            digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
            allowMissingAccounts: allowMissingAccounts
        )
    }

    // Strict decimal grammar avoids silently accepting malformed values or overflowing Int64.
    static func money(_ value: String, exported: Bool = false) -> Int64? {
        let value = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "．", with: ".")
        let grammar = exported ? #"^[+-]?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$"# : #"^[+-]?[0-9]+(\.[0-9]{1,2})?$"#
        guard value.range(of: grammar, options: .regularExpression) != nil,
              let number = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
              abs(number) <= Decimal(1_000_000_000_000) else { return nil }
        var source = number, rounded = Decimal()
        NSDecimalRound(&rounded, &source, 2, .plain)
        // XLSX stores values such as 17.670000000000002. Accept representation noise,
        // while rejecting genuine sub-cent amounts rather than silently rounding them.
        guard abs(number - rounded) < Decimal(string: "0.0000001")! else { return nil }
        return MoneyValue.minorUnits(from: NSDecimalNumber(decimal: rounded).stringValue, allowsNegative: true)
    }

    static func parse(sheets: [XLSXReader.Sheet], fileName: String, digest: String, allowMissingAccounts: Bool = false) throws -> SuishoujiPreview {
        let types = Set(supportedTypes)
        var rows: [SuishoujiRow] = [], issues: [String] = []
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.isLenient = false
        for sheet in sheets {
            guard let header = sheet.rows.first(where: { $0.cells.values.contains("交易类型") }) else {
                if sheet.rows.contains(where: { $0.cells.values.contains(where: { !$0.isEmpty }) }) { issues.append("\(sheet.name)：未找到随手记表头。") }
                continue
            }
            var columns: [String: String] = [:]
            for (key, value) in header.cells where !value.isEmpty {
                if columns[value] != nil { issues.append("\(sheet.name)：重复列名「\(value)」。") }
                columns[value] = key
            }
            guard ["交易类型", "日期", "金额", "账户币种"].allSatisfy({ columns[$0] != nil }) else { issues.append("\(sheet.name)：缺少交易类型、日期、金额或账户币种列。"); continue }
            for line in sheet.rows where line.number > header.number {
                func field(_ name: String) -> String { (line.cells[columns[name] ?? ""] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
                if line.cells.values.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
                let location = "\(sheet.name) 第 \(line.number) 行"
                let type = field("交易类型")
                guard types.contains(type) else { issues.append("\(location)：不支持的交易类型「\(type)」。"); continue }
                guard field("账户币种") == "CNY" else { issues.append("\(location)：目前仅支持 CNY 人民币，请分开导出其他币种。"); continue }
                guard let date = formatter.date(from: field("日期")), formatter.string(from: date) == field("日期") else { issues.append("\(location)：日期无效，需 yyyy-MM-dd HH:mm:ss 格式。"); continue }
                guard let signed = money(field("金额"), exported: true) else { issues.append("\(location)：金额无效或精度超过两位小数。"); continue }
                let account: String
                switch type {
                case "支出":
                    account = field("支出账户")
                case "收入":
                    account = field("收入账户")
                case "转账":
                    account = field("转出账户")
                default:
                    // 退款 / 余额变更 / 负债变更 / 债权变更 prefer 账户1, fallback to 支出账户 / 收入账户
                    let primary = field("账户1")
                    if !primary.isEmpty { account = primary }
                    else {
                        let expAcc = field("支出账户")
                        account = !expAcc.isEmpty ? expAcc : field("收入账户")
                    }
                }
                let destination = type == "转账" ? field("转入账户") : ""
                let missingAccount1 = account.isEmpty
                let missingDestination = type == "转账" && destination.isEmpty
                if !allowMissingAccounts {
                    guard !missingAccount1, type != "转账" || (!missingDestination && destination != account) else {
                        issues.append("\(location)：账户缺失或转入转出账户相同。"); continue
                    }
                } else if type == "转账", !missingAccount1, !missingDestination, destination == account {
                    issues.append("\(location)：转入转出账户相同。"); continue
                }
                guard !["负债变更", "债权变更", "余额变更"].contains(type) || field("账户2").isEmpty else { issues.append("\(location)：双账户债务或余额变更需核对后转换为转账。"); continue }
                let recorder = field("记账人")
                let rawNote = field("备注")
                let extra = ["成员", "商家", "项目分类", "项目", "记账人"].compactMap { field($0).isEmpty ? nil : "\($0)：\(field($0))" }
                let note = ([rawNote] + extra + ["随手记来源：\(location)"]).filter { !$0.isEmpty }.joined(separator: "\n")
                rows.append(SuishoujiRow(
                    id: "\(sheet.name):\(line.number)",
                    sourceType: type,
                    date: date,
                    parent: field("一级分类"),
                    category: field("二级分类"),
                    account: account,
                    destination: type == "转账" ? destination : nil,
                    amount: type == "退款" ? -signed : signed,
                    note: note,
                    recorder: recorder,
                    rawNote: rawNote,
                    isMissingAccount1: missingAccount1,
                    isMissingDestination: missingDestination
                ))
            }
        }
        guard rows.count <= 100_000 else { throw SuishoujiError.message("单次最多导入 10 万条，请分批导出。") }
        var movements: [String: Int64] = [:], counts: [String: Int] = [:]
        var totalMagnitude: Int64 = 0
        for row in rows {
            let sum = totalMagnitude.addingReportingOverflow(abs(row.amount))
            guard !sum.overflow, sum.partialValue <= 9_000_000_000_000_000 else { throw SuishoujiError.message("流水总金额超出支持范围。") }
            totalMagnitude = sum.partialValue
            var legs: [(String, Int64)] = []
            if !row.account.isEmpty { legs.append((row.account, row.delta)) }
            if let destination = row.destination, !destination.isEmpty { legs.append((destination, row.amount)) }
            for (name, delta) in legs {
                let result = movements[name, default: 0].addingReportingOverflow(delta)
                guard !result.overflow else { throw SuishoujiError.message("账户流水金额合计超出支持范围。") }
                movements[name] = result.partialValue
                counts[name, default: 0] += 1
            }
        }
        if rows.isEmpty && issues.isEmpty { issues.append("文件中没有可导入的账目。") }
        let accounts = movements.keys.sorted().map { SuishoujiAccountReview(sourceName: $0, count: counts[$0]!, movement: movements[$0]!, name: $0, group: AccountGroup.recommended(name: $0)) }
        return SuishoujiPreview(fileName: fileName, digest: digest, rows: rows, issues: issues, accounts: accounts)
    }
}

struct SuishoujiIconProposal: Identifiable, Hashable, Sendable {
    let id: UUID
    let path: String
    let currentSymbol: String
    let recommendedAsset: String
    let kind: EntryKind
}

struct SuishoujiImportSummary: Sendable {
    let entryCount: Int
    let createdCategories: Int
    let reusedCategories: Int
    let updatedIcons: Int
    let genericIcons: Int
}

struct ImportCategoryIconChange: Codable {
    let categoryID: UUID
    let before: String
    let after: String

    private static let marker = "\ncategory-icon-changes:"

    static func append(_ changes: [Self], to receipt: ImportReceipt) throws {
        guard !changes.isEmpty else { return }
        let data = try SyncJSON.encode(changes)
        receipt.verificationSummary += marker + String(decoding: data, as: UTF8.self)
    }

    static func read(from receipt: ImportReceipt) throws -> [Self] {
        guard let range = receipt.verificationSummary.range(of: marker) else { return [] }
        return try SyncJSON.decode([Self].self, from: Data(receipt.verificationSummary[range.upperBound...].utf8))
    }
}

private struct SuishoujiCategoryPlan {
    struct Item {
        let path: CategoryPath
        let existing: LedgerCategory?
        let asset: String

        var proposal: SuishoujiIconProposal? {
            guard let existing, Self.legacyDefaults.contains(existing.systemSymbol),
                  asset != CategorySymbolResolver.importFallback(for: path.kind) else { return nil }
            let label = [path.parent, path.name].compactMap { $0 }.joined(separator: " / ")
            return SuishoujiIconProposal(id: existing.id, path: label, currentSymbol: existing.systemSymbol,
                                         recommendedAsset: asset, kind: path.kind)
        }

        static let legacyDefaults: Set<String> = ["", "tag", "banknote", "receipt", "plus.circle", "arrow.down.circle"]
    }

    let items: [Item]

    init(rows: [SuishoujiRow], ledger: Ledger) {
        self.init(rows: rows, existingCategories: ledger.categories)
    }

    init(rows: [SuishoujiRow], existingCategories: [LedgerCategory], extraPaths: [CategoryPath] = []) {
        let active = existingCategories
            .filter { !$0.isArchived && $0.sourceIdentifier != nil }
            .sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        let roots = Dictionary(grouping: active.filter { $0.sourceLevel == 0 && $0.parentSourceIdentifier == nil }) {
            CategoryPath(kind: $0.kind, parent: nil, name: CategorySymbolResolver.clean($0.name))
        }
        let children = Dictionary(grouping: active.filter { $0.sourceLevel == 1 }) {
            CategoryPath(kind: $0.kind, parent: $0.parentSourceIdentifier, name: CategorySymbolResolver.clean($0.name))
        }

        var seen = Set<CategoryPath>()
        var result: [Item] = []
        for row in rows {
            let root = Self.rootPath(for: row)
            let matchedRoot = roots[root]?.first
            if seen.insert(root).inserted {
                result.append(Self.item(for: root, existing: matchedRoot))
            }
            if let leaf = Self.leafPath(for: row), seen.insert(leaf).inserted {
                let matchedChild = matchedRoot?.sourceIdentifier.flatMap {
                    children[CategoryPath(kind: leaf.kind, parent: $0, name: leaf.name)]?.first
                }
                result.append(Self.item(for: leaf, existing: matchedChild))
            }
        }
        for path in extraPaths where seen.insert(path).inserted {
            let matched = path.parent == nil ? roots[path]?.first : nil
            result.append(Self.item(for: path, existing: matched))
        }
        items = result
    }

    static func rootPath(for row: SuishoujiRow) -> CategoryPath {
        CategoryPath(kind: row.kind == .refund ? .expense : row.kind,
                     parent: nil, name: row.parent.isEmpty ? row.sourceType : row.parent)
    }

    static func leafPath(for row: SuishoujiRow) -> CategoryPath? {
        guard !row.category.isEmpty else { return nil }
        let root = rootPath(for: row)
        return CategoryPath(kind: root.kind, parent: root.name, name: row.category)
    }

    private static func item(for path: CategoryPath, existing: LedgerCategory?) -> Item {
        let asset = CategorySymbolResolver.importAsset(for: path)
        return Item(path: path, existing: existing, asset: asset)
    }
}

enum SuishoujiImporter {
    private struct Result {
        let summary: SuishoujiImportSummary
        let groups: [UUID: String]
        let envelopes: [ChangeEnvelope]
    }

    @MainActor
    static func proposals(_ preview: SuishoujiPreview, ledgerID: UUID, container: ModelContainer) async throws -> [SuishoujiIconProposal] {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            guard let ledger = try context.fetch(FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == ledgerID })).first else {
                throw SuishoujiError.message("目标账本已不存在，请重新选择。")
            }
            return SuishoujiCategoryPlan(rows: preview.rows, ledger: ledger).items.compactMap(\.proposal)
        }.value
    }

    @MainActor
    static func commit(
        _ preview: SuishoujiPreview, ledgerID: UUID, container: ModelContainer,
        approvedIcons: Set<SuishoujiIconProposal> = []
    ) async throws -> SuishoujiImportSummary {
        let result = try await Task.detached(priority: .userInitiated) {
            try write(preview, ledgerID: ledgerID, container: container, approvedIcons: approvedIcons)
        }.value
        for (id, group) in result.groups { AccountGroupStore.set(group, for: id) }
        for envelope in result.envelopes { ChangeJournal.notifyLocalHandlers(envelope) }
        return result.summary
    }
    /// A separate context with autosave disabled makes cancellation and failures all-or-nothing.
    private static func write(
        _ preview: SuishoujiPreview, ledgerID: UUID, container: ModelContainer, approvedIcons: Set<SuishoujiIconProposal>
    ) throws -> Result {
        guard preview.isReady else { throw SuishoujiError.message("请先解决文件问题，并逐个确认账户。") }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let digest = preview.digest
        guard try context.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.archiveSHA256 == digest && $0.statusRaw != "withdrawn" })).isEmpty else { throw SuishoujiError.message("这个文件已经导入过，无需重复导入。") }
        guard let ledger = try context.fetch(FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == ledgerID })).first else { throw SuishoujiError.message("目标账本已不存在，请重新选择。") }
        var accounts: [String: Account] = [:]
        var categories: [CategoryPath: LedgerCategory] = [:]
        var entries: [LedgerEntry] = []
        var envelopes: [ChangeEnvelope] = []
        let receipt = ImportReceipt(sourceBundleIdentifier: "suishouji", sourceRealmSHA256: digest, archiveSHA256: digest, archiveFileName: preview.fileName, format: "suishouji.xlsx.v2", statusRaw: "complete", sourceRecordCount: preview.rows.count, importedEntryCount: preview.rows.count, importedAccountCount: preview.accounts.count, verificationSummary: "全部行通过；逐账户确认；余额与分录校验通过")
        let prefix = "suishouji:\(digest):\(receipt.id.uuidString):"
        do {
            let existing = try context.fetch(FetchDescriptor<Account>()).filter { $0.ledger?.id == ledgerID }
            for (index, review) in preview.accounts.enumerated() {
                let name = review.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !existing.contains(where: { $0.name == name }) else { throw SuishoujiError.message("目标账本已有「\(name)」，请修改导入账户名称以免混淆。") }
                let visual = AccountBrandMatcher.match(name: name, group: review.group, typeName: review.group.title)
                let account = Account(sourceIdentifier: prefix + "account:\(review.sourceName)", name: name, note: "随手记导入；期初余额经用户确认", kind: review.group == .credit ? .creditCard : .custom, typeName: review.group.title, systemSymbol: visual.systemSymbol, colorHex: visual.colorHex, openingBalanceMinor: review.openingMinor!, currentBalanceMinor: review.closingMinor!, sortOrder: existing.count + index, ledger: ledger)
                context.insert(account)
                accounts[review.sourceName] = account
            }
            let plan = SuishoujiCategoryPlan(rows: preview.rows, ledger: ledger)
            var created: [LedgerCategory] = []
            var updated: [LedgerCategory] = []
            var iconChanges: [ImportCategoryIconChange] = []
            var genericIconCount = 0
            for item in plan.items {
                let path = item.path
                let category: LedgerCategory
                if let existing = item.existing {
                    category = existing
                    if let proposal = item.proposal, approvedIcons.contains(proposal) {
                        let newSymbol = "asset:\(proposal.recommendedAsset)"
                        iconChanges.append(ImportCategoryIconChange(categoryID: category.id, before: category.systemSymbol, after: newSymbol))
                        category.systemSymbol = newSymbol
                        updated.append(category)
                    }
                } else {
                    let parentID = path.parent.flatMap {
                        categories[CategoryPath(kind: path.kind, parent: nil, name: $0)]?.sourceIdentifier
                    }
                    // The prefix gives withdrawal ownership without encoding display names in IDs.
                    category = LedgerCategory(
                        sourceIdentifier: prefix + "category:\(created.count)", parentSourceIdentifier: parentID,
                        sourceLevel: path.parent == nil ? 0 : 1, name: path.name, kind: path.kind,
                        systemSymbol: "asset:\(item.asset)", colorHex: LedgerCategorySeeder.color(for: path.kind),
                        sortOrder: Int.max, ledger: ledger
                    )
                    context.insert(category)
                    created.append(category)
                }
                categories[path] = category
                if path.kind == .expense || path.kind == .income {
                    let icon = CategorySymbolResolver.icon(for: path.name, parentName: path.parent,
                        sourceIdentifier: category.sourceIdentifier, storedSymbol: category.systemSymbol, kind: path.kind)
                    if icon.assetName == CategorySymbolResolver.importFallback(for: path.kind)
                        || (icon.assetName == nil && SuishoujiCategoryPlan.Item.legacyDefaults.contains(category.systemSymbol)) {
                        genericIconCount += 1
                    }
                }
            }
            try ImportCategoryIconChange.append(iconChanges, to: receipt)
            for row in preview.rows {
                let path = SuishoujiCategoryPlan.leafPath(for: row) ?? SuishoujiCategoryPlan.rootPath(for: row)
                guard let leaf = categories[path] else { throw SuishoujiError.message("无法解析流水分类。") }
                let entry = LedgerEntry(sourceIdentifier: prefix + row.id, sourceType: sourceType(for: row.kind), categorySourceIdentifier: leaf.sourceIdentifier, kind: row.kind, amountMinor: row.amount, categoryName: leaf.name, accountDisplayText: [accounts[row.account]!.name, row.destination.flatMap { accounts[$0]?.name }].compactMap { $0 }.joined(separator: " → "), note: row.note, occurredAt: row.date, createdAt: row.date, ledger: ledger)
                context.insert(entry)
                entries.append(entry)
                context.insert(Posting(amountMinor: row.delta, createdAt: row.date, account: accounts[row.account], entry: entry))
                if let destination = row.destination { context.insert(Posting(amountMinor: row.amount, createdAt: row.date, account: accounts[destination], entry: entry)) }
            }
            for account in accounts.values {
                guard LedgerMath.balanceMinor(for: account) == account.currentBalanceMinor else { throw SuishoujiError.message("账户余额校验失败，未写入数据。") }
            }
            receipt.importedCategoryCount = created.count
            context.insert(receipt)
            // Persist the complete sync journal in the same transaction, and publish only after save.
            let clock = try ChangeJournal.clockState(in: context, deviceID: LocalDeviceIdentity.id)
            func record(_ type: SyncEntityType, _ id: UUID, _ payload: Data) {
                clock.lamport += 1
                let event = ChangeEnvelope(eventID: UUID(), deviceID: LocalDeviceIdentity.id, logicalClock: clock.lamport, createdAt: .now, entityType: type, entityID: id, op: .upsert, payload: payload)
                context.insert(ChangeEvent(envelope: event, originRaw: "local"))
                envelopes.append(event)
            }
            record(.ledger, ledger.id, try SyncJSON.encode(ChangeJournal.snapshot(for: ledger)))
            let groups = Dictionary(uniqueKeysWithValues: preview.accounts.map { (accounts[$0.sourceName]!.id, $0.group.rawValue) })
            for account in accounts.values {
                var snapshot = ChangeJournal.snapshot(for: account)
                snapshot.groupRaw = groups[account.id]
                record(.account, account.id, try SyncJSON.encode(snapshot))
            }
            for category in created + updated { record(.category, category.id, try SyncJSON.encode(ChangeJournal.snapshot(for: category))) }
            for entry in entries {
                var snapshot = ChangeJournal.snapshot(for: entry)
                snapshot.accounts = snapshot.accounts.map { account in var account = account; account.groupRaw = groups[account.id]; return account }
                record(.entry, entry.id, try SyncJSON.encode(snapshot))
            }
            try context.save()
            // Group metadata is stored outside SwiftData; only write it after the transaction succeeds.
            return Result(summary: SuishoujiImportSummary(
                entryCount: preview.rows.count, createdCategories: created.count, reusedCategories: categories.count - created.count,
                updatedIcons: updated.count, genericIcons: genericIconCount
            ), groups: groups, envelopes: envelopes)
        } catch { context.rollback(); throw error }
    }

    static func sourceType(for kind: EntryKind) -> Int {
        switch kind {
        case .expense: 0
        case .income: 1
        case .transfer: 3
        case .refund: 4
        case .adjustment: 5
        }
    }

    // MARK: - Multi-ledger split preview, atomic commit, and 4D reconciliation

    @MainActor
    static func buildSplitPreview(
        _ preview: SuishoujiPreview,
        config: SuishoujiImportSplitConfig,
        container: ModelContainer
    ) async throws -> SuishoujiSplitPreview {
        try await Task.detached(priority: .userInitiated) {
            try buildSplitPreview(preview, config: config, in: ModelContext(container))
        }.value
    }

    static func buildSplitPreview(
        _ preview: SuishoujiPreview,
        config: SuishoujiImportSplitConfig,
        in context: ModelContext
    ) throws -> SuishoujiSplitPreview {
        try config.validate()
        var issues = preview.issues
        var accountAccum: [SuishoujiImportSplitConfig.AccountKey: (resolved: SuishoujiImportSplitConfig.ResolvedAccount, count: Int, movement: Int64)] = [:]
        var crossLedgerCount = 0
        var crossLedgerAmount: Int64 = 0
        var genericSplitCount = 0
        var missingRowCount = 0
        var typeCounts: [String: Int] = [:]
        var typeAmounts: [String: Int64] = [:]

        for row in preview.rows {
            typeCounts[row.sourceType, default: 0] += 1
            let amtSum = typeAmounts[row.sourceType, default: 0].addingReportingOverflow(row.amount)
            guard !amtSum.overflow else { throw SuishoujiError.message("按类型汇总金额超出范围。") }
            typeAmounts[row.sourceType] = amtSum.partialValue

            let sourceResolved: SuishoujiImportSplitConfig.ResolvedAccount
            do {
                sourceResolved = try config.resolve(rawAccountName: row.account, row: row)
            } catch {
                issues.append(error.localizedDescription)
                continue
            }
            var rowHasGeneric = sourceResolved.isGenericSplitAccount
            var rowHasMissing = sourceResolved.isHoldingAccount

            let sourceKey = SuishoujiImportSplitConfig.AccountKey(ledgerKey: sourceResolved.ledgerKey, accountName: sourceResolved.accountName)
            var sEntry = accountAccum[sourceKey] ?? (sourceResolved, 0, 0)
            let sMov = sEntry.movement.addingReportingOverflow(row.delta)
            guard !sMov.overflow else { throw SuishoujiError.message("账户「\(sourceResolved.accountName)」净变动超出范围。") }
            sEntry.count += 1
            sEntry.movement = sMov.partialValue
            accountAccum[sourceKey] = sEntry

            if row.kind == .transfer {
                let destRaw = row.destination ?? ""
                let destResolved: SuishoujiImportSplitConfig.ResolvedAccount
                do {
                    destResolved = try config.resolve(rawAccountName: destRaw, row: row)
                } catch {
                    issues.append(error.localizedDescription)
                    continue
                }
                rowHasGeneric = rowHasGeneric || destResolved.isGenericSplitAccount
                rowHasMissing = rowHasMissing || destResolved.isHoldingAccount

                let destKey = SuishoujiImportSplitConfig.AccountKey(ledgerKey: destResolved.ledgerKey, accountName: destResolved.accountName)
                var dEntry = accountAccum[destKey] ?? (destResolved, 0, 0)
                let dMov = dEntry.movement.addingReportingOverflow(row.amount)
                guard !dMov.overflow else { throw SuishoujiError.message("账户「\(destResolved.accountName)」净变动超出范围。") }
                dEntry.count += 1
                dEntry.movement = dMov.partialValue
                accountAccum[destKey] = dEntry

                if sourceResolved.ledgerKey != destResolved.ledgerKey {
                    crossLedgerCount += 1
                    let xSum = crossLedgerAmount.addingReportingOverflow(row.amount)
                    guard !xSum.overflow else { throw SuishoujiError.message("跨账本转账金额超出范围。") }
                    crossLedgerAmount = xSum.partialValue
                }
            }

            if rowHasGeneric { genericSplitCount += 1 }
            if rowHasMissing { missingRowCount += 1 }
        }

        let existingLedgers = try context.fetch(FetchDescriptor<Ledger>()).filter { !$0.isArchived }
        let existingLedgerByName = Dictionary(grouping: existingLedgers, by: \.name)
        var existingLedgerNames = Set<String>()
        var createdLedgerNames: [String] = []
        for spec in config.ledgers {
            if existingLedgerByName[spec.name]?.first != nil {
                existingLedgerNames.insert(spec.name)
            } else {
                createdLedgerNames.append(spec.name)
            }
        }

        let existingAccounts = try context.fetch(FetchDescriptor<Account>())
        var conflictingNames: [String] = []
        let ledgerOrder = Dictionary(uniqueKeysWithValues: config.ledgers.enumerated().map { ($0.element.key, $0.offset) })
        let accountPlans: [SuishoujiSplitAccountPlan] = accountAccum.values.map { item in
            let r = item.resolved
            let targetMinor = config.targetBalanceMinor(for: r.ledgerKey, accountName: r.accountName)
            let calibrationMinor = targetMinor.map { $0 - item.movement } ?? 0
            let closingMinor = item.movement + calibrationMinor
            let group = config.group(for: r.ledgerKey, accountName: r.accountName)
            if let existingLedger = existingLedgerByName[r.ledgerName]?.first,
               existingAccounts.contains(where: { $0.ledger?.id == existingLedger.id && $0.name == r.accountName }) {
                conflictingNames.append("\(r.ledgerName) / \(r.accountName)")
            }
            return SuishoujiSplitAccountPlan(
                ledgerKey: r.ledgerKey,
                ledgerName: r.ledgerName,
                name: r.accountName,
                group: group,
                includesInNetWorth: r.includesInNetWorth,
                historicalCount: item.count,
                historicalMovementMinor: item.movement,
                targetBalanceMinor: targetMinor,
                calibrationMinor: calibrationMinor,
                closingMinor: closingMinor,
                isHoldingAccount: r.isHoldingAccount,
                isGenericSplitAccount: r.isGenericSplitAccount
            )
        }.sorted { lhs, rhs in
            let lo = ledgerOrder[lhs.ledgerKey] ?? Int.max
            let ro = ledgerOrder[rhs.ledgerKey] ?? Int.max
            if lo != ro { return lo < ro }
            if lhs.group.rawValue != rhs.group.rawValue { return lhs.group.rawValue < rhs.group.rawValue }
            return lhs.name < rhs.name
        }

        return SuishoujiSplitPreview(
            fileName: preview.fileName,
            digest: preview.digest,
            config: config,
            rows: preview.rows,
            issues: issues,
            accountPlans: accountPlans,
            existingLedgerNames: existingLedgerNames,
            createdLedgerNames: createdLedgerNames,
            crossLedgerTransferCount: crossLedgerCount,
            crossLedgerTransferAmountMinor: crossLedgerAmount,
            genericSplitRowCount: genericSplitCount,
            missingAccountRowCount: missingRowCount,
            typeCounts: typeCounts,
            typeAmountsMinor: typeAmounts,
            conflictingAccountNames: conflictingNames.sorted()
        )
    }

    @MainActor
    static func commitSplit(
        _ preview: SuishoujiSplitPreview,
        container: ModelContainer
    ) async throws -> SuishoujiSplitImportResult {
        let written = try await Task.detached(priority: .userInitiated) {
            let result = try writeSplit(preview, container: container)
            let report = try buildReconciliationReport(preview: preview, receiptID: result.receiptID, in: ModelContext(container))
            return (result, report)
        }.value
        for (id, group) in written.0.groups { AccountGroupStore.set(group, for: id) }
        for envelope in written.0.envelopes { ChangeJournal.notifyLocalHandlers(envelope) }
        return SuishoujiSplitImportResult(
            receiptID: written.0.receiptID,
            summary: written.0.summary,
            report: written.1
        )
    }

    /// Synchronous split commit + fresh-context 4D reconciliation for deterministic testing/dry runs.
    static func commitSplitSync(
        _ preview: SuishoujiSplitPreview,
        container: ModelContainer
    ) throws -> SuishoujiSplitImportResult {
        let written = try writeSplit(preview, container: container)
        for (id, group) in written.groups { AccountGroupStore.set(group, for: id) }
        for envelope in written.envelopes { ChangeJournal.notifyLocalHandlers(envelope) }
        let report = try buildReconciliationReport(preview: preview, receiptID: written.receiptID, in: ModelContext(container))
        return SuishoujiSplitImportResult(
            receiptID: written.receiptID,
            summary: written.summary,
            report: report
        )
    }

    private struct SplitWriteResult {
        let receiptID: UUID
        let summary: SuishoujiImportSummary
        let groups: [UUID: String]
        let envelopes: [ChangeEnvelope]
    }

    private static func writeSplit(
        _ preview: SuishoujiSplitPreview,
        container: ModelContainer
    ) throws -> SplitWriteResult {
        guard preview.isReady else {
            throw SuishoujiError.message("拆分导入预检未通过，请先处理异常或重名账户。")
        }
        try preview.config.validate()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let digest = preview.digest
        guard try context.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.archiveSHA256 == digest && $0.statusRaw != "withdrawn" })).isEmpty else {
            throw SuishoujiError.message("这个文件已经导入过，无需重复导入。")
        }

        let config = preview.config
        let calibrationNote = config.effectiveCalibrationNote
        let expectedCalibrationCount = preview.calibrationEntryCount
        let receipt = ImportReceipt(
            sourceBundleIdentifier: "suishouji",
            sourceRealmSHA256: digest,
            archiveSHA256: digest,
            archiveFileName: preview.fileName,
            format: "suishouji.xlsx.v3",
            statusRaw: "complete",
            sourceRecordCount: preview.rows.count,
            importedEntryCount: preview.rows.count + expectedCalibrationCount,
            importedAccountCount: preview.accountPlans.count,
            verificationSummary: "多账本拆分导入：\(config.ledgers.count) 个账本；原始 \(preview.rows.count) 条；期初校准 \(expectedCalibrationCount) 条；跨账本转账 \(preview.crossLedgerTransferCount) 笔"
        )
        let prefix = "suishouji:\(digest):\(receipt.id.uuidString):"
        var envelopes: [ChangeEnvelope] = []

        do {
            // 1. Resolve or create target ledgers (auto-seeding 162 default categories for new ones).
            let existingLedgers = try context.fetch(FetchDescriptor<Ledger>())
            var nextLedgerOrder = (existingLedgers.map(\.sortOrder).max() ?? -1) + 1
            var ledgerByKey: [String: Ledger] = [:]
            var createdLedgers: [Ledger] = []
            var existingCategoriesByLedger: [UUID: [LedgerCategory]] = [:]
            let allExistingCategories = try context.fetch(FetchDescriptor<LedgerCategory>())
            for cat in allExistingCategories {
                if let lid = cat.ledger?.id {
                    existingCategoriesByLedger[lid, default: []].append(cat)
                }
            }
            var seededCategories: [LedgerCategory] = []

            for spec in config.ledgers {
                if let found = existingLedgers.first(where: { !$0.isArchived && $0.name == spec.name }) {
                    ledgerByKey[spec.key] = found
                } else {
                    let sortOrder = spec.sortOrder ?? nextLedgerOrder
                    nextLedgerOrder = max(nextLedgerOrder, sortOrder) + 1
                    let ledger = Ledger(
                        sourceIdentifier: prefix + "ledger:\(spec.key)",
                        name: spec.name,
                        currencyCode: spec.currencyCode,
                        sortOrder: sortOrder
                    )
                    context.insert(ledger)
                    LedgerCategorySeeder.seedDefaultCategories(for: ledger, in: context)
                    let justSeeded = try context.fetch(FetchDescriptor<LedgerCategory>()).filter { $0.ledger?.id == ledger.id }
                    existingCategoriesByLedger[ledger.id] = justSeeded
                    seededCategories.append(contentsOf: justSeeded)
                    ledgerByKey[spec.key] = ledger
                    createdLedgers.append(ledger)
                }
            }

            // 2. Create routed accounts per ledger with explicit groups and includesInNetWorth.
            let existingAccounts = try context.fetch(FetchDescriptor<Account>())
            var accountsByKey: [SuishoujiImportSplitConfig.AccountKey: Account] = [:]
            var groups: [UUID: String] = [:]
            var accountSortByLedger: [UUID: Int] = [:]
            for acc in existingAccounts {
                if let lid = acc.ledger?.id {
                    accountSortByLedger[lid] = max(accountSortByLedger[lid] ?? 0, acc.sortOrder + 1)
                }
            }

            for plan in preview.accountPlans {
                guard let ledger = ledgerByKey[plan.ledgerKey] else {
                    throw SuishoujiError.message("未找到目标账本「\(plan.ledgerName)」。")
                }
                guard !existingAccounts.contains(where: { $0.ledger?.id == ledger.id && $0.name == plan.name }) else {
                    throw SuishoujiError.message("账本「\(ledger.name)」已有同名账户「\(plan.name)」。")
                }
                let sortOrder = accountSortByLedger[ledger.id] ?? 0
                accountSortByLedger[ledger.id] = sortOrder + 1
                let kind: AccountKind
                switch plan.group {
                case .credit: kind = .creditCard
                case .investment: kind = .investment
                case .recharge: kind = .mobileWallet
                case .funds: kind = plan.name.contains("现金") ? .cash : .debitCard
                case .receivable, .payable: kind = .custom
                }
                let accountNote = plan.isHoldingAccount
                    ? "随手记导入；历史缺失账户待核对归集"
                    : (plan.isGenericSplitAccount ? "随手记导入；通用账户历史窗口拆分" : "随手记导入")
                let visual = AccountBrandMatcher.match(name: plan.name, group: plan.group, typeName: plan.group.title)
                let account = Account(
                    sourceIdentifier: prefix + "account:\(plan.ledgerKey):\(plan.name)",
                    name: plan.name,
                    note: accountNote,
                    kind: kind,
                    typeName: plan.group.title,
                    systemSymbol: visual.systemSymbol,
                    colorHex: visual.colorHex,
                    currencyCode: ledger.currencyCode,
                    openingBalanceMinor: 0,
                    currentBalanceMinor: plan.closingMinor,
                    includesInNetWorth: plan.includesInNetWorth,
                    sortOrder: sortOrder,
                    ledger: ledger
                )
                context.insert(account)
                let key = SuishoujiImportSplitConfig.AccountKey(ledgerKey: plan.ledgerKey, accountName: plan.name)
                accountsByKey[key] = account
                groups[account.id] = plan.group.rawValue
            }

            // 3. Plan & insert categories per ledger.
            var rowsByLedger: [UUID: [SuishoujiRow]] = [:]
            var resolvedByRowID: [String: (source: SuishoujiImportSplitConfig.ResolvedAccount, dest: SuishoujiImportSplitConfig.ResolvedAccount?)] = [:]
            for row in preview.rows {
                let src = try config.resolve(rawAccountName: row.account, row: row)
                let dst = try row.kind == .transfer ? config.resolve(rawAccountName: row.destination ?? "", row: row) : nil
                resolvedByRowID[row.id] = (src, dst)
                guard let ledger = ledgerByKey[src.ledgerKey] else {
                    throw SuishoujiError.message("无法解析账本「\(src.ledgerKey)」。")
                }
                rowsByLedger[ledger.id, default: []].append(row)
            }

            var categoryByLedgerPath: [UUID: [CategoryPath: LedgerCategory]] = [:]
            var createdCategories: [LedgerCategory] = []
            var reusedCount = 0
            var genericIconCount = 0
            let calibrationPath = CategoryPath(kind: .adjustment, parent: nil, name: calibrationNote)

            for spec in config.ledgers {
                guard let ledger = ledgerByKey[spec.key] else { continue }
                let ledgerRows = rowsByLedger[ledger.id] ?? []
                let needsCalibration = preview.accountPlans.contains { $0.ledgerKey == spec.key && $0.calibrationMinor != 0 }
                let extra = needsCalibration ? [calibrationPath] : []
                let plan = SuishoujiCategoryPlan(
                    rows: ledgerRows,
                    existingCategories: existingCategoriesByLedger[ledger.id] ?? [],
                    extraPaths: extra
                )
                var map: [CategoryPath: LedgerCategory] = [:]
                for item in plan.items {
                    let path = item.path
                    let category: LedgerCategory
                    if let existing = item.existing {
                        category = existing
                        reusedCount += 1
                    } else {
                        let parentID = path.parent.flatMap {
                            map[CategoryPath(kind: path.kind, parent: nil, name: $0)]?.sourceIdentifier
                        }
                        category = LedgerCategory(
                            sourceIdentifier: prefix + "category:\(createdCategories.count)",
                            parentSourceIdentifier: parentID,
                            sourceLevel: path.parent == nil ? 0 : 1,
                            name: path.name,
                            kind: path.kind,
                            systemSymbol: "asset:\(item.asset)",
                            colorHex: LedgerCategorySeeder.color(for: path.kind),
                            sortOrder: Int.max,
                            ledger: ledger
                        )
                        context.insert(category)
                        createdCategories.append(category)
                    }
                    map[path] = category
                    if path.kind == .expense || path.kind == .income {
                        let icon = CategorySymbolResolver.icon(
                            for: path.name,
                            parentName: path.parent,
                            sourceIdentifier: category.sourceIdentifier,
                            storedSymbol: category.systemSymbol,
                            kind: path.kind
                        )
                        if icon.assetName == CategorySymbolResolver.importFallback(for: path.kind)
                            || (icon.assetName == nil && SuishoujiCategoryPlan.Item.legacyDefaults.contains(category.systemSymbol)) {
                            genericIconCount += 1
                        }
                    }
                }
                categoryByLedgerPath[ledger.id] = map
            }

            // 4. Insert all original rows (cross-ledger transfers stay as 1 LedgerEntry + 2 Postings).
            var entries: [LedgerEntry] = []
            for row in preview.rows {
                guard let resolved = resolvedByRowID[row.id],
                      let sourceLedger = ledgerByKey[resolved.source.ledgerKey],
                      let sourceAccount = accountsByKey[SuishoujiImportSplitConfig.AccountKey(ledgerKey: resolved.source.ledgerKey, accountName: resolved.source.accountName)] else {
                    throw SuishoujiError.message("无法定位流水「\(row.id)」的源账户。")
                }
                let destAccount: Account?
                if let d = resolved.dest {
                    guard let found = accountsByKey[SuishoujiImportSplitConfig.AccountKey(ledgerKey: d.ledgerKey, accountName: d.accountName)] else {
                        throw SuishoujiError.message("无法定位流水「\(row.id)」的目标账户。")
                    }
                    destAccount = found
                } else {
                    destAccount = nil
                }
                let path = SuishoujiCategoryPlan.leafPath(for: row) ?? SuishoujiCategoryPlan.rootPath(for: row)
                guard let leaf = categoryByLedgerPath[sourceLedger.id]?[path] else {
                    throw SuishoujiError.message("无法解析账本「\(sourceLedger.name)」的分类「\(path.name)」。")
                }
                let display = [sourceAccount.name, destAccount?.name].compactMap { $0 }.joined(separator: " → ")
                let entry = LedgerEntry(
                    sourceIdentifier: prefix + row.id,
                    sourceType: sourceType(for: row.kind),
                    categorySourceIdentifier: leaf.sourceIdentifier,
                    kind: row.kind,
                    amountMinor: row.amount,
                    categoryName: leaf.name,
                    accountDisplayText: display,
                    note: row.note,
                    occurredAt: row.date,
                    createdAt: row.date,
                    ledger: sourceLedger
                )
                context.insert(entry)
                entries.append(entry)

                let p1 = Posting(
                    amountMinor: row.delta,
                    currencyCode: sourceAccount.currencyCode,
                    createdAt: row.date,
                    accountIdentifier: sourceAccount.id,
                    entryIdentifier: entry.id,
                    entryStatusRaw: entry.statusRaw,
                    entryKindRaw: entry.kindRaw,
                    entryCategoryName: entry.categoryName,
                    occurredAt: row.date,
                    account: sourceAccount,
                    entry: entry
                )
                context.insert(p1)

                if let destAccount {
                    let p2 = Posting(
                        amountMinor: row.amount,
                        currencyCode: destAccount.currencyCode,
                        createdAt: row.date,
                        accountIdentifier: destAccount.id,
                        entryIdentifier: entry.id,
                        entryStatusRaw: entry.statusRaw,
                        entryKindRaw: entry.kindRaw,
                        entryCategoryName: entry.categoryName,
                        occurredAt: row.date,
                        account: destAccount,
                        entry: entry
                    )
                    context.insert(p2)
                }
            }

            // 5. Insert opening-balance calibration adjustments (earlier than earliest imported row).
            let earliestDate = preview.rows.map(\.date).min() ?? .now
            let calibrationDate = earliestDate.addingTimeInterval(-60)
            for plan in preview.accountPlans where plan.calibrationMinor != 0 {
                guard let ledger = ledgerByKey[plan.ledgerKey],
                      let account = accountsByKey[SuishoujiImportSplitConfig.AccountKey(ledgerKey: plan.ledgerKey, accountName: plan.name)],
                      let calCat = categoryByLedgerPath[ledger.id]?[calibrationPath] else {
                    throw SuishoujiError.message("无法创建账户「\(plan.name)」的期初校准流水。")
                }
                let entry = LedgerEntry(
                    sourceIdentifier: prefix + "calibration:\(plan.ledgerKey):\(plan.name)",
                    sourceType: sourceType(for: .adjustment),
                    categorySourceIdentifier: calCat.sourceIdentifier,
                    kind: .adjustment,
                    amountMinor: plan.calibrationMinor,
                    categoryName: calibrationNote,
                    accountDisplayText: account.name,
                    note: "\(calibrationNote)：流水净变动 \(MoneyValue.formatted(plan.historicalMovementMinor))，校准至目标余额 \(MoneyValue.formatted(plan.targetBalanceMinor ?? plan.closingMinor))",
                    occurredAt: calibrationDate,
                    createdAt: calibrationDate,
                    ledger: ledger
                )
                context.insert(entry)
                entries.append(entry)
                let posting = Posting(
                    amountMinor: plan.calibrationMinor,
                    currencyCode: account.currencyCode,
                    createdAt: calibrationDate,
                    accountIdentifier: account.id,
                    entryIdentifier: entry.id,
                    entryStatusRaw: entry.statusRaw,
                    entryKindRaw: entry.kindRaw,
                    entryCategoryName: entry.categoryName,
                    occurredAt: calibrationDate,
                    account: account,
                    entry: entry
                )
                context.insert(posting)
            }

            // 6. Strict balance invariant check before commit.
            for account in accountsByKey.values {
                guard LedgerMath.balanceMinor(for: account) == account.currentBalanceMinor else {
                    throw SuishoujiError.message("账户「\(account.name)」余额校验失败，已回滚未写入数据。")
                }
            }

            receipt.importedCategoryCount = createdCategories.count
            context.insert(receipt)

            // 7. Record ChangeJournal events in the same transaction.
            let clock = try ChangeJournal.clockState(in: context, deviceID: LocalDeviceIdentity.id)
            func record(_ type: SyncEntityType, _ id: UUID, _ payload: Data) {
                clock.lamport += 1
                let event = ChangeEnvelope(
                    eventID: UUID(),
                    deviceID: LocalDeviceIdentity.id,
                    logicalClock: clock.lamport,
                    createdAt: .now,
                    entityType: type,
                    entityID: id,
                    op: .upsert,
                    payload: payload
                )
                context.insert(ChangeEvent(envelope: event, originRaw: "local"))
                envelopes.append(event)
            }
            for ledger in ledgerByKey.values {
                record(.ledger, ledger.id, try SyncJSON.encode(ChangeJournal.snapshot(for: ledger)))
            }
            for account in accountsByKey.values {
                var snapshot = ChangeJournal.snapshot(for: account)
                snapshot.groupRaw = groups[account.id]
                record(.account, account.id, try SyncJSON.encode(snapshot))
            }
            for category in seededCategories + createdCategories {
                record(.category, category.id, try SyncJSON.encode(ChangeJournal.snapshot(for: category)))
            }
            for entry in entries {
                var snapshot = ChangeJournal.snapshot(for: entry)
                snapshot.accounts = snapshot.accounts.map { acc in
                    var copy = acc
                    copy.groupRaw = groups[acc.id]
                    return copy
                }
                record(.entry, entry.id, try SyncJSON.encode(snapshot))
            }

            try context.save()
            return SplitWriteResult(
                receiptID: receipt.id,
                summary: SuishoujiImportSummary(
                    entryCount: entries.count,
                    createdCategories: createdCategories.count,
                    reusedCategories: reusedCount,
                    updatedIcons: 0,
                    genericIcons: genericIconCount
                ),
                groups: groups,
                envelopes: envelopes
            )
        } catch {
            context.rollback()
            throw error
        }
    }

    static func buildReconciliationReport(
        preview: SuishoujiSplitPreview,
        receiptID: UUID,
        in context: ModelContext
    ) throws -> SuishoujiReconciliationReport {
        let prefix = "suishouji:\(preview.digest):\(receiptID.uuidString):"
        let allEntries = try context.fetch(FetchDescriptor<LedgerEntry>())
        let batchEntries = allEntries.filter { $0.sourceIdentifier?.hasPrefix(prefix) == true }
        let calPrefix = prefix + "calibration:"
        let calibrationEntries = batchEntries.filter { $0.sourceIdentifier?.hasPrefix(calPrefix) == true }
        let originalEntries = batchEntries.filter { $0.sourceIdentifier?.hasPrefix(calPrefix) != true }

        // Dimension 2: per-type counts & exact minor sums
        let rowBySourceID = Dictionary(uniqueKeysWithValues: preview.rows.map { (prefix + $0.id, $0) })
        var importedCounts: [String: Int] = [:]
        var importedAmounts: [String: Int64] = [:]
        for entry in originalEntries {
            guard let sid = entry.sourceIdentifier, let srcRow = rowBySourceID[sid] else { continue }
            importedCounts[srcRow.sourceType, default: 0] += 1
            importedAmounts[srcRow.sourceType, default: 0] += entry.amountMinor
        }
        let typeSummaries: [SuishoujiSplitTypeSummary] = SuishoujiParser.supportedTypes.map { type in
            SuishoujiSplitTypeSummary(
                sourceType: type,
                sourceCount: preview.typeCounts[type, default: 0],
                importedCount: importedCounts[type, default: 0],
                sourceAmountMinor: preview.typeAmountsMinor[type, default: 0],
                importedAmountMinor: importedAmounts[type, default: 0]
            )
        }

        // Dimension 3: cross-ledger transfers & double-entry posting conservation
        var crossCount = 0
        var crossAmount: Int64 = 0
        var transferPostingSum: Int64 = 0
        var allPostingsNetDelta: Int64 = 0
        for entry in batchEntries {
            let pSum = entry.postings.reduce(Int64.zero) { $0 + $1.amountMinor }
            allPostingsNetDelta += pSum
            if entry.kind == .transfer {
                transferPostingSum += pSum
                if LedgerScope.isCrossLedgerTransfer(entry) {
                    crossCount += 1
                    crossAmount += entry.amountMinor
                }
            }
        }

        // Dimension 4: per-account persisted balances vs targetBalancesMinor
        let allAccounts = try context.fetch(FetchDescriptor<Account>())
        let batchAccounts = allAccounts.filter { $0.sourceIdentifier?.hasPrefix(prefix + "account:") == true }
        var allBalancesMatch = true
        for acc in batchAccounts {
            if LedgerMath.balanceMinor(for: acc) != acc.currentBalanceMinor {
                allBalancesMatch = false
            }
        }

        let planByKey = Dictionary(uniqueKeysWithValues: preview.accountPlans.map { ("\($0.ledgerKey):\($0.name)", $0) })
        let accountByKey: [String: Account] = Dictionary(uniqueKeysWithValues: batchAccounts.compactMap { acc in
            guard let sid = acc.sourceIdentifier, sid.hasPrefix(prefix + "account:") else { return nil }
            let suffix = String(sid.dropFirst((prefix + "account:").count))
            return (suffix, acc)
        })

        var accountChecks: [SuishoujiReconciliationReport.AccountCheck] = []
        var mismatched: [String] = []
        for plan in preview.accountPlans {
            let key = "\(plan.ledgerKey):\(plan.name)"
            guard let acc = accountByKey[key] else {
                mismatched.append("\(plan.ledgerName)/\(plan.name)(未落库)")
                continue
            }
            let actual = LedgerMath.balanceMinor(for: acc)
            let diff = plan.targetBalanceMinor.map { actual - $0 }
            if let diff, diff != 0 {
                mismatched.append("\(plan.ledgerName)/\(plan.name)(\(MoneyValue.formatted(diff)))")
            }
            accountChecks.append(.init(
                ledgerKey: plan.ledgerKey,
                ledgerName: plan.ledgerName,
                accountName: plan.name,
                groupRaw: plan.group.rawValue,
                includesInNetWorth: acc.includesInNetWorth,
                historicalMovementMinor: plan.historicalMovementMinor,
                calibrationMinor: plan.calibrationMinor,
                targetBalanceMinor: plan.targetBalanceMinor,
                actualBalanceMinor: actual,
                diffMinor: diff
            ))
        }
        _ = planByKey

        // Ledger & global net worth summaries matching AccountsView convention
        var ledgerSummaries: [SuishoujiReconciliationReport.LedgerNetWorthSummary] = []
        var globalAssets: Int64 = 0
        var globalLiabs: Int64 = 0
        var globalAllSigned: Int64 = 0
        for spec in preview.config.ledgers {
            let checks = accountChecks.filter { $0.ledgerKey == spec.key }
            var assets: Int64 = 0
            var liabs: Int64 = 0
            var allSigned: Int64 = 0
            for c in checks {
                allSigned += c.actualBalanceMinor
                if c.includesInNetWorth {
                    if c.actualBalanceMinor > 0 { assets += c.actualBalanceMinor }
                    else if c.actualBalanceMinor < 0 { liabs -= c.actualBalanceMinor }
                }
            }
            globalAssets += assets
            globalLiabs += liabs
            globalAllSigned += allSigned
            ledgerSummaries.append(.init(
                ledgerKey: spec.key,
                ledgerName: spec.name,
                accountCount: checks.count,
                includedAssetsMinor: assets,
                includedLiabilitiesMinor: liabs,
                includedNetWorthMinor: assets - liabs,
                allSignedNetWorthMinor: allSigned
            ))
        }

        let isDoubleEntryBalanced = (transferPostingSum == 0)
            && (crossCount == preview.crossLedgerTransferCount)
            && (crossAmount == preview.crossLedgerTransferAmountMinor)
            && allBalancesMatch

        return SuishoujiReconciliationReport(
            parsedRowCount: preview.rows.count,
            importedOriginalRowCount: originalEntries.count,
            calibrationEntryCount: calibrationEntries.count,
            totalImportedEntryCount: batchEntries.count,
            typeSummaries: typeSummaries,
            crossLedgerTransferCount: crossCount,
            crossLedgerTransferAmountMinor: crossAmount,
            transferPostingSumMinor: transferPostingSum,
            allPostingsNetDeltaMinor: allPostingsNetDelta,
            allAccountBalancesMatchPostings: allBalancesMatch,
            isDoubleEntryBalanced: isDoubleEntryBalanced,
            accountChecks: accountChecks,
            mismatchedAccounts: mismatched,
            ledgerSummaries: ledgerSummaries,
            globalIncludedAssetsMinor: globalAssets,
            globalIncludedLiabilitiesMinor: globalLiabs,
            globalIncludedNetWorthMinor: globalAssets - globalLiabs,
            globalAllSignedNetWorthMinor: globalAllSigned
        )
    }
}
