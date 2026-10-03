import SwiftData
import SwiftUI

private enum RootTab: Hashable {
    case ledger
    case assets
    case statistics
    case memories
}

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TransactionCatalog.self) private var catalog
    @State private var recurringRouter = RecurringNotificationRouter.shared
    @State private var selectedTab: RootTab = .ledger
    @State private var showsAccountCreation = false
    @State private var showsAIAssistant = false
    @State private var rowSwipeController = RowSwipeController()
    @Environment(QuickEntryRouter.self) private var quickEntryRouter
    @State private var hidesBottomBar = false
    @State private var ledgerNavigated = false
    @State private var aiManager = AIAssistantConversationManager.shared

    var body: some View {
        @Bindable var router = quickEntryRouter
        @Bindable var recurring = recurringRouter
        ZStack(alignment: .bottom) {
            RootTabContent(
                selectedTab: selectedTab,
                onAddAccount: { showsAccountCreation = true },
                onLedgerNavigationChanged: { ledgerNavigated = $0 },
                onAccountNavigationChanged: { hidesBottomBar = $0 }
            )

            if showsTabBar {
                HStack(spacing: 0) {
                    BottomTabButton(
                        title: "账本",
                        systemSymbol: "list.bullet.rectangle.portrait",
                        isSelected: selectedTab == .ledger
                    ) { selectedTab = .ledger }
                    BottomTabButton(
                        title: "资产",
                        systemSymbol: "square.stack.3d.up.fill",
                        isSelected: selectedTab == .assets
                    ) { selectedTab = .assets }
                    BottomTabButton(
                        title: "统计",
                        systemSymbol: "chart.bar.fill",
                        isSelected: selectedTab == .statistics
                    ) { selectedTab = .statistics }
                    BottomTabButton(
                        title: "回忆",
                        systemSymbol: "globe.asia.australia.fill",
                        isSelected: selectedTab == .memories,
                        selectedTint: AppTheme.memoryGold
                    ) { selectedTab = .memories }
                }
                .frame(height: 56)
                .background(selectedTab == .memories ? AppTheme.memorySpace : AppTheme.canvas)
            }

            RootFloatingActions(
                selectedTab: selectedTab,
                ledgerNavigated: ledgerNavigated,
                showsAIAssistant: showsAIAssistant,
                onShowAIAssistant: { showsAIAssistant = true }
            )

            TransactionComposerHost()
        }
        .sheet(isPresented: $showsAccountCreation, onDismiss: {
            catalog.refresh(from: modelContext)
        }) {
            AccountCreationFlowView()
        }
        .sheet(isPresented: $showsAIAssistant) {
            AIAssistantView(manager: aiManager)
        }
        .sheet(isPresented: $router.showQuickEntry, onDismiss: {
            catalog.refresh(from: modelContext)
        }) {
            QuickEntrySheet()
        }
        .sheet(isPresented: $recurring.showsRules) {
            NavigationStack {
                RecurringRuleListView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { recurring.showsRules = false }
                        }
                    }
            }
        }
        .environment(rowSwipeController)
        .onChange(of: selectedTab) { _, _ in
            rowSwipeController.closeAll()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { @MainActor in
                    try? RecurringRuleEngine.catchUp(in: modelContext)
                }
            }
        }
        .environment(\.colorScheme, selectedTab == .memories ? .dark : .light)
        .preferredColorScheme(selectedTab == .memories ? .dark : .light)
        .onAppear { PerformanceTrace.markLaunchInteractive() }
    }

    private var showsTabBar: Bool {
        // Hide the global tab bar while either tab is showing a pushed detail
        // screen, so the detail screen's own bottom actions remain visible.
        !(selectedTab == .assets && hidesBottomBar) && !ledgerNavigated
    }

}

