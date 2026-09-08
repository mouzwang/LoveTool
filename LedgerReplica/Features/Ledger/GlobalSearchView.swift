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

    private struct MonthSection: Identifiable {
        let monthStart: Date
        let title: String
        let entries: [LedgerEntry]
        var id: Date { monthStart }

        var expenseMinor: Int64 {
            entries.filter { $0.kind == .expense }.map(\.amountMinor).reduce(0, +)
        }
        var incomeMinor: Int64 {
            entries.filter { $0.kind == .income || $0.kind == .refund }.map(\.amountMinor).reduce(0, +)
        }
    }

    private var filteredEntries: [LedgerEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }

        return allEntries.filter { entry in
            if let targetKind = selectedFilter.kind, entry.kind != targetKind {
                return false
            }
            if entry.categoryName.localizedCaseInsensitiveContains(query) { return true }
            if entry.note.localizedCaseInsensitiveContains(query) { return true }
            if let account = entry.accountDisplayText, account.localizedCaseInsensitiveContains(query) { return true }
            if entry.postings.contains(where: { $0.account?.name.localizedCaseInsensitiveContains(query) == true }) { return true }
            if let ledgerName = entry.ledger?.name, ledgerName.localizedCaseInsensitiveContains(query) { return true }
            let formatted = MoneyValue.formatted(entry.amountMinor)
            if formatted.contains(query) { return true }
            let raw = String(Double(entry.amountMinor) / 100.0)
            if raw.contains(query) { return true }
            return false
        }
    }

    private var monthSections: [MonthSection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredEntries) { entry in
            calendar.dateInterval(of: .month, for: entry.occurredAt)?.start ?? entry.occurredAt
        }
        return grouped.map { (start, entries) in
            let sorted = entries.sorted { $0.occurredAt > $1.occurredAt }
            let title = start.formatted(.dateTime.year().month())
            return MonthSection(monthStart: start, title: title, entries: sorted)
        }
        .sorted { $0.monthStart > $1.monthStart }
    }

    private var totalExpense: Int64 {
        filteredEntries.filter { $0.kind == .expense }.map(\.amountMinor).reduce(0, +)
    }

    private var totalIncome: Int64 {
        filteredEntries.filter { $0.kind == .income || $0.kind == .refund }.map(\.amountMinor).reduce(0, +)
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
                                Button(action: { searchText = "" }) {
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
                                Button(action: { selectedFilter = filter }) {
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
                        if searchText.isEmpty {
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
                        } else if filteredEntries.isEmpty {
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
                                Text("找到 \(filteredEntries.count) 笔账单 (跨 \(monthSections.count) 个月份)")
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
        }
    }
}
