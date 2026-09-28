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

enum SuishoujiImporter {
    private struct Result {
        let count: Int
        let groups: [UUID: String]
        let envelopes: [ChangeEnvelope]
    }
    @MainActor
    static func commit(_ preview: SuishoujiPreview, ledgerID: UUID, container: ModelContainer) async throws -> Int {
        let result = try await Task.detached(priority: .userInitiated) {
            try write(preview, ledgerID: ledgerID, container: container)
        }.value
        for (id, group) in result.groups { AccountGroupStore.set(group, for: id) }
        for envelope in result.envelopes { for handler in ChangeJournal.localHandlers { handler(envelope) } }
        return result.count
    }
    /// A separate context with autosave disabled makes cancellation and failures all-or-nothing.
    private static func write(_ preview: SuishoujiPreview, ledgerID: UUID, container: ModelContainer) throws -> Result {
        guard preview.isReady else { throw SuishoujiError.message("请先解决文件问题，并逐个确认账户。") }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let digest = preview.digest
        guard try context.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.archiveSHA256 == digest && $0.statusRaw != "withdrawn" })).isEmpty else { throw SuishoujiError.message("这个文件已经导入过，无需重复导入。") }
        guard let ledger = try context.fetch(FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == ledgerID })).first else { throw SuishoujiError.message("目标账本已不存在，请重新选择。") }
        var accounts: [String: Account] = [:], categories: [String: LedgerCategory] = [:]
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
            func category(_ name: String, kind: EntryKind, parent: LedgerCategory? = nil) -> LedgerCategory {
                let key = "\(kind.rawValue):\(parent?.sourceIdentifier ?? "root"):\(name)"
                if let value = categories[key] { return value }
                let value = LedgerCategory(sourceIdentifier: prefix + key, parentSourceIdentifier: parent?.sourceIdentifier, sourceLevel: parent == nil ? 0 : 1, name: name, kind: kind, systemSymbol: kind == .income ? "banknote" : "tag", colorHex: kind == .income ? "F66052" : "27C76F", sortOrder: categories.count, ledger: ledger)
                context.insert(value); categories[key] = value
                return value
            }
            for row in preview.rows {
                let categoryKind: EntryKind = row.kind == .refund ? .expense : row.kind
                let root = category(row.parent.isEmpty ? row.sourceType : row.parent, kind: categoryKind)
                let leaf = row.category.isEmpty ? root : category(row.category, kind: categoryKind, parent: root)
                let entry = LedgerEntry(sourceIdentifier: prefix + row.id, categorySourceIdentifier: leaf.sourceIdentifier, kind: row.kind, amountMinor: row.amount, categoryName: leaf.name, accountDisplayText: [accounts[row.account]!.name, row.destination.flatMap { accounts[$0]?.name }].compactMap { $0 }.joined(separator: " → "), note: row.note, occurredAt: row.date, createdAt: row.date, ledger: ledger)
                context.insert(entry)
                entries.append(entry)
                context.insert(Posting(amountMinor: row.delta, createdAt: row.date, account: accounts[row.account], entry: entry))
                if let destination = row.destination { context.insert(Posting(amountMinor: row.amount, createdAt: row.date, account: accounts[destination], entry: entry)) }
            }
            for account in accounts.values {
                guard LedgerMath.balanceMinor(for: account) == account.currentBalanceMinor else { throw SuishoujiError.message("账户余额校验失败，未写入数据。") }
            }
            receipt.importedCategoryCount = categories.count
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
            for category in categories.values { record(.category, category.id, try SyncJSON.encode(ChangeJournal.snapshot(for: category))) }
            for entry in entries {
                var snapshot = ChangeJournal.snapshot(for: entry)
                snapshot.accounts = snapshot.accounts.map { account in var account = account; account.groupRaw = groups[account.id]; return account }
                record(.entry, entry.id, try SyncJSON.encode(snapshot))
            }
            try context.save()
            // Group metadata is stored outside SwiftData; only write it after the transaction succeeds.
            return Result(count: preview.rows.count, groups: groups, envelopes: envelopes)
        } catch { context.rollback(); throw error }
    }
}
