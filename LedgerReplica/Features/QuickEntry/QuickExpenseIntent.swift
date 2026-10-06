import AppIntents
import SwiftUI

struct QuickExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "快捷记账"
    static var description = IntentDescription("快速打开爱情工具箱的极速记账面板，一键记录收支")

    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickEntryRouter.shared.trigger()
        return .result()
    }
}

struct LedgerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskGrowthIntent(),
            phrases: ["用\(.applicationName)问问过去的我", "\(.applicationName)成长提问"],
            shortTitle: "问问过去的我",
            systemImageName: "leaf.fill"
        )
        AppShortcut(
            intent: QuickExpenseIntent(),
            phrases: [
                "用\(.applicationName)快速记一笔",
                "打开\(.applicationName)快捷记账",
                "\(.applicationName)记一笔"
            ],
            shortTitle: "快捷记账",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: RecognizeReceiptIntent(),
            phrases: [
                "用\(.applicationName)识别屏幕记账",
                "\(.applicationName)自动记账",
                "\(.applicationName)识别账单"
            ],
            shortTitle: "智能识别记账",
            systemImageName: "viewfinder.rectangular"
        )
    }
}
