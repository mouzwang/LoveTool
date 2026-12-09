import SwiftData
import SwiftUI

enum AccountGroupOrder {
    private static let key = "account.group.order.v1"

    static func load() -> [AccountGroup] {
        guard let rawValues = UserDefaults.standard.stringArray(forKey: key) else {
            return AccountGroup.allCases
        }
        let saved = rawValues.compactMap(AccountGroup.init(rawValue:))
        let missing = AccountGroup.allCases.filter { !saved.contains($0) }
        return saved + missing
    }

    static func save(_ groups: [AccountGroup]) {
        UserDefaults.standard.set(groups.map(\.rawValue), forKey: key)
    }
}

struct AccountSortView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var accounts: [Account]
    @State private var groupOrder: [AccountGroup] = AccountGroupOrder.load()

    init(accounts: [Account]) {
        _accounts = State(initialValue: accounts)
    }

    var body: some View {
        let accountsByGroup = Dictionary(grouping: accounts, by: \.group)
        NavigationStack {
            List {
                ForEach(groupOrder) { group in
                    let groupAccounts = accountsByGroup[group] ?? []
                    if !groupAccounts.isEmpty {
                        Section {
                            ForEach(groupAccounts) { account in
                                AccountSortRow(account: account)
                            }
                            .onMove { source, destination in
                                moveAccounts(group: group, from: source, to: destination)
                            }
                        } header: {
                            GroupSortHeader(
                                group: group,
                                canMoveUp: groupOrder.first != group,
                                canMoveDown: groupOrder.last != group,
                                onMoveUp: { moveGroup(group, direction: -1) },
                                onMoveDown: { moveGroup(group, direction: 1) }
                            )
                        }
                    }
                }
            }
            .navigationTitle("调整排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func moveAccounts(group: AccountGroup, from source: IndexSet, to destination: Int) {
        let indices = accounts.enumerated().compactMap { offset, account in
            account.group == group ? offset : nil
        }
        let groupAccounts = indices.map { accounts[$0] }
        var reordered = groupAccounts
        reordered.move(fromOffsets: source, toOffset: destination)

        for (localIndex, originalIndex) in indices.enumerated() {
            accounts[originalIndex] = reordered[localIndex]
        }
        for (index, account) in reordered.enumerated() {
            account.sortOrder = index
        }
        try? modelContext.save()
    }

    private func moveGroup(_ group: AccountGroup, direction: Int) {
        guard let index = groupOrder.firstIndex(of: group) else { return }
        let newIndex = index + direction
        guard groupOrder.indices.contains(newIndex) else { return }
        groupOrder.swapAt(index, newIndex)
        AccountGroupOrder.save(groupOrder)
    }
}

private struct AccountSortRow: View {
    let account: Account

    var body: some View {
        HStack(spacing: 12) {
            LedgerAccountIconView(account: account, size: 32)
            Text(account.name)
                .font(.system(size: 15, weight: .medium))
            Spacer()
            Text(MoneyValue.formatted(account.currentBalanceMinor ?? account.openingBalanceMinor))
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
    }
}

private struct GroupSortHeader: View {
    let group: AccountGroup
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(group.title)
                .font(.system(size: 15, weight: .semibold))
            Spacer()
            Button(action: onMoveUp) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .semibold))
            }
            .disabled(!canMoveUp)
            Button(action: onMoveDown) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
            }
            .disabled(!canMoveDown)
        }
    }
}
