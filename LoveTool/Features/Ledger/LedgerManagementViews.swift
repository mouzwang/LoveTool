import SwiftData
import SwiftUI

/// 首页左上角呼出的账本切换抽屉
struct LedgerSwitcherSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager

    @Query(
        filter: #Predicate<Ledger> { !$0.isArchived },
        sort: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
    ) private var ledgers: [Ledger]

    @Query private var monthEntries: [LedgerEntry]

    @State private var showsEditor = false
    @State private var showsManagement = false
    @State private var editingLedger: Ledger? = nil
    @State private var selectedDetent: PresentationDetent = .medium

    var onManage: (() -> Void)? = nil

    init(onManage: (() -> Void)? = nil) {
        self.onManage = onManage
        let interval = Calendar.current.dateInterval(of: .month, for: .now)
        let start = interval?.start ?? .now
        let end = interval?.end ?? .now
        let confirmed = EntryStatus.confirmed.rawValue
        _monthEntries = Query(
            filter: #Predicate<LedgerEntry> { entry in
                entry.statusRaw == confirmed &&
                entry.occurredAt >= start &&
                entry.occurredAt < end
            }
        )
    }

    var body: some View {
        let monthlyTotals = computeMonthlyTotals()
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(ledgers) { ledger in
                        let totals = monthlyTotals[ledger.id] ?? (expense: 0, income: 0)

                        LedgerSwitcherCard(
                            ledger: ledger,
                            isActive: ledger.id == (ledgerManager.activeLedgerID ?? ledgers.first?.id),
                            expenseMinor: totals.expense,
                            incomeMinor: totals.income,
                            onSelect: {
                                HapticFeedback.tap()
                                ledgerManager.switchTo(ledger: ledger)
                                dismiss()
                            }
                        )
                    }

                    Button {
                        editingLedger = nil
                        showsEditor = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                            Text("新建账本")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundStyle(AppTheme.blue)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AppTheme.blue.opacity(0.3), lineWidth: 1)
                        )
                    }
                    .accessibilityIdentifier("ledger_new_button")
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(AppTheme.canvas)
            .navigationTitle("切换账本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(AppTheme.secondaryText)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if let onManage {
                            dismiss()
                            onManage()
                        } else {
                            selectedDetent = .large
                            showsManagement = true
                        }
                    } label: {
                        Label("管理", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("ledger_manage_button")
                }
            }
            .sheet(isPresented: $showsEditor) {
                LedgerEditorSheet(ledger: editingLedger, onSaved: {
                    dismiss()
                })
            }
            .navigationDestination(isPresented: $showsManagement) {
                LedgerManagementView()
            }
            .onChange(of: showsManagement) { _, isNavigating in
                if !isNavigating {
                    selectedDetent = .medium
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
    }

    private func computeMonthlyTotals() -> [UUID: (expense: Int64, income: Int64)] {
        let defaultLedgerIDs = ledgers.filter(\.isDefault).map(\.id)
        var totals: [UUID: (expense: Int64, income: Int64)] = [:]
        totals.reserveCapacity(ledgers.count)

        for entry in monthEntries {
            guard entry.kind == .expense || entry.kind == .income || entry.kind == .refund else { continue }
            let targetIDs: [UUID]
            if let entryLedger = entry.ledger {
                if entryLedger.isDefault {
                    if defaultLedgerIDs.contains(entryLedger.id) {
                        targetIDs = defaultLedgerIDs
                    } else {
                        targetIDs = defaultLedgerIDs + [entryLedger.id]
                    }
                } else {
                    targetIDs = [entryLedger.id]
                }
            } else {
                targetIDs = defaultLedgerIDs
            }
            for id in targetIDs {
                var bucket = totals[id] ?? (expense: 0, income: 0)
                if entry.kind == .expense {
                    bucket.expense += entry.amountMinor
                } else if entry.kind == .refund {
                    bucket.expense -= entry.amountMinor
                } else {
                    bucket.income += entry.amountMinor
                }
                totals[id] = bucket
            }
        }
        return totals
    }
}

/// 单个账本选择卡片
private struct LedgerSwitcherCard: View {
    let ledger: Ledger
    let isActive: Bool
    let expenseMinor: Int64
    let incomeMinor: Int64
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(isActive ? AppTheme.blue.opacity(0.15) : Color(hex: "F2F2F7"))
                        .frame(width: 44, height: 44)
                    Image(systemName: iconName(for: ledger.name))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(isActive ? AppTheme.blue : Color(hex: "8E8E93"))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(ledger.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)

