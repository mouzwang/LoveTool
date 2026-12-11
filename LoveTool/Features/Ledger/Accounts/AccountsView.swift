import SwiftData
import SwiftUI

struct AccountsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Environment(RowSwipeController.self) private var swipeController
    @Query(
        filter: #Predicate<Account> { account in !account.isArchived },
        sort: \Account.sortOrder
    ) private var accounts: [Account]
    @State private var collapsedGroups: Set<AccountGroup> = []
    @State private var path: [UUID] = []
    @State private var groupOrder: [AccountGroup] = AccountGroupOrder.load()
    @State private var showSortView = false
    @State private var showGlobalSearch = false
    let onAdd: () -> Void
    let onNavigationDepthChanged: (Bool) -> Void

    init(onAdd: @escaping () -> Void, onNavigationDepthChanged: @escaping (Bool) -> Void = { _ in }) {
        self.onAdd = onAdd
        self.onNavigationDepthChanged = onNavigationDepthChanged
    }

    var body: some View {
        let activeLedgerID = ledgerManager.displayedLedger(in: modelContext).id
        let currentAccounts = accounts.filter { $0.ledger?.id == activeLedgerID }
        let balanceByID = Dictionary(uniqueKeysWithValues: currentAccounts.map {
            ($0.id, $0.currentBalanceMinor ?? $0.openingBalanceMinor)
        })
        let accountsByGroup = AccountGrouping.group(currentAccounts)
        let totals = currentAccounts.reduce(into: (assets: Int64.zero, liabilities: Int64.zero)) { result, account in
            guard account.includesInNetWorth else { return }
            let bal = balanceByID[account.id] ?? 0
            if bal > 0 {
                result.assets += bal
            } else if bal < 0 {
                result.liabilities -= bal
            }
        }
        let totalAssetsMinor = totals.assets
        let totalLiabilitiesMinor = totals.liabilities
        let totalMinor = totalAssetsMinor - totalLiabilitiesMinor

        let payableAccounts = accountsByGroup[.payable] ?? []
        let totalBorrowedMinor = abs(payableAccounts.reduce(0) { $0 + (balanceByID[$1.id] ?? 0) })
        let receivableAccounts = accountsByGroup[.receivable] ?? []
        let totalLentMinor = abs(receivableAccounts.reduce(0) { $0 + (balanceByID[$1.id] ?? 0) })

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Button(action: onAdd) {
                            Image(systemName: "plus")
                                .frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("添加账户")
                        .accessibilityIdentifier("添加账户")
                        Spacer()
                        HStack(spacing: 18) {
                            Button(action: { showGlobalSearch = true }) {
                                Image(systemName: "magnifyingglass")
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("全局搜索")
                            .accessibilityIdentifier("assets_search_button")

                            Button(action: { showSortView = true }) {
                                Image(systemName: "ellipsis.circle.fill")
                                    .frame(width: 28, height: 28)
                            }
                            .accessibilityLabel("更多选项")
                            .accessibilityIdentifier("assets_more_button")
                        }
                    }
                    .frame(height: 28)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(AppTheme.blue)

                    HStack {
                        Text("资产")
                            .font(.system(size: 28, weight: .bold))
                            .accessibilityIdentifier("assets_title")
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
                        .accessibilityIdentifier("assets_avatar_button")
                    }
                    .frame(height: 38)

                    SummaryCard(
                        title: "净资产",
                        value: MoneyValue.formatted(totalMinor),
                        firstFooter: "总资产 \(MoneyValue.formatted(totalAssetsMinor))",
                        secondFooter: "总负债 \(MoneyValue.formatted(totalLiabilitiesMinor))",
                        tint: AppTheme.blue
                    )

                    HStack(spacing: 12) {
                        BorrowCard(
                            title: "总借入",
                            amountMinor: totalBorrowedMinor,
                            symbol: "arrow.down",
                            tint: AppTheme.expense
                        )
                        BorrowCard(
                            title: "总借出",
                            amountMinor: totalLentMinor,
                            symbol: "arrow.up",
                            tint: AppTheme.income
                        )
                    }

                    if currentAccounts.isEmpty {
                        Text("暂无数据")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(hex: "D5D5D7"))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 58)
                    } else {
                        LazyVStack(spacing: 20) {
                            ForEach(groupOrder) { group in
                                let groupAccounts = accountsByGroup[group] ?? []
                                if !groupAccounts.isEmpty {
                                    AccountGroupSection(
                                        group: group,
                                        accounts: groupAccounts,
                                        balances: groupAccounts.map { balanceByID[$0.id] ?? 0 },
                                        isCollapsed: collapsedGroups.contains(group),
                                        onToggle: {
                                            withAnimation(.easeInOut(duration: 0.18)) {
                                                if collapsedGroups.contains(group) {
                                                    collapsedGroups.remove(group)
                                                } else {
                                                    collapsedGroups.insert(group)
                                                }
                                            }
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 110)
            }
            .background(AppTheme.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { accountID in
                if let account = currentAccounts.first(where: { $0.id == accountID }) {
                    AccountDetailView(account: account)
                        .onAppear { swipeController.closeAll() }
                } else {
                    ContentUnavailableView("账户不存在", systemImage: "wallet.pass")
                }
            }
            .onChange(of: path) { _, newPath in
                onNavigationDepthChanged(!newPath.isEmpty)
            }
            .task {
                // Scene restoration can relaunch directly into a pushed
                // destination; onChange never fires for the initial value.
                onNavigationDepthChanged(!path.isEmpty)
            }
            .sheet(isPresented: $showSortView, onDismiss: {
                groupOrder = AccountGroupOrder.load()
            }) {
                AccountSortView(accounts: currentAccounts)
            }
            .sheet(isPresented: $showGlobalSearch) {
                GlobalSearchView()
            }
        }
    }
}

enum AccountGrouping {
    static func group(_ accounts: [Account]) -> [AccountGroup: [Account]] {
        Dictionary(grouping: accounts, by: \Account.group)
    }
}

private struct AccountGroupSection: View {
    let group: AccountGroup
    let accounts: [Account]
    let balances: [Int64]
    let isCollapsed: Bool
    let onToggle: () -> Void

    private static let countTextColor = Color(hex: "9A9B9E")
    private static let totalTextColor = Color(hex: "A6A7A9")
    private static let badgeTextColor = Color(hex: "A5A6A8")
    private static let badgeBackgroundColor = Color(hex: "F1F1F2")
    private static let typeTextColor = Color(hex: "A1A2A5")

    private var totalMinor: Int64 {
        balances.reduce(0, +)
    }

    private var displayedTotalMinor: Int64 {
        group == .credit || group == .payable ? abs(totalMinor) : totalMinor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onToggle) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(group.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.primary)
                    Text("（\(accounts.count)）")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Self.countTextColor)
                    Spacer()
                    Text("\(group.balancePrefix): \(MoneyValue.formatted(displayedTotalMinor))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Self.totalTextColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Self.totalTextColor)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.tactile)

            if !isCollapsed {
                VStack(spacing: 0) {
                    ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                        NavigationLink(value: account.id) {
                            HStack(spacing: 12) {
                                LedgerAccountIconView(account: account, size: 40)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(account.name)
                                            .font(.system(size: 16, weight: .semibold))
                                        if !account.includesInNetWorth {
                                            Text("不计入")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(Self.badgeTextColor)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(Self.badgeBackgroundColor, in: RoundedRectangle(cornerRadius: 5))
                                        }
                                    }
                                    Text(account.typeName)
                                        .font(.system(size: 13))
                                        .foregroundStyle(Self.typeTextColor)
                                }
                                Spacer(minLength: 8)
                                Text(MoneyValue.formatted(balances[index]))
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("account-row-\(account.name)")
                        }
                        .buttonStyle(.tactile)
                        if index < accounts.count - 1 {
                            Divider().padding(.leading, 68)
                        }
                    }
                }
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }
}

