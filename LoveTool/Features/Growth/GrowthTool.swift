import SwiftUI

/// 改进自己：从过去的经历里找到向前的方法。
struct GrowthTool: ToolboxTool {
    static let id = "growth"

    let title = "改进自己"
    let subtitle = "从过去的经历，找到向前的方法"
    let symbol = "leaf.fill"
    let tint = AppTheme.expense

    func makeView(isActive: Bool) -> AnyView {
        AnyView(GrowthRootView())
    }
}