                        if ledger.sourceIdentifier == "lovetool:default" || ledger.name == "默认账本" {
                            Text("默认")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AppTheme.secondaryText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(hex: "E5E5EA"))
                                .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 12) {
                        Text("本月支出 \(MoneyValue.formatted(expenseMinor, currencyCode: ledger.currencyCode))")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText)

                        Text("本月收入 \(MoneyValue.formatted(incomeMinor, currencyCode: ledger.currencyCode))")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }

                Spacer()

                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(AppTheme.blue)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isActive ? AppTheme.blue : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ledger_switch_item_\(ledger.name)")
    }

    private func iconName(for name: String) -> String {
        if name.contains("旅行") || name.contains("出游") || name.contains("度假") { return "airplane.departure" }
        if name.contains("家庭") || name.contains("公账") || name.contains("房") { return "house.fill" }
        if name.contains("生意") || name.contains("公司") || name.contains("工作") || name.contains("报销") { return "briefcase.fill" }
        if name.contains("装修") { return "hammer.fill" }
        if name.contains("宝宝") || name.contains("育儿") { return "stroller.fill" }
        return "book.closed.fill"
    }
}

/// 新建与编辑账本弹窗
struct LedgerEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager

    @Query(
        filter: #Predicate<Ledger> { !$0.isArchived },
        sort: [SortDescriptor(\.sortOrder)]
    ) private var availableLedgers: [Ledger]

    var ledger: Ledger? = nil
    var onSaved: (() -> Void)? = nil

    @State private var name: String = ""
    @State private var currencyCode: String = "CNY"
    @State private var setAsActive: Bool = true
    @State private var sourceMode: LedgerSourceMode = .standard
    @State private var selectedSourceLedgerID: UUID? = nil
    @State private var cloneScope: LedgerCloneScope = .structureOnly
    @State private var sourceEntryCounts: [UUID: Int] = [:]
    @State private var errorMessage: String? = nil

    private let templates = [
        ("日常开销", "book.closed.fill"),
        ("家庭公账", "house.fill"),
        ("旅行出游", "airplane.departure"),
        ("生意往来", "briefcase.fill"),
        ("工作报销", "doc.text.fill")
    ]

    private let currencies = [
        ("人民币 CNY (¥)", "CNY"),
        ("美元 USD ($)", "USD"),
        ("港币 HKD (HK$)", "HKD"),
        ("欧元 EUR (€)", "EUR"),
        ("日元 JPY (円)", "JPY"),
        ("英镑 GBP (£)", "GBP")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("账本名称") {
                    TextField("例如：家庭账本、旅行专账", text: $name)
                        .accessibilityIdentifier("ledger_name_field")

                    // 快速模板胶囊
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(templates, id: \.0) { t in
                                Button {
                                    HapticFeedback.tap()
                                    name = t.0
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: t.1)
                                            .font(.caption2)
                                        Text(t.0)
                                            .font(.caption)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(name == t.0 ? AppTheme.blue.opacity(0.15) : Color(hex: "F2F2F7"))
                                    .foregroundStyle(name == t.0 ? AppTheme.blue : Color.primary)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("货币结算") {
                    Picker("结算货币", selection: $currencyCode) {
                        ForEach(currencies, id: \.1) { item in
                            Text(item.0).tag(item.1)
                        }
                    }
                }

                if ledger == nil {
                    Section {
                        Picker("数据来源", selection: $sourceMode) {
                            Text(LedgerSourceMode.standard.title).tag(LedgerSourceMode.standard)
                            Text(LedgerSourceMode.clone.title).tag(LedgerSourceMode.clone)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("ledger_source_mode_picker")

                        if sourceMode == .clone {
                            if !availableLedgers.isEmpty {
                                Picker("选择源账本", selection: Binding(
                                    get: { selectedSourceLedgerID ?? availableLedgers.first?.id },
                                    set: { selectedSourceLedgerID = $0 }
                                )) {
                                    ForEach(availableLedgers) { item in
                                        Text("\(item.name)（\(sourceEntryCounts[item.id] ?? 0)笔流水）")
                                            .tag(Optional(item.id))
                                    }
                                }
                                .accessibilityIdentifier("ledger_source_picker")

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("复制范围")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Picker("复制范围", selection: $cloneScope) {
                                        ForEach(LedgerCloneScope.allCases) { scope in
                                            Text(scope.title).tag(scope)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .accessibilityIdentifier("ledger_clone_scope_picker")

                                    Text(cloneScope.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                                .padding(.vertical, 4)
                            } else {
                                Text("暂无可供复制的源账本")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("数据来源与复制")
                    } footer: {
                        if sourceMode == .clone {
                            Text("复制后的新账本与原账本数据完全独立，后续任何记账或修改均互不影响。")
                        } else {
                            Text("新账本将自动继承基础日常分类体系（餐饮、交通、购物、工资等），您可以随时进行修改。")
                        }
                    }

                    Section {
                        Toggle("创建后立即切换为当前账本", isOn: $setAsActive)
                    }
                }

                if let err = errorMessage {
                    Section {
                        Text(err)
                            .foregroundStyle(AppTheme.destructive)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle(ledger == nil ? "新建账本" : "编辑账本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .font(.headline)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("ledger_save_button")
                }
            }
            .onAppear {
                if let ledger {
                    name = ledger.name
                    currencyCode = ledger.currencyCode
                } else {
                    if selectedSourceLedgerID == nil {
                        selectedSourceLedgerID = ledgerManager.activeLedgerID ?? availableLedgers.first?.id
                    }
                    refreshSourceEntryCounts()
                }
            }
            .onChange(of: availableLedgers.count) { _, _ in
                if ledger == nil {
                    refreshSourceEntryCounts()
                }
            }
        }
    }

    private func refreshSourceEntryCounts() {
        var counts: [UUID: Int] = [:]
        counts.reserveCapacity(availableLedgers.count)
        for item in availableLedgers {
            let ledgerID = item.id
            let descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.ledger?.id == ledgerID })
            counts[ledgerID] = (try? modelContext.fetchCount(descriptor)) ?? 0
        }
        sourceEntryCounts = counts
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "账本名称不能为空"
            return
        }

        if let existing = ledger {
            ledgerManager.rename(ledger: existing, newName: trimmed, in: modelContext)
            existing.currencyCode = currencyCode
            try? modelContext.save()
        } else {
            let created = ledgerManager.createLedger(
                name: trimmed,
                currencyCode: currencyCode,
                sourceMode: sourceMode,
                sourceLedgerID: sourceMode == .clone ? (selectedSourceLedgerID ?? availableLedgers.first?.id) : nil,
                cloneScope: cloneScope,
                in: modelContext,
                switchImmediately: setAsActive
            )
            if setAsActive {
                ledgerManager.switchTo(ledger: created)
            }
        }

        dismiss()
        onSaved?()
    }
}

/// 账本管理页面（支持自定义排序、重命名、归档与删除）
struct LedgerManagementView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager

    var isModal: Bool = false

    @Query(
        filter: #Predicate<Ledger> { !$0.isArchived },
        sort: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
    ) private var activeLedgers: [Ledger]

    @Query(
        filter: #Predicate<Ledger> { $0.isArchived },
        sort: [SortDescriptor(\.updatedAt, order: .reverse)]
    ) private var archivedLedgers: [Ledger]

    @Query private var allEntries: [LedgerEntry]

    @State private var showsEditor = false
    @State private var editingLedger: Ledger? = nil
    @State private var ledgerToDelete: Ledger? = nil
    @State private var showsDeleteConfirmation = false
    @State private var alertMessage: String? = nil
    @State private var countCache = LedgerVisibleCountCache()

    var body: some View {
        let entryCounts = countCache.counts(
            for: allEntries,
            ledgers: activeLedgers + archivedLedgers,
            in: modelContext
        )
        List {
            Section {
                ForEach(activeLedgers) { ledger in
                    HStack(spacing: 12) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(Color(hex: "C7C7CC"))

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(ledger.name)
                                    .font(.system(size: 16, weight: .semibold))
                                if ledger.id == ledgerManager.activeLedgerID {
                                    Text("当前")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AppTheme.blue)
                                        .clipShape(Capsule())
                                }
                            }
                            Text("币种: \(ledger.currencyCode) · 流水 \(entryCounts[ledger.id] ?? 0) 笔")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            editingLedger = ledger
                            showsEditor = true
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(AppTheme.blue)
                        }
                        .buttonStyle(.plain)
                    }
                    .accessibilityIdentifier("ledger_management_row_\(ledger.name)")
                    .swipeActions(edge: .trailing) {
                        Button("删除", role: .destructive) {
                            if activeLedgers.count == 1 && archivedLedgers.isEmpty {
                                alertMessage = "系统至少需要保留一个账本，无法删除最后一个账本。"
                            } else {
                                ledgerToDelete = ledger
                                showsDeleteConfirmation = true
                            }
                        }
                        .accessibilityIdentifier("ledger_swipe_delete_\(ledger.name)")

                        if activeLedgers.count > 1 {
                            Button("归档") {
                                ledgerManager.archive(ledger: ledger, in: modelContext)
                            }
                            .tint(Color(hex: "F4A340"))
                            .accessibilityIdentifier("ledger_swipe_archive_\(ledger.name)")
                        }
                    }
                }
                .onMove(perform: moveLedgers)
            } header: {
                Text("活跃账本（支持上下拖拽排序）")
            } footer: {
                Text("左滑可对账本进行「归档」或「删除」。归档后数据仍完好保留，删除将清理该账本与其关联数据。")
            }

            if !archivedLedgers.isEmpty {
                Section("已归档账本") {
                    ForEach(archivedLedgers) { ledger in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ledger.name)
                                    .foregroundStyle(.secondary)
                                Text("流水 \(entryCounts[ledger.id] ?? 0) 笔")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Button("恢复") {
                                ledgerManager.unarchive(ledger: ledger, in: modelContext)
                            }
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.blue)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                ledgerToDelete = ledger
                                showsDeleteConfirmation = true
                            } label: {
                                Label("彻底删除", systemImage: "trash")
                            }
                            .accessibilityIdentifier("ledger_swipe_delete_\(ledger.name)")
                        }
                    }
                }
            }
        }
        .navigationTitle("多账本管理")
        .toolbar {
            if isModal {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.blue)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingLedger = nil
                    showsEditor = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityIdentifier("ledger_management_add_button")
            }
        }
        .sheet(isPresented: $showsEditor) {
            LedgerEditorSheet(ledger: editingLedger)
        }
        .confirmationDialog(
            "确认彻底删除账本？",
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible,
            presenting: ledgerToDelete
        ) { ledger in
            Button("彻底删除此账本及所有流水", role: .destructive) {
                do {
                    try ledgerManager.delete(ledger: ledger, in: modelContext)
                } catch {
                    alertMessage = "删除失败：\(error.localizedDescription)"
                }
            }
            Button("取消", role: .cancel) {}
        } message: { ledger in
            Text("删除【\(ledger.name)】将连带删除其关联的 \(entryCounts[ledger.id] ?? 0) 笔流水与分类；存在跨账本转账时系统会拒绝删除。")
        }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func moveLedgers(from source: IndexSet, to destination: Int) {
        var updated = activeLedgers
        updated.move(fromOffsets: source, toOffset: destination)
        for (index, item) in updated.enumerated() {
            item.sortOrder = index
            item.updatedAt = .now
        }
        try? modelContext.save()
    }

    static func visibleEntryCount(for ledger: Ledger, in entries: [LedgerEntry]) -> Int {
        let trace = PerformanceTrace.begin("LedgerManagementCount")
        defer { trace.end() }
        return entries.filter {
            LedgerScope.contains($0, ledgerID: ledger.id, includesLegacyEntries: ledger.isDefault)
        }.count
    }
}

