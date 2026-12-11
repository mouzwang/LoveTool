import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SuishoujiImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(TransactionCatalog.self) private var catalog
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Query(sort: \Ledger.sortOrder) private var ledgers: [Ledger]
    @Query private var existingAccounts: [Account]
    @State private var preview: SuishoujiPreview?
    @State private var ledgerID: UUID?
    @State private var choosing = false
    @State private var busy = false
    @State private var error: String?
    @State private var imported: SuishoujiImportSummary?
    @State private var confirmImport = false
    @State private var iconProposals: [SuishoujiIconProposal] = []
    @State private var reviewsIcons = false
    @State private var managesIcons = false

    private var conflictingNames: [String] {
        let names = Set(existingAccounts.filter { $0.ledger?.id == ledgerID }.map(\.name))
        return preview?.accounts.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { names.contains($0) } ?? []
    }

    var body: some View {
        List {
            Section { NavigationLink("导入历史与撤回") { ImportHistoryView() }.accessibilityIdentifier("import-history") }
            if let imported {
                Section {
                    Label("导入完成", systemImage: "checkmark.circle.fill")
                        .font(.title2.bold()).foregroundStyle(AppTheme.expense)
                    Text("已导入 \(imported.entryCount) 条账目")
                        .accessibilityIdentifier("import-success")
                    let targetLedgerName = ledgers.first(where: { $0.id == ledgerID })?.name ?? "目标账本"
                    Text("已成功导入至【\(targetLedgerName)】，账户、分类和流水已保存，可返回对应账本与资产查看。")
                        .foregroundStyle(.secondary)
                }
                Section("分类匹配") {
                    LabeledContent("新建分类", value: "\(imported.createdCategories) 个")
                    LabeledContent("复用已有分类", value: "\(imported.reusedCategories) 个")
                    LabeledContent("补配图标", value: "\(imported.updatedIcons) 个")
                        .accessibilityIdentifier("import-updated-icons")
                    LabeledContent("使用通用图标", value: "\(imported.genericIcons) 个")
                    Button { managesIcons = true } label: {
                        Label("管理分类图标", systemImage: "square.grid.2x2")
                            .foregroundStyle(AppTheme.blue)
                    }
                        .accessibilityIdentifier("import-manage-icons")
                }
                Section { Button("继续导入其他文件") { self.imported = nil; preview = nil } }
            } else {
                Section {
                    Label("随手记 Excel 导入", systemImage: "doc.badge.arrow.up")
                        .font(.headline)
                    Text("选择随手记导出的 .xlsx 文件，在核对账户后完成导入。文件仅在本机解析。")
                        .foregroundStyle(.secondary)
                    Button(preview == nil ? "选择文件" : "重新选择文件") { choosing = true }
                        .accessibilityIdentifier("import-choose-file")
                    if busy { ProgressView("正在处理，请稍候…") }
                }
                if preview != nil { previewSections }
            }
            if let error {
                Section("未能导入") { Text(error).foregroundStyle(AppTheme.destructive).accessibilityIdentifier("import-error") }
            }
        }
        .navigationTitle("账单导入")
        .tint(AppTheme.blue)
        .disabled(busy)
        .navigationBarBackButtonHidden(busy)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "xlsx") ?? .data]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .sheet(isPresented: $reviewsIcons) {
            SuishoujiIconReviewSheet(proposals: iconProposals, entryCount: preview?.rows.count ?? 0) { selection in
                reviewsIcons = false
                commit(approvedIcons: selection)
            }
        }
        .sheet(isPresented: $managesIcons) {
            CategorySettingsView(kind: .expense, ledgerID: ledgerID)
        }
        .confirmationDialog("确认将 \(preview?.rows.count ?? 0) 条账目导入所选账本？", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("确认完成导入") { commit() }
        } message: { Text("将创建核对后的账户并保存全部流水。请确认这些账目尚未通过其他文件导入。") }
        .onAppear {
            if ledgerID == nil { ledgerID = ledgerManager.activeLedgerID ?? ledgers.first?.id }
            if imported != nil, let digest = preview?.digest {
                let reader = ModelContext(context.container)
                if let receipts = try? reader.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.archiveSHA256 == digest && $0.statusRaw != "withdrawn" })), receipts.isEmpty {
                    imported = nil; preview = nil
                }
            }
        }
        .onChange(of: ledgerID) { _, newLedgerID in
            guard var currentPreview = preview else { return }
            var names = Set(existingAccounts.filter { $0.ledger?.id == newLedgerID }.map(\.name))
            for index in currentPreview.accounts.indices {
                let source = currentPreview.accounts[index].sourceName
                var name = source, suffix = 1
                while names.contains(name) {
                    name = source + (suffix == 1 ? "（随手记）" : "（随手记\(suffix)）")
                    suffix += 1
                }
                currentPreview.accounts[index].name = name
                names.insert(name)
            }
            preview = currentPreview
        }
    }

    @ViewBuilder private var previewSections: some View {
        if let value = preview {
            Section("文件预览") {
                Text(value.fileName).font(.subheadline).lineLimit(3)
                LabeledContent("账目", value: "\(value.rows.count) 条")
                LabeledContent("账户", value: "\(value.accounts.count) 个")
                ForEach(["支出", "收入", "转账", "退款", "负债变更", "债权变更"], id: \.self) { type in
                    LabeledContent(type, value: "\(value.rows.filter { $0.sourceType == type }.count) 条")
                }
                if let first = value.rows.map(\.date).min(), let last = value.rows.map(\.date).max() {
                    Text("\(first.formatted(date: .numeric, time: .omitted)) 至 \(last.formatted(date: .numeric, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                }
                NavigationLink("查看解析后的流水") {
                    List(value.rows) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { Text(row.sourceType + " · " + (row.category.isEmpty ? row.parent : row.category)); Spacer(); Text(MoneyValue.formatted(row.amount)).monospacedDigit() }
                            Text([row.account, row.destination].compactMap { $0 }.joined(separator: " → ")).font(.subheadline)
                            Text(row.date.formatted()).font(.caption).foregroundStyle(.secondary)
                            Text(row.note).font(.caption).foregroundStyle(.secondary)
                        }
                    }.navigationTitle("流水预览")
                }
            }
            if !value.issues.isEmpty {
                Section("发现 \(value.issues.count) 个问题，修正后重新选择文件") {
                    ForEach(Array(value.issues.prefix(100).enumerated()), id: \.offset) { _, issue in Text(issue).font(.subheadline).foregroundStyle(AppTheme.destructive) }
                }
            }
            Section {
                Picker("导入到账本", selection: $ledgerID) {
                    ForEach(ledgers.filter { !$0.isArchived }) { Text($0.name).tag(Optional($0.id)) }
                }
                Text("为每个来源账户创建独立账户。同名账户自动加上“随手记”后缀，也可在核对时改名。")
                    .font(.caption).foregroundStyle(.secondary)
                if !conflictingNames.isEmpty {
                    Text("与已有账户重名，请修改：" + conflictingNames.joined(separator: "、"))
                        .font(.caption).foregroundStyle(AppTheme.destructive)
                }
            }
            Section {
                Text("导出文件没有期初余额。请填写文件中最早流水之前的余额；默认 0.00 仅适用于从零开始的账户。欠款填负数。")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("负债变更按金额减少余额，债权变更按金额增加余额，均不计入收支。请重点核对这些账户。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(value.accounts.indices, id: \.self) { index in
                    NavigationLink {
                        SuishoujiAccountReviewView(account: Binding(get: { preview!.accounts[index] }, set: { preview!.accounts[index] = $0 }))
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(value.accounts[index].name)
                                Text("\(value.accounts[index].count) 笔 · 净变动 \(MoneyValue.formatted(value.accounts[index].movement))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(value.accounts[index].confirmed ? "已确认" : "待核对")
                                .font(.caption).foregroundStyle(value.accounts[index].confirmed ? AppTheme.expense : .secondary)
                        }
                    }.accessibilityIdentifier("import-account-\(index)")
                }
            } header: { Text("账户确认 \(value.accounts.filter(\.confirmed).count)/\(value.accounts.count)") }
            Section {
                Button("确认导入 \(value.rows.count) 条账目", action: prepareConfirmation)
                    .disabled(!value.isReady || ledgerID == nil || !conflictingNames.isEmpty)
                    .accessibilityIdentifier("import-submit")
                if !value.isReady { Text("请逐个打开账户，核对名称、分组与余额后确认。账户名称不能重复。") .font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func load(_ url: URL) {
        busy = true; error = nil; preview = nil
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 30_000_000 else { throw SuishoujiError.message("请选择 30 MB 以内的文件。") }
                    return try SuishoujiParser.parse(data: Data(contentsOf: url), fileName: url.lastPathComponent)
                }.value
                let digest = result.digest
                if try !context.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.archiveSHA256 == digest && $0.statusRaw != "withdrawn" })).isEmpty {
                    error = "这个文件已经导入过，无需重复导入。"
                } else {
                    var result = result
                    var names = Set(existingAccounts.filter { $0.ledger?.id == ledgerID }.map(\.name))
                    for index in result.accounts.indices {
                        let source = result.accounts[index].name
                        var name = source, suffix = 1
                        while names.contains(name) {
                            name = source + (suffix == 1 ? "（随手记）" : "（随手记\(suffix)）")
                            suffix += 1
                        }
                        result.accounts[index].name = name
                        names.insert(name)
                    }
                    preview = result
                }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func prepareConfirmation() {
        guard let preview, let ledgerID else { return }
        busy = true
        error = nil
        Task {
            do {
                iconProposals = try await SuishoujiImporter.proposals(preview, ledgerID: ledgerID, container: context.container)
                if iconProposals.isEmpty { confirmImport = true }
                else { reviewsIcons = true }
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }

    private func commit(approvedIcons: Set<SuishoujiIconProposal> = []) {
        guard let preview, let ledgerID else { return }
        busy = true; error = nil
        Task {
            // Allow the progress indicator to render before the local transaction begins.
            try? await Task.sleep(for: .milliseconds(100))
            do {
                imported = try await SuishoujiImporter.commit(preview, ledgerID: ledgerID, container: context.container, approvedIcons: approvedIcons)
                catalog.refresh(from: context)
                await GlobalSearchEngine.shared.invalidate()
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

private struct SuishoujiIconReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<SuishoujiIconProposal> = []
    let proposals: [SuishoujiIconProposal]
    let entryCount: Int
    let onConfirm: (Set<SuishoujiIconProposal>) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("将导入 \(entryCount) 条账目。勾选要补配的分类。")
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("全选") { selected = Set(proposals) }
                            .accessibilityIdentifier("import-icons-select-all")
                            .disabled(selected.count == proposals.count)
                        Spacer()
                        Text("已选 \(selected.count) 项").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("全不选") { selected.removeAll() }
                            .accessibilityIdentifier("import-icons-select-none")
                            .disabled(selected.isEmpty)
                    }
                    .buttonStyle(.borderless)
                }
                Section("为以下已有分类补配图标") {
                    ForEach(proposals) { proposal in
                        let isSelected = selected.contains(proposal)
                        Button {
                            if isSelected { selected.remove(proposal) }
                            else { selected.insert(proposal) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(proposal.path)
                                    HStack(spacing: 10) {
                                        image(asset: nil, symbol: proposal.currentSymbol.isEmpty
                                              ? CategorySymbolResolver.defaultSymbol(for: proposal.kind) : proposal.currentSymbol, caption: "当前")
                                        Image(systemName: "arrow.right")
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.secondaryText)
                                        image(asset: proposal.recommendedAsset, symbol: "tag", caption: "推荐")
                                    }
                                }
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? AppTheme.blue : AppTheme.secondaryText)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(isSelected ? AppTheme.blue.opacity(0.08) : Color.white)
                        .accessibilityValue(isSelected ? "已勾选" : "未勾选")
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        .accessibilityIdentifier("import-icon-proposal-\(proposal.path)")
                    }
                }
            }
            .navigationTitle("补配分类图标")
            .navigationBarTitleDisplayMode(.inline)
            .tint(AppTheme.blue)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认完成导入") { onConfirm(selected) }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("import-icons-confirm")
                }
            }
        }
    }

    private func image(asset: String?, symbol: String, caption: String) -> some View {
        HStack(spacing: 5) {
            CategoryIconView(assetName: asset, systemSymbol: symbol)
                .font(.system(size: 19))
                .frame(width: 24, height: 24)
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct SuishoujiAccountReviewView: View {
    @Binding var account: SuishoujiAccountReview
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editing: Bool
    var body: some View {
        Form {
            Section("账户信息") {
                LabeledContent("来源账户", value: account.sourceName)
                HStack {
                    Text("导入名称")
                    TextField("导入账户名称", text: $account.name).multilineTextAlignment(.trailing).focused($editing).accessibilityIdentifier("import-account-name")
                }
                Picker("账户分组", selection: $account.group) {
                    ForEach(AccountGroup.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("余额核对 · 人民币") {
                LabeledContent("流水笔数", value: "\(account.count) 笔")
                LabeledContent("流水净变动", value: MoneyValue.formatted(account.movement))
                HStack {
                    Text("期初余额")
                    TextField("期初余额", text: $account.opening)
                        .multilineTextAlignment(.trailing)
                        .focused($editing)
                        .keyboardType(.numbersAndPunctuation).accessibilityIdentifier("import-opening-balance")
                }
                if let closing = account.closingMinor {
                    LabeledContent("导入后余额", value: MoneyValue.formatted(closing))
                        .accessibilityIdentifier("import-closing-balance")
                } else { Text("请输入有效金额，最多两位小数。欠款为负数。").foregroundStyle(AppTheme.destructive) }
                Text("期初余额是这份文件最早流水之前的余额。导入后余额 = 期初余额 + 流水净变动；可据此与随手记核对。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("账户数据无误，确认") { account.confirmed = true; dismiss() }
                    .disabled(account.closingMinor == nil || account.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("import-account-confirm")
            }
        }
        .navigationTitle("核对账户")
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成输入") { editing = false }
            }
        }
        .onChange(of: account.name) { _, _ in account.confirmed = false }
        .onChange(of: account.opening) { _, _ in account.confirmed = false }
        .onChange(of: account.group) { _, _ in account.confirmed = false }
    }
}
