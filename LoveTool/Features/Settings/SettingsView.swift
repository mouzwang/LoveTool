import SwiftData
import SwiftUI

struct SettingsView: View {
    @Query private var importReceipts: [ImportReceipt]

    init() {
        var descriptor = FetchDescriptor<ImportReceipt>(
            sortBy: [SortDescriptor(\ImportReceipt.importedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        _importReceipts = Query(descriptor)
    }

    private let groups = [
        ["密码保护"],
        ["账单导入", "账单导出"],
        ["截图导入"],
        ["语音快记"],
        ["报销功能", "货币和汇率"],
        ["资产设置", "统计设置", "模板设置", "退款设置", "存钱功能", "记账位置", "账单图片", "时间设置"],
        ["备份与恢复"],
        ["效率", "个性化", "外观"]
    ]

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "person.circle.fill")
                        .font(.system(size: 78))
                        .foregroundStyle(Color(hex: "9DA4AD"))
                    Text("您的名字").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if let receipt = importReceipts.first {
                Section(receipt.format.hasPrefix("suishouji") ? "随手记导入记录" : "iCost 数据迁移") {
                    LabeledContent("状态", value: receipt.statusRaw == "withdrawn" ? "已撤回" : receipt.statusRaw == "complete" ? "校验通过" : "需要检查")
                    LabeledContent("账目", value: "\(receipt.importedEntryCount) 条")
                    LabeledContent("资金账户", value: "\(receipt.importedAccountCount) 个")
                    LabeledContent("分类", value: "\(receipt.importedCategoryCount) 个")
                    LabeledContent("导入时间", value: receipt.importedAt.formatted(date: .abbreviated, time: .shortened))
                    NavigationLink("导入历史与撤回") { ImportHistoryView() }
                }
            }
            Section("同步") {
                NavigationLink("局域网同步") {
                    LanSyncSettingsView()
                }
                HStack {
                    Text("iCloud 云同步")
                    Spacer()
                    Text("需开发者计划")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                NavigationLink("多账本管理") {
                    LedgerManagementView()
                }
                .accessibilityIdentifier("settings_ledger_management")
                NavigationLink("智能记账") {
                    AIAssistantSettingsView()
                }
                NavigationLink("周期记账") {
                    RecurringRuleListView()
                }
                .accessibilityIdentifier("settings_recurring")
                NavigationLink {
                    QuickEntrySettingsView()
                } label: {
                    HStack {
                        Text("快捷记账 / 轻点背面")
                        Spacer()
                        Text("随手记同款")
                            .font(.caption)
                            .foregroundStyle(AppTheme.blue)
                    }
                }
                .accessibilityIdentifier("settings_quick_entry")
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group, id: \.self) { label in
                        if label == "账单导入" {
                            NavigationLink("账单导入") { SuishoujiImportView() }
                                .accessibilityIdentifier("settings-import")
                        } else {
                        HStack {
                            Text(label)
                            Spacer()
                            Text("待接入")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .navigationTitle("设置")
    }
}

struct CalendarPlaceholderView: View {
    var body: some View {
        ContentUnavailableView("收支日历", systemImage: "calendar", description: Text("日历数据联动将在主功能迭代中接入。"))
            .navigationTitle("收支日历")
    }
}