@MainActor
private final class LedgerVisibleCountCache {
    private struct EntrySignature: Equatable {
        let id: UUID
        let updatedAt: Date
    }

    private var lastEntrySignatures: [EntrySignature] = []
    private var lastLedgerIDs: [UUID] = []
    private var cachedCounts: [UUID: Int] = [:]
    private var isBuilt = false

    func counts(for entries: [LedgerEntry], ledgers: [Ledger], in context: ModelContext) -> [UUID: Int] {
        let ledgerIDs = ledgers.map(\.id)
        if isBuilt && ledgerIDs == lastLedgerIDs && entriesMatch(entries) {
            return cachedCounts
        }
        let trace = PerformanceTrace.begin("LedgerManagementCount")
        defer { trace.end() }

        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let accountLedgerByID = Dictionary(uniqueKeysWithValues: accounts.compactMap { account in
            account.ledger.map { (account.id, $0.id) }
        })
        let result = LedgerScope.visibleEntryCounts(
            entries: entries,
            ledgers: ledgers,
            accountLedgerByID: accountLedgerByID
        )
        lastEntrySignatures = entries.map { EntrySignature(id: $0.id, updatedAt: $0.updatedAt) }
        lastLedgerIDs = ledgerIDs
        cachedCounts = result
        isBuilt = true
        return result
    }

    private func entriesMatch(_ entries: [LedgerEntry]) -> Bool {
        guard entries.count == lastEntrySignatures.count else { return false }
        for (entry, sig) in zip(entries, lastEntrySignatures) {
            if entry.id != sig.id || entry.updatedAt != sig.updatedAt {
                return false
            }
        }
        return true
    }
}
