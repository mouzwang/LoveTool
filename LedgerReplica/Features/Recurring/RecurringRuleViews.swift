import SwiftData
import SwiftUI

struct RecurringRuleListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog
    @Query(sort: [SortDescriptor(\RecurringRule.createdAt, order: .reverse)])
    private var rules: [RecurringRule]

    @State private var editingRule: RecurringRule? = nil
    @State private var showsEditor = false

    var body: some View {
        List {
            if rules.isEmpty {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.2.circlepath")
                            .font(.system(size: 48))
                            .foregroundStyle(AppTheme.secondaryText.opacity(0.6))
                        Text("暂无周期记账规则")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("点击右上角 + 创建固定房租、工资、会员订阅等定时流水，在预定时间自动记账。")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(rules) { rule in
                    RecurringRuleRowView(rule: rule) {
                        editingRule = rule
                        showsEditor = true
                    } onToggle: { enabled in
                        rule.isEnabled = enabled
                        rule.updatedAt = .now
                        if enabled {
                            RecurringNotificationScheduler.scheduleNotification(for: rule)
                            try? RecurringRuleEngine.catchUp(in: modelContext)
                        } else {
                            RecurringNotificationScheduler.removeNotification(for: rule)
                        }
                        try? modelContext.save()
                    }
                }
                .onDelete(perform: deleteRules)
            }
        }
        .navigationTitle("周期记账")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingRule = nil
                    showsEditor = true
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("新建周期规则")
                .accessibilityIdentifier("recurring_add_button")
            }
        }
        .sheet(isPresented: $showsEditor) {
            RecurringRuleEditorView(rule: editingRule)
        }
        .onAppear {
            if !catalog.isReady {
                catalog.refresh(from: modelContext)
            }
            try? RecurringRuleEngine.catchUp(in: modelContext)
        }
    }

    private func deleteRules(at offsets: IndexSet) {
        for index in offsets {
            let rule = rules[index]
            RecurringNotificationScheduler.removeNotification(for: rule)
            modelContext.delete(rule)
        }
        try? modelContext.save()
    }
}

struct RecurringRuleRowView: View {
    @Bindable var rule: RecurringRule
    let onEdit: () -> Void
    let onToggle: (Bool) -> Void

    private var amountColor: Color {
        rule.kind == .expense ? AppTheme.expense : AppTheme.income
    }

    private var signPrefix: String {
        rule.kind == .expense ? "-" : "+"
    }

    var body: some View {
        Button(action: onEdit) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(amountColor.opacity(0.12))
                        .frame(width: 42, height: 42)
                    Image(systemName: rule.kind == .expense ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(amountColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(rule.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)

                        if !rule.isEnabled {
                            Text("已停用")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.gray.opacity(0.15))
                                .foregroundStyle(AppTheme.secondaryText)
                                .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 6) {
                        Text(rule.categoryName)
                        Text("·")
                        Text(rule.accountName)
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)

                    Text(rule.frequencyDescription)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.blue)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Text("\(signPrefix)¥\(Decimal(rule.amountMinor) / 100)")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(amountColor)

                    Toggle("", isOn: Binding(
                        get: { rule.isEnabled },
                        set: { onToggle($0) }
                    ))
                    .labelsHidden()
                    .controlSize(.small)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RecurringRuleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog

    let existingRule: RecurringRule?

    @State private var name: String = ""
    @State private var kind: EntryKind = .expense
    @State private var amountText: String = ""
    @State private var selectedAccountID: UUID?
    @State private var selectedAccountName: String = ""
    @State private var selectedCategoryName: String = ""
    @State private var selectedCategorySourceID: String?
    @State private var note: String = ""

    @State private var frequency: RecurringFrequencyType = .monthly
    @State private var monthlyDay: Int = 15
    @State private var weeklyDay: Int = 2
    @State private var executionTime: Date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    @State private var startDate: Date = .now
    @State private var isAutoCommit: Bool = true
    @State private var notificationEnabled: Bool = true

    @State private var errorMessage: String? = nil

    init(rule: RecurringRule?) {
        self.existingRule = rule
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基础要素") {
                    TextField("规则名称（如：房租、宽带）", text: $name)

                    Picker("收支类型", selection: $kind) {
                        Text("支出").tag(EntryKind.expense)
                        Text("收入").tag(EntryKind.income)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, newKind in
                        setDefaultCategory(for: newKind)
                    }

                    HStack {
                        Text("金额")
                        Spacer()
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                    }

                    // Account Picker
                    let accounts = catalog.selectableAccounts(including: [selectedAccountID])
                    Picker("扣款账户", selection: $selectedAccountName) {
                        ForEach(accounts) { account in
                            Text("\(account.name)（\(account.typeName)）").tag(account.name)
                        }
                    }

                    // Category Picker
                    let roots = catalog.roots(kind: kind, ledgerID: nil)
                    Picker("记账分类", selection: $selectedCategoryName) {
                        ForEach(roots) { root in
                            let children = catalog.children(of: root)
                            if children.isEmpty {
                                Text(root.name).tag(root.name)
                            } else {
                                ForEach(children) { child in
                                    Text("\(root.name) - \(child.name)").tag(child.name)
                                }
                            }
                        }
                    }

                    TextField("备注（选填）", text: $note)
                }

                Section("周期与时间") {
                    Picker("执行周期", selection: $frequency) {
                        ForEach(RecurringFrequencyType.allCases, id: \.self) { type in
                            Text(type.title).tag(type)
                        }
                    }

                    if frequency == .monthly {
                        Picker("每月执行日", selection: $monthlyDay) {
                            ForEach(1...31, id: \.self) { day in
                                Text("\(day) 日").tag(day)
                            }
                        }
                    } else if frequency == .weekly {
                        Picker("每周执行日", selection: $weeklyDay) {
                            Text("周一").tag(2)
                            Text("周二").tag(3)
                            Text("周三").tag(4)
                            Text("周四").tag(5)
                            Text("周五").tag(6)
                            Text("周六").tag(7)
                            Text("周日").tag(1)
                        }
                    }

                    DatePicker("执行时间", selection: $executionTime, displayedComponents: .hourAndMinute)

                    DatePicker("起始日期", selection: $startDate, displayedComponents: .date)
                }

                Section("执行偏好") {
                    Toggle("自动入账", isOn: $isAutoCommit)
                    Text("开启后，到达指定时间由系统自动写入本地流水数据库。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)

                    Toggle("系统通知提醒", isOn: $notificationEnabled)
                    Text("到达预定时间通过本地日历通知弹出系统横幅（无需联网）。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle(existingRule == nil ? "新建周期规则" : "编辑周期规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveRule() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("recurring_save_button")
                }
            }
            .onAppear(perform: setupInitialValues)
        }
    }