private struct BorrowCard: View {
    let title: String
    let amountMinor: Int64
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(.secondary)
                Text(MoneyValue.formatted(amountMinor))
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier(title == "总借入" ? "assets_total_borrow_in_amount" : "assets_total_borrow_out_amount")
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(title == "总借入" ? "assets_total_borrow_in_card" : "assets_total_borrow_out_card")
    }
}

private struct AccountDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showsArchiveConfirmation = false
    @State private var showsEditor = false
    @State private var showsBalanceAdjustment = false
    @State private var showsBalanceInfoBanner = true
    @State private var saveError: String?
    @State private var postingLimit = 500
    @State private var showsPostings = false
    @Environment(TransactionComposer.self) private var composer
    let account: Account
    @State private var showsAIAssistant = false
    @State private var aiSession: AIAssistantSession?

    init(account: Account) {
        self.account = account
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(spacing: 16) {
                    accountCard

                    if showsBalanceInfoBanner {
                        HStack(spacing: 7) {
                            Image(systemName: "info.circle.fill")
                            Text("关于金额调整")
                            Spacer()
                            Button {
                                showsBalanceInfoBanner = false
                            } label: {
                                Image(systemName: "xmark")
                                    .padding(4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "B0B1B3"))
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            showsBalanceAdjustment = true
                        }
                    }

                    if showsPostings {
                        AccountPostingsSection(
                            accountID: account.id,
                            currentBalanceMinor: account.currentBalanceMinor ?? account.openingBalanceMinor,
                            currencyCode: account.currencyCode,
                            limit: postingLimit,
                            onLoadMore: { postingLimit += 500 }
                        )
                    } else {
                        AccountPostingsPlaceholder()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
            }
            .background(AppTheme.canvas)

            // Floating action buttons
            VStack(spacing: 12) {
                BookkeepingActionButton(isAI: true) {
                    if aiSession == nil {
                        aiSession = AIAssistantSession(defaultAccountID: account.id)
                    }
                    showsAIAssistant = true
                }
                BookkeepingActionButton {
                    composer.presentNew(accountID: account.id)
                }
            }
            .padding(.trailing, 22)
            .padding(.bottom, 26)
        }
        .task {
            await Task.yield()
            showsPostings = true
        }
        .navigationTitle("账户详情")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsBalanceAdjustment) {
            AccountBalanceAdjustSheet(account: account)
        }
        .sheet(isPresented: $showsAIAssistant) {
            AIAssistantView(
                session: aiSession ?? AIAssistantSession(defaultAccountID: account.id),
                defaultAccountName: account.name
            )
        }
        .confirmationDialog("确定归档这个账户？", isPresented: $showsArchiveConfirmation, titleVisibility: .visible) {
            Button("归档", role: .destructive, action: archiveAccount)
            Button("取消", role: .cancel) {}
        } message: {
            Text("历史流水会保留，记账时将不再显示此账户。")
        }
        .alert("归档失败", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .navigationDestination(isPresented: $showsEditor) {
            AccountEditView(account: account)
        }
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                LedgerAccountIconView(account: account, size: 46)
                Text(account.name).font(.system(size: 19, weight: .bold))
                Spacer()
                Menu {
                    Button("修改") { showsEditor = true }
                    Button("归档账户", role: .destructive) { showsArchiveConfirmation = true }
                } label: {
                    Text("更多")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color(hex: "F0F1F1"), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("账户余额 (\(account.currencyCode))")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: "A1A2A5"))
                HStack(alignment: .center, spacing: 8) {
                    Text(MoneyValue.formatted(account.currentBalanceMinor ?? account.openingBalanceMinor, currencyCode: account.currencyCode))
                        .font(.custom("DINAlternate-Bold", size: 32, relativeTo: .title))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)

                    Button {
                        showsBalanceAdjustment = true
                    } label: {
                        Image(systemName: "pencil.line")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(hex: "909296"))
                            .padding(6)
                            .background(Color(hex: "F2F3F5"), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("调整账户余额")

                    Spacer(minLength: 4)
                }
            }
        }
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func archiveAccount() {
        account.isArchived = true
        account.updatedAt = .now
        do {
            try modelContext.save()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct AccountBalanceAdjustSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let account: Account

    @State private var balanceText: String
    @State private var isNegative: Bool = false
    @State private var createAdjustmentEntry: Bool = true
    @State private var adjustNote: String = "余额调整"
    @State private var errorMessage: String?
    @FocusState private var isFieldFocused: Bool

    init(account: Account) {
        self.account = account
        let current = account.currentBalanceMinor ?? account.openingBalanceMinor
        _isNegative = State(initialValue: current < 0)
        let absVal = current.magnitude
        let initialString = "\(absVal / 100).\(String(format: "%02llu", absVal % 100))"
        _balanceText = State(initialValue: initialString)
    }

    private var currentBalanceMinor: Int64 {
        account.currentBalanceMinor ?? account.openingBalanceMinor
    }

    private var newBalanceMinor: Int64? {
        guard let absUnits = MoneyValue.minorUnits(from: balanceText, allowsNegative: false) else { return nil }
        return isNegative ? -absUnits : absUnits
    }

    private var differenceMinor: Int64? {
        guard let newBal = newBalanceMinor else { return nil }
        return newBal - currentBalanceMinor
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Account Info Card
                    HStack(spacing: 14) {
                        LedgerAccountIconView(account: account, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.name)
                                .font(.system(size: 17, weight: .bold))
                            Text("当前记录余额：\(MoneyValue.formatted(currentBalanceMinor, currencyCode: account.currencyCode))")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            if account.openingBalanceMinor != 0 {
                                Text("含期初余额：\(MoneyValue.formatted(account.openingBalanceMinor, currencyCode: account.currencyCode))")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Input Card
                    VStack(alignment: .leading, spacing: 12) {
                        Text("调整后实际余额")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Button {
                                isNegative.toggle()
                            } label: {
                                Text(isNegative ? "- ¥" : "¥")
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(isNegative ? AppTheme.expense : Color(hex: "1F2024"))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color(hex: "F2F3F5"), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)

                            TextField("0.00", text: $balanceText)
                                .font(.custom("DINAlternate-Bold", size: 34, relativeTo: .largeTitle))
                                .monospacedDigit()
                                .keyboardType(.decimalPad)
                                .focused($isFieldFocused)

                            if !balanceText.isEmpty {
                                Button {
                                    balanceText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(Color(hex: "C4C5C8"))
                                        .font(.system(size: 18))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider()

                        // Difference preview
                        if let diff = differenceMinor {
                            HStack(spacing: 6) {
                                Image(systemName: diff == 0 ? "checkmark.circle.fill" : (diff > 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill"))
                                if diff == 0 {
                                    Text("差额：¥0.00（余额无变动）")
                                } else {
                                    let sign = diff > 0 ? "+" : ""
                                    Text("差额：\(sign)\(MoneyValue.formatted(diff, currencyCode: account.currencyCode))")
                                }
                                Spacer()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(diff == 0 ? Color.secondary : (diff > 0 ? AppTheme.income : AppTheme.expense))
                        } else {
                            Text("请输入有效金额")
                                .font(.system(size: 13))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(18)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Options Card
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("生成平账流水记录", isOn: $createAdjustmentEntry)
                            .font(.system(size: 15, weight: .semibold))

                        if createAdjustmentEntry {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("流水备注")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                TextField("余额调整", text: $adjustNote)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color(hex: "F7F8F9"), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }

                        Text(createAdjustmentEntry
                             ? "开启后将在历史明细中生成一笔“调整”流水记录，方便对账与追溯。"
                             : "关闭后将直接对齐账户期初金额，流水列表中不会多出记录。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: "9A9B9E"))
                            .lineSpacing(2)
                    }
                    .padding(18)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(16)
            }
            .background(AppTheme.canvas)
            .navigationTitle("调整账户余额")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: saveAdjustment)
                        .fontWeight(.semibold)
                        .disabled(newBalanceMinor == nil)
                }
            }
            .alert("调整失败", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear {
                isFieldFocused = true
            }
        }
    }

    private func saveAdjustment() {
        guard let newBal = newBalanceMinor else { return }
        let diff = newBal - currentBalanceMinor

        do {
            if createAdjustmentEntry && diff != 0 {
                let noteText = adjustNote.trimmingCharacters(in: .whitespacesAndNewlines)
                let draft = TransactionDraft(
                    kind: .adjustment,
                    amountMinor: diff,
                    categoryName: "余额调整",
                    categorySourceIdentifier: nil,
                    note: noteText.isEmpty ? "余额调整" : noteText,
                    occurredAt: .now,
                    sourceAccount: account,
                    destinationAccount: nil,
                    ledger: account.ledger
                )
                _ = try TransactionWriter.save(draft: draft, in: modelContext)
            } else {
                let accountID = account.id
                let confirmed = EntryStatus.confirmed.rawValue
                var descriptor = FetchDescriptor<Posting>(
                    predicate: #Predicate<Posting> { posting in
                        posting.accountIdentifier == accountID && posting.entryStatusRaw == confirmed
                    }
                )
                descriptor.propertiesToFetch = [\.amountMinor]
                let confirmedPostings = try modelContext.fetch(descriptor)
                let sum = confirmedPostings.reduce(into: Int64.zero) { $0 += $1.amountMinor }
                account.openingBalanceMinor = newBal - sum
                account.currentBalanceMinor = newBal
                account.updatedAt = .now
                try ChangeJournal.recordAccount(account, op: .upsert, in: modelContext)
                try modelContext.save()
                Task { await GlobalSearchEngine.shared.invalidate() }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AccountEditView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let account: Account

    @State private var name: String
    @State private var note: String
    @State private var group: AccountGroup
    @State private var kind: AccountKind
    @State private var typeName: String
    @State private var systemSymbol: String
    @State private var colorHex: String
    @State private var includesInNetWorth: Bool
    @State private var isSelectable: Bool
    @State private var showsTypePicker = false
    @State private var saveError: String?

    init(account: Account) {
        self.account = account
        _name = State(initialValue: account.name)
        _note = State(initialValue: account.note)
        _group = State(initialValue: account.group)
        _kind = State(initialValue: account.kind)
        _typeName = State(initialValue: account.typeName)
        _systemSymbol = State(initialValue: account.systemSymbol)
        _colorHex = State(initialValue: account.colorHex)
        _includesInNetWorth = State(initialValue: account.includesInNetWorth)
        _isSelectable = State(initialValue: account.isSelectable)
    }

    var body: some View {
        Form {
            Section {
                Button {
                    showsTypePicker = true
                } label: {
                    HStack(spacing: 13) {
                        LedgerAccountIconView(name: name, typeName: typeName, systemSymbol: systemSymbol, colorHex: colorHex, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.title)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(typeName)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)

                LabeledContent("账户名称") {
                    TextField("账户名称", text: $name)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("账户备注") {
                    TextField("点击填写备注（可不填）", text: $note)
                        .multilineTextAlignment(.trailing)
                }
            }

            Section {
                LabeledContent("账户余额", value: MoneyValue.formatted(account.currentBalanceMinor ?? account.openingBalanceMinor))
                if account.openingBalanceMinor != 0 {
                    LabeledContent("期初余额", value: MoneyValue.formatted(account.openingBalanceMinor, currencyCode: account.currencyCode))
                }
                LabeledContent("账户币种", value: account.currencyCode == "CNY" ? "人民币 (CNY)" : account.currencyCode)
                Toggle("计入总资产", isOn: $includesInNetWorth)
            }

            Section {
                Toggle("记账时可被选择", isOn: $isSelectable)
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.canvas)
        .navigationTitle("修改账户")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: save).fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $showsTypePicker) {
            AccountTypeSelectionSheet(selectedTypeName: typeName) { option, bank in
                let oldTypeName = self.typeName
                self.group = option.group
                self.kind = option.kind
                let newTypeName = bank?.name ?? option.name
                self.typeName = newTypeName
                self.systemSymbol = bank?.brandAssetName ?? option.systemSymbol
                self.colorHex = bank?.colorHex ?? option.colorHex
                if name.isEmpty || name == oldTypeName {
                    name = newTypeName
                }
            }
        }
        .alert("保存失败", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            saveError = "请输入账户名称"
            return
        }
        account.name = trimmedName
        account.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        account.group = group
        account.kind = kind
        account.typeName = typeName
        account.systemSymbol = systemSymbol
        account.colorHex = colorHex
        account.includesInNetWorth = includesInNetWorth
        account.isSelectable = isSelectable
        account.updatedAt = .now
        do {
            try ChangeJournal.recordAccount(account, op: .upsert, in: modelContext)
            try modelContext.save()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct AccountPostingsPlaceholder: View {
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                RoundedRectangle(cornerRadius: 5).frame(width: 92, height: 20)
                Spacer()
                RoundedRectangle(cornerRadius: 5).frame(width: 74, height: 30)
            }
            Divider()
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 12) {
                    Circle().frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 7) {
                        RoundedRectangle(cornerRadius: 4).frame(width: 84, height: 14)
                        RoundedRectangle(cornerRadius: 4).frame(width: 112, height: 10)
                    }
                    Spacer()
                    RoundedRectangle(cornerRadius: 4).frame(width: 72, height: 14)
                }
            }
        }
        .foregroundStyle(Color(hex: "ECEDEF"))
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityHidden(true)
    }
}

private enum AccountDateFormats {
    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    static let daySectionFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("MMddEEEE")
        return formatter
    }()

    static let monthTitleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("yyyyMM")
        return formatter
    }()

    static let monthRangeDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("MMdd")
        return formatter
    }()
}

struct AccountPostingItem: Identifiable, Sendable {
    struct CacheSignature: Equatable, Sendable {
        let entryUpdatedAt: Date?
        let refundedMinor: Int64
        let balanceMinor: Int64
        let categoryName: String
        let note: String
        let transferRoute: String?
        let discountMinor: Int64?
        let originalAmountMinor: Int64?
        let amountMinor: Int64
        let currencyCode: String
    }

    let id: UUID
    let posting: Posting
    let signature: CacheSignature
    let balanceMinor: Int64
    let categoryName: String
    let kind: EntryKind
    let timeText: String
    let note: String
    let transferRoute: String?
    let amountText: String
    let balanceText: String
    let isPositive: Bool
    let refundedMinor: Int64
    let sourceIdentifier: String?
    let ledgerID: UUID?
    let originalAmountText: String?
    let discountText: String?
}

struct AccountDaySection: Identifiable {
    let date: Date
    let dateText: String
    let outflowText: String?
    let items: [AccountPostingItem]
    var id: Date { date }
}

struct AccountMonthSection: Identifiable {
    let monthStart: Date
    let interval: DateInterval
    let monthTitle: String
    let dateRangeText: String
    let outflowText: String
    let inflowText: String
    let daySections: [AccountDaySection]
    var id: Date { monthStart }
}

@MainActor
enum AccountPostingsSectionBuilder {
    static func build(
        postings displayed: [Posting],
        currentBalanceMinor: Int64,
        currencyCode: String,
        itemCache: inout [UUID: AccountPostingItem],
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> [AccountMonthSection] {
        let trace = PerformanceTrace.begin("LedgerAccountDetailLoad")
        defer { trace.end() }

        guard !displayed.isEmpty else {
            itemCache.removeAll()
            return []
        }

        var runningBalances: [UUID: Int64] = [:]
        runningBalances.reserveCapacity(displayed.count)
        var balance = currentBalanceMinor
        var transferEntryIDs = Set<UUID>()
        var visibleIDs = Set<UUID>()
        visibleIDs.reserveCapacity(displayed.count)

        for posting in displayed {
            visibleIDs.insert(posting.id)
            runningBalances[posting.id] = balance
            balance -= posting.amountMinor
            if EntryKind(rawValue: posting.entryKindRaw ?? "") == .transfer {
                if let entryID = posting.entryIdentifier ?? posting.entry?.id {
                    transferEntryIDs.insert(entryID)
                }
            }
        }

        // Batch-fetch transfer counterparty postings and account names once instead of per-row faulting.
        var accountNameByID: [UUID: String] = [:]
        var transferPostingsByEntryID: [UUID: [Posting]] = [:]
        if !transferEntryIDs.isEmpty {
            var accountDescriptor = FetchDescriptor<Account>()
            accountDescriptor.propertiesToFetch = [\.id, \.name]
            let allAccounts = (try? context.fetch(accountDescriptor)) ?? []
            accountNameByID = Dictionary(uniqueKeysWithValues: allAccounts.map { ($0.id, $0.name) })

            let idList: [UUID?] = transferEntryIDs.map(Optional.some)
            var transferDescriptor = FetchDescriptor<Posting>(predicate: #Predicate {
                idList.contains($0.entryIdentifier)
            })
            transferDescriptor.propertiesToFetch = [\.entryIdentifier, \.accountIdentifier, \.amountMinor]
            let fetchedTransferPostings = (try? context.fetch(transferDescriptor)) ?? []
            for p in fetchedTransferPostings {
                if let entryID = p.entryIdentifier {
                    transferPostingsByEntryID[entryID, default: []].append(p)
                }
            }
        }

        func accountName(for posting: Posting) -> String {
            if let id = posting.accountIdentifier, let name = accountNameByID[id] {
                return name
            }
            return posting.account?.name ?? "未知账户"
        }

        let monthGrouped = Dictionary(grouping: displayed) { posting in
            let date = posting.occurredAt ?? posting.createdAt
            return calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        }

        let newSections = monthGrouped.map { monthStart, monthPostings -> AccountMonthSection in
            let interval = calendar.dateInterval(of: .month, for: monthStart) ?? DateInterval(start: monthStart, duration: 0)
            var outflow: Int64 = 0
            var inflow: Int64 = 0
            for p in monthPostings {
                if p.amountMinor < 0 {
                    outflow -= p.amountMinor
                } else if p.amountMinor > 0 {
                    inflow += p.amountMinor
                }
            }

            let dayGrouped = Dictionary(grouping: monthPostings) {
                calendar.startOfDay(for: $0.occurredAt ?? $0.createdAt)
            }

            let daySections = dayGrouped.map { date, dayPostings -> AccountDaySection in
                let sortedPostings = dayPostings.sorted {
                    ($0.occurredAt ?? $0.createdAt) > ($1.occurredAt ?? $1.createdAt)
                }
                let items = sortedPostings.map { posting -> AccountPostingItem in
                    let bal = runningBalances[posting.id] ?? currentBalanceMinor
                    let k = EntryKind(rawValue: posting.entryKindRaw ?? "") ?? .expense
                    let catName = posting.entryCategoryName?.isEmpty == false ? (posting.entryCategoryName ?? "") : k.title
                    let entry = posting.entry

                    let transferRoute: String?
                    if k == .transfer, let entry {
                        let entryID = posting.entryIdentifier ?? entry.id
                        let fetched = transferPostingsByEntryID[entryID]
                        let routePostings = (fetched?.count ?? 0) >= 2 ? (fetched ?? []) : entry.postings
                        let source = routePostings.first(where: { $0.amountMinor < 0 }).map(accountName(for:)) ?? "未知账户"
                        let destination = routePostings.first(where: { $0.amountMinor > 0 }).map(accountName(for:)) ?? "未知账户"
                        transferRoute = "\(source) → \(destination)"
                    } else {
                        transferRoute = nil
                    }

                    let refunded: Int64
                    if let entry, entry.kind == .expense {
                        refunded = TransactionMetadataStore.refundedMinor(for: entry.id)
                    } else {
                        refunded = 0
                    }

                    let noteText = entry?.note ?? ""
                    let discountMinor = entry?.discountMinor
                    let originalAmountMinor = entry?.originalAmountMinor

                    let signature = AccountPostingItem.CacheSignature(
                        entryUpdatedAt: entry?.updatedAt,
                        refundedMinor: refunded,
                        balanceMinor: bal,
                        categoryName: catName,
                        note: noteText,
                        transferRoute: transferRoute,
                        discountMinor: discountMinor,
                        originalAmountMinor: originalAmountMinor,
                        amountMinor: posting.amountMinor,
                        currencyCode: currencyCode
                    )

                    if let cached = itemCache[posting.id], cached.signature == signature {
                        return cached
                    }

                    let time = AccountDateFormats.timeFormatter.string(from: posting.occurredAt ?? posting.createdAt)
                    let sign = posting.amountMinor > 0 ? "+" : ""
                    let amtStr = "\(sign)\(MoneyValue.formatted(posting.amountMinor, currencyCode: currencyCode))"
                    let balStr = "余额：\(MoneyValue.formatted(bal, currencyCode: currencyCode))"

                    var originalAmountText: String? = nil
                    var discountText: String? = nil
                    if entry != nil {
                        let amount = abs(posting.amountMinor)
                        if let orig = originalAmountMinor, orig > amount {
                            originalAmountText = MoneyValue.formatted(orig, currencyCode: currencyCode)
                        }
                        if let disc = discountMinor, disc > 0 {
                            discountText = "优惠 \(MoneyValue.formatted(disc, currencyCode: currencyCode))"
                        }
                    }

                    let item = AccountPostingItem(
                        id: posting.id,
                        posting: posting,
                        signature: signature,
                        balanceMinor: bal,
                        categoryName: catName,
                        kind: k,
                        timeText: time,
                        note: noteText,
                        transferRoute: transferRoute,
                        amountText: amtStr,
                        balanceText: balStr,
                        isPositive: posting.amountMinor > 0,
                        refundedMinor: refunded,
                        sourceIdentifier: entry?.categorySourceIdentifier,
                        ledgerID: entry?.ledger?.id,
                        originalAmountText: originalAmountText,
                        discountText: discountText
                    )
                    itemCache[posting.id] = item
                    return item
                }
                let dayOutflow = -dayPostings.filter { $0.amountMinor < 0 }.reduce(0) { $0 + $1.amountMinor }
                let outflowStr = dayOutflow > 0 ? "流出: \(MoneyValue.formatted(dayOutflow, currencyCode: currencyCode))" : nil
                let dateStr = AccountDateFormats.daySectionFormatter.string(from: date)
                return AccountDaySection(date: date, dateText: dateStr, outflowText: outflowStr, items: items)
            }
            .sorted { $0.date > $1.date }

            let monthTitleStr = AccountDateFormats.monthTitleFormatter.string(from: interval.start)
            let rangeStart = AccountDateFormats.monthRangeDateFormatter.string(from: interval.start)
            let rangeEnd = AccountDateFormats.monthRangeDateFormatter.string(from: interval.end.addingTimeInterval(-1))
            let rangeStr = "\(rangeStart) - \(rangeEnd)"
            let outflowFormatted = MoneyValue.formatted(outflow, currencyCode: currencyCode)
            let inflowFormatted = MoneyValue.formatted(inflow, currencyCode: currencyCode)

            return AccountMonthSection(
                monthStart: monthStart,
                interval: interval,
                monthTitle: monthTitleStr,
                dateRangeText: rangeStr,
                outflowText: outflowFormatted,
                inflowText: inflowFormatted,
                daySections: daySections
            )
        }
        .sorted { $0.monthStart > $1.monthStart }

        // Prune deleted or no-longer-visible posting IDs so stale rows are never retained.
        itemCache = itemCache.filter { visibleIDs.contains($0.key) }
        return newSections
    }
}

private struct AccountPostingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(RowSwipeController.self) private var swipeController
    @Query private var postings: [Posting]
    @State private var selectedPosting: Posting?
    @State private var copyingEntry: LedgerEntry?
    @State private var refundingEntry: LedgerEntry?
    @State private var deletingPosting: Posting?
    @State private var alertMessage: String?
    @State private var userToggledMonths: [Date: Bool] = [:]
    @State private var isPrefetching = false
    @State private var sections: [AccountMonthSection] = []
    @State private var itemCache: [UUID: AccountPostingItem] = [:]

    private static let loadingHintColor = Color(hex: "B0B1B3")
    private static let loadedAllColor = Color(hex: "C5C5C8")

    let currentBalanceMinor: Int64
    let currencyCode: String
    let limit: Int
    let onLoadMore: () -> Void

    init(accountID: UUID, currentBalanceMinor: Int64, currencyCode: String, limit: Int, onLoadMore: @escaping () -> Void) {
        self.currentBalanceMinor = currentBalanceMinor
        self.currencyCode = currencyCode
        self.limit = limit
        self.onLoadMore = onLoadMore
        var descriptor = FetchDescriptor<Posting>(
            predicate: #Predicate<Posting> { posting in
                posting.accountIdentifier == accountID && posting.entryStatusRaw == "confirmed"
            },
            sortBy: [SortDescriptor(\Posting.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit + 1
        descriptor.relationshipKeyPathsForPrefetching = [\Posting.entry]
        _postings = Query(descriptor)
    }

    private var displayedPostings: [Posting] {
        Array(postings.prefix(limit))
    }

    private var hasMore: Bool {
        postings.count > limit
    }

    private func updateSections() {
        sections = AccountPostingsSectionBuilder.build(
            postings: displayedPostings,
            currentBalanceMinor: currentBalanceMinor,
            currencyCode: currencyCode,
            itemCache: &itemCache,
            in: modelContext
        )
    }

    private func isMonthExpanded(_ monthStart: Date, recentTwo: Set<Date>) -> Bool {
        if let userPref = userToggledMonths[monthStart] {
            return userPref
        }
        return recentTwo.contains(monthStart)
    }

    private func toggleMonth(_ monthStart: Date, recentTwo: Set<Date>) {
        withAnimation(.snappy(duration: 0.22)) {
            let current = isMonthExpanded(monthStart, recentTwo: recentTwo)
            userToggledMonths[monthStart] = !current
        }
    }

    private func triggerPrefetch() {
        guard hasMore, !isPrefetching else { return }
        isPrefetching = true
        onLoadMore()
    }

    var body: some View {
        let recentTwo = Set(sections.prefix(2).map(\.monthStart))
        let prefetchSentinelID = sections.suffix(2).first?.id

        LazyVStack(spacing: 16) {
            if sections.isEmpty {
                if displayedPostings.isEmpty {
                    Text("暂无流水")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                }
            } else {
                ForEach(sections) { section in
                    let expanded = isMonthExpanded(section.monthStart, recentTwo: recentTwo)
                    AccountMonthCard(
                        section: section,
                        expanded: expanded,
                        onToggle: {
                            toggleMonth(section.monthStart, recentTwo: recentTwo)
                        },
                        onSelectPosting: { posting in
                            selectedPosting = posting
                        },
                        onCopy: { posting in
                            if let entry = posting.entry {
                                copyingEntry = entry
                            } else {
                                alertMessage = "找不到对应流水"
                            }
                        },
                        onRefund: { posting in
                            if let entry = posting.entry {
                                if entry.kind == .expense {
                                    refundingEntry = entry
                                } else {
                                    alertMessage = entry.kind == .refund ? "退款记录不能再退款" : "只能对支出账单退款"
                                }
                            } else {
                                alertMessage = "找不到对应流水"
                            }
                        },
                        onDelete: { posting in
                            deletingPosting = posting
                        }
                    )
                    .onAppear {
                        if section.id == prefetchSentinelID {
                            triggerPrefetch()
                        }
                    }
                }

                if hasMore {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在载入历史流水...")
                            .font(.system(size: 12))
                            .foregroundStyle(Self.loadingHintColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .onAppear {
                        triggerPrefetch()
                    }
                } else if displayedPostings.count >= 20 {
                    Text("已加载全部流水")
                        .font(.system(size: 12))
                        .foregroundStyle(Self.loadedAllColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            }
        }
        .navigationDestination(item: $selectedPosting) { posting in
            AccountPostingDestination(posting: posting)
        }
        .sheet(item: $copyingEntry) { entry in
            TransactionEditorView(template: entry)
        }
        .sheet(item: $refundingEntry) { entry in
            RefundEditorSheet(entry: entry) {}
        }
        .confirmationDialog("确定删除这笔流水？", isPresented: Binding(
            get: { deletingPosting != nil },
            set: { if !$0 { deletingPosting = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let entry = deletingPosting?.entry {
                    do {
                        try TransactionWriter.delete(entry, in: modelContext)
                        itemCache.removeAll()
                    } catch {
                        alertMessage = error.localizedDescription
                    }
                }
                deletingPosting = nil
            }
            Button("取消", role: .cancel) { deletingPosting = nil }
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
        .onAppear {
            updateSections()
        }
        .onChange(of: selectedPosting) { _, posting in
            if posting != nil { swipeController.closeAll() }
        }
        .onChange(of: copyingEntry) { oldVal, newVal in
            if oldVal != nil && newVal == nil {
                itemCache.removeAll()
                updateSections()
            }
        }
        .onChange(of: refundingEntry) { oldVal, newVal in
            if oldVal != nil && newVal == nil {
                itemCache.removeAll()
                updateSections()
            }
        }
        .onChange(of: limit) { _, _ in
            isPrefetching = false
            updateSections()
        }
        .onChange(of: postings.count) { _, _ in
            isPrefetching = false
            updateSections()
        }
        .onChange(of: currentBalanceMinor) { _, _ in
            isPrefetching = false
            itemCache.removeAll()
            updateSections()
        }
        .onReceive(NotificationCenter.default.publisher(for: TransactionMetadataStore.refundIndexDidChange)) { _ in
            updateSections()
        }
    }
}

private struct AccountMonthCard: View {
    let section: AccountMonthSection
    let expanded: Bool
    let onToggle: () -> Void
    let onSelectPosting: (Posting) -> Void
    let onCopy: (Posting) -> Void
    let onRefund: (Posting) -> Void
    let onDelete: (Posting) -> Void

    private static let dayHeaderBackground = Color(hex: "FAFAFA")
    private static let chevronColor = Color(hex: "C5C5C8")
    private static let rangeBadgeBackground = Color(hex: "F0F1F2")

    var body: some View {
        VStack(spacing: 0) {
            monthHeader(
                title: section.monthTitle,
                rangeText: section.dateRangeText,
                outflowText: section.outflowText,
                inflowText: section.inflowText,
                expanded: expanded
            )

            if expanded {
                VStack(spacing: 0) {
                    ForEach(section.daySections) { dayGroup in
                        HStack {
                            Text(dayGroup.dateText)
                            Spacer()
                            if let outflow = dayGroup.outflowText {
                                Text(outflow)
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Self.dayHeaderBackground)

                        ForEach(dayGroup.items) { item in
                            SwipeableAccountPostingRow(
                                item: item,
                                onOpen: { onSelectPosting(item.posting) },
                                onCopy: { onCopy(item.posting) },
                                onRefund: { onRefund(item.posting) },
                                onDelete: { onDelete(item.posting) }
                            )
                            if item.id != dayGroup.items.last?.id {
                                Divider().padding(.leading, 62)
                            }
                        }
                    }
                }
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func monthHeader(title: String, rangeText: String, outflowText: String, inflowText: String, expanded: Bool) -> some View {
        Button(action: onToggle) {
            VStack(spacing: 6) {
                HStack {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 20, weight: .bold))
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Self.chevronColor)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("流出: \(outflowText)")
                            .foregroundStyle(AppTheme.expense)
                        Text("流入: \(inflowText)")
                            .foregroundStyle(AppTheme.income)
                    }
                    .font(.system(size: 13, weight: .semibold))
                }
                HStack {
                    Text(rangeText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Self.rangeBadgeBackground, in: RoundedRectangle(cornerRadius: 5))
                    Spacer()
                }
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.tactile)
        .accessibilityLabel(expanded ? "收起该月流水" : "展开该月流水")
        .accessibilityIdentifier("account-month-header")
    }
}

private struct SwipeableAccountPostingRow: View {
    @State private var offset: CGFloat = 0
    @State private var isDragging = false
    let item: AccountPostingItem
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onRefund: () -> Void
    let onDelete: () -> Void

    private let actionWidth: CGFloat = 64
    private var maximumOffset: CGFloat { actionWidth * 3 }

    var body: some View {
        SwipeRevealRow(rowID: item.id, offset: $offset, isDragging: $isDragging, maximumOffset: maximumOffset) {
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
            AccountPostingRow(item: item)
                .frame(maxWidth: .infinity)
                .background(Color.white)
                .contentShape(Rectangle())
                .accessibilityIdentifier("account-transaction-row")
                .onTapGesture {
                    if offset == 0 { onOpen() }
                    else { close() }
                }
        }
        .clipped()
    }

    private func close() {
        withAnimation(.snappy(duration: 0.18)) { offset = 0 }
    }
}

private struct AccountPostingDestination: View {
    let posting: Posting

    var body: some View {
        if let entry = posting.entry {
            TransactionDetailView(entry: entry)
        } else {
            ContentUnavailableView("流水不存在", systemImage: "doc.questionmark")
        }
    }
}

private struct AccountPostingRow: View {
    let item: AccountPostingItem

    private static let mutedTagForeground = Color(hex: "A5A6A8")
    private static let mutedTagBackground = Color(hex: "F1F1F2")

    var body: some View {
        HStack(alignment: .transactionSummaryCenter, spacing: 12) {
            TransactionCategoryIconView(
                categoryName: item.categoryName,
                sourceIdentifier: item.sourceIdentifier,
                ledgerID: item.ledgerID,
                kind: item.kind
            )
            VStack(alignment: .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.categoryName)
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
                if let route = item.transferRoute {
                    Text(route)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let discount = item.discountText {
                    Text(discount)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Self.mutedTagForeground)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Self.mutedTagBackground, in: RoundedRectangle(cornerRadius: 4))
                }
                if item.refundedMinor > 0 {
                    Text("已退款 \(MoneyValue.formatted(item.refundedMinor))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppTheme.expense)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppTheme.expense.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let original = item.originalAmountText {
                        Text(original)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Self.mutedTagForeground)
                            .strikethrough(true, color: Self.mutedTagForeground)
                    }
                    Text(item.amountText)
                        .font(.system(size: 16, weight: .medium))
                }
                Text(item.balanceText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}
