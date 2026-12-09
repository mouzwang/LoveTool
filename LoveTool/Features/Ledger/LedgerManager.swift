import Foundation
import SwiftData
import SwiftUI

/// 负责为新账本初始化开箱即用的标准分类体系
@MainActor
enum LedgerCategorySeeder {
    static func seedDefaultCategories(for ledger: Ledger, in context: ModelContext) {
        let isDefaultLedger = ledger.sourceIdentifier == "lovetool:default" || ledger.name == "默认账本"
        let ledgerSuffix = isDefaultLedger ? "" : ":\(ledger.id.uuidString.prefix(8))"

        let expenseCategories = [
            ("default:expense:food", "餐饮", "fork.knife", "27C76F"),
            ("default:expense:shopping", "购物", "bag", "27C76F"),
            ("default:expense:clothing", "服饰", "tshirt", "27C76F"),
            ("default:expense:daily", "日用", "cart", "27C76F"),
            ("default:expense:digital", "数码", "iphone", "27C76F"),
            ("default:expense:housing", "住房", "house", "27C76F"),
            ("default:expense:transport", "交通", "car", "27C76F"),
            ("default:expense:entertainment", "娱乐", "gamecontroller", "27C76F"),
            ("default:expense:medical", "医疗", "cross.case", "27C76F"),
            ("default:expense:travel", "旅行", "airplane", "27C76F")
        ]
        let incomeCategories = [
            ("default:income:salary", "工资", "banknote", "F66052"),
            ("default:income:bonus", "奖金", "gift", "F66052"),
            ("default:income:part-time", "兼职", "briefcase", "F66052"),
            ("default:income:investment", "投资", "chart.line.uptrend.xyaxis", "F66052"),
            ("default:income:other", "其他收入", "plus.circle", "F66052")
        ]

        for (index, item) in expenseCategories.enumerated() {
            context.insert(
                LedgerCategory(
                    sourceIdentifier: "\(item.0)\(ledgerSuffix)",
                    name: item.1,
                    kind: .expense,
                    systemSymbol: item.2,
                    colorHex: item.3,
                    sortOrder: index,
                    ledger: ledger
                )
            )
        }

        for (index, item) in incomeCategories.enumerated() {
            context.insert(
                LedgerCategory(
                    sourceIdentifier: "\(item.0)\(ledgerSuffix)",
                    name: item.1,
                    kind: .income,
                    systemSymbol: item.2,
                    colorHex: item.3,
                    sortOrder: index,
                    ledger: ledger
                )
            )
        }

        for (index, name) in ["三餐", "零食", "水果", "蔬菜"].enumerated() {
            let parentID = "default:expense:food\(ledgerSuffix)"
            context.insert(
                LedgerCategory(
                    sourceIdentifier: "default:expense:food:\(index)\(ledgerSuffix)",
                    parentSourceIdentifier: parentID,
                    sourceLevel: 1,
                    name: name,
                    kind: .expense,
                    systemSymbol: "fork.knife",
                    colorHex: "27C76F",
                    sortOrder: index,
                    ledger: ledger
                )
            )
        }
    }
}

/// 账本创建来源模式
enum LedgerSourceMode: String, CaseIterable, Identifiable {
    case standard = "standard"
    case clone = "clone"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: return "全新标准体系"
        case .clone: return "从已有账本复制"
        }
    }
}

/// 复制已有账本的数据范围
enum LedgerCloneScope: String, CaseIterable, Identifiable {
    case structureOnly = "structure"
    case fullData = "full"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .structureOnly: return "仅复制结构（分类与账户）"
        case .fullData: return "全量数据复制（含全部流水）"
        }
    }

    var subtitle: String {
        switch self {
        case .structureOnly: return "继承分类树与资产账户，历史流水清零，适合新阶段记账"
        case .fullData: return "完整克隆全部历史流水、账户余额与分类，作为独立副本"
        }
    }
}

/// 全局活跃账本管理器
@Observable
@MainActor
final class ActiveLedgerManager {
    static let shared = ActiveLedgerManager()

    private let storageKey = "lovetool.active-ledger-id"

    private struct CachedLedger {
        let id: UUID
        let ledger: Ledger
        weak var context: ModelContext?
    }

    @ObservationIgnored private var cachedLedger: CachedLedger?
    @ObservationIgnored private let startupLedger = Ledger(sourceIdentifier: "lovetool:default", name: "默认账本", currencyCode: "CNY")

