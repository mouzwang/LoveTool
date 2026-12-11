import CryptoKit
import Foundation
import SwiftData

enum SuishoujiError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}

struct SuishoujiRow: Identifiable {
    let id: String
    let sourceType: String
    let date: Date
    let parent: String
    let category: String
    let account: String
    let destination: String?
    let amount: Int64
    let note: String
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
    static func parse(data: Data, fileName: String) throws -> SuishoujiPreview {
        try parse(sheets: XLSXReader.read(data), fileName: fileName, digest: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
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

    static func parse(sheets: [XLSXReader.Sheet], fileName: String, digest: String) throws -> SuishoujiPreview {
        let types: Set<String> = ["支出", "收入", "转账", "退款", "负债变更", "债权变更"]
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
                let accountColumn = ["支出": "支出账户", "收入": "收入账户", "转账": "转出账户"][type] ?? "账户1"
                let account = field(accountColumn), destination = field("转入账户")
                guard !account.isEmpty, type != "转账" || (!destination.isEmpty && destination != account) else { issues.append("\(location)：账户缺失或转入转出账户相同。"); continue }
                guard !["负债变更", "债权变更"].contains(type) || field("账户2").isEmpty else { issues.append("\(location)：双账户债务变更需核对后转换为转账。"); continue }
                let extra = ["成员", "商家", "项目分类", "项目", "记账人"].compactMap { field($0).isEmpty ? nil : "\($0)：\(field($0))" }
                let note = ([field("备注")] + extra + ["随手记来源：\(location)"]).filter { !$0.isEmpty }.joined(separator: "\n")
                rows.append(SuishoujiRow(id: "\(sheet.name):\(line.number)", sourceType: type, date: date, parent: field("一级分类"), category: field("二级分类"), account: account, destination: type == "转账" ? destination : nil, amount: type == "退款" ? -signed : signed, note: note))
            }
        }
        guard rows.count <= 100_000 else { throw SuishoujiError.message("单次最多导入 10 万条，请分批导出。") }
        var movements: [String: Int64] = [:], counts: [String: Int] = [:]
        var totalMagnitude: Int64 = 0
        for row in rows {
            let sum = totalMagnitude.addingReportingOverflow(abs(row.amount))
            guard !sum.overflow, sum.partialValue <= 9_000_000_000_000_000 else { throw SuishoujiError.message("流水总金额超出支持范围。") }
            totalMagnitude = sum.partialValue
            for (name, delta) in [(row.account, row.delta)] + (row.destination.map { [($0, row.amount)] } ?? []) {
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
        let active = ledger.categories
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
                let account = Account(sourceIdentifier: prefix + "account:\(review.sourceName)", name: name, note: "随手记导入；期初余额经用户确认", kind: review.group == .credit ? .creditCard : .custom, typeName: review.group.title, systemSymbol: "creditcard", colorHex: "568BFF", openingBalanceMinor: review.openingMinor!, currentBalanceMinor: review.closingMinor!, sortOrder: existing.count + index, ledger: ledger)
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
                let entry = LedgerEntry(sourceIdentifier: prefix + row.id, categorySourceIdentifier: leaf.sourceIdentifier, kind: row.kind, amountMinor: row.amount, categoryName: leaf.name, accountDisplayText: [accounts[row.account]!.name, row.destination.flatMap { accounts[$0]?.name }].compactMap { $0 }.joined(separator: " → "), note: row.note, occurredAt: row.date, createdAt: row.date, ledger: ledger)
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
}
