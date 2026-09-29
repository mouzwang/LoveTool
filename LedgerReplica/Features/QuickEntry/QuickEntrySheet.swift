import SwiftUI
import SwiftData

struct QuickEntrySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(TransactionCatalog.self) private var catalog
    @Environment(ActiveLedgerManager.self) private var ledgerManager

    @State private var amountString = "0"
    @State private var selectedAccountID: UUID?
    @State private var selectedCategory: TransactionCategorySnapshot?
    @State private var selectedKind: EntryKind = .expense
    @State private var note = ""
    @State private var showSaveSuccess = false
    @State private var errorMessage: String?
    @State private var showErrorAlert = false

    var body: some View {
        VStack(spacing: 0) {
            // ─── Handle Bar ───
            RoundedRectangle(cornerRadius: 2.5)
                .fill(Color.gray.opacity(0.4))
                .frame(width: 36, height: 5)
                .padding(.top, 8)

            // ─── Amount Header ───
            amountHeader
                .padding(.top, 8)

            Divider().padding(.horizontal)

            // ─── Body ───
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    kindToggle
                    accountPicker
                    categoryPicker
                    noteField
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }

            Divider()

            // ─── Keypad + Confirm ───
            VStack(spacing: 8) {
                keypadView
                confirmButton
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .padding(.top, 8)
        }
        .background(AppTheme.canvas.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .onAppear(perform: setupDefaults)
        .overlay {
            if showSaveSuccess {
                saveSuccessOverlay
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .alert("保存提示", isPresented: $showErrorAlert) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "发生未知错误，请重试。")
        }
    }

    // MARK: - Amount Header

    private var amountHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("¥")
                .font(.system(size: 28, weight: .semibold, design: .rounded))
            Text(amountString)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityIdentifier("quick_entry_amount_text")
            Spacer()
        }
        .foregroundStyle(amountTint)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quick_entry_amount_header")
    }

    private var amountTint: Color {
        selectedKind == .expense ? AppTheme.expense : AppTheme.income
    }

    // MARK: - Kind Toggle

    private var kindToggle: some View {
        HStack(spacing: 0) {
            kindButton(kind: .expense, title: "支出")
            kindButton(kind: .income, title: "收入")
        }
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func kindButton(kind: EntryKind, title: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedKind = kind
            }
            updateCategoryDefaults(for: kind)
            HapticFeedback.tap()
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selectedKind == kind ? .white : .primary)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selectedKind == kind ? AppTheme.blue : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Account Picker

    private var accountPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("账户")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    let selectableAccounts = catalog.selectableAccounts(including: [selectedAccountID])
                        .filter { $0.ledgerID == ledgerManager.activeLedgerID || $0.ledgerID == nil }
                    ForEach(selectableAccounts, id: \.id) { account in
                        let isSelected = selectedAccountID == account.id
                        Button {
                            selectedAccountID = account.id
                            HapticFeedback.tap()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: account.systemSymbol)
                                    .font(.system(size: 14))
                                Text(account.name)
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .background(
                                isSelected ? AppTheme.blue.opacity(0.12) : Color(.systemBackground),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSelected ? AppTheme.blue : Color.gray.opacity(0.2), lineWidth: 1)
                            )
                            .foregroundStyle(isSelected ? AppTheme.blue : .primary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Category Picker

    private var categoryPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("分类")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    let categories = catalog.roots(kind: selectedKind, ledgerID: ledgerManager.activeLedgerID)
                    ForEach(categories, id: \.id) { cat in
                        let isSelected = selectedCategory?.id == cat.id
                        Button {
                            selectedCategory = cat
                            HapticFeedback.tap()
                        } label: {
                            VStack(spacing: 4) {
                                if let assetName = cat.displayAssetName {
                                    Image(assetName)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 28, height: 28)
                                } else {
                                    Image(systemName: cat.displaySymbol)
                                        .font(.system(size: 22))
                                }
                                Text(cat.name)
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                            }
                            .frame(width: 60, height: 60)
                            .background(
                                isSelected ? AppTheme.blue.opacity(0.12) : Color(.systemBackground),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(isSelected ? AppTheme.blue : Color.gray.opacity(0.15), lineWidth: 1)
                            )
                            .foregroundStyle(isSelected ? AppTheme.blue : .primary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Note Field

    private var noteField: some View {
        TextField("备注（可选）", text: $note)
            .font(.system(size: 14))
            .padding(12)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.15), lineWidth: 1)
            )
            .accessibilityIdentifier("quick_entry_note_field")
    }

    // MARK: - Keypad

    private let keyRows: [[String]] = [
        ["1", "2", "3", "delete"],
        ["4", "5", "6", "C"],
        ["7", "8", "9", "."],
        ["00", "0", "确认"]
    ]

    private var keypadView: some View {
        VStack(spacing: 8) {
            ForEach(keyRows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        if key == "确认" {
                            Button(action: saveEntry) {
                                Text("确认")
                                    .font(.system(size: 18, weight: .bold))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(AppTheme.blue, in: RoundedRectangle(cornerRadius: 10))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.tactile)
                            .accessibilityIdentifier("quick_entry_confirm_button")
                        } else {
                            Button(action: { handleKey(key) }) {
                                Group {
                                    if key == "delete" {
                                        Image(systemName: "delete.left")
                                            .font(.system(size: 20, weight: .medium))
                                    } else if key == "C" {
                                        Text(key)
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundStyle(AppTheme.destructive)
                                    } else {
                                        Text(key)
                                            .font(.system(size: 22, weight: .medium, design: .rounded))
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(.primary)
                            }
                            .buttonStyle(.tactile)
                            .accessibilityIdentifier("quick_entry_key_\(key)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Confirm Button (standalone, alternative to keypad confirm)

    private var confirmButton: some View {
        EmptyView() // Confirm is integrated into keypad last row
    }

    // MARK: - Save Success Overlay

    private var saveSuccessOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(AppTheme.expense)
            Text("记账成功")
                .font(.system(size: 17, weight: .semibold))
        }
        .padding(32)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityIdentifier("quick_entry_save_success")
    }

    // MARK: - Logic

    private func setupDefaults() {
        let selectableAccounts = catalog.selectableAccounts(including: [])
            .filter { $0.ledgerID == ledgerManager.activeLedgerID || $0.ledgerID == nil }
        if let firstAcc = selectableAccounts.first {
            selectedAccountID = firstAcc.id
        }
        updateCategoryDefaults(for: selectedKind)
    }

    private func updateCategoryDefaults(for kind: EntryKind) {
        let roots = catalog.roots(kind: kind, ledgerID: ledgerManager.activeLedgerID)
        selectedCategory = roots.first
    }

    private func handleKey(_ key: String) {
        HapticFeedback.tap()

        switch key {
        case "C":
            amountString = "0"
        case "delete":
            if amountString.count > 1 {
                amountString.removeLast()
                // Clean trailing dot
                if amountString.hasSuffix(".") == false, amountString.last == "." {
                    amountString.removeLast()
                }
            } else {
                amountString = "0"
            }
        case ".":
            if !amountString.contains(".") {
                amountString += "."
            }
        default:
            if amountString == "0" {
                if key == "00" || key == "0" {
                    // Stay at 0
                    return
                }
                amountString = key
            } else {
                // Enforce max 2 decimal places
                if let dotIndex = amountString.firstIndex(of: ".") {
                    let decimals = amountString[amountString.index(after: dotIndex)...]
                    if decimals.count >= 2 { return }
                }
                // Enforce reasonable max length
                if amountString.count >= 10 { return }
                amountString += key
            }
        }
    }

    private func saveEntry() {
        guard let accountID = selectedAccountID,
              let category = selectedCategory else {
            errorMessage = "请先选择账户和分类"
            showErrorAlert = true
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }

        guard let minorAmount = MoneyValue.minorUnits(from: amountString, allowsNegative: false) else {
            errorMessage = "请输入有效的金额"
            showErrorAlert = true
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }

        // Fetch actual Account model from SwiftData
        let descriptor = FetchDescriptor<Account>(predicate: #Predicate { $0.id == accountID })
        guard let account = try? modelContext.fetch(descriptor).first else {
            errorMessage = "找不到所选账户，请重试"
            showErrorAlert = true
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }

        // Resolve active ledger
        let ledger = ledgerManager.resolveActiveLedger(in: modelContext)

        let draft = TransactionDraft(
            kind: selectedKind,
            amountMinor: minorAmount,
            categoryName: category.name,
            categorySourceIdentifier: category.sourceIdentifier,
            note: note,
            occurredAt: Date(),
            sourceAccount: account,
            destinationAccount: nil,
            ledger: ledger
        )

        do {
            try TransactionWriter.save(draft: draft, in: modelContext)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            // Success feedback
            withAnimation(.spring(response: 0.3)) {
                showSaveSuccess = true
            }
            // Brief delay then dismiss
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                dismiss()
                QuickEntryRouter.shared.dismiss()
            }
        } catch {
            print("[QuickEntry] Save failed: \(error)")
            errorMessage = "保存失败：\(error.localizedDescription)"
            showErrorAlert = true
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