    var activeLedgerID: UUID? {
        didSet {
            guard activeLedgerID != oldValue else { return }
            if cachedLedger?.id != activeLedgerID {
                cachedLedger = nil
            }
            if let id = activeLedgerID {
                UserDefaults.standard.set(id.uuidString, forKey: storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
        }
    }

    init() {
        if let raw = UserDefaults.standard.string(forKey: storageKey), let uuid = UUID(uuidString: raw) {
            self.activeLedgerID = uuid
        }
    }

    /// 清空缓存（当账本状态被外部变更时调用）
    func invalidateCache() {
        cachedLedger = nil
    }

    /// 解析或兜底获取当前活跃账本
    func resolveActiveLedger(in context: ModelContext) -> Ledger {
        if let ledger = selectedLedger(in: context) {
            switchTo(ledger: ledger)
            return ledger
        }

        // 兜底创建默认账本
        let defaultLedger = Ledger(
            sourceIdentifier: "lovetool:default",
            name: "默认账本",
            currencyCode: "CNY"
        )
        context.insert(defaultLedger)
        LedgerCategorySeeder.seedDefaultCategories(for: defaultLedger, in: context)
        try? context.save()
        switchTo(ledger: defaultLedger)
        return defaultLedger
    }

    func switchTo(ledger: Ledger) {
        self.cachedLedger = CachedLedger(id: ledger.id, ledger: ledger, context: ledger.modelContext)
        self.activeLedgerID = ledger.id
    }

    @discardableResult
    func createLedger(
        name: String,
        currencyCode: String = "CNY",
        sourceMode: LedgerSourceMode = .standard,
        sourceLedgerID: UUID? = nil,
        cloneScope: LedgerCloneScope = .structureOnly,
        in context: ModelContext,
        switchImmediately: Bool = true
    ) -> Ledger {
        var descriptor = FetchDescriptor<Ledger>(sortBy: [SortDescriptor(\.sortOrder, order: .reverse)])
        descriptor.fetchLimit = 1
        let maxSortOrder = (try? context.fetch(descriptor))?.first?.sortOrder ?? 0

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "新建账本" : trimmedName

        let newLedger = Ledger(
            name: finalName,
            currencyCode: currencyCode,
            sortOrder: maxSortOrder + 1
        )
        context.insert(newLedger)

        if sourceMode == .clone, let sourceID = sourceLedgerID {
            let sourceLedger = (try? context.fetch(FetchDescriptor<Ledger>(predicate: #Predicate<Ledger> { $0.id == sourceID })))?.first
            if let sourceLedger {
                cloneLedgerData(from: sourceLedger, into: newLedger, scope: cloneScope, in: context)
            } else {
                LedgerCategorySeeder.seedDefaultCategories(for: newLedger, in: context)
            }
        } else {
            LedgerCategorySeeder.seedDefaultCategories(for: newLedger, in: context)
        }

        try? context.save()

        if switchImmediately {
            switchTo(ledger: newLedger)
        }

        return newLedger
    }

    private func cloneLedgerData(
        from sourceLedger: Ledger,
        into targetLedger: Ledger,
        scope: LedgerCloneScope,
        in context: ModelContext
    ) {
        // 1. 克隆分类体系 (LedgerCategory)
        let sourceID = sourceLedger.id
        let includesLegacy = sourceLedger.isDefault
        let categoryDescriptor = FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.ledger?.id == sourceID || (includesLegacy && $0.ledger == nil) },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        let sourceCategories = (try? context.fetch(categoryDescriptor)) ?? []

        var categorySourceIDMap: [String: String] = [:]
        let ledgerPrefix = ":\(targetLedger.id.uuidString.prefix(8))"

        // 先克隆根分类 (sourceLevel == 0 或 parentSourceIdentifier == nil)
        let roots = sourceCategories.filter { $0.parentSourceIdentifier == nil || $0.sourceLevel == 0 }
        for oldCat in roots {
            let newSourceID = (oldCat.sourceIdentifier ?? "cat_\(UUID().uuidString.prefix(8))") + ledgerPrefix
            if let oldID = oldCat.sourceIdentifier {
                categorySourceIDMap[oldID] = newSourceID
            }
            let newCat = LedgerCategory(
                sourceIdentifier: newSourceID,
                parentSourceIdentifier: nil,
                sourceType: oldCat.sourceType,
                sourceLevel: 0,
                name: oldCat.name,
                kind: oldCat.kind,
                systemSymbol: oldCat.systemSymbol,
                colorHex: oldCat.colorHex,
                sortOrder: oldCat.sortOrder,
                isArchived: oldCat.isArchived,
                ledger: targetLedger
            )
            context.insert(newCat)
        }

        // 再克隆子分类
        let children = sourceCategories.filter { $0.parentSourceIdentifier != nil && $0.sourceLevel > 0 }
        for oldCat in children {
            let mappedParent = oldCat.parentSourceIdentifier.flatMap { categorySourceIDMap[$0] }
                ?? (oldCat.parentSourceIdentifier.map { $0 + ledgerPrefix })
            let newSourceID = (oldCat.sourceIdentifier ?? "cat_\(UUID().uuidString.prefix(8))") + ledgerPrefix
            if let oldID = oldCat.sourceIdentifier {
                categorySourceIDMap[oldID] = newSourceID
            }
            let newCat = LedgerCategory(
                sourceIdentifier: newSourceID,
                parentSourceIdentifier: mappedParent,
                sourceType: oldCat.sourceType,
                sourceLevel: oldCat.sourceLevel,
                name: oldCat.name,
                kind: oldCat.kind,
                systemSymbol: oldCat.systemSymbol,
                colorHex: oldCat.colorHex,
                sortOrder: oldCat.sortOrder,
                isArchived: oldCat.isArchived,
                ledger: targetLedger
            )
            context.insert(newCat)
        }

        // 2. 克隆资产账户 (Account)
        let accountDescriptor = FetchDescriptor<Account>(
            predicate: #Predicate { $0.ledger?.id == sourceID || (includesLegacy && $0.ledger == nil) },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        let sourceAccounts = (try? context.fetch(accountDescriptor)) ?? []

        var accountMap: [UUID: Account] = [:]

        for oldAcc in sourceAccounts {
            let newAcc = Account(
                name: oldAcc.name,
                kind: oldAcc.kind,
                typeName: oldAcc.typeName,
                systemSymbol: oldAcc.systemSymbol,
                colorHex: oldAcc.colorHex,
                currencyCode: oldAcc.currencyCode,
                openingBalanceMinor: scope == .fullData ? oldAcc.openingBalanceMinor : 0,
                isArchived: oldAcc.isArchived,
                sortOrder: oldAcc.sortOrder,
                ledger: targetLedger
            )
            newAcc.note = oldAcc.note
            newAcc.isSelectable = oldAcc.isSelectable
            newAcc.includesInNetWorth = oldAcc.includesInNetWorth
            newAcc.group = oldAcc.group
            if scope == .fullData {
                newAcc.currentBalanceMinor = oldAcc.currentBalanceMinor
            } else {
                newAcc.currentBalanceMinor = 0
            }
            context.insert(newAcc)
            accountMap[oldAcc.id] = newAcc
        }

        // 3. 若为全量数据克隆，克隆全部流水 (LedgerEntry) 与分录 (Posting)
        if scope == .fullData {
            var entryDescriptor = FetchDescriptor<LedgerEntry>(
                predicate: LedgerScope.primaryLedgerPredicate(sourceID, includesLegacyEntries: includesLegacy),
                sortBy: [SortDescriptor(\.occurredAt)]
            )
            entryDescriptor.relationshipKeyPathsForPrefetching = [\.postings]
            let sourceEntries = (try? context.fetch(entryDescriptor)) ?? []

            for oldEntry in sourceEntries {
                let mappedCategorySourceID = oldEntry.categorySourceIdentifier.flatMap { categorySourceIDMap[$0] }
                    ?? oldEntry.categorySourceIdentifier

                let newEntry = LedgerEntry(
                    sourceStatus: oldEntry.sourceStatus,
                    sourceType: oldEntry.sourceType,
                    categorySourceIdentifier: mappedCategorySourceID,
                    tagSourceIdentifiersJSON: oldEntry.tagSourceIdentifiersJSON,
                    kind: oldEntry.kind,
                    status: oldEntry.status,
                    amountMinor: oldEntry.amountMinor,
                    originalAmountMinor: oldEntry.originalAmountMinor,
                    discountMinor: oldEntry.discountMinor,
                    currencyCode: oldEntry.currencyCode,
                    categoryName: oldEntry.categoryName,
                    accountDisplayText: oldEntry.accountDisplayText,
                    note: oldEntry.note,
                    occurredAt: oldEntry.occurredAt,
                    createdAt: oldEntry.createdAt,
                    updatedAt: oldEntry.updatedAt,
                    ledger: targetLedger
                )
                context.insert(newEntry)

                // 复制分录
                for oldPosting in oldEntry.postings {
                    let targetAccount = oldPosting.account.flatMap { accountMap[$0.id] }
                        ?? (oldPosting.accountIdentifier.flatMap { accountMap[$0] })

                    let newPosting = Posting(
                        amountMinor: oldPosting.amountMinor,
                        currencyCode: oldPosting.currencyCode,
                        createdAt: oldPosting.createdAt,
                        accountIdentifier: targetAccount?.id,
                        entryIdentifier: newEntry.id,
                        entryStatusRaw: oldPosting.entryStatusRaw,
                        entryKindRaw: oldPosting.entryKindRaw,
                        entryCategoryName: oldPosting.entryCategoryName,
                        occurredAt: oldPosting.occurredAt,
                        account: targetAccount,
                        entry: newEntry
                    )
                    context.insert(newPosting)
                }

                // 复制交易元数据（标签、图片等）
                let meta = TransactionMetadataStore.load(for: oldEntry)
                if !meta.tags.isEmpty || meta.feeMinor != nil || meta.discountMinor != nil || !meta.imagePaths.isEmpty {
                    _ = try? TransactionMetadataStore.save(meta, for: newEntry.id)
                }
            }
        }
    }

    func rename(ledger: Ledger, newName: String, in context: ModelContext) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ledger.name = trimmed
        ledger.updatedAt = .now
        if cachedLedger?.id == ledger.id {
            cachedLedger = CachedLedger(id: ledger.id, ledger: ledger, context: context)
        }
        try? context.save()
    }

    func archive(ledger: Ledger, in context: ModelContext) {
        ledger.isArchived = true
        ledger.updatedAt = .now
        if cachedLedger?.id == ledger.id {
            cachedLedger = nil
        }

        if activeLedgerID == ledger.id {
            // 自动回退到其他未归档账本
            _ = resolveActiveLedger(in: context)
        }

        try? context.save()
    }

    func unarchive(ledger: Ledger, in context: ModelContext) {
        ledger.isArchived = false
        ledger.updatedAt = .now
        try? context.save()
    }

    func delete(ledger: Ledger, in context: ModelContext) throws {
        let transfer = EntryKind.transfer.rawValue
        let entries = try context.fetch(FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.kindRaw == transfer }))
        let linkedCrossLedgerTransfers = entries.filter {
            LedgerScope.isCrossLedgerTransfer($0) && LedgerScope.contains($0, ledgerID: ledger.id)
        }
        guard linkedCrossLedgerTransfers.isEmpty else {
            throw LedgerDeletionError.hasCrossLedgerTransfers(linkedCrossLedgerTransfers.count)
        }

        if cachedLedger?.id == ledger.id {
            cachedLedger = nil
        }
        // 若删除的是当前账本，提前切换
        if activeLedgerID == ledger.id {
            let descriptor = FetchDescriptor<Ledger>(
                predicate: #Predicate<Ledger> { !$0.isArchived },
                sortBy: [SortDescriptor(\.sortOrder)]
            )
            let remaining = (try? context.fetch(descriptor))?.filter { $0.id != ledger.id } ?? []
            if let next = remaining.first {
                switchTo(ledger: next)
            } else {
                let allDescriptor = FetchDescriptor<Ledger>(sortBy: [SortDescriptor(\.sortOrder)])
                let allRemaining = (try? context.fetch(allDescriptor))?.filter { $0.id != ledger.id } ?? []
                if let nextArchived = allRemaining.first {
                    nextArchived.isArchived = false
                    switchTo(ledger: nextArchived)
                } else {
                    activeLedgerID = nil
                    _ = resolveActiveLedger(in: context)
                }
            }
        }

        context.delete(ledger)
        try? context.save()
    }

    private func selectedLedger(in context: ModelContext) -> Ledger? {
        let requestedID = activeLedgerID
        if let cachedLedger, cachedLedger.context === context, cachedLedger.id == requestedID,
           !cachedLedger.ledger.isDeleted, !cachedLedger.ledger.isArchived {
            return cachedLedger.ledger
        }
        if let id = requestedID {
            var requested = FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == id && !$0.isArchived })
            requested.fetchLimit = 1
            if let match = try? context.fetch(requested).first, !match.isArchived { return match }
        }
        var first = FetchDescriptor<Ledger>(
            predicate: #Predicate { !$0.isArchived },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        if !context.hasChanges { first.fetchLimit = 1 }
        return try? context.fetch(first).first { !$0.isArchived }
    }

    func activeLedger(in context: ModelContext) -> Ledger {
        resolveActiveLedger(in: context)
    }

    /// A view may render while the asynchronous startup is still creating the default ledger.
    func displayedLedger(in context: ModelContext) -> Ledger {
        selectedLedger(in: context) ?? startupLedger
    }
}

enum LedgerDeletionError: LocalizedError, Equatable {
    case hasCrossLedgerTransfers(Int)

    var errorDescription: String? {
        switch self {
        case .hasCrossLedgerTransfers(let count):
            "该账本仍关联 \(count) 笔跨账本转账。为保护另一账本的流水和余额，请先保留或归档此账本。"
        }
    }
}

extension Ledger {
    var isDefault: Bool {
        sourceIdentifier == "lovetool:default" || name == "默认账本"
    }
}
