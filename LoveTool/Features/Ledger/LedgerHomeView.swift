import SwiftData
import SwiftUI

struct LedgerHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Environment(RowSwipeController.self) private var swipeController
    @Environment(SyncEngine.self) private var syncEngine
    @State private var month = Date()
    @State private var monthSwitchTrace = PerformanceTrace.PendingInterval()
    @State private var path = NavigationPath()
    @State private var isSearchActive = false
    @State private var searchText = ""
    @State private var showsLedgerSwitcher = false
    @State private var showsLedgerManagement = false
    @State private var showsExpenseList = false
    @State private var expenseListEntries: [LedgerEntry] = []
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
        let activeLedger = ledgerManager.displayedLedger(in: modelContext)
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
                        onNavigationDepthChanged: onNavigationDepthChanged,
                        onOpenExpenseList: { list in
                            expenseListEntries = list
                            showsExpenseList = true
                        }
                    )
                    .id("\(ledgerManager.activeLedgerID?.uuidString ?? "default")-\(Calendar.current.dateInterval(of: .month, for: month)?.start.timeIntervalSince1970 ?? 0)")
                    .onAppear { monthSwitchTrace.end() }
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
            .navigationDestination(isPresented: $showsExpenseList) {
                TransactionListView(entries: expenseListEntries)
                    .onAppear { swipeController.closeAll() }
            }
            .onChange(of: showsExpenseList) { _, shown in
                onNavigationDepthChanged(shown || !path.isEmpty)
            }
            .onAppear { onNavigationDepthChanged(!path.isEmpty) }
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: path) { _, newPath in
                onNavigationDepthChanged(!newPath.isEmpty)
            }
            .onDisappear {
                monthSwitchTrace.end()
                scrollIdleTask?.cancel()
                syncEngine.setForegroundInteraction("ledger-scroll", active: false)
            }
        }
    }

    private func moveMonth(_ value: Int) {
        let next = Calendar.current.date(byAdding: .month, value: value, to: month) ?? month
        if next != month { monthSwitchTrace.begin("LedgerMonthSwitch") }
        month = next
    }
}

private struct LedgerMonthContent: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Environment(RowSwipeController.self) private var swipeController
    @Query private var entries: [LedgerEntry]
    @State private var searchCache = LedgerMonthSearchCache()
    let month: Date
    let activeLedgerID: UUID
    let includesLegacyEntries: Bool
    let searchText: String
    let onNavigationDepthChanged: (Bool) -> Void
    let onOpenExpenseList: ([LedgerEntry]) -> Void

    init(
        month: Date,
        activeLedgerID: UUID,
        includesLegacyEntries: Bool,
        searchText: String = "",
        onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in },
        onOpenExpenseList: @escaping ([LedgerEntry]) -> Void = { _ in }
    ) {
        let interval = Calendar.current.dateInterval(of: .month, for: month)
        let start = interval?.start ?? month
        let end = interval?.end ?? month
        let confirmed = EntryStatus.confirmed.rawValue
        var descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate<LedgerEntry> { entry in
                entry.statusRaw == confirmed
                    && entry.occurredAt >= start
                    && entry.occurredAt < end
            },
            sortBy: [SortDescriptor(\LedgerEntry.occurredAt, order: .reverse)]
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.postings]
        _entries = Query(descriptor)
        self.month = month
        self.activeLedgerID = activeLedgerID
        self.includesLegacyEntries = includesLegacyEntries
        self.searchText = searchText
        self.onNavigationDepthChanged = onNavigationDepthChanged
        self.onOpenExpenseList = onOpenExpenseList
    }

    private var currentLedger: Ledger {
        ledgerManager.displayedLedger(in: modelContext)
    }

    var body: some View {
        let active = currentLedger
        let currentScopedEntries = entries.filter {
            LedgerScope.contains(
                $0,
                ledgerID: activeLedgerID,
                includesLegacyEntries: includesLegacyEntries
            )
        }

        Group {
            if !searchText.isEmpty {
                let filtered = searchCache.matches(in: currentScopedEntries, searchText: searchText)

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
                let projection = LedgerMonthProjection(entries: currentScopedEntries)
                let summary = projection.summary
                Button {
                    swipeController.closeAll()
                    onOpenExpenseList(currentScopedEntries.filter { $0.kind == .expense || $0.kind == .refund })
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
                    TransactionRows(projection: projection, onNavigationDepthChanged: onNavigationDepthChanged)
                }
            }
        }
    }
}

enum LedgerMonthSearch {
    static func matches(in entries: [LedgerEntry], searchText: String) -> [LedgerEntry] {
        guard !searchText.isEmpty else { return entries }
        let trace = PerformanceTrace.begin("LedgerMonthSearch")
        defer { trace.end() }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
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
}

/// Caches per-entry searchable text and formatted amount strings for in-month search.
/// Automatically invalidates whenever the entry list, any entry's `updatedAt`,
/// or any posting-associated account name changes.
@MainActor
final class LedgerMonthSearchCache {
    private static let fieldSeparator = "\u{1F}"

