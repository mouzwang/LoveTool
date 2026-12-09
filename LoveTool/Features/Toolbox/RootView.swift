import SwiftUI

/// 工具箱首页：渲染 ``ToolRegistry/all``，自身不硬编码任何工具。
///
/// 工具切换用「首页 → 工具」两态加左滑返回，没有系统导航栈，
/// 因为记账工具内部自带底部 TabBar 和浮动按钮，再套一层 NavigationStack 会挤压布局。
struct RootView: View {
    @State private var selected: AnyToolboxTool?
    @State private var loaded = Set<String>()
    @Environment(QuickEntryRouter.self) private var quickRouter
    @State private var recurringRouter = RecurringNotificationRouter.shared
    @State private var growthRoute = GrowthRoute.shared
    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingBack = false

    var body: some View {
        GeometryReader { geometry in
            let screenWidth = geometry.size.width
            ZStack {
                home
                    .opacity(selected == nil ? 1 : (isDraggingBack || dragOffset > 0 ? 1 : 0))
                    .offset(x: selected == nil ? 0 : (isDraggingBack ? -screenWidth * 0.25 + (dragOffset / screenWidth) * (screenWidth * 0.25) : 0))
                    .allowsHitTesting(selected == nil)
                    .accessibilityHidden(selected != nil)

                ForEach(ToolRegistry.all) { tool in
                    if loaded.contains(tool.id) {
                        tool.view(isActive: selected?.id == tool.id)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .environment(\.colorScheme, tool.prefersDarkAppearance ? .dark : .light)
                            .zIndex(selected?.id == tool.id ? 1 : 0)
                            .offset(x: selected?.id == tool.id ? dragOffset : 0)
                            .shadow(color: Color.black.opacity(selected?.id == tool.id && dragOffset > 0 ? 0.18 : 0), radius: 12, x: -6, y: 0)
                            .opacity(selected?.id == tool.id ? 1 : 0)
                            .allowsHitTesting(selected?.id == tool.id)
                            .accessibilityHidden(selected?.id != tool.id)
                            .accessibilityAction(named: Text("返回工具箱")) {
                                withAnimation(.easeOut(duration: 0.22)) { selected = nil }
                            }
                    }
                }

                // VoiceOver 返回操作保留语义；透明触发器不拦截底下的切账本或导航按钮。
                if selected != nil {
                    Button {
                        withAnimation(.easeOut(duration: 0.22)) {
                            selected = nil
                        }
                    } label: {
                        Color.clear
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("toolbox_back")
                    .accessibilityLabel("返回工具箱")
                    .allowsHitTesting(false)
                    .position(x: 16, y: 16)
                    .zIndex(2)
                }
            }
            .background(AppTheme.canvas)
            .preferredColorScheme(selected?.prefersDarkAppearance == true ? .dark : .light)
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .onChanged { value in
                        guard selected != nil else { return }
                        if !isDraggingBack {
                            guard value.startLocation.x <= 50 else { return }
                            let dx = value.translation.width
                            let dy = value.translation.height
                            guard dx > 10 && dx > abs(dy) * 1.2 else { return }
                            isDraggingBack = true
                        }
                        guard isDraggingBack else { return }
                        dragOffset = max(0, value.translation.width)
                    }
                    .onEnded { value in
                        guard isDraggingBack else { return }
                        isDraggingBack = false
                        let dx = value.translation.width
                        let predictedDx = value.predictedEndTranslation.width
                        if dx > screenWidth * 0.25 || predictedDx > screenWidth * 0.4 {
                            withAnimation(.easeOut(duration: 0.22)) {
                                dragOffset = screenWidth
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                                selected = nil
                                dragOffset = 0
                            }
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                dragOffset = 0
                            }
                        }
                    }
            )
        }
        .onChange(of: growthRoute.revision, initial: true) { _, _ in if growthRoute.conversationID != nil { open(id: GrowthTool.id) } }
        .onChange(of: quickRouter.showQuickEntry, initial: true) { _, show in if show { open(id: LedgerTool.id) } }
        .onChange(of: recurringRouter.showsRules, initial: true) { _, show in if show { open(id: LedgerTool.id) } }
    }

    private func open(id: String) {
        guard let tool = ToolRegistry.tool(id: id) else { return }
        loaded.insert(id)
        dragOffset = 0
        isDraggingBack = false
        selected = tool
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "heart.fill").font(.system(size: 30)).foregroundStyle(AppTheme.income)
                    Text("爱情工具箱").font(.largeTitle.bold()).accessibilityIdentifier("toolbox_title")
                    Text("照顾生活，也照顾彼此和自己。").foregroundStyle(.secondary)
                }.padding(.top, 30).padding(.bottom, 12)
                ForEach(ToolRegistry.all) { tool in
                    Button { open(id: tool.id) } label: {
                        HStack(spacing: 18) {
                            Image(systemName: tool.symbol).font(.title).foregroundStyle(tool.tint)
                                .frame(width: 58, height: 64).background(tool.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                            VStack(alignment: .leading, spacing: 8) { Text(tool.title).font(.title3.bold()).foregroundStyle(.primary); Text(tool.subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                            Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius))
                    }.buttonStyle(.tactile).accessibilityLabel(tool.title)
                }
            }.padding(22)
        }
    }
}
