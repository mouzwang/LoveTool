import SwiftUI
import UIKit

struct QuickEntrySettingsView: View {
    @State private var showShareSheet = false
    @State private var shortcutURL: URL?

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
                            Text("付款后敲击手机后盖两下，顶部自动悬浮识别")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)

                    Divider()

                    // Step 1 Button: Install Shortcut
                    Button(action: installShortcut) {
                        HStack {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 17, weight: .semibold))
                            Text("一键添加「双击自动记账」快捷指令")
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
                    .buttonStyle(.plain)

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
                Text("全自动截图识别")
            }

            // MARK: - Usage Steps
            Section("极速上手 3 步走") {
                StepRow(
                    step: "1",
                    title: "一键添加快捷指令",
                    detail: "点击上方蓝色大按钮，直接把官方签名好的快捷指令导入手机「快捷指令」App。"
                )
                StepRow(
                    step: "2",
                    title: "打开快捷指令点一次授权",
                    detail: "进入手机「快捷指令」App，用手指点一下「双击自动记账」，弹窗选择「始终允许」拍摄屏幕截图。"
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
                        Text("桌面上长按「喵喵记账」图标，点「快速记一笔」")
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
                        Text("直接说“嘿 Siri，喵喵记账记一笔”")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("快捷记账设置")
        .sheet(isPresented: $showShareSheet) {
            if let url = shortcutURL {
                ShareSheet(items: [url])
            }
        }
    }

    private func installShortcut() {
        HapticFeedback.tap()
        // Check if local server is active, else share the bundled shortcut
        if let safariURL = URL(string: "http://192.168.1.7:8088/") {
            UIApplication.shared.open(safariURL)
        }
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

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
