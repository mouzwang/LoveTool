import SwiftData
import SwiftUI

struct RecurringRuleListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog
    @Query(sort: [SortDescriptor(\RecurringRule.createdAt, order: .reverse)])
    private var rules: [RecurringRule]

    private struct EditorTarget: Identifiable {
        let id = UUID()
        let rule: RecurringRule?
    }
    @State private var editorTarget: EditorTarget?
    @State private var pendingConfirmation: RecurringRuleEngine.PendingOccurrence?
    @State private var errorMessage: String?
    @State private var now = Date.now

    private var pending: [RecurringRuleEngine.PendingOccurrence] {
        RecurringRuleEngine.pendingOccurrences(rules: rules, now: now)
    }

    var body: some View {
        List {
            if !pending.isEmpty {
                Section("待确认入账") {
                    ForEach(pending) { occurrence in
                        Button {
                            pendingConfirmation = occurrence
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(occurrence.rule.name).font(.headline)
                                    Spacer()
                                    Text(MoneyValue.formatted(occurrence.rule.amountMinor, currencyCode: occurrence.rule.currencyCode))
                                        .foregroundStyle(occurrence.rule.kind == .expense ? AppTheme.expense : AppTheme.income)
                                }
                                Text(occurrence.dueDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline).foregroundStyle(AppTheme.secondaryText)
                                Text("\(occurrence.rule.accountName) · \(occurrence.rule.categoryName)")
                                    .font(.caption).foregroundStyle(AppTheme.secondaryText)
                                Text(occurrence.remainingCount > 1 ? "共 \(occurrence.remainingCount) 笔待确认，先处理最早一笔" : "核对后确认入账")
                                    .font(.caption).foregroundStyle(AppTheme.blue)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recurring_pending_\(occurrence.rule.name)")
                    }
                }
            }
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
                Section("周期规则") {
                    ForEach(rules) { rule in
                        RecurringRuleRowView(rule: rule) {
                            editorTarget = EditorTarget(rule: rule)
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
        }
        .navigationTitle("周期记账")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorTarget = EditorTarget(rule: nil)
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("新建周期规则")
                .accessibilityIdentifier("recurring_add_button")
            }
        }
        .sheet(item: $editorTarget, onDismiss: {
            do { try RecurringRuleEngine.catchUp(in: modelContext) }
            catch { errorMessage = error.localizedDescription }
            now = .now
        }) { target in
            RecurringRuleEditorView(rule: target.rule)
        }
        .alert("确认周期账目", isPresented: Binding(
            get: { pendingConfirmation != nil },
            set: { if !$0 { pendingConfirmation = nil } }
        ), presenting: pendingConfirmation) { occurrence in
            Button("取消", role: .cancel) { pendingConfirmation = nil }
            Button("确认入账") {
                do {
                    _ = try RecurringRuleEngine.confirm(occurrence, in: modelContext)
                    catalog.refresh(from: modelContext)
                } catch { errorMessage = error.localizedDescription }
                pendingConfirmation = nil
                now = .now
            }
        } message: { occurrence in
            Text("\(occurrence.rule.name)\n\(MoneyValue.formatted(occurrence.rule.amountMinor, currencyCode: occurrence.rule.currencyCode)) · \(occurrence.rule.accountName) · \(occurrence.rule.categoryName)\n\(occurrence.dueDate.formatted(date: .abbreviated, time: .shortened))\n\(occurrence.rule.note)")
        }
        .alert("无法入账", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .onAppear {
            if !catalog.isReady {
                catalog.refresh(from: modelContext)
            }
            do { try RecurringRuleEngine.catchUp(in: modelContext) }
            catch { errorMessage = error.localizedDescription }
            now = .now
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
        HStack(spacing: 12) {
            Button(action: onEdit) {
                HStack(spacing: 12) {
                    Image(systemName: rule.kind == .expense ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                        .font(.system(size: 24)).foregroundStyle(amountColor)
                        .frame(width: 42, height: 42)
                        .background(amountColor.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rule.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary)
                        Text("\(rule.categoryName) · \(rule.accountName)")
                            .font(.caption).foregroundStyle(AppTheme.secondaryText)
                        Text(rule.isEnabled ? (rule.isAutoCommit ? "自动入账" : "确认后入账") : "已停用")
                            .font(.caption2).foregroundStyle(AppTheme.secondaryText)
                        Text(rule.frequencyDescription).font(.caption2).foregroundStyle(AppTheme.blue)
                    }
                    Spacer(minLength: 4)
                    Text("\(signPrefix)\(MoneyValue.formatted(rule.amountMinor, currencyCode: rule.currencyCode))")
                        .font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(amountColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recurring_rule_\(rule.name)")
            Toggle("启用\(rule.name)", isOn: Binding(get: { rule.isEnabled }, set: { onToggle($0) }))
                .labelsHidden().controlSize(.small)
        }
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
    private enum InputField: Hashable { case name, amount, note }
    @FocusState private var focusedField: InputField?

    init(rule: RecurringRule?) {
        self.existingRule = rule
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基础要素") {
                    TextField("规则名称（如：房租、宽带）", text: $name)
                        .accessibilityIdentifier("recurring_name_field")
                        .focused($focusedField, equals: .name)

                    Picker("收支类型", selection: $kind) {
                        Text("支出").tag(EntryKind.expense)
                        Text("收入").tag(EntryKind.income)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, newKind in
                        validateCategorySelection(for: newKind)
                    }

                    HStack {
                        Text("金额")
                        Spacer()
                        TextField("0.00", text: $amountText)
                            .accessibilityIdentifier("recurring_amount_field")
                            .focused($focusedField, equals: .amount)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                    }

                    // Account Picker
                    let accounts = catalog.selectableAccounts(including: [selectedAccountID])
                    Picker("扣款账户", selection: $selectedAccountID) {
                        ForEach(accounts) { account in
                            let ledgerName = catalog.ledgers.first { $0.id == account.ledgerID }?.name ?? ""
                            Text("\(account.name) · \(ledgerName)").tag(Optional(account.id))
                        }
                    }
                    .onChange(of: selectedAccountID) { _, id in
                        selectedAccountName = catalog.accounts.first { $0.id == id }?.name ?? ""
                        validateCategorySelection(for: kind)
                    }

                    let roots = catalog.roots(kind: kind, ledgerID: catalog.accounts.first { $0.id == selectedAccountID }?.ledgerID)
                    Picker("记账分类", selection: $selectedCategorySourceID) {
                        ForEach(roots) { root in
                            Text(root.name).tag(root.sourceIdentifier)
                            ForEach(catalog.children(of: root)) { child in
                                Text("\(root.name) - \(child.name)").tag(child.sourceIdentifier)
                            }
                        }
                    }
                    .onChange(of: selectedCategorySourceID) { _, sourceID in
                        if let sourceID, let match = (roots + roots.flatMap(catalog.children(of:))).first(where: { $0.sourceIdentifier == sourceID }) {
                            selectedCategoryName = match.name
                        }
                    }
                    .accessibilityIdentifier("recurring_category_picker")
                    TextField("备注（选填）", text: $note)
                        .focused($focusedField, equals: .note)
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
                        .accessibilityIdentifier("recurring_auto_commit")
                    Text(isAutoCommit ? "开启后，打开 App 时自动补记到期账目。" : "关闭后，到期账目保留在待确认列表，核对后逐笔入账。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)

                    Toggle("系统通知提醒", isOn: $notificationEnabled)
                        .accessibilityIdentifier("recurring_notification")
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existingRule == nil ? "新建周期规则" : "编辑周期规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                        .accessibilityIdentifier("recurring_keyboard_done")
                }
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
            validateCategorySelection(for: rule.kind)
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

    private func validateCategorySelection(for kind: EntryKind) {
        let ledgerID = catalog.accounts.first { $0.id == selectedAccountID }?.ledgerID
        if let existing = catalog.matchingCategory(kind: kind, ledgerID: ledgerID, sourceIdentifier: selectedCategorySourceID, name: selectedCategoryName) {
            selectedCategoryName = existing.name
            selectedCategorySourceID = existing.sourceIdentifier
            return
        }
        for candidate in CategorySymbolResolver.compatibleNames(for: selectedCategoryName) {
            if let match = catalog.matchingCategory(kind: kind, ledgerID: ledgerID, sourceIdentifier: nil, name: candidate) {
                selectedCategoryName = match.name
                selectedCategorySourceID = match.sourceIdentifier
                return
            }
        }
        setDefaultCategory(for: kind)
    }

    private func setDefaultCategory(for kind: EntryKind) {
        let roots = catalog.roots(kind: kind, ledgerID: catalog.accounts.first { $0.id == selectedAccountID }?.ledgerID)
        selectedCategoryName = roots.first?.name ?? ""
        selectedCategorySourceID = roots.first?.sourceIdentifier
    }

    private func saveRule() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "请输入规则名称"
            return
        }

        guard let minor = RecurringRuleEngine.amountMinor(from: amountText) else {
            errorMessage = "请输入有效的金额"
            return
        }

        guard !selectedAccountName.isEmpty else {
            errorMessage = "请选择扣款账户"
            return
        }

        guard !selectedCategoryName.isEmpty else {
            errorMessage = "请选择记账分类"
            return
        }

        let accounts = catalog.selectableAccounts(including: [selectedAccountID])
        let account = accounts.first(where: { $0.id == selectedAccountID })
        let accID = account?.id ?? selectedAccountID
        guard let accID, let liveAccount = try? modelContext.fetch(FetchDescriptor<Account>(predicate: #Predicate { $0.id == accID })).first else {
            errorMessage = "请选择有效账户"
            return
        }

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
                rule.currencyCode = liveAccount.currencyCode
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
                rule.ledger = liveAccount.ledger
                RecurringNotificationScheduler.scheduleNotification(for: rule)
            } else {
                let newRule = RecurringRule(
                    name: trimmedName,
                    kind: kind,
                    amountMinor: minor,
                    currencyCode: liveAccount.currencyCode,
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
                    notificationEnabled: notificationEnabled,
                    ledger: liveAccount.ledger
                )
                modelContext.insert(newRule)
                RecurringNotificationScheduler.scheduleNotification(for: newRule)
            }

            do {
                try modelContext.save()
                dismiss()
            } catch { errorMessage = "保存失败：\(error.localizedDescription)" }
        }
    }
}
