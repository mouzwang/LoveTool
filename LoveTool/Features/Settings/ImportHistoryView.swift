import SwiftData
import SwiftUI

struct ImportHistoryView: View {
    @Query(sort: \ImportReceipt.importedAt, order: .reverse) private var receipts: [ImportReceipt]
    var body: some View {
        List {
            if receipts.isEmpty { Text("暂无导入记录").foregroundStyle(.secondary) }
            ForEach(receipts) { receipt in
                NavigationLink {
                    ImportWithdrawalView(receiptID: receipt.id)
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(receipt.archiveFileName).lineLimit(2)
                        Text("\(receipt.importedEntryCount) 条 · \(receipt.importedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(receipt.statusRaw == "withdrawn" ? "已撤回" : "已导入")
                            .font(.caption).foregroundStyle(receipt.statusRaw == "withdrawn" ? .secondary : AppTheme.blue)
                    }
                }.accessibilityIdentifier("import-history-record")
            }
        }
        .navigationTitle("导入历史")
    }
}

private struct ImportWithdrawalView: View {
    let receiptID: UUID
    @Environment(\.modelContext) private var context
    @Environment(TransactionCatalog.self) private var catalog
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @State private var preview: ImportWithdrawalPreview?
    @State private var fileName = ""
    @State private var busy = false
    @State private var withdrawn = false
    @State private var error: String?
    @State private var confirming = false

    var body: some View {
        List {
            Section("来源文件") { Text(fileName).lineLimit(3) }
            if busy { ProgressView("正在核对数据，请稍候…") }
            if withdrawn {
                Section {
                    Label("本次导入已撤回", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.expense).accessibilityIdentifier("withdraw-success")
                    Text("撤回记录已保留。需要时可重新选择原文件导入。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else if let preview {
                Section("撤回影响") {
                    LabeledContent("删除本批次流水", value: "\(preview.entryCount) 条")
                    if preview.alreadyRemovedCount > 0 { LabeledContent("此前已删除", value: "\(preview.alreadyRemovedCount) 条") }
                    LabeledContent("删除未使用账户", value: "\(preview.accounts.filter(\.willDelete).count) 个")
                    LabeledContent("保留后续使用或修改的账户", value: "\(preview.accounts.filter { !$0.willDelete }.count) 个")
                    LabeledContent("删除未使用分类", value: "\(preview.categoryCount) 个")
                    LabeledContent("保留分类", value: "\(preview.retainedCategoryCount) 个")
                    if preview.deletedLedgersCount > 0 {
                        LabeledContent("删除空新建账本", value: "\(preview.deletedLedgersCount) 个")
                            .accessibilityIdentifier("withdraw-deleted-ledgers")
                    }
                    Text("只撤回这个批次。后续新增的账目会保留；仍被使用或修改过的账户、分类也会保留。未使用的导入账户会连同期初余额一起移除。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !preview.blockers.isEmpty {
                    Section("暂时无法撤回") {
                        ForEach(preview.blockers, id: \.self) { Text($0).font(.subheadline).foregroundStyle(AppTheme.destructive) }
                    }.accessibilityIdentifier("withdraw-blockers")
                }
                Section("账户余额变化") {
                    ForEach(preview.accounts) { account in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(account.name)
                            Text(account.willDelete ? "将删除账户 · 当前余额 \(MoneyValue.formatted(account.before))" : "\(MoneyValue.formatted(account.before)) → \(MoneyValue.formatted(account.after))（保留账户）")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button("撤回本次导入", role: .destructive) { confirming = true }
                        .foregroundStyle(preview.canWithdraw ? AppTheme.destructive : .secondary)
                        .disabled(!preview.canWithdraw)
                        .accessibilityIdentifier("withdraw-submit")
                    Button("刷新影响范围") { refresh() }.foregroundStyle(AppTheme.blue)
                }
            }
            if let error { Section("提示") { Text(error).foregroundStyle(AppTheme.destructive).accessibilityIdentifier("withdraw-error") } }
        }
        .navigationTitle("撤回导入")
        .navigationBarBackButtonHidden(busy)
        .disabled(busy)
        .confirmationDialog("确认撤回本次导入？", isPresented: $confirming, titleVisibility: .visible) {
            Button("确认撤回", role: .destructive) { withdraw() }
            Button("取消", role: .cancel) {}
        } message: { Text("将删除上方列出的本批次流水和未使用账户、分类。此操作无法直接恢复，但可以重新导入原文件。已配对设备将同步这些删除。") }
        .task { refresh() }
    }

    private func refresh() {
        busy = true; error = nil; preview = nil
        Task {
            do {
                let id = receiptID
                let reader = ModelContext(context.container)
                guard let receipt = try reader.fetch(FetchDescriptor<ImportReceipt>(predicate: #Predicate { $0.id == id })).first else { throw SuishoujiError.message("导入记录不存在。") }
                fileName = receipt.archiveFileName
                withdrawn = receipt.statusRaw == "withdrawn"
                if !withdrawn { preview = try await ImportWithdrawal.preview(receiptID: receiptID, container: context.container) }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
    private func withdraw() {
        guard let preview else { return }
        busy = true; error = nil
        Task {
            do {
                try await ImportWithdrawal.withdraw(preview, container: context.container)
                _ = ledgerManager.resolveActiveLedger(in: context)
                catalog.refresh(from: context)
                withdrawn = true
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
