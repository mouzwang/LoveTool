import SwiftData
import SwiftUI

enum GlobalSearchKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case expense = "支出"
    case income = "收入"
    case transfer = "转账"
    case refund = "退款"

    var id: String { rawValue }

    var kind: EntryKind? {
        switch self {
        case .all: return nil
        case .expense: return .expense
        case .income: return .income
        case .transfer: return .transfer
        case .refund: return .refund
        }
    }
}

struct SearchEntrySnapshot: Identifiable, Sendable {
    let id: UUID
    let occurredAt: Date
    let monthStart: Date
    let monthTitle: String
    let kind: EntryKind
    let amountMinor: Int64
    let originalAmountMinor: Int64?
    let discountMinor: Int64?
    let categoryName: String
    let accountDisplayText: String
    let note: String
    let ledgerName: String?
    let iconAsset: String?
    let iconSymbol: String
    let timeText: String
    let amountFormattedText: String
    let originalAmountFormattedText: String?

    // Pre-calculated tokens for fast searching
    let noteLower: String
    let categoryNameLower: String
    let accountDisplayTextLower: String
    let ledgerNameLower: String?
    let amountWholeYuan: Int64
    let amountExactString: String
}

struct SearchMonthSection: Identifiable, Sendable {
    let id: Date
    let monthStart: Date
    let title: String
    let items: [SearchEntrySnapshot]
    let expenseMinor: Int64
    let incomeMinor: Int64
}

struct SearchResultSet: Sendable {
    let sections: [SearchMonthSection]
    let totalCount: Int
    let totalExpense: Int64
    let totalIncome: Int64
}

