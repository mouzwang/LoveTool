import SwiftData
import SwiftUI

private struct LedgerHomeScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct LedgerHomeView: View {
    @Environment(RowSwipeController.self) private var swipeController
    @State private var month = Date()
    @State private var path = NavigationPath()
    @State private var isSearchActive = false
    @State private var searchText = ""
    let onAdd: () -> Void
    let onNavigationDepthChanged: (Bool) -> Void
    var onScrollStateChanged: ((Bool) -> Void)? = nil

    @State private var isScrolling = false
    @State private var scrollTask: Task<Void, Never>? = nil
    @State private var lastScrollOffset: CGFloat = 0

    init(
        onAdd: @escaping () -> Void,
        onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in },
        onScrollStateChanged: ((Bool) -> Void)? = nil
    ) {
        self.onAdd = onAdd
        self.onNavigationDepthChanged = onNavigationDepthChanged
        self.onScrollStateChanged = onScrollStateChanged
    }

    private func markScrolling() {
        if !isScrolling {
            isScrolling = true
            onScrollStateChanged?(true)
        }
        scheduleRestore()
    }

    private func handleScroll(offset: CGFloat) {
        guard abs(offset - lastScrollOffset) > 1 else { return }
        lastScrollOffset = offset
        markScrolling()
    }

    private func scheduleRestore() {
        scrollTask?.cancel()
        scrollTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            isScrolling = false
            onScrollStateChanged?(false)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Button(action: {}) {
                            Image(systemName: "arrow.left.arrow.right")
                                .frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("切换账本")
                        .accessibilityIdentifier("ledger_switch_button")
                        Spacer()
                        HStack(spacing: 18) {
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isSearchActive.toggle()
                                    if !isSearchActive {
                                        searchText = ""
                                    }
                                }
                            }) {
                                Image(systemName: isSearchActive ? "magnifyingglass.circle.fill" : "magnifyingglass")
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel(isSearchActive ? "收起搜索" : "搜索当月流水")
                            .accessibilityIdentifier("ledger_search_button")

                            Button(action: {}) {
                                Image(systemName: "ellipsis.circle.fill")
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("更多选项")
                            .accessibilityIdentifier("ledger_more_button")
                        }
                    }
                    .frame(height: 28)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(AppTheme.blue)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: LedgerHomeScrollOffsetKey.self,
                                value: proxy.frame(in: .named("LedgerHomeScroll")).minY
                            )
                        }
                    )

                    if isSearchActive {
                        HStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Color(hex: "8D8D92"))
                                TextField("搜索当月备注、分类、金额、账户", text: $searchText)
                                    .font(.system(size: 14))
                                    .textFieldStyle(.plain)
                                    .autocorrectionDisabled()
                                if !searchText.isEmpty {
                                    Button(action: { searchText = "" }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(Color(hex: "8D8D92"))
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            Button("取消") {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isSearchActive = false
                                    searchText = ""
                                }
                            }
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.blue)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    HStack {
                        Text("默认账本")
                            .font(.system(size: 28, weight: .bold))
                            .accessibilityIdentifier("ledger_title")
                        Spacer()
                        NavigationLink {
                            SettingsView()
                                .onAppear { swipeController.closeAll() }
                        } label: {
                            Image(systemName: "person.circle")
                                .font(.system(size: 32))
                                .frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("设置")
                        .accessibilityIdentifier("ledger_avatar_button")
                    }
                    .frame(height: 38)

                    HStack(spacing: 10) {
                        Text(month, format: .dateTime.year().month())
                            .font(.system(size: 17, weight: .bold))
                        Button { moveMonth(-1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(hex: "C5C5C8"))
                                .frame(width: 26, height: 26)
                                .background(.white, in: Circle())
                        }
                            .accessibilityLabel("上一个月")
                        Button { moveMonth(1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(hex: "C5C5C8"))
                                .frame(width: 26, height: 26)
                                .background(.white, in: Circle())
                        }
                            .accessibilityLabel("下一个月")
                        Spacer()
                        NavigationLink("收支日历") {
                            CalendarPlaceholderView()
                                .onAppear { swipeController.closeAll() }
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.white, in: Capsule())
                    }

                    LedgerMonthContent(month: month, searchText: isSearchActive ? searchText : "", onNavigationDepthChanged: onNavigationDepthChanged)
                        .id(Calendar.current.dateInterval(of: .month, for: month)?.start)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 110)
            }
            .coordinateSpace(name: "LedgerHomeScroll")
            .onPreferenceChange(LedgerHomeScrollOffsetKey.self) { offset in
                handleScroll(offset: offset)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { _ in
                        markScrolling()
                    }
                    .onEnded { _ in
                        scheduleRestore()
                    }
            )
            .background(AppTheme.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: path) { _, newPath in
                onNavigationDepthChanged(!newPath.isEmpty)
            }
        }
    }

    private func moveMonth(_ value: Int) {
        month = Calendar.current.date(byAdding: .month, value: value, to: month) ?? month
    }
}

