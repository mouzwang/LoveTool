import SwiftUI

struct GrowthShortcutSettingsView: View {
    @State private var hidden = GrowthWidgetSnapshotStore.shared.hidden
    @State private var preview = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("问问过去的我") {
                    if let file = Bundle.main.url(forResource: "问问过去的我", withExtension: "shortcut") {
                        ShareLink(item: file) { Label("添加语音快捷指令", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("growth_shortcut_import")
                    }
                    Text("先在快捷指令中运行一次，允许听写。说完后手动结束，确认或修改文字，再开始分析。取消不会发送问题。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("每次提问是独立会话，回答保存到历史对话。系统听写或编辑可能显示快捷指令界面。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-ui-testing-growth-device-qa") {
                    Section("合成真机验收") {
                        if let file = Bundle.main.url(forResource: "成长快捷验收", withExtension: "shortcut") {
                            ShareLink(item: file) { Text("导入合成快捷测试") }.accessibilityIdentifier("growth_device_shortcut_import")
                        }
                        Button("清理合成快捷测试") { try? GrowthDeviceVerification.cleanup() }.accessibilityIdentifier("growth_device_shortcut_cleanup")
                    }
                }
                #endif
                Section("轻点背面三下") {
                    Text("设置 → 辅助功能 → 触控 → 轻点背面 → 轻点三下 → 问问过去的我")
                    Text("轻点两下保留给快捷记账。首次配置需要在系统设置中完成。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("桌面与 Siri") {
                    Text("在快捷指令的详情中选择「添加到主屏幕」。也可以说「嘿 Siri，问问过去的我」，等待收音后再说问题。")
                    Text("长按桌面 → 添加小组件 → 爱情工具箱 → 改进自己，选择横向中号组件。")
                    Toggle("隐藏桌面内容", isOn: Binding(get: { hidden }, set: { value in
                        hidden = value
                        GrowthWidgetSnapshotStore.shared.hidden = value
                    })).accessibilityIdentifier("growth_widget_hide")
                    Button("预览桌面组件") { preview = true }.accessibilityIdentifier("growth_widget_preview")
                }
                Section("数据处理") {
                    Text("听写使用苹果系统服务，是否本地处理取决于系统和语言配置。确认后，问题文字、经验摘要与召回原文会发送到当前模型服务商。本功能不保存录音，默认不朗读回答。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("语音快捷入口").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.accessibilityIdentifier("growth_shortcut_settings_done") } }
                .sheet(isPresented: $preview) { GrowthWidgetPreviewView() }
        }
    }
}
struct GrowthWidgetPreviewView: View {
    @State private var mode = 0
    @State private var previewRevision = 0
    private var snapshot: GrowthWidgetSnapshot? {
        if mode == 1 { return nil }
        if mode == 3 { return GrowthWidgetSnapshot(conversationID: UUID(), question: "面对工作与生活中反复出现的沟通分歧，怎样避免重蹈覆辙？", points: ["先暂停争论，整理自己的感受与具体需求。", "约定恢复沟通的时间，并确认双方理解。", "表达自己的感受，避免把历史情境直接套用。"], needsClarification: false, updatedAt: Date()) }
        return GrowthWidgetSnapshotStore.shared.read()
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("预览状态", selection: $mode) {
                        Text("最近回答").tag(0); Text("空状态").tag(1); Text("隐藏").tag(2); Text("长内容").tag(3)
                    }.pickerStyle(.segmented).accessibilityIdentifier("growth_widget_modes")
                    GrowthAdviceCard(snapshot: snapshot, hidden: mode == 2 || (mode == 0 && GrowthWidgetSnapshotStore.shared.hidden))
                        .padding(16).frame(height: 180).background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 22))
                        .id(previewRevision)
                    Text("使用与桌面相同的展示组件。实际尺寸与刷新时间由系统决定。")
                        .font(.footnote).foregroundStyle(.secondary)
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-ui-testing-growth-mock") {
                        Button("运行合成快捷提问") {
                            Task { _ = try? await GrowthRuntime.service().quickQuestions.ask("我们又发生分歧，怎样沟通？"); mode = 0; previewRevision += 1 }
                        }.accessibilityIdentifier("growth_shortcut_test")
                        Button("打开最近回答") {
                            if let snapshot { GrowthRoute.shared.open(snapshot.deepLink) }
                        }.accessibilityIdentifier("growth_deeplink_test")
                    }
                    #endif
                }.padding()
            }.navigationTitle("桌面组件预览").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.accessibilityIdentifier("growth_widget_preview_done") } }
        }
    }
    @Environment(\.dismiss) private var dismiss
}
