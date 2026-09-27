import SwiftData
import SwiftUI

struct LedgerHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Environment(RowSwipeController.self) private var swipeController
    @Environment(SyncEngine.self) private var syncEngine
    @State private var month = Date()
    @State private var path = NavigationPath()
    @State private var isSearchActive = false
    @State private var searchText = ""
    @State private var showsLedgerSwitcher = false
    @State private var showsLedgerManagement = false
    @State private var scrollIdleTask: Task<Void, Never>?
    let onAdd: () -> Void
    let onNavigationDepthChanged: (Bool) -> Void

    init(
        onAdd: @escaping () -> Void,
        onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.onAdd = onAdd
        self.onNavigationDepthChanged = onNavigationDepthChanged
    }

    var body: some View {
        let activeLedger = ledgerManager.activeLedger(in: modelContext)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Button(action: {
                            showsLedgerSwitcher = true
                        }) {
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

                            Menu {
                                NavigationLink {
                                    RecurringRuleListView()
                                } label: {
                                    Label("周期记账", systemImage: "clock.arrow.2.circlepath")
                                }
                            } label: {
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
                        Text(activeLedger.name)
                            .font(.system(size: 28, weight: .bold))
                            .accessibilityIdentifier("ledger_title")
                        Spacer()
                        NavigationLink {
                            SettingsView()
                                .onAppear {
                                    swipeController.closeAll()
                                    onNavigationDepthChanged(true)
                                }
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

                    LedgerMonthContent(
                        month: month,
                        activeLedgerID: activeLedger.id,
                        includesLegacyEntries: activeLedger.isDefault,
                        searchText: isSearchActive ? searchText : "",
                        onNavigationDepthChanged: onNavigationDepthChanged
                    )
                    .id("\(ledgerManager.activeLedgerID?.uuidString ?? "default")-\(Calendar.current.dateInterval(of: .month, for: month)?.start.timeIntervalSince1970 ?? 0)")
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 110)
            }
            .accessibilityIdentifier("ledger-scroll-view")
            .background(AppTheme.canvas)
            .simultaneousGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { _ in
                        scrollIdleTask?.cancel()
                        syncEngine.setForegroundInteraction("ledger-scroll", active: true)
                    }
                    .onEnded { _ in
                        scrollIdleTask?.cancel()
                        scrollIdleTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            guard !Task.isCancelled else { return }
                            syncEngine.setForegroundInteraction("ledger-scroll", active: false)
                        }
                    }
            )
            .sheet(isPresented: $showsLedgerSwitcher) {
                LedgerSwitcherSheet(onManage: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showsLedgerManagement = true
                    }
                })
            }
            .sheet(isPresented: $showsLedgerManagement) {
                NavigationStack {
                    LedgerManagementView(isModal: true)
                }
            }
            .onAppear { onNavigationDepthChanged(!path.isEmpty) }
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: path) { _, newPath in
                onNavigationDepthChanged(!newPath.isEmpty)
            }
            .onDisappear {
                scrollIdleTask?.cancel()
                syncEngine.setForegroundInteraction("ledger-scroll", active: false)
            }
        }
    }

    private func moveMonth(_ value: Int) {
        month = Calendar.current.date(byAdding: .month, value: value, to: month) ?? month
    }
}

