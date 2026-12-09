import SwiftUI

/// 记账：双式记账账本、资产、统计、周期记账与 AI 记账。
struct LedgerTool: ToolboxTool {
    static let id = "ledger"

    let title = "记账"
    let subtitle = "把每一天的生活，认真记下来"
    let symbol = "book.closed.fill"
    let tint = AppTheme.blue

    func makeView(isActive: Bool) -> AnyView {
        AnyView(LedgerToolView())
    }
}