private struct LedgerMonthContent: View {
    @Environment(RowSwipeController.self) private var swipeController
    @Query private var entries: [LedgerEntry]
    let month: Date
    let searchText: String
    let onNavigationDepthChanged: (Bool) -> Void

    init(month: Date, searchText: String = "", onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }) {
        let interval = Calendar.current.dateInterval(of: .month, for: month)
        let start = interval?.start ?? month
        let end = interval?.end ?? month
        let confirmed = EntryStatus.confirmed.rawValue
        _entries = Query(
            filter: #Predicate<LedgerEntry> { entry in
                entry.statusRaw == confirmed && entry.occurredAt >= start && entry.occurredAt < end
            },
            sort: [SortDescriptor(\LedgerEntry.occurredAt, order: .reverse)]
        )
        self.month = month
        self.searchText = searchText
        self.onNavigationDepthChanged = onNavigationDepthChanged
    }

    private var filteredEntries: [LedgerEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return entries }
        return entries.filter { entry in
            if entry.categoryName.localizedCaseInsensitiveContains(query) { return true }
            if entry.note.localizedCaseInsensitiveContains(query) { return true }
            if let account = entry.accountDisplayText, account.localizedCaseInsensitiveContains(query) { return true }
            if entry.postings.contains(where: { $0.account?.name.localizedCaseInsensitiveContains(query) == true }) { return true }
            let raw = String(Double(entry.amountMinor) / 100.0)
            if raw.contains(query) { return true }
            let intPart = String(entry.amountMinor / 100)
            if intPart.contains(query) { return true }
            return false
        }
    }

    private var summary: LedgerMonthSummary {
        LedgerMath.monthSummary(entries: entries, containing: entries.first?.occurredAt ?? .now)
    }

    var body: some View {
        if !searchText.isEmpty {
            HStack {
                Text("\(month, format: .dateTime.month())搜索 · 找到 \(filteredEntries.count) 条")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
            }
            .padding(.horizontal, 4)

            if filteredEntries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36))
                        .foregroundStyle(Color(hex: "D5D5D7"))
                    Text("本月未找到包含“\(searchText)”的账单")
                        .font(.system(size: 15))
                        .foregroundStyle(Color(hex: "8D8D92"))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
            } else {
                TransactionRows(entries: filteredEntries, onNavigationDepthChanged: onNavigationDepthChanged)
            }
        } else {
            NavigationLink {
                TransactionListView(entries: entries.filter { $0.kind == .expense })
                    .onAppear { swipeController.closeAll() }
            } label: {
                SummaryCard(
                    title: "总支出",
                    value: MoneyValue.formatted(summary.expenseMinor),
                    firstFooter: "总收入 \(MoneyValue.formatted(summary.incomeMinor))",
                    secondFooter: "月结余 \(MoneyValue.formatted(summary.balanceMinor))",
                    showsPager: true
                )
            }
            .buttonStyle(.tactile)
            .accessibilityLabel("查看本月支出明细")

            if entries.isEmpty {
                Text("本月暂无数据")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: "D5D5D7"))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 84)
                    .accessibilityIdentifier("ledger-empty-state")
            } else {
                TransactionRows(entries: entries, onNavigationDepthChanged: onNavigationDepthChanged)
            }
        }
    }
}