actor GlobalSearchEngine {
    static let shared = GlobalSearchEngine()

    private var snapshots: [SearchEntrySnapshot] = []
    private var isIndexed = false
    private var indexBuild: Task<Void, Never>?
    private var indexGeneration = 0

    func invalidate() {
        isIndexed = false
        indexGeneration &+= 1
    }

    func buildIndexIfNeeded(container: ModelContainer) async {
        while !isIndexed {
            if let indexBuild {
                await indexBuild.value
                continue
            }
            let generation = indexGeneration
            let build = Task {
                let items = await Self.buildSnapshots(container: container)
                if generation == indexGeneration {
                    snapshots = items
                    isIndexed = true
                }
                indexBuild = nil
            }
            indexBuild = build
            await build.value
        }
    }

    private static func buildSnapshots(container: ModelContainer) async -> [SearchEntrySnapshot] {
        await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            context.autosaveEnabled = false

            // 1. Fetch ledgers once to map id -> name without faulting
            let ledgers = (try? context.fetch(FetchDescriptor<Ledger>())) ?? []
            let ledgerMap = Dictionary(uniqueKeysWithValues: ledgers.map { ($0.id, $0.name) })

            // 2. Fetch categories once to resolve icons without faulting
            let categories = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
            var categoryIconMap: [String: (asset: String?, symbol: String)] = [:]
            for cat in categories {
                let icon = CategorySymbolResolver.icon(
                    for: cat.name,
                    parentName: nil,
                    sourceIdentifier: cat.sourceIdentifier,
                    storedSymbol: cat.systemSymbol,
                    kind: cat.kind
                )
                categoryIconMap["\(cat.kindRaw):\(cat.name)"] = (icon.assetName, icon.systemSymbol)
                if let src = cat.sourceIdentifier {
                    categoryIconMap["id:\(src)"] = (icon.assetName, icon.systemSymbol)
                }
            }

            // 3. Fetch all confirmed entries
            let descriptor = FetchDescriptor<LedgerEntry>(
                predicate: #Predicate<LedgerEntry> { entry in
                    entry.statusRaw == "confirmed"
                },
                sortBy: [SortDescriptor(\LedgerEntry.occurredAt, order: .reverse)]
            )

            let entries = (try? context.fetch(descriptor)) ?? []
            let calendar = Calendar.current
            var items: [SearchEntrySnapshot] = []
            items.reserveCapacity(entries.count)

            var monthTitleCache: [Date: String] = [:]

            for entry in entries {
                let date = entry.occurredAt
                let monthStart = calendar.dateInterval(of: .month, for: date)?.start ?? date
                let monthTitle: String
                if let cached = monthTitleCache[monthStart] {
                    monthTitle = cached
                } else {
                    let formatted = monthStart.formatted(.dateTime.year().month())
                    monthTitleCache[monthStart] = formatted
                    monthTitle = formatted
                }

                let ledgerName = entry.ledger.flatMap { ledgerMap[$0.id] }
                let icon = categoryIconMap["\(entry.kindRaw):\(entry.categoryName)"]
                    ?? (entry.categorySourceIdentifier.flatMap { categoryIconMap["id:\($0)"] })
                    ?? {
                        let res = CategorySymbolResolver.icon(
                            for: entry.categoryName,
                            parentName: nil,
                            sourceIdentifier: entry.categorySourceIdentifier,
                            storedSymbol: "",
                            kind: entry.kind
                        )
                        return (res.assetName, res.systemSymbol)
                    }()

                let accountText = entry.accountDisplayText ?? ""
                let amountWhole = entry.amountMinor / 100
                let remainder = abs(entry.amountMinor % 100)
                let exactStr: String
                if remainder == 0 {
                    exactStr = "\(amountWhole)"
                } else if remainder % 10 == 0 {
                    exactStr = String(format: "%lld.%lld", amountWhole, remainder / 10)
                } else {
                    exactStr = String(format: "%lld.%02lld", amountWhole, remainder)
                }

                let sign = (entry.kind == .expense) ? "-" : ((entry.kind == .income || entry.kind == .refund) ? "+" : "")
                let amountText = "\(sign)\(MoneyValue.formatted(entry.amountMinor))"
                let origText: String?
                if let orig = entry.originalAmountMinor, orig > entry.amountMinor {
                    origText = MoneyValue.formatted(orig)
                } else {
                    origText = nil
                }

                items.append(SearchEntrySnapshot(
                    id: entry.id,
                    occurredAt: date,
                    monthStart: monthStart,
                    monthTitle: monthTitle,
                    kind: entry.kind,
                    amountMinor: entry.amountMinor,
                    originalAmountMinor: entry.originalAmountMinor,
                    discountMinor: entry.discountMinor,
                    categoryName: entry.categoryName,
                    accountDisplayText: accountText,
                    note: entry.note,
                    ledgerName: ledgerName,
                    iconAsset: icon.asset,
                    iconSymbol: icon.symbol,
                    timeText: date.formatted(date: .omitted, time: .shortened),
                    amountFormattedText: amountText,
                    originalAmountFormattedText: origText,
                    noteLower: entry.note.lowercased(),
                    categoryNameLower: entry.categoryName.lowercased(),
                    accountDisplayTextLower: accountText.lowercased(),
                    ledgerNameLower: ledgerName?.lowercased(),
                    amountWholeYuan: amountWhole,
                    amountExactString: exactStr
                ))
            }

            return items
        }.value
    }

    func searchAfterIndexing(
        query: String, filter: GlobalSearchKindFilter, container: ModelContainer, limit: Int = 50
    ) async -> SearchResultSet {
        await buildIndexIfNeeded(container: container)
        return search(query: query, filter: filter, limit: limit)
    }

    func search(query rawQuery: String, filter: GlobalSearchKindFilter, limit: Int = 50) -> SearchResultSet {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            return SearchResultSet(sections: [], totalCount: 0, totalExpense: 0, totalIncome: 0)
        }

        let queryDouble = Double(query)
        let queryInt = Int64(query)
        let queryMinor: Int64? = queryDouble.map { Int64(round($0 * 100)) }

        var matches: [SearchEntrySnapshot] = []
        var totalCount = 0
        var totalExpense: Int64 = 0
        var totalIncome: Int64 = 0

        for item in snapshots {
            if let targetKind = filter.kind, item.kind != targetKind {
                continue
            }

            var isMatch = false
            if item.noteLower.contains(query)
                || item.categoryNameLower.contains(query)
                || item.accountDisplayTextLower.contains(query)
                || (item.ledgerNameLower?.contains(query) == true) {
                isMatch = true
            }

            if !isMatch {
                if let queryMinor, item.amountMinor == queryMinor {
                    isMatch = true
                } else if let queryInt, item.amountWholeYuan == queryInt {
                    isMatch = true
                } else if item.amountExactString == query {
                    isMatch = true
                }
            }

            if isMatch {
                totalCount += 1
                if item.kind == .expense {
                    totalExpense += item.amountMinor
                } else if item.kind == .income || item.kind == .refund {
                    totalIncome += item.amountMinor
                }
                if matches.count < limit {
                    matches.append(item)
                }
            }
        }

        var monthBuckets: [Date: (title: String, items: [SearchEntrySnapshot], expense: Int64, income: Int64)] = [:]
        var monthOrder: [Date] = []

        for item in matches {
            if var bucket = monthBuckets[item.monthStart] {
                bucket.items.append(item)
                if item.kind == .expense { bucket.expense += item.amountMinor }
                else if item.kind == .income || item.kind == .refund { bucket.income += item.amountMinor }
                monthBuckets[item.monthStart] = bucket
            } else {
                monthOrder.append(item.monthStart)
                let exp = (item.kind == .expense) ? item.amountMinor : 0
                let inc = (item.kind == .income || item.kind == .refund) ? item.amountMinor : 0
                monthBuckets[item.monthStart] = (item.monthTitle, [item], exp, inc)
            }
        }

        let sections = monthOrder.compactMap { date -> SearchMonthSection? in
            guard let bucket = monthBuckets[date] else { return nil }
            return SearchMonthSection(
                id: date,
                monthStart: date,
                title: bucket.title,
                items: bucket.items,
                expenseMinor: bucket.expense,
                incomeMinor: bucket.income
            )
        }

        return SearchResultSet(
            sections: sections,
            totalCount: totalCount,
            totalExpense: totalExpense,
            totalIncome: totalIncome
        )
    }
}

