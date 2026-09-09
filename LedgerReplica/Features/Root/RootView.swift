import SwiftData
import SwiftUI

struct RootView: View {
    private enum Tab: Hashable {
        case ledger
        case assets
        case statistics
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog
    @Environment(TransactionComposer.self) private var composer
    @State private var selectedTab: Tab = .ledger
    @State private var showsAccountCreation = false
    @State private var showsAIAssistant = false
    @State private var rowSwipeController = RowSwipeController()
    @State private var hidesBottomBar = false
    @State private var ledgerNavigated = false
    @State private var aiSession = AIAssistantSession()

    var body: some View {
        ZStack(alignment: .bottom) {
            // Keep each root tab alive while switching between them, but do
            // not embed the navigation stacks in TabView. TabView reserves a
            // tab-container safe area even when its tab bar is hidden, and
            // that reservation leaks into pushed account details.
            ZStack {
                LedgerHomeView(onAdd: {}, onNavigationDepthChanged: { ledgerNavigated = $0 })
                    .opacity(selectedTab == .ledger ? 1 : 0)
                    .allowsHitTesting(selectedTab == .ledger)
                    .accessibilityHidden(selectedTab != .ledger)
                AccountsView(
                    onAdd: { showsAccountCreation = true },
                    onNavigationDepthChanged: {
                        hidesBottomBar = $0
                    }
                )
                    .opacity(selectedTab == .assets ? 1 : 0)
                    .allowsHitTesting(selectedTab == .assets)
                    .accessibilityHidden(selectedTab != .assets)
                StatisticsView()
                    .opacity(selectedTab == .statistics ? 1 : 0)
                    .allowsHitTesting(selectedTab == .statistics)
                    .accessibilityHidden(selectedTab != .statistics)
            }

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
                }
                .frame(height: 56)
                .background(AppTheme.canvas)
            }

            if transactionButtonVisible {
                TransactionLauncherButton {
                    composer.presentNew()
                }
            }

            if aiButtonVisible {
                AIAssistantLauncherButton {
                    showsAIAssistant = true
                }
            }

            TransactionComposerHost()
        }
        .sheet(isPresented: $showsAccountCreation, onDismiss: {
            catalog.refresh(from: modelContext)
        }) {
            AccountCreationFlowView()
        }
        .sheet(isPresented: $showsAIAssistant) {
            AIAssistantView(session: aiSession)
        }
        .environment(rowSwipeController)
        .onChange(of: selectedTab) { _, _ in
            rowSwipeController.closeAll()
        }
    }

    private var showsTabBar: Bool {
        // Hide the global tab bar while either tab is showing a pushed detail
        // screen, so the detail screen's own bottom actions remain visible.
        !(selectedTab == .assets && hidesBottomBar) && !ledgerNavigated
    }

    private var transactionButtonVisible: Bool {
        selectedTab == .ledger && !ledgerNavigated && !composer.isPresented && !showsAIAssistant
    }

    private var aiButtonVisible: Bool {
        selectedTab == .ledger && !ledgerNavigated && !composer.isPresented && !showsAIAssistant
    }
}

/// Shared by the ledger launchers and the account detail floating buttons.
struct BookkeepingActionButton: View {
    var isAI = false
    var isTranslucent = false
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
                            .background(tint.opacity(isTranslucent ? 0.9 : 1.0), in: Circle())
                            .offset(x: 7, y: -5)
                    }
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .bold))
                }
            }
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background {
                if isTranslucent {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Circle()
                                .fill(tint.opacity(0.85))
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                        )
                } else {
                    Circle()
                        .fill(tint)
                }
            }
            .shadow(
                color: tint.opacity(isTranslucent ? 0.22 : 0.28),
                radius: isTranslucent ? 6 : 8,
                x: 0,
                y: 3
            )
        }
        .buttonStyle(.tactile)
        .accessibilityLabel(isAI ? "AI 记账" : "记一笔")
    }
}

private struct AIAssistantLauncherButton: View {
    let action: () -> Void

    var body: some View {
        BookkeepingActionButton(isAI: true, action: action)
            .shadow(color: AppTheme.blue.opacity(0.28), radius: 10, y: 4)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 26)
            .padding(.bottom, 129)
    }
}

private struct TransactionLauncherButton: View {
    let action: () -> Void

    var body: some View {
        BookkeepingActionButton(action: action)
            .shadow(color: AppTheme.transfer.opacity(0.28), radius: 10, y: 4)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 26)
            .padding(.bottom, 71)
    }
}

private struct BottomTabButton: View {
    let title: String
    let systemSymbol: String
    let isSelected: Bool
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
            .foregroundStyle(isSelected ? AppTheme.blue : Color(hex: "A6A6A8"))
            .frame(maxWidth: .infinity)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
