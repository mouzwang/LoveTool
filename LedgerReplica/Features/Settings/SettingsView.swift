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
        ["会员超值购买"],
        ["密码保护"],
        ["账单导入", "账单导出"],
        ["截图导入"],
        ["语音快记", "智能记账"],
        ["报销功能", "货币和汇率"],
        ["资产设置", "统计设置", "模板设置", "退款设置", "多账本功能", "存钱功能", "记账位置", "账单图片", "时间设置"],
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
                    Text("普通用户").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if let receipt = importReceipts.first {
                Section("iCost 数据迁移") {
                    LabeledContent("状态", value: receipt.statusRaw == "complete" ? "校验通过" : "需要检查")
                    LabeledContent("账目", value: "\(receipt.importedEntryCount) 条")
                    LabeledContent("资金账户", value: "\(receipt.importedAccountCount) 个")
                    LabeledContent("分类", value: "\(receipt.importedCategoryCount) 个")
                    LabeledContent("导入时间", value: receipt.importedAt.formatted(date: .abbreviated, time: .shortened))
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
                NavigationLink("智能记账") {
                    AIAssistantSettingsView()
                }
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group, id: \.self) { label in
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
        .navigationTitle("设置")
    }
}

struct CalendarPlaceholderView: View {
    var body: some View {
        ContentUnavailableView("收支日历", systemImage: "calendar", description: Text("日历数据联动将在主功能迭代中接入。"))
            .navigationTitle("收支日历")
    }
}