struct SearchResultRow: View {
    let item: SearchEntrySnapshot

    private var accountText: String {
        if let ledgerName = item.ledgerName, !ledgerName.isEmpty {
            if !item.accountDisplayText.isEmpty {
                return "\(ledgerName) · \(item.accountDisplayText)"
            }
            return ledgerName
        }
        return item.accountDisplayText.isEmpty ? "未关联账户" : item.accountDisplayText
    }

    var body: some View {
        HStack(alignment: .transactionSummaryCenter, spacing: 12) {
            Group {
                if item.kind == .expense || item.kind == .income {
                    CategoryIconView(
                        assetName: item.iconAsset,
                        systemSymbol: item.iconSymbol,
                        renderingMode: .template
                    )
                    .font(.system(size: 28))
                    .foregroundStyle(item.kind == .expense ? AppTheme.expense : AppTheme.income)
                } else {
                    TransactionKindIconView(kind: item.kind)
                }
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.categoryName.isEmpty ? item.kind.title : item.categoryName)
                        .font(.system(size: 16, weight: .semibold))
                    HStack(spacing: 4) {
                        Text(item.timeText)
                            .fixedSize()
                        if !item.note.isEmpty {
                            Text("· \(item.note)")
                                .lineLimit(1)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                .alignmentGuide(.transactionSummaryCenter) { $0[VerticalAlignment.center] }

                if let discount = item.discountMinor, discount > 0 {
                    Text("优惠 \(MoneyValue.formatted(discount))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: "A5A6A8"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color(hex: "F1F1F2"), in: RoundedRectangle(cornerRadius: 4))
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let original = item.originalAmountFormattedText {
                        Text(original)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Color(hex: "A5A6A8"))
                            .strikethrough(true, color: Color(hex: "A5A6A8"))
                    }
                    Text(item.amountFormattedText)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle((item.kind == .income || item.kind == .refund) ? AppTheme.income : .primary)
                }
                Text(accountText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct GlobalSearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var selectedFilter: GlobalSearchKindFilter = .all
    @State private var selectedEntry: LedgerEntry?
    @FocusState private var isSearchFocused: Bool

    // Search results state
    @State private var monthSections: [SearchMonthSection] = []
    @State private var totalMatchCount: Int = 0
    @State private var totalExpense: Int64 = 0
    @State private var totalIncome: Int64 = 0
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Top Search & Filter Header
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 15))
                                .foregroundStyle(Color(hex: "8D8D92"))
                            TextField("搜索所有账单、分类、备注、账户", text: $searchText)
                                .font(.system(size: 15))
                                .textFieldStyle(.plain)
                                .focused($isSearchFocused)
                                .autocorrectionDisabled()
                            if !searchText.isEmpty {
                                Button(action: {
                                    searchText = ""
                                    performSearch(immediate: true)
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(Color(hex: "8D8D92"))
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Button("取消") {
                            dismiss()
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AppTheme.blue)
                    }

                    // Filter chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(GlobalSearchKindFilter.allCases) { filter in
                                let isSelected = selectedFilter == filter
                                Button(action: {
                                    selectedFilter = filter
                                    performSearch(immediate: true)
                                }) {
                                    Text(filter.rawValue)
                                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 6)
                                        .background(
                                            isSelected ? AppTheme.blue : Color.white,
                                            in: Capsule()
                                        )
                                        .foregroundStyle(isSelected ? .white : AppTheme.secondaryText)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .background(AppTheme.canvas)

                Divider()

                // Content area
                ScrollView {
                    VStack(spacing: 14) {
                        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            // Initial state
                            VStack(spacing: 14) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 42))
                                    .foregroundStyle(Color(hex: "D5D5D7"))
                                Text("全局搜索")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text("跨账本 · 跨月份检索所有历史账单\n支持搜索分类、备注、账户、账本与金额")
                                    .font(.system(size: 13))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .multilineTextAlignment(.center)
                                    .lineSpacing(4)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                        } else if monthSections.isEmpty {
                            // Empty results
                            VStack(spacing: 14) {
                                Image(systemName: "tray")
                                    .font(.system(size: 42))
                                    .foregroundStyle(Color(hex: "D5D5D7"))
                                Text("未找到相关账单")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text("换个关键词或切换分类筛选试试")
                                    .font(.system(size: 13))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                        } else {
                            // Results Header
                            HStack {
                                Text("找到 \(totalMatchCount) 笔账单 (跨 \(monthSections.count) 个月份)")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(AppTheme.secondaryText)
                                Spacer()
                                Text("支 \(MoneyValue.formatted(totalExpense))  收 \(MoneyValue.formatted(totalIncome))")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .padding(.horizontal, 4)
                            .padding(.top, 4)

                            // Month Sections
                            LazyVStack(spacing: 14) {
                                ForEach(monthSections) { section in
                                    VStack(spacing: 0) {
                                        HStack {
                                            Text(section.title)
                                                .font(.system(size: 14, weight: .bold))
                                            Spacer()
                                            Text("支 \(MoneyValue.formatted(section.expenseMinor))  收 \(MoneyValue.formatted(section.incomeMinor))")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)

                                        Divider()

                                        ForEach(section.items) { item in
                                            Button(action: {
                                                openDetail(for: item.id)
                                            }) {
                                                SearchResultRow(item: item)
                                            }
                                            .buttonStyle(.plain)

                                            if item.id != section.items.last?.id {
                                                Divider().padding(.leading, 54)
                                            }
                                        }
                                    }
                                    .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                                }

                                if totalMatchCount > 50 {
                                    Text("已展示前 50 条结果，输入更详细关键词可缩小范围")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .padding(.top, 8)
                                        .padding(.bottom, 16)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 40)
                }
                .background(AppTheme.canvas)
            }
            .navigationTitle("全局搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $selectedEntry) { entry in
                TransactionDetailView(entry: entry)
            }
        }
        .task {
            isSearchFocused = true
            await GlobalSearchEngine.shared.buildIndexIfNeeded(container: modelContext.container)
            if !Task.isCancelled && !searchText.isEmpty { performSearch(immediate: true) }
        }
        .onChange(of: searchText) { _, _ in
            performSearch(immediate: false)
        }
    }

    private func openDetail(for id: UUID) {
        var descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate<LedgerEntry> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        if let entry = try? modelContext.fetch(descriptor).first {
            selectedEntry = entry
        }
    }

    private func performSearch(immediate: Bool) {
        searchTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = selectedFilter

        if query.isEmpty {
            monthSections = []
            totalMatchCount = 0
            totalExpense = 0
            totalIncome = 0
            isSearching = false
            return
        }

        isSearching = true
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 200_000_000) // 200ms debounce
            }
            guard !Task.isCancelled else { return }

            let resultSet = await GlobalSearchEngine.shared.searchAfterIndexing(
                query: query, filter: filter, container: modelContext.container
            )
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.monthSections = resultSet.sections
                self.totalMatchCount = resultSet.totalCount
                self.totalExpense = resultSet.totalExpense
                self.totalIncome = resultSet.totalIncome
                self.isSearching = false
            }
        }
    }
}
