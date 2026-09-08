import SwiftData
import SwiftUI

enum GlobalSearchKindFilter: String, CaseIterable, Identifiable {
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

private struct SearchIndexItem: Identifiable {
    let id: UUID
    let entry: LedgerEntry
    let occurredAt: Date
    let monthStart: Date
    let monthTitle: String
    let kind: EntryKind
    let amountMinor: Int64
    let searchableText: String
}

struct GlobalSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(
        filter: #Predicate<LedgerEntry> { entry in
            entry.statusRaw == "confirmed"
        },
        sort: [SortDescriptor(\LedgerEntry.occurredAt, order: .reverse)]
    ) private var allEntries: [LedgerEntry]

    @State private var searchText = ""
    @State private var selectedFilter: GlobalSearchKindFilter = .all
    @State private var selectedEntry: LedgerEntry?
    @FocusState private var isSearchFocused: Bool

    // Precomputed in-memory search index
    @State private var searchIndex: [SearchIndexItem] = []

    // Decoupled search results state
    @State private var monthSections: [MonthSection] = []
    @State private var totalMatchCount: Int = 0
    @State private var totalExpense: Int64 = 0
    @State private var totalIncome: Int64 = 0
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    struct MonthSection: Identifiable {
        let monthStart: Date
        let title: String
        let entries: [LedgerEntry]
        var id: Date { monthStart }
        let expenseMinor: Int64
        let incomeMinor: Int64
    }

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

                                        ForEach(section.entries) { entry in
                                            Button(action: { selectedEntry = entry }) {
                                                TransactionRow(entry: entry, showsLedger: true)
                                            }
                                            .buttonStyle(.plain)

                                            if entry.id != section.entries.last?.id {
                                                Divider().padding(.leading, 54)
                                            }
                                        }
                                    }
                                    .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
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
        .onAppear {
            isSearchFocused = true
            buildIndex()
        }
        .onChange(of: allEntries.count) { _, _ in
            buildIndex()
        }
        .onChange(of: searchText) { _, _ in
            performSearch(immediate: false)
        }
    }

    private func buildIndex() {
        guard !allEntries.isEmpty else { return }
        let calendar = Calendar.current
        var items: [SearchIndexItem] = []
        items.reserveCapacity(allEntries.count)

        var monthTitleCache: [Date: String] = [:]

        for entry in allEntries {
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

            let account = entry.accountDisplayText ?? ""
            let ledgerName = entry.ledger?.name ?? ""
            let amountYuan = String(Double(entry.amountMinor) / 100.0)
            let amountInt = String(entry.amountMinor / 100)

            let combined = "\(entry.categoryName) \(entry.note) \(account) \(ledgerName) \(amountYuan) \(amountInt)".lowercased()

            items.append(SearchIndexItem(
                id: entry.id,
                entry: entry,
                occurredAt: date,
                monthStart: monthStart,
                monthTitle: monthTitle,
                kind: entry.kind,
                amountMinor: entry.amountMinor,
                searchableText: combined
            ))
        }
        self.searchIndex = items
    }

    private func performSearch(immediate: Bool) {
        searchTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filter = selectedFilter

        if query.isEmpty {
            monthSections = []
            totalMatchCount = 0
            totalExpense = 0
            totalIncome = 0
            return
        }

        let indexSnapshot = searchIndex
        guard !indexSnapshot.isEmpty else { return }

        searchTask = Task {
            if !immediate {
                // Debounce 50ms for buttery smooth typing
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            guard !Task.isCancelled else { return }

            var matches: [SearchIndexItem] = []
            var expenseSum: Int64 = 0
            var incomeSum: Int64 = 0

            for item in indexSnapshot {
                if Task.isCancelled { return }
                if let targetKind = filter.kind, item.kind != targetKind {
                    continue
                }
                if item.searchableText.contains(query) {
                    matches.append(item)
                    if item.kind == .expense {
                        expenseSum += item.amountMinor
                    } else if item.kind == .income || item.kind == .refund {
                        incomeSum += item.amountMinor
                    }
                }
            }

            guard !Task.isCancelled else { return }

            // Group into month sections (limit displayed results to first 200 for silky scrolling)
            var monthBuckets: [Date: (title: String, entries: [LedgerEntry], expense: Int64, income: Int64)] = [:]
            let displayMatches = matches.prefix(200)

            for item in displayMatches {
                if var bucket = monthBuckets[item.monthStart] {
                    bucket.entries.append(item.entry)
                    if item.kind == .expense { bucket.expense += item.amountMinor }
                    else if item.kind == .income || item.kind == .refund { bucket.income += item.amountMinor }
                    monthBuckets[item.monthStart] = bucket
                } else {
                    let exp = (item.kind == .expense) ? item.amountMinor : 0
                    let inc = (item.kind == .income || item.kind == .refund) ? item.amountMinor : 0
                    monthBuckets[item.monthStart] = (item.monthTitle, [item.entry], exp, inc)
                }
            }

            let sortedSections = monthBuckets
                .map { MonthSection(monthStart: $0.key, title: $0.value.title, entries: $0.value.entries, expenseMinor: $0.value.expense, incomeMinor: $0.value.income) }
                .sorted { $0.monthStart > $1.monthStart }

            await MainActor.run {
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    self.monthSections = sortedSections
                    self.totalMatchCount = matches.count
                    self.totalExpense = expenseSum
                    self.totalIncome = incomeSum
                }
            }
        }
    }
}