    private struct EntryToken: Equatable {
        let id: UUID
        let updatedAt: Date
    }

    private struct AccountSnapshot {
        let account: Account
        let name: String
    }

    private struct Record {
        let entry: LedgerEntry
        let searchableText: String
        let fields: [String]
        let amountRaw: String
        let amountInt: String
    }

    private var entryTokens: [EntryToken] = []
    private var accountSnapshots: [AccountSnapshot] = []
    private var records: [Record] = []
    private var isBuilt = false

    func matches(in entries: [LedgerEntry], searchText: String) -> [LedgerEntry] {
        guard !searchText.isEmpty else { return entries }
        let trace = PerformanceTrace.begin("LedgerMonthSearch")
        defer { trace.end() }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }

        ensureIndex(for: entries)

        let usesIndividualCheck = query.contains(Self.fieldSeparator)
        var result: [LedgerEntry] = []
        for record in records {
            if usesIndividualCheck {
                if record.fields.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                    result.append(record.entry)
                    continue
                }
            } else if record.searchableText.localizedCaseInsensitiveContains(query) {
                result.append(record.entry)
                continue
            }
            if record.amountRaw.contains(query) || record.amountInt.contains(query) {
                result.append(record.entry)
            }
        }
        return result
    }

    func invalidate() {
        isBuilt = false
        entryTokens = []
        accountSnapshots = []
        records = []
    }

    private func ensureIndex(for entries: [LedgerEntry]) {
        if isBuilt && isValid(for: entries) {
            return
        }
        rebuild(for: entries)
    }

    private func isValid(for entries: [LedgerEntry]) -> Bool {
        guard entries.count == entryTokens.count else { return false }
        for (entry, token) in zip(entries, entryTokens) {
            if entry.id != token.id || entry.updatedAt != token.updatedAt {
                return false
            }
        }
        for snapshot in accountSnapshots {
            if snapshot.account.isDeleted || snapshot.account.name != snapshot.name {
                return false
            }
        }
        return true
    }

    private func rebuild(for entries: [LedgerEntry]) {
        var newTokens: [EntryToken] = []
        newTokens.reserveCapacity(entries.count)
        var newRecords: [Record] = []
        newRecords.reserveCapacity(entries.count)
        var seenAccounts: [UUID: AccountSnapshot] = [:]

        for entry in entries {
            newTokens.append(EntryToken(id: entry.id, updatedAt: entry.updatedAt))

            var fields: [String] = []
            fields.reserveCapacity(4)
            if !entry.categoryName.isEmpty { fields.append(entry.categoryName) }
            if !entry.note.isEmpty { fields.append(entry.note) }
            if let display = entry.accountDisplayText, !display.isEmpty { fields.append(display) }
            for posting in entry.postings {
                if let account = posting.account {
                    let accountName = account.name
                    if seenAccounts[account.id] == nil {
                        seenAccounts[account.id] = AccountSnapshot(account: account, name: accountName)
                    }
                    if !accountName.isEmpty {
                        fields.append(accountName)
                    }
                }
            }

            let searchableText = fields.joined(separator: Self.fieldSeparator)
            let amountRaw = String(Double(entry.amountMinor) / 100.0)
            let amountInt = String(entry.amountMinor / 100)
            newRecords.append(Record(
                entry: entry,
                searchableText: searchableText,
                fields: fields,
                amountRaw: amountRaw,
                amountInt: amountInt
            ))
        }

        entryTokens = newTokens
        accountSnapshots = Array(seenAccounts.values)
        records = newRecords
        isBuilt = true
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
    let summary: LedgerMonthSummary

    init(entries: [LedgerEntry], calendar: Calendar = .current) {
        PerformanceTrace.beginMonthProjection(count: entries.count)
        var datedEntries = entries.map { (entry: $0, date: $0.occurredAt) }
        if zip(datedEntries, datedEntries.dropFirst()).contains(where: { $0.date < $1.date }) {
            datedEntries.sort { $0.date > $1.date }
        }

        var groups: [TransactionDayGroup] = []
        var day: DateInterval?
        var dayEntries: [LedgerEntry] = []
        var totals = LedgerSummaryTotals()
        var monthTotals = LedgerSummaryTotals()

        func appendDay() {
            guard let day, !dayEntries.isEmpty else { return }
            let summary = totals.summary
            monthTotals.add(summary)
            let text = "支 \(MoneyValue.formatted(summary.expenseMinor))  收 \(MoneyValue.formatted(summary.incomeMinor))"
            groups.append(TransactionDayGroup(date: day.start, entries: dayEntries, summaryText: text))
        }

        for (entry, date) in datedEntries {
            if day.map({ date < $0.start || date >= $0.end }) ?? true {
                appendDay()
                day = calendar.dateInterval(of: .day, for: date)
                    ?? DateInterval(start: calendar.startOfDay(for: date), duration: 0)
                dayEntries = []
                totals = LedgerSummaryTotals()
            }
            dayEntries.append(entry)
            totals.include(entry)
        }
        appendDay()
        dayGroups = groups
        summary = monthTotals.summary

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

    let onNavigationDepthChanged: (Bool) -> Void
    private let projection: LedgerMonthProjection

    init(entries: [LedgerEntry], onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }) {
        self.onNavigationDepthChanged = onNavigationDepthChanged
        self.projection = LedgerMonthProjection(entries: entries)
    }

    init(projection: LedgerMonthProjection, onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }) {
        self.onNavigationDepthChanged = onNavigationDepthChanged
        self.projection = projection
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
                    let rowCard = VStack(spacing: 0) {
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

                    if isLastInDay {
                        rowCard.clipShape(UnevenRoundedRectangle(
                            bottomLeadingRadius: AppTheme.cardRadius,
                            bottomTrailingRadius: AppTheme.cardRadius
                        ))
                    } else {
                        rowCard
                    }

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
    @Environment(TransactionCatalog.self) private var catalog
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
            let formattedAmount = MoneyValue.formatted(entry.amountMinor)
            TransactionRow(entry: entry, formattedAmount: formattedAmount)
                .frame(maxWidth: .infinity)
                .background(Color.white)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("transaction-row")
                .accessibilityLabel(transactionAccessibilityLabel(formattedAmount: formattedAmount))
                .accessibilityValue(categoryIconName)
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

    private var categoryIconName: String {
        guard entry.kind == .expense || entry.kind == .income else { return "" }
        let icon = catalog.categoryIcon(ledgerID: entry.ledger?.id, sourceID: entry.categorySourceIdentifier,
                                        name: entry.categoryName, kind: entry.kind)
        return icon.assetName.flatMap(CategoryIconCatalog.name(for:)) ?? ""
    }

    private func transactionAccessibilityLabel(formattedAmount: String) -> String {
        let category = entry.categoryName.isEmpty ? entry.kind.title : entry.categoryName
        let sign = entry.kind == .expense ? "-" : (entry.kind == .income || entry.kind == .refund) ? "+" : ""
        var label = "\(category)，\(sign)\(formattedAmount)"
        if !entry.note.isEmpty {
            label += "，备注 \(entry.note)"
        }
        return label
    }
}

struct TransactionRow: View {
    let entry: LedgerEntry
    var showsLedger: Bool = false
    var formattedAmount: String? = nil

    private static let mutedTagForeground = Color(hex: "A5A6A8")
    private static let mutedTagBackground = Color(hex: "F1F1F2")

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
                        .foregroundStyle(Self.mutedTagForeground)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Self.mutedTagBackground, in: RoundedRectangle(cornerRadius: 4))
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
                            .foregroundStyle(Self.mutedTagForeground)
                            .strikethrough(true, color: Self.mutedTagForeground)
                    }
                    let amountText = formattedAmount ?? MoneyValue.formatted(entry.amountMinor)
                    Text("\(entry.kind == .expense ? "-" : (entry.kind == .income || entry.kind == .refund) ? "+" : "")\(amountText)")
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
    @State private var selectedEntry: LedgerEntry?

    private var netExpenseMinor: Int64 {
        LedgerMath.daySummary(entries: entries).expenseMinor
    }

    var body: some View {
        List {
            if !entries.isEmpty {
                Section {
                    HStack {
                        Text("净支出合计")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(MoneyValue.formatted(netExpenseMinor))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(netExpenseMinor < 0 ? AppTheme.income : .primary)
                            .accessibilityIdentifier("expense-list-net-total")
                    }
                }
            }
            Section {
                ForEach(entries) { entry in
                    Button {
                        selectedEntry = entry
                    } label: {
                        HStack {
                            TransactionCategoryIconView(entry: entry)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.categoryName.isEmpty ? entry.kind.title : entry.categoryName)
                                    if entry.kind == .refund {
                                        Text("退款冲减")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(AppTheme.income)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.income.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                Text(entry.occurredAt, format: .dateTime.year().month().day().hour().minute())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(entry.kind == .refund ? "+\(MoneyValue.formatted(entry.amountMinor))" : "-\(MoneyValue.formatted(entry.amountMinor))")
                                .monospacedDigit()
                                .foregroundStyle(entry.kind == .refund ? AppTheme.income : .primary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .foregroundStyle(.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("expense-list-row-\(entry.kind.rawValue)")
                }
            }
        }
        .navigationDestination(item: $selectedEntry) { entry in
            TransactionDetailView(entry: entry)
        }
        .overlay {
            if entries.isEmpty { ContentUnavailableView("本月暂无数据", systemImage: "tray") }
        }
        .navigationTitle("本月支出明细")
    }
}
