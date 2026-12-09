import SwiftUI
import SwiftData
import UIKit

struct QuickEntrySettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<Ledger> { !$0.isArchived }, sort: \Ledger.sortOrder) private var ledgers: [Ledger]
    @State private var showMissingShortcut = false
    @State private var defaultLedgerID = QuickEntryPreferences.defaultLedgerID

    var body: some View {
        List {
            // MARK: - Banner Header
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.blue.opacity(0.12))
                                .frame(width: 52, height: 52)
                            Image(systemName: "hand.tap.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(AppTheme.blue)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("随手记同款 · 轻点背面记账")
                                .font(.headline)
                            Text("付款后敲击手机后盖两下，核对金额并选择账户、分类")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)

                    Divider()

                    // Step 1 Button: Install Shortcut
                    if let url = Bundle.main.url(forResource: "双击自动记账", withExtension: "shortcut") {
                        ShareLink(item: url) { shortcutInstallLabel }
                            .accessibilityIdentifier("quick_entry_add_shortcut")
                            .buttonStyle(.plain)
                    } else {
                        Button { showMissingShortcut = true } label: { shortcutInstallLabel }
                            .accessibilityIdentifier("quick_entry_add_shortcut")
                            .buttonStyle(.plain)
                    }

                    // Step 2 Button: Open Settings
                    Button(action: openSystemAccessibilitySettings) {
                        HStack {
                            Image(systemName: "gearshape.fill")
                            Text("前往系统设置绑定「轻点背面」")
                            Spacer()
                            Image(systemName: "arrow.up.forward.app")
                                .font(.caption)
                        }
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.blue)
                        .padding(.top, 4)
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Text("截图快捷记账")
            }

            Section {
                Picker("默认账本", selection: $defaultLedgerID) {
                    Text("不指定 · 显示所有账户").tag(UUID?.none)
                    ForEach(ledgers) { ledger in
                        Text(ledger.name).tag(Optional(ledger.id))
                    }
                }
                .accessibilityIdentifier("quick_entry_default_ledger")
                .onChange(of: defaultLedgerID) { _, value in
                    QuickEntryPreferences.defaultLedgerID = value
                }
            } header: {
                Text("账户范围")
            } footer: {
                Text("设置后仅显示该账本的账户；不指定时显示所有账本的账户。")
            }

            // MARK: - Usage Steps
            Section("极速上手 3 步走") {
                StepRow(
                    step: "1",
                    title: "从 App 添加快捷指令",
                    detail: "点击上方按钮，选择「快捷指令」并在系统页面确认添加。"
                )
                StepRow(
                    step: "2",
                    title: "打开快捷指令点一次授权",
                    detail: "进入「快捷指令」App 运行一次「双击自动记账」，按系统提示允许截图。"
                )
                StepRow(
                    step: "3",
                    title: "绑定手机后盖敲击",
                    detail: "进入系统「设置 ➔ 辅助功能 ➔ 触控 ➔ 轻点背面 ➔ 轻点两下」，勾选「双击自动记账」。"
                )
            }

            // MARK: - Other Fast Entries
            Section("其他快捷入口") {
                HStack(spacing: 12) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 20))
                        .foregroundStyle(.orange)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("桌面长按图标")
                            .font(.subheadline.bold())
                        Text("桌面上长按「爱情工具箱」图标，点「快速记一笔」")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20))
                        .foregroundStyle(.purple)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Siri 语音记账")
                            .font(.subheadline.bold())
                        Text("直接说“嘿 Siri，爱情工具箱记一笔”")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("快捷记账设置")
        .onAppear {
            defaultLedgerID = QuickEntryPreferences.validDefaultLedgerID(in: modelContext)
        }
        .alert("快捷指令文件缺失", isPresented: $showMissingShortcut) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("请重新安装爱情工具箱后再试。")
        }
    }

    private var shortcutInstallLabel: some View {
        HStack {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 17, weight: .semibold))
            Text("添加「双击自动记账」快捷指令")
                .fontWeight(.semibold)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(AppTheme.blue)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func openSystemAccessibilitySettings() {
        HapticFeedback.tap()
        if let settingsURL = URL(string: "App-prefs:ACCESSIBILITY") {
            UIApplication.shared.open(settingsURL)
        } else if let generalSettings = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(generalSettings)
        }
    }
}

private struct StepRow: View {
    let step: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(step)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(AppTheme.blue, in: Circle())
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.bold())
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}