/// Keeps the expensive tab trees outside the composer's observation scope.
/// Changing `TransactionComposer.isPresented` therefore updates only the
/// floating controls and editor overlay, while each tab retains navigation
/// and scroll state.
private struct RootTabContent: View {
    let selectedTab: RootTab
    let onAddAccount: () -> Void
    let onLedgerNavigationChanged: (Bool) -> Void
    let onAccountNavigationChanged: (Bool) -> Void
    @State private var memoriesLoaded = false

    var body: some View {
        ZStack {
            LedgerHomeView(onAdd: {}, onNavigationDepthChanged: onLedgerNavigationChanged)
                .opacity(selectedTab == .ledger ? 1 : 0)
                .allowsHitTesting(selectedTab == .ledger)
                .accessibilityHidden(selectedTab != .ledger)
            AccountsView(onAdd: onAddAccount, onNavigationDepthChanged: onAccountNavigationChanged)
                .opacity(selectedTab == .assets ? 1 : 0)
                .allowsHitTesting(selectedTab == .assets)
                .accessibilityHidden(selectedTab != .assets)
            StatisticsView()
                .opacity(selectedTab == .statistics ? 1 : 0)
                .allowsHitTesting(selectedTab == .statistics)
                .accessibilityHidden(selectedTab != .statistics)
            if memoriesLoaded {
                MemoriesRootView(isActive: selectedTab == .memories)
                    .opacity(selectedTab == .memories ? 1 : 0)
                    .allowsHitTesting(selectedTab == .memories)
                    .accessibilityHidden(selectedTab != .memories)
            }
        }
        .onChange(of: selectedTab, initial: true) { _, tab in
            if tab == .memories { memoriesLoaded = true }
        }
    }
}

private struct RootFloatingActions: View {
    @Environment(TransactionComposer.self) private var composer
    @Environment(SyncEngine.self) private var syncEngine
    let selectedTab: RootTab
    let ledgerNavigated: Bool
    let showsAIAssistant: Bool
    let onShowAIAssistant: () -> Void

    private var isVisible: Bool {
        selectedTab == .ledger && !ledgerNavigated && !composer.isPresented && !showsAIAssistant
    }

    var body: some View {
        Group {
            if isVisible {
                TransactionLauncherButton { composer.presentNew() }
                AIAssistantLauncherButton(action: onShowAIAssistant)
            }
        }
        .onChange(of: composer.isPresented, initial: true) { _, isPresented in
            syncEngine.setForegroundInteraction("composer", active: isPresented)
        }
    }
}

/// Shared by the ledger launchers and the account detail floating buttons.
struct BookkeepingActionButton: View {
    var isAI = false
    let action: () -> Void

    private var tint: Color { isAI ? AppTheme.blue : AppTheme.transfer }

    var body: some View {
        Button(action: action) {
            Group {
                if isAI {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 22, weight: .semibold))
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .bold))
                            .padding(2)
                            .background(tint, in: Circle())
                            .offset(x: 7, y: -5)
                    }
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .bold))
                }
            }
            .foregroundStyle(.white)
            .frame(width: 46, height: 46)
            .background(tint, in: Circle())
            .shadow(color: tint.opacity(0.28), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.tactile)
        .accessibilityLabel(isAI ? "AI 记账" : "记一笔")
    }
}

private struct AIAssistantLauncherButton: View {
    let action: () -> Void

    var body: some View {
        BookkeepingActionButton(isAI: true, action: action)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 26)
            .padding(.bottom, 129)
    }
}

private struct TransactionLauncherButton: View {
    let action: () -> Void

    var body: some View {
        BookkeepingActionButton(action: action)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 26)
            .padding(.bottom, 71)
    }
}

private struct BottomTabButton: View {
    let title: String
    let systemSymbol: String
    let isSelected: Bool
    var selectedTint: Color = AppTheme.blue
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemSymbol)
                    .font(.system(size: 21, weight: .medium))
                    .frame(height: 23)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isSelected ? selectedTint : Color(hex: "A6A6A8"))
            .frame(maxWidth: .infinity)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