private struct LedgerMonthContent: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Environment(RowSwipeController.self) private var swipeController
    @Query private var entries: [LedgerEntry]
    let month: Date
    let activeLedgerID: UUID
    let includesLegacyEntries: Bool
    let searchText: String
    let onNavigationDepthChanged: (Bool) -> Void

    init(
        month: Date,
        activeLedgerID: UUID,
        includesLegacyEntries: Bool,
        searchText: String = "",
        onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let interval = Calendar.current.dateInterval(of: .month, for: month)
        let start = interval?.start ?? month
        let end = interval?.end ?? month
        let confirmed = EntryStatus.confirmed.rawValue
        let ledgerID = activeLedgerID
        if includesLegacyEntries {
            _entries = Query(
                filter: #Predicate<LedgerEntry> { entry in
                    entry.statusRaw == confirmed
                        && entry.occurredAt >= start
                        && entry.occurredAt < end
                        && (entry.ledger == nil || entry.ledger?.id == ledgerID)
                },
                sort: [SortDescriptor(\LedgerEntry.occurredAt, order: .reverse)]
            )
        } else {
            _entries = Query(
                filter: #Predicate<LedgerEntry> { entry in
                    entry.statusRaw == confirmed
                        && entry.occurredAt >= start
                        && entry.occurredAt < end
                        && entry.ledger?.id == ledgerID
                },
                sort: [SortDescriptor(\LedgerEntry.occurredAt, order: .reverse)]
            )
        }
        self.month = month
        self.activeLedgerID = activeLedgerID
        self.includesLegacyEntries = includesLegacyEntries
        self.searchText = searchText
        self.onNavigationDepthChanged = onNavigationDepthChanged
    }

    private var currentLedger: Ledger {
        ledgerManager.activeLedger(in: modelContext)
    }

    var body: some View {
        let active = currentLedger
        let currentScopedEntries = entries

        if !searchText.isEmpty {
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let filtered: [LedgerEntry] = currentScopedEntries.filter { entry in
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

            HStack {
                Text("\(month, format: .dateTime.month())搜索 · 找到 \(filtered.count) 条")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
            }
            .padding(.horizontal, 4)

            if filtered.isEmpty {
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
                TransactionRows(entries: filtered, onNavigationDepthChanged: onNavigationDepthChanged)
            }
        } else {
            let summary = LedgerMath.monthSummary(entries: currentScopedEntries, containing: month)
            NavigationLink {
                TransactionListView(entries: currentScopedEntries.filter { $0.kind == .expense })
                    .onAppear { swipeController.closeAll() }
            } label: {
                SummaryCard(
                    title: "总支出",
                    value: MoneyValue.formatted(summary.expenseMinor, currencyCode: active.currencyCode),
                    firstFooter: "总收入 \(MoneyValue.formatted(summary.incomeMinor, currencyCode: active.currencyCode))",
                    secondFooter: "月结余 \(MoneyValue.formatted(summary.balanceMinor, currencyCode: active.currencyCode))",
                    showsPager: true
                )
            }
            .buttonStyle(.tactile)
            .accessibilityLabel("查看本月支出明细")

            if currentScopedEntries.isEmpty {
                Text("本月暂无数据")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: "D5D5D7"))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 84)
                    .accessibilityIdentifier("ledger-empty-state")
            } else {
                TransactionRows(entries: currentScopedEntries, onNavigationDepthChanged: onNavigationDepthChanged)
            }
        }
    }
}

struct TransactionDayGroup: Identifiable {
    let date: Date
    let entries: [LedgerEntry]
    let summaryText: String
    var id: Date { date }
}

enum TransactionListItem: Identifiable {
    enum ID: Hashable {
        case dayHeader(Date)
        case entry(UUID)
        case daySpacing(Date)
    }

    case dayHeader(TransactionDayGroup)
    case entry(LedgerEntry, isLastInDay: Bool)
    case daySpacing(Date)

    var id: ID {
        switch self {
        case .dayHeader(let group): .dayHeader(group.date)
        case .entry(let entry, _): .entry(entry.id)
        case .daySpacing(let date): .daySpacing(date)
        }
    }
}

struct LedgerMonthProjection {
    let dayGroups: [TransactionDayGroup]
    let items: [TransactionListItem]

    init(entries: [LedgerEntry], calendar: Calendar = .current) {
        PerformanceTrace.beginMonthProjection(count: entries.count)
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.occurredAt) }
        dayGroups = grouped.map { date, dayEntries in
            let sortedEntries = dayEntries.sorted { $0.occurredAt > $1.occurredAt }
            let summary = LedgerMath.daySummary(entries: sortedEntries)
            let summaryText = "支 \(MoneyValue.formatted(summary.expenseMinor))  收 \(MoneyValue.formatted(summary.incomeMinor))"
            return TransactionDayGroup(date: date, entries: sortedEntries, summaryText: summaryText)
        }.sorted { $0.date > $1.date }

        var flattened: [TransactionListItem] = []
        flattened.reserveCapacity(entries.count + dayGroups.count * 2)
        for group in dayGroups {
            flattened.append(.dayHeader(group))
            for (index, entry) in group.entries.enumerated() {
                flattened.append(.entry(entry, isLastInDay: index == group.entries.count - 1))
            }
            flattened.append(.daySpacing(group.date))
        }
        items = flattened
        PerformanceTrace.endMonthProjection(count: flattened.count)
    }
}