private struct TransactionRows: View {
    @Environment(RowSwipeController.self) private var swipeController
    @State private var selectedEntry: LedgerEntry?
    let entries: [LedgerEntry]
    let onNavigationDepthChanged: (Bool) -> Void

    init(entries: [LedgerEntry], onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }) {
        self.entries = entries
        self.onNavigationDepthChanged = onNavigationDepthChanged
    }

    private var dayGroups: [(date: Date, entries: [LedgerEntry])] {
        let calendar = Calendar.current
        return Dictionary(grouping: entries) { calendar.startOfDay(for: $0.occurredAt) }
            .map { (date: $0.key, entries: $0.value.sorted { $0.occurredAt > $1.occurredAt }) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        LazyVStack(spacing: 12) {
            ForEach(dayGroups, id: \.date) { group in
                VStack(spacing: 0) {
                    HStack {
                        Text(group.date, format: .dateTime.month().day().weekday())
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        let summary = LedgerMath.daySummary(entries: group.entries)
                        Text("支 \(MoneyValue.formatted(summary.expenseMinor))  收 \(MoneyValue.formatted(summary.incomeMinor))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider()

                    ForEach(group.entries) { entry in
                        SwipeableTransactionRow(entry: entry) { selectedEntry = entry }
                        if entry.id != group.entries.last?.id { Divider().padding(.leading, 54) }
                    }
                }
                .background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
            }
        }
        .navigationDestination(item: $selectedEntry) { entry in
            TransactionDetailView(entry: entry)
        }
        .onChange(of: selectedEntry) { _, entry in
            if entry != nil { swipeController.closeAll() }
            onNavigationDepthChanged(entry != nil)
        }
    }

}

private struct SwipeableTransactionRow: View {
    @Environment(\.modelContext) private var modelContext
    @State private var offset: CGFloat = 0
    @State private var isDragging = false
    @State private var showsCopyEditor = false
    @State private var showsRefund = false
    @State private var showsDeleteConfirmation = false
    @State private var refundUnavailableMessage: String?
    @State private var errorMessage: String?
    let entry: LedgerEntry
    let onOpen: () -> Void

    private let actionWidth: CGFloat = 64
    private var maximumOffset: CGFloat { actionWidth * 3 }

    var body: some View {
        SwipeRevealRow(rowID: entry.id, offset: $offset, isDragging: $isDragging, maximumOffset: maximumOffset) {
            LedgerRowSwipeActions(
                actionWidth: actionWidth,
                onCopy: {
                    showsCopyEditor = true
                    offset = 0
                },
                onRefund: {
                    if entry.kind == .expense {
                        showsRefund = true
                    } else {
                        refundUnavailableMessage = entry.kind == .refund ? "退款记录不能再退款" : "只能对支出账单退款"
                    }
                    offset = 0
                },
                onDelete: {
                    showsDeleteConfirmation = true
                    offset = 0
                }
            )
        } content: {
            TransactionRow(entry: entry)
                .frame(maxWidth: .infinity)
                .background(Color.white)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("transaction-row")
                .accessibilityLabel(transactionAccessibilityLabel)
                .onTapGesture {
                    if offset == 0 {
                        onOpen()
                    } else {
                        close()
                    }
                }
        }
        .clipped()
        .sheet(isPresented: $showsCopyEditor) { TransactionEditorView(template: entry) }
        .sheet(isPresented: $showsRefund) { RefundEditorSheet(entry: entry) {} }
        .confirmationDialog("确定删除这笔流水？", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
            Button("删除", role: .destructive, action: deleteEntry)
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后账户余额会同步恢复。")
        }
        .alert("无法退款", isPresented: Binding(
            get: { refundUnavailableMessage != nil },
            set: { if !$0 { refundUnavailableMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(refundUnavailableMessage ?? "")
        }
        .alert("操作失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func close() {
        withAnimation(.snappy(duration: 0.18)) { offset = 0 }
    }

    private func deleteEntry() {
        do { try TransactionWriter.delete(entry, in: modelContext) }
        catch { errorMessage = error.localizedDescription }
    }

    private var transactionAccessibilityLabel: String {
        let category = entry.categoryName.isEmpty ? entry.kind.title : entry.categoryName
        let sign = entry.kind == .expense ? "-" : entry.kind == .income ? "+" : ""
        var label = "\(category)，\(sign)\(MoneyValue.formatted(entry.amountMinor))"
        if !entry.note.isEmpty {
            label += "，备注 \(entry.note)"
        }
        return label
    }
}

struct TransactionRow: View {
    let entry: LedgerEntry
    var showsLedger: Bool = false

    private var accountText: String {
        let baseAccount: String
        if let accountDisplayText = entry.accountDisplayText, !accountDisplayText.isEmpty {
            baseAccount = accountDisplayText
        } else if entry.kind == .transfer {
            let source = entry.postings.first(where: { $0.amountMinor < 0 })?.account?.name ?? "未知账户"
            let destination = entry.postings.first(where: { $0.amountMinor > 0 })?.account?.name ?? "未知账户"
            baseAccount = "\(source) → \(destination)"
        } else {
            baseAccount = entry.postings.first?.account?.name ?? "未关联账户"
        }

        if showsLedger, let ledgerName = entry.ledger?.name, !ledgerName.isEmpty {
            return "\(ledgerName) · \(baseAccount)"
        }
        return baseAccount
    }

    var body: some View {
        HStack(alignment: .transactionSummaryCenter, spacing: 12) {
            TransactionCategoryIconView(entry: entry)
            VStack(alignment: .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.categoryName.isEmpty ? entry.kind.title : entry.categoryName)
                        .font(.system(size: 16, weight: .semibold))
                    HStack(spacing: 4) {
                        Text(entry.occurredAt.formatted(date: .omitted, time: .shortened))
                            .fixedSize()
                        if !entry.note.isEmpty {
                            Text("· \(entry.note)")
                                .lineLimit(1)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                .alignmentGuide(.transactionSummaryCenter) { $0[VerticalAlignment.center] }
                if let discount = entry.discountMinor, discount > 0 {
                    Text("优惠 \(MoneyValue.formatted(discount))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: "A5A6A8"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color(hex: "F1F1F2"), in: RoundedRectangle(cornerRadius: 4))
                }
                let refundedMinor = TransactionMetadataStore.refundedMinor(for: entry.id)
                if entry.kind == .expense, refundedMinor > 0 {
                    Text("已退款 \(MoneyValue.formatted(refundedMinor))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.expense)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppTheme.expense.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let original = entry.originalAmountMinor, original > entry.amountMinor {
                        Text(MoneyValue.formatted(original))
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Color(hex: "A5A6A8"))
                            .strikethrough(true, color: Color(hex: "A5A6A8"))
                    }
                    Text("\(entry.kind == .expense ? "-" : (entry.kind == .income || entry.kind == .refund) ? "+" : "")\(MoneyValue.formatted(entry.amountMinor))")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle((entry.kind == .income || entry.kind == .refund) ? AppTheme.income : .primary)
                }
                Text(accountText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

private struct TransactionListView: View {
    let entries: [LedgerEntry]

    var body: some View {
        List(entries) { entry in
            NavigationLink {
                TransactionDetailView(entry: entry)
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(entry.categoryName.isEmpty ? entry.kind.title : entry.categoryName)
                        Text(entry.occurredAt, format: .dateTime.year().month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(MoneyValue.formatted(entry.amountMinor))
                        .monospacedDigit()
                }
            }
        }
        .overlay {
            if entries.isEmpty { ContentUnavailableView("本月暂无数据", systemImage: "tray") }
        }
        .navigationTitle("本月账单")
    }
}
