import SwiftUI

/// 回忆：收藏一起走过的地方和时光，渲染成一颗可旋转的星球。
struct MemoriesTool: ToolboxTool {
    static let id = "memories"

    let title = "回忆"
    let subtitle = "收藏一起走过的地方和时光"
    let symbol = "globe.asia.australia.fill"
    let tint = AppTheme.memoryGold
    let prefersDarkAppearance = true

    func makeView(isActive: Bool) -> AnyView {
        AnyView(MemoriesRootView(isActive: isActive))
    }
}