    private func setupInitialValues() {
        if !catalog.isReady {
            catalog.refresh(from: modelContext)
        }

        if let rule = existingRule {
            name = rule.name
            kind = rule.kind
            amountText = "\(Decimal(rule.amountMinor) / 100)"
            selectedAccountID = rule.accountID
            selectedAccountName = rule.accountName
            selectedCategoryName = rule.categoryName
            selectedCategorySourceID = rule.categorySourceIdentifier
            note = rule.note
            frequency = rule.frequency
            monthlyDay = rule.frequencyValue
            weeklyDay = rule.frequencyValue
            startDate = rule.startDate
            isAutoCommit = rule.isAutoCommit
            notificationEnabled = rule.notificationEnabled

            let cal = Calendar.current
            executionTime = cal.date(bySettingHour: rule.executionHour, minute: rule.executionMinute, second: 0, of: .now) ?? .now
        } else {
            let accounts = catalog.selectableAccounts(including: [])
            if let first = accounts.first {
                selectedAccountID = first.id
                selectedAccountName = first.name
            }
            setDefaultCategory(for: kind)
        }
    }

    private func setDefaultCategory(for kind: EntryKind) {
        let roots = catalog.roots(kind: kind, ledgerID: nil)
        if let first = roots.first {
            let children = catalog.children(of: first)
            selectedCategoryName = children.first?.name ?? first.name
            selectedCategorySourceID = children.first?.sourceIdentifier ?? first.sourceIdentifier
        }
    }

    private func saveRule() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "请输入规则名称"
            return
        }

        guard let amount = Double(amountText), amount > 0 else {
            errorMessage = "请输入有效的金额"
            return
        }
        let minor = Int64(round(amount * 100))

        guard !selectedAccountName.isEmpty else {
            errorMessage = "请选择扣款账户"
            return
        }

        guard !selectedCategoryName.isEmpty else {
            errorMessage = "请选择记账分类"
            return
        }

        let accounts = catalog.selectableAccounts(including: [selectedAccountID])
        let account = accounts.first(where: { $0.name == selectedAccountName })
        let accID = account?.id ?? selectedAccountID

        let cal = Calendar.current
        let hour = cal.component(.hour, from: executionTime)
        let minute = cal.component(.minute, from: executionTime)

        let freqValue: Int
        switch frequency {
        case .monthly: freqValue = monthlyDay
        case .weekly: freqValue = weeklyDay
        case .daily: freqValue = 1
        case .yearly: freqValue = 1
        }

        Task { @MainActor in
            if notificationEnabled {
                _ = await RecurringNotificationScheduler.requestAuthorizationIfNeeded()
            }

            if let rule = existingRule {
                rule.name = trimmedName
                rule.kind = kind
                rule.amountMinor = minor
                rule.accountName = selectedAccountName
                rule.accountID = accID
                rule.categoryName = selectedCategoryName
                rule.categorySourceIdentifier = selectedCategorySourceID
                rule.note = note
                rule.frequency = frequency
                rule.frequencyValue = freqValue
                rule.executionHour = hour
                rule.executionMinute = minute
                rule.startDate = startDate
                rule.isAutoCommit = isAutoCommit
                rule.notificationEnabled = notificationEnabled
                rule.updatedAt = .now
                RecurringNotificationScheduler.scheduleNotification(for: rule)
            } else {
                let newRule = RecurringRule(
                    name: trimmedName,
                    kind: kind,
                    amountMinor: minor,
                    categoryName: selectedCategoryName,
                    categorySourceIdentifier: selectedCategorySourceID,
                    accountName: selectedAccountName,
                    accountID: accID,
                    note: note,
                    frequency: frequency,
                    frequencyValue: freqValue,
                    executionHour: hour,
                    executionMinute: minute,
                    startDate: startDate,
                    isAutoCommit: isAutoCommit,
                    isEnabled: true,
                    notificationEnabled: notificationEnabled
                )
                modelContext.insert(newRule)
                RecurringNotificationScheduler.scheduleNotification(for: newRule)
            }

            try? modelContext.save()
            try? RecurringRuleEngine.catchUp(in: modelContext)
            dismiss()
        }
    }
}
