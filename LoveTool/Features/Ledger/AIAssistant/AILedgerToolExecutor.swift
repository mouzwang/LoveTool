import Foundation
import SwiftData

struct AIToolExecutionResult {
    let payloadJSON: String
    let snapshot: AITransactionSnapshot?
    let action: AITransactionCardAction?
}

@MainActor
struct AILedgerToolExecutor {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Tool Definitions

    static let toolDefinitions: [[String: Any]] = [
        [
            "type": "function",
            "function": [
                "name": "create_transaction",
                "description": "创建一笔流水。金额单位为元。occurred_at 使用 ISO8601 格式，用户说今天/昨天时根据当前时间换算。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "kind": [
                            "type": "string",
                            "enum": ["expense", "income", "transfer", "refund", "adjustment"],
                            "description": "支出/收入/转账/退款/调整"
                        ],
                        "amount": ["type": "number", "description": "金额，单位元，例如 35 或 35.5"],
                        "category_name": ["type": "string", "description": "分类名称，可填写子分类名，或父分类/子分类路径，例如 请客、人情费用/请客"],
                        "account_name": ["type": "string", "description": "账户名称，需来自用户已有账户"],
                        "destination_account_name": ["type": "string", "description": "转账时的目标账户"],
                        "note": [
                            "type": "string",
                            "description": "流水备注。必须主动提炼用户提及的具体事物、用途、商户或场景（如：生活费、咖啡、打车、超市买菜等），不要随意置空"
                        ],
                        "occurred_at": ["type": "string", "description": "发生时间，ISO8601，缺省为现在"]
                    ],
                    "required": ["kind", "amount", "account_name", "occurred_at"]
                ]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "update_transaction",
                "description": "修改一笔已存在的流水。transaction_id 来自 create/query 的结果。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "transaction_id": ["type": "string", "description": "流水 UUID"],
                        "kind": ["type": "string", "enum": ["expense", "income", "transfer", "refund", "adjustment"]],
                        "amount": ["type": "number", "description": "新金额，单位元"],
                        "category_name": ["type": "string", "description": "分类名称，可填写子分类名或父分类/子分类路径"],
                        "account_name": ["type": "string"],
                        "destination_account_name": ["type": "string"],
                        "note": ["type": "string"],
                        "occurred_at": ["type": "string", "description": "ISO8601"]
                    ],
                    "required": ["transaction_id"]
                ]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "delete_transaction",
                "description": "删除一笔流水。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "transaction_id": ["type": "string", "description": "流水 UUID"]
                    ],
                    "required": ["transaction_id"]
                ]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "query_transactions",
                "description": "查询流水，返回摘要列表。时间范围为闭区间。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "date_from": ["type": "string", "description": "起始时间 ISO8601，可选"],
                        "date_to": ["type": "string", "description": "结束时间 ISO8601，可选"],
                        "category_name": ["type": "string", "description": "按分类筛选，可选"],
                        "account_name": ["type": "string", "description": "按账户筛选，可选"],
                        "keyword": ["type": "string", "description": "备注关键词，可选"],
                        "limit": ["type": "integer", "description": "最多返回条数，默认 20"]
                    ]
                ]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "list_accounts",
                "description": "获取用户所有可用账户及当前余额。",
                "parameters": ["type": "object", "properties": [:]]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "list_categories",
                "description": "获取指定类型的分类（含子分类）。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "kind": ["type": "string", "enum": ["expense", "income"]]
                    ],
                    "required": ["kind"]
                ]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "ask_clarification",
                "description": "当关键记账要素（如支付账户、分类等）缺失或模糊时，向用户发起追问并提供 2~4 个选项供用户直接点选。不要用于已经明确要素的记账。",
                "parameters": [
                    "type": "object",
                    "properties": [
                        "question": [
                            "type": "string",
                            "description": "向用户询问的问题，例如：请问这笔 35 元是使用哪个账户支付的？"
                        ],
                        "options": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "提供给用户的推荐选项列表（2~4个），例如 [\"微信钱包\", \"支付宝\", \"招商银行\"]"
                        ]
                    ],
                    "required": ["question", "options"]
                ]
            ]
        ]
    ]

    // MARK: - Execution

    func execute(name: String, argumentsJSON: String) -> AIToolExecutionResult {
        let arguments = (try? JSONSerialization.jsonObject(
            with: Data(argumentsJSON.utf8)
        )) as? [String: Any] ?? [:]

        do {
            switch name {
            case "create_transaction":
                return try createTransaction(arguments: arguments)
            case "update_transaction":
                return try updateTransaction(arguments: arguments)
            case "delete_transaction":
                return try deleteTransaction(arguments: arguments)
            case "query_transactions":
                return try queryTransactions(arguments: arguments)
            case "list_accounts":
                return listAccounts()
            case "list_categories":
                return try listCategories(arguments: arguments)
            case "ask_clarification":
                return askClarification(arguments: arguments)
            default:
                return failure("未知工具：\(name)")
            }
        } catch let error as AIToolError {
            return failure(error.message)
        } catch {
            return failure("执行失败：\(error.localizedDescription)")
        }
    }

    // MARK: - create

    private func createTransaction(arguments: [String: Any]) throws -> AIToolExecutionResult {
        let kind = try parseKind(arguments["kind"])
        let amountMinor = try parseAmount(arguments["amount"])
        let account = try matchAccount(named: arguments["account_name"] as? String)
        var destination: Account?
        if kind == .transfer {
            destination = try matchAccount(
                named: arguments["destination_account_name"] as? String,
                role: "目标账户",
                includesAllLedgers: true
            )
            if destination?.id == account.id {
                throw AIToolError("转账的两个账户不能相同")
            }
        }
        let category = matchCategory(
            named: arguments["category_name"] as? String,
            kind: kind,
            ledgerID: account.ledger?.id
        )
        let occurredAt = try parseOccurredAt(arguments["occurred_at"])
        let note = arguments["note"] as? String ?? ""

        let draft = TransactionDraft(
            kind: kind,
            amountMinor: amountMinor,
            categoryName: category?.name ?? defaultCategoryName(for: kind),
            categorySourceIdentifier: category?.sourceIdentifier,
            note: note,
            occurredAt: occurredAt,
            sourceAccount: account,
            destinationAccount: destination,
            ledger: account.ledger ?? ActiveLedgerManager.shared.resolveActiveLedger(in: context)
        )
        let entry = try TransactionWriter.save(draft: draft, in: context)
        return AIToolExecutionResult(
            payloadJSON: successPayload(entry: entry),
            snapshot: Self.snapshot(of: entry),
            action: .created
        )
    }

    // MARK: - update

    private func updateTransaction(arguments: [String: Any]) throws -> AIToolExecutionResult {
        let entry = try matchEntry(idText: arguments["transaction_id"] as? String)
        let kind = (arguments["kind"] as? String).flatMap(EntryKind.init(rawValue:)) ?? entry.kind
        let amountMinor = try arguments["amount"].map(parseAmount) ?? entry.amountMinor

        var sourceAccount = entry.postings.first(where: { $0.amountMinor < 0 })?.account
            ?? entry.postings.first?.account
        var destination = entry.postings.first(where: { $0.amountMinor > 0 })?.account
        if kind != .transfer { destination = nil }

        if let accountName = arguments["account_name"] as? String, !accountName.isEmpty {
            let matched = try matchAccount(named: accountName, ledgerID: entry.ledger?.id)
            sourceAccount = matched
            if kind != .transfer { destination = nil }
        }
        if let destinationName = arguments["destination_account_name"] as? String, !destinationName.isEmpty {
            destination = try matchAccount(
                named: destinationName,
                role: "目标账户",
                includesAllLedgers: true
            )
        }
        if kind == .transfer, destination == nil || destination?.id == sourceAccount?.id {
            throw AIToolError("转账需要提供与源账户不同的目标账户")
        }

        let rawCategory = arguments["category_name"] as? String
        let category = matchCategory(named: rawCategory, kind: kind, ledgerID: sourceAccount?.ledger?.id)
        let categoryName = category?.name
            ?? (rawCategory == nil ? entry.categoryName : rawCategory)
            ?? defaultCategoryName(for: kind)
        let occurredAt: Date
        if arguments["occurred_at"] != nil {
            occurredAt = try parseOccurredAt(arguments["occurred_at"], fallback: entry.occurredAt)
        } else {
            occurredAt = entry.occurredAt
        }
        let note = (arguments["note"] as? String) ?? entry.note

        let draft = TransactionDraft(
            kind: kind,
            amountMinor: amountMinor,
            categoryName: categoryName,
            categorySourceIdentifier: category?.sourceIdentifier ?? entry.categorySourceIdentifier,
            note: note,
            occurredAt: occurredAt,
            sourceAccount: try requireAccount(sourceAccount),
            destinationAccount: destination,
            ledger: entry.ledger
        )
        let updated = try TransactionWriter.save(draft: draft, editing: entry, in: context)
        return AIToolExecutionResult(
            payloadJSON: successPayload(entry: updated),
            snapshot: Self.snapshot(of: updated),
            action: .updated
        )
    }

    // MARK: - delete

    private func deleteTransaction(arguments: [String: Any]) throws -> AIToolExecutionResult {
        let entry = try matchEntry(idText: arguments["transaction_id"] as? String)
        let snapshot = Self.snapshot(of: entry)
        try TransactionWriter.delete(entry, in: context)
        return AIToolExecutionResult(
            payloadJSON: "{\"ok\":true}",
            snapshot: snapshot,
            action: .deleted
        )
    }

    // MARK: - query

    private func queryTransactions(arguments: [String: Any]) throws -> AIToolExecutionResult {
        let trace = PerformanceTrace.begin("AIQueryTransactions")
        defer { trace.end() }
        let lowerBound = parseDate(arguments["date_from"])
        let upperBound = parseDate(arguments["date_to"])
        let lower = lowerBound ?? .distantPast
        let upper = upperBound ?? .distantFuture
        let hasLower = lowerBound != nil
        let hasUpper = upperBound != nil
        let category = (arguments["category_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let account = (arguments["account_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let keyword = (arguments["keyword"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let limit = (arguments["limit"] as? Int) ?? 20
        let ledger = ActiveLedgerManager.shared.resolveActiveLedger(in: context)
        let ledgerID = ledger.id
        let includesLegacy = ledger.isDefault
        let transfer = EntryKind.transfer.rawValue
        let draft = EntryStatus.draft.rawValue
        let voided = EntryStatus.voided.rawValue

        let outsideLedger = FetchDescriptor<LedgerEntry>(predicate: #Predicate {
            $0.kindRaw == transfer && $0.statusRaw != draft && $0.statusRaw != voided
                && (!hasLower || $0.occurredAt >= lower) && (!hasUpper || $0.occurredAt <= upper)
                && ($0.ledger?.id != ledgerID || $0.ledger == nil) && (!includesLegacy || $0.ledger != nil)
        })
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let accountLedgerByID = Dictionary(uniqueKeysWithValues: accounts.compactMap { account in
            account.ledger.map { (account.id, $0.id) }
        })
        let transferIDs = try context.fetch(outsideLedger).compactMap { entry in
            LedgerScope.contains(entry, ledgerID: ledgerID, accountLedgerByID: accountLedgerByID) ? entry.id : nil
        }
        let hasTransfers = !transferIDs.isEmpty
        var descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate {
                $0.statusRaw != draft && $0.statusRaw != voided
                    && (!hasLower || $0.occurredAt >= lower) && (!hasUpper || $0.occurredAt <= upper)
                    && ($0.ledger?.id == ledgerID || (includesLegacy && $0.ledger == nil)
                        || (hasTransfers && transferIDs.contains($0.id)))
            },
            sortBy: [SortDescriptor(\.occurredAt, order: .reverse)]
        )
        let filtered: [LedgerEntry]
        let totalMatched: Int
        if category == nil && keyword == nil && account == nil && !context.hasChanges {
            totalMatched = try context.fetchCount(descriptor)
            descriptor.fetchLimit = limit
            filtered = limit == 0 ? [] : try context.fetch(descriptor)
        } else {
            if account != nil { descriptor.relationshipKeyPathsForPrefetching = [\.postings] }
            filtered = try context.fetch(descriptor).filter { entry in
                if let category, !entry.categoryName.localizedCaseInsensitiveContains(category) { return false }
                if let keyword, !entry.note.localizedCaseInsensitiveContains(keyword) { return false }
                if let account {
                    return entry.postings.contains { $0.account?.name.localizedCaseInsensitiveContains(account) == true }
                }
                return true
            }
            totalMatched = filtered.count
        }

        let summaries: [[String: Any]] = filtered.prefix(limit).map { entry in
            [
                "transaction_id": entry.id.uuidString,
                "kind": entry.kind.rawValue,
                "amount": Self.amountString(entry.amountMinor),
                "category": entry.categoryName,
                "account": entry.accountDisplayText ?? "",
                "note": entry.note,
                "occurred_at": Self.isoFormatter.string(from: entry.occurredAt)
            ]
        }
        let payload: [String: Any] = [
            "ok": true,
            "total_matched": totalMatched,
            "returned": summaries.count,
            "transactions": summaries
        ]
        return AIToolExecutionResult(
            payloadJSON: Self.encodeJSON(payload),
            snapshot: nil,
            action: nil
        )
    }

    // MARK: - list

    private func listAccounts() -> AIToolExecutionResult {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let ledgerID = ActiveLedgerManager.shared.resolveActiveLedger(in: context).id
        let selectable = accounts.filter { !$0.isArchived && $0.isSelectable && $0.ledger?.id == ledgerID }
        let items: [[String: Any]] = selectable.map { account in
            [
                "name": account.name,
                "type": account.typeName,
                "kind": account.kind.rawValue,
                "currency": account.currencyCode,
                "balance": Self.amountString(account.currentBalanceMinor ?? account.openingBalanceMinor)
            ]
        }
        return AIToolExecutionResult(
            payloadJSON: Self.encodeJSON(["ok": true, "accounts": items]),
            snapshot: nil,
            action: nil
        )
    }

    private func listCategories(arguments: [String: Any]) throws -> AIToolExecutionResult {
        let rawKind = (arguments["kind"] as? String) ?? "expense"
        guard let kind = EntryKind(rawValue: rawKind) else {
            throw AIToolError("分类类型无效")
        }
        let categories = try context.fetch(
            FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)])
        )
        let ledgerID = ActiveLedgerManager.shared.resolveActiveLedger(in: context).id
        let parentNames = Self.categoryNamesBySourceID(categories)
        let names = categories
            .filter { $0.kind == kind && !$0.isArchived && $0.ledger?.id == ledgerID }
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { Self.categoryPath(for: $0, parentNames: parentNames) }
        return AIToolExecutionResult(
            payloadJSON: Self.encodeJSON(["ok": true, "categories": names]),
            snapshot: nil,
            action: nil
        )
    }

    private func askClarification(arguments: [String: Any]) -> AIToolExecutionResult {
        let question = arguments["question"] as? String ?? "请选择："
        let options = arguments["options"] as? [String] ?? []
        let payload: [String: Any] = [
            "ok": true,
            "question": question,
            "options": options
        ]
        return AIToolExecutionResult(
            payloadJSON: Self.encodeJSON(payload),
            snapshot: nil,
            action: nil
        )
    }

    // MARK: - System Prompt

    func systemPrompt(defaultAccountID: UUID? = nil) -> String {
        let trace = PerformanceTrace.begin("AISystemPrompt")
        defer { trace.end() }
        let ledgerID = ActiveLedgerManager.shared.resolveActiveLedger(in: context).id
        let accountDescriptor = FetchDescriptor<Account>(
            predicate: #Predicate { !$0.isArchived && $0.isSelectable && $0.ledger?.id == ledgerID },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        let selectableAccounts = (try? context.fetch(accountDescriptor)) ?? []
        let accounts = AIOptionExtractor.rankAccountsByUsage(accounts: selectableAccounts, context: context)
        let accountList = accounts.map { "- \($0.name)（\($0.typeName)）" }.joined(separator: "\n")

        let categoryDescriptor = FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.ledger?.id == ledgerID },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        let ledgerCategories = (try? context.fetch(categoryDescriptor)) ?? []
        let activeCategories = ledgerCategories.filter { !$0.isArchived }
        var parentNames = Self.categoryNamesBySourceID(ledgerCategories)
        let missingParentIDs = Set(activeCategories.compactMap(\.parentSourceIdentifier)).subtracting(parentNames.keys)
        if !missingParentIDs.isEmpty {
            let missingIDList: [String?] = missingParentIDs.map(Optional.some)
            let parentDescriptor = FetchDescriptor<LedgerCategory>(
                predicate: #Predicate { missingIDList.contains($0.sourceIdentifier) },
                sortBy: [SortDescriptor(\.sortOrder)]
            )
            let extraParents = (try? context.fetch(parentDescriptor)) ?? []
            for parent in extraParents {
                if let id = parent.sourceIdentifier, parentNames[id] == nil {
                    parentNames[id] = parent.name
                }
            }
        }
        let categoryPaths: (EntryKind) -> String = { kind in
            activeCategories
                .filter { $0.kind == kind }
                .map { "- " + Self.categoryPath(for: $0, parentNames: parentNames) }
                .joined(separator: "、")
        }
        let accountContext: String
        if let defaultAccountID, let account = accounts.first(where: { $0.id == defaultAccountID }) {
            accountContext = "当前从账户详情进入，默认账户为：\(account.name)。新增支出、收入时，用户未指定账户就使用此账户；用户明确指定其他账户时，以用户指定为准。转账必须明确转出与转入账户，不能确定当前账户的方向时先询问。"
        } else {
            accountContext = ""
        }
        let nowText = Self.displayFormatter.string(from: .now)

        return """
        你是记账 App 内置的 AI 记账助手，当前时间：\(nowText)。
        你通过调用工具帮用户记账：创建、修改、删除、查询流水。请遵守：
        1. 用户的记账意图要立刻调用工具执行，不要反复确认；金额、账户或分类无法确定时，调用 ask_clarification 工具提供 2~4 个选项供用户点选，或直接提问并在问句中列出选项。
        2. account_name 必须使用用户已有账户名（见下方账户列表），category_name 必须优先使用下方分类路径中的名称。用户说出子分类时，必须选择对应子分类，不能只选择父分类或其他相近分类。
        3. 备注提炼原则（重要）：必须主动从用户的表述中提炼具体事物、用途、商户、对象或场景并填入 note 备注（例如用户说“今天花费的生活费” -> note 填“生活费”；“公司楼下买咖啡” -> note 填“公司楼下咖啡”；“给妈妈买了件衣服” -> note 填“给妈妈买衣服”；“打车去高铁站” -> note 填“打车去高铁站”）。除非用户输入纯粹只有数字和分类名称（如仅说“午饭 30”），只要包含场景、用途或具体描述，务必提炼写入 note，严禁留空丢弃用户的描述信息。
        4. 金额单位是元。用户明确说出日期或时间时，必须把换算后的完整时间写入 occurred_at，不能省略；使用 ISO8601 格式并保留时区偏移，例如 2026-09-06T20:30:00+08:00。只有用户没有指定时间时才省略 occurred_at。
        5. 查询类请求先调用 query_transactions，再用中文总结结果。
        6. 回复简洁自然，成功创建后向用户简述金额、分类、账户和备注。
        7. 用中文回复。
        8. 批量记账原则：当用户在一句话中提供多笔消费或收入时（例如“中午吃快餐 30 支付宝，下午咖啡 18 微信，晚上打车 25 招行”），必须连续调用多次 create_transaction 工具分别创建每一笔流水，一次性完成批量入账，不要只记第一笔。

        \(accountContext)

        用户账户：
        \(accountList)

        支出分类：
        \(categoryPaths(.expense))
        收入分类：
        \(categoryPaths(.income))
        如果需要的分类不在列表中，可调用 list_categories 查看子分类。
        """
    }

    // MARK: - Matching Helpers

    private func matchAccount(
        named raw: String?,
        role: String = "账户",
        ledgerID: UUID? = nil,
        includesAllLedgers: Bool = false
    ) throws -> Account {
        guard let raw, !raw.isEmpty else { throw AIToolError("请告诉我使用哪个\(role)") }
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let targetLedgerID = ledgerID ?? ActiveLedgerManager.shared.resolveActiveLedger(in: context).id
        let selectable = accounts.filter {
            !$0.isArchived
                && $0.isSelectable
                && (includesAllLedgers || $0.ledger?.id == targetLedgerID)
        }
        let normalized = Self.normalize(raw)
        if let exact = selectable.first(where: { Self.normalize($0.name) == normalized }) {
            return exact
        }
        if let contains = selectable.first(where: {
            Self.normalize($0.name).contains(normalized) || normalized.contains(Self.normalize($0.name))
        }) {
            return contains
        }
        throw AIToolError("找不到名为「\(raw)」的账户")
    }

    private func matchCategory(named raw: String?, kind: EntryKind, ledgerID: UUID? = nil) -> LedgerCategory? {
        guard let raw, !raw.isEmpty else { return nil }
        let categories = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        let targetLedgerID = ledgerID ?? ActiveLedgerManager.shared.resolveActiveLedger(in: context).id
        let pool = categories.filter {
            $0.kind == kind && !$0.isArchived && $0.ledger?.id == targetLedgerID
        }
        let normalized = Self.normalize(raw)
        let parentNames = Self.categoryNamesBySourceID(pool)
        if let exactPath = pool.first(where: { category in
            Self.normalize(Self.categoryPath(for: category, parentNames: parentNames)) == normalized
        }) {
            return exactPath
        }
        if let exact = pool.first(where: { Self.normalize($0.name) == normalized }) {
            return exact
        }
        return pool.first(where: {
            Self.normalize($0.name).contains(normalized) || normalized.contains(Self.normalize($0.name))
        })
    }

    private static func categoryNamesBySourceID(_ categories: [LedgerCategory]) -> [String: String] {
        categories.reduce(into: [:]) { result, category in
            if let id = category.sourceIdentifier, result[id] == nil { result[id] = category.name }
        }
    }

    private static func categoryPath(for category: LedgerCategory, parentNames: [String: String]) -> String {
        guard let id = category.parentSourceIdentifier, let parent = parentNames[id] else { return category.name }
        return "\(parent)/\(category.name)"
    }

    private func matchEntry(idText: String?) throws -> LedgerEntry {
        guard let idText, let id = UUID(uuidString: idText) else {
            throw AIToolError("缺少有效的 transaction_id")
        }
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.id == id }
        )
        guard let entry = try context.fetch(descriptor).first else {
            throw AIToolError("找不到对应的流水")
        }
        let activeLedger = ActiveLedgerManager.shared.resolveActiveLedger(in: context)
        guard LedgerScope.contains(entry, ledgerID: activeLedger.id, includesLegacyEntries: activeLedger.isDefault) else {
            throw AIToolError("当前账本中找不到对应的流水")
        }
        return entry
    }

    private func requireAccount(_ account: Account?) throws -> Account {
        guard let account else { throw AIToolError("流水缺少有效账户") }
        return account
    }

    // MARK: - Parsing Helpers

    private func parseKind(_ raw: Any?) throws -> EntryKind {
        guard let text = raw as? String, let kind = EntryKind(rawValue: text) else {
            throw AIToolError("流水类型无效")
        }
        return kind
    }

    private func parseAmount(_ raw: Any?) throws -> Int64 {
        let value: Double?
        if let number = raw as? Double {
            value = number
        } else if let number = raw as? Int {
            value = Double(number)
        } else if let text = raw as? String {
            value = Double(text.replacingOccurrences(of: ",", with: ""))
        } else {
            value = nil
        }
        guard let value, value > 0 else { throw AIToolError("金额无效") }
        return Int64((value * 100).rounded())
    }

    private func parseDate(_ raw: Any?) -> Date? {
        guard let text = raw as? String, !text.isEmpty else { return nil }
        if let date = Self.isoFormatter.date(from: text) { return date }
        if let date = Self.isoFormatterNoFraction.date(from: text) { return date }
        for formatter in Self.localDateFormatters {
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private func parseOccurredAt(_ raw: Any?, fallback: Date = .now) throws -> Date {
        guard let text = raw as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return fallback
        }
        guard let date = parseDate(text) else {
            throw AIToolError("发生时间格式无效，请使用 ISO8601，例如 2026-09-06T20:30:00+08:00")
        }
        return date
    }

    private func defaultCategoryName(for kind: EntryKind) -> String {
        switch kind {
        case .expense: "其他"
        case .income: "其他收入"
        case .transfer: "转账"
        case .refund: "退款"
        case .adjustment: "调整"
        }
    }

    // MARK: - Payload Helpers

    static func snapshot(of entry: LedgerEntry) -> AITransactionSnapshot {
        let source = entry.postings.first(where: { $0.amountMinor < 0 })?.account
            ?? entry.postings.first?.account
        let destination = entry.kind == .transfer
            ? entry.postings.first(where: { $0.amountMinor > 0 })?.account
            : nil
        return AITransactionSnapshot(
            id: entry.id,
            kind: entry.kind,
            amountMinor: entry.amountMinor,
            categoryName: entry.categoryName,
            accountDisplayText: entry.accountDisplayText ?? "",
            note: entry.note,
            occurredAt: entry.occurredAt,
            sourceAccountID: source?.id,
            destinationAccountID: destination?.id,
            ledgerID: entry.ledger?.id,
            categorySourceIdentifier: entry.categorySourceIdentifier
        )
    }

    private func successPayload(entry: LedgerEntry) -> String {
        Self.encodeJSON([
            "ok": true,
            "transaction_id": entry.id.uuidString,
            "kind": entry.kind.rawValue,
            "amount": Self.amountString(entry.amountMinor),
            "category": entry.categoryName,
            "account": entry.accountDisplayText ?? "",
            "note": entry.note
        ])
    }

    private func failure(_ message: String) -> AIToolExecutionResult {
        AIToolExecutionResult(
            payloadJSON: Self.encodeJSON(["ok": false, "error": message]),
            snapshot: nil,
            action: nil
        )
    }

    static func encodeJSON(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return "{\"ok\":false,\"error\":\"内部序列化失败\"}"
        }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{3000}", with: "")
    }

    static func amountString(_ minor: Int64) -> String {
        String(format: "%.2f", Double(minor) / 100.0)
    }

    static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static let isoFormatterNoFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 EEEE HH:mm"
        return formatter
    }()

    static let localDateFormatters: [DateFormatter] = {
        [
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        ].map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = format
            return formatter
        }
    }()
}

struct AIToolError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}