private struct TransactionRows: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(RowSwipeController.self) private var swipeController
    @State private var selectedEntry: LedgerEntry?
    @State private var copyingEntry: LedgerEntry?
    @State private var refundingEntry: LedgerEntry?
    @State private var deletingEntry: LedgerEntry?
    @State private var alertMessage: String?
    @State private var refundIndexRevision = 0

    let entries: [LedgerEntry]
    let onNavigationDepthChanged: (Bool) -> Void
    private let projection: LedgerMonthProjection

    init(entries: [LedgerEntry], onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }) {
        self.entries = entries
        self.onNavigationDepthChanged = onNavigationDepthChanged

        self.projection = LedgerMonthProjection(entries: entries)
    }

    var body: some View {
        let _ = refundIndexRevision
        LazyVStack(spacing: 0) {
            ForEach(projection.items) { item in
                switch item {
                case .dayHeader(let group):
                    VStack(spacing: 0) {
                    HStack {
                        Text(group.date, format: .dateTime.month().day().weekday())
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(group.summaryText)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider()
                    }
                    .background(.white)
                    .clipShape(UnevenRoundedRectangle(
                        topLeadingRadius: AppTheme.cardRadius,
                        topTrailingRadius: AppTheme.cardRadius
                    ))

                case .entry(let entry, let isLastInDay):
                    VStack(spacing: 0) {
                        SwipeableTransactionRow(
                            entry: entry,
                            onOpen: { selectedEntry = entry },
                            onCopy: { copyingEntry = entry },
                            onRefund: {
                                if entry.kind == .expense {
                                    refundingEntry = entry
                                } else {
                                    alertMessage = entry.kind == .refund ? "退款记录不能再退款" : "只能对支出账单退款"
                                }
                            },
                            onDelete: { deletingEntry = entry }
                        )
                        if !isLastInDay { Divider().padding(.leading, 54) }
                    }
                    .background(.white)
                    .clipShape(UnevenRoundedRectangle(
                        bottomLeadingRadius: isLastInDay ? AppTheme.cardRadius : 0,
                        bottomTrailingRadius: isLastInDay ? AppTheme.cardRadius : 0
                    ))

                case .daySpacing:
                    Color.clear.frame(height: 12)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: TransactionMetadataStore.refundIndexDidChange)) { _ in
            refundIndexRevision &+= 1
        }
        .navigationDestination(item: $selectedEntry) { entry in
            TransactionDetailView(entry: entry)
        }
        .onChange(of: selectedEntry) { _, entry in
            if entry != nil { swipeController.closeAll() }
            onNavigationDepthChanged(entry != nil)
        }
        .sheet(item: $copyingEntry) { entry in
            TransactionEditorView(template: entry)
        }
        .sheet(item: $refundingEntry) { entry in
            RefundEditorSheet(entry: entry) {}
        }
        .confirmationDialog("确定删除这笔流水？", isPresented: Binding(
            get: { deletingEntry != nil },
            set: { if !$0 { deletingEntry = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let entry = deletingEntry {
                    do {
                        try TransactionWriter.delete(entry, in: modelContext)
                    } catch {
                        alertMessage = error.localizedDescription
                    }
                    deletingEntry = nil
                }
            }
            Button("取消", role: .cancel) { deletingEntry = nil }
        } message: {
            Text("删除后账户余额会同步恢复。")
        }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }
}

private struct SwipeableTransactionRow: View {
    @State private var offset: CGFloat = 0
    @State private var isDragging = false
    let entry: LedgerEntry
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onRefund: () -> Void
    let onDelete: () -> Void

    private let actionWidth: CGFloat = 64
    private var maximumOffset: CGFloat { actionWidth * 3 }

    var body: some View {
        SwipeRevealRow(rowID: entry.id, offset: $offset, isDragging: $isDragging, maximumOffset: maximumOffset) {
            LedgerRowSwipeActions(
                actionWidth: actionWidth,
                onCopy: {
                    offset = 0
                    onCopy()
                },
                onRefund: {
                    offset = 0
                    onRefund()
                },
                onDelete: {
                    offset = 0
                    onDelete()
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
    }

    private func close() {
        withAnimation(.snappy(duration: 0.18)) { offset = 0 }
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
                        Text(LedgerRowFormatting.time.string(from: entry.occurredAt))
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

private enum LedgerRowFormatting {
    static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()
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
