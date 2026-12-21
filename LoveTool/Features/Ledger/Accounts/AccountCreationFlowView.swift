import SwiftData
import SwiftUI
import UIKit

struct AccountCreationFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [AccountCreationRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            AccountTypePickerView(navigationValueProvider: { option in
                option.needsBankSelection ? .bankSelection(option) : .accountForm(option, nil)
            })
            .navigationDestination(for: AccountCreationRoute.self) { route in
                switch route {
                case .bankSelection(let option):
                    BankSelectionView(option: option) { bank in
                        path.append(.accountForm(option, bank))
                    }
                case .accountForm(let option, let bank):
                    AccountFormView(option: option, bank: bank) {
                        dismiss()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

enum AccountCreationRoute: Hashable {
    case bankSelection(AccountTypeOption)
    case accountForm(AccountTypeOption, BankOption?)
}

struct AccountIconView: View {
    let systemSymbol: String
    let colorHex: String
    let brandAssetName: String?
    let size: CGFloat

    var body: some View {
        if let brandAssetName, shouldRenderAsset(named: brandAssetName) {
            Image(brandAssetName)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(hex: colorHex), in: Circle())
        }
    }

    private var fallbackSymbol: String {
        systemSymbol.hasPrefix("bank-") ? "building.columns" : systemSymbol
    }

    private func shouldRenderAsset(named assetName: String) -> Bool {
        LedgerAccountIconResolver.hasAsset(named: assetName)
    }
}

struct LedgerAccountIconView: View {
    private let accountName: String
    private let typeName: String
    private let systemSymbol: String
    private let colorHex: String
    private let accountGroup: AccountGroup?
    let size: CGFloat

    init(account: Account, size: CGFloat) {
        self.accountName = account.name
        self.typeName = account.typeName
        self.systemSymbol = account.systemSymbol
        self.colorHex = account.colorHex
        self.accountGroup = account.group
        self.size = size
    }

    init(account: TransactionAccountSnapshot, size: CGFloat) {
        self.accountName = account.name
        self.typeName = account.typeName
        self.systemSymbol = account.systemSymbol
        self.colorHex = account.colorHex
        self.accountGroup = nil
        self.size = size
    }

    init(name: String, typeName: String, systemSymbol: String, colorHex: String, group: AccountGroup? = nil, size: CGFloat) {
        self.accountName = name
        self.typeName = typeName
        self.systemSymbol = systemSymbol
        self.colorHex = colorHex
        self.accountGroup = group
        self.size = size
    }

    var body: some View {
        if let assetName = LedgerAccountIconResolver.assetName(
            name: accountName,
            typeName: typeName,
            systemSymbol: systemSymbol,
            colorHex: colorHex,
            group: accountGroup
        ), LedgerAccountIconResolver.hasAsset(named: assetName) {
            Image(assetName)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(hex: colorHex), in: Circle())
        }
    }

    private var fallbackSymbol: String {
        systemSymbol.hasPrefix("bank-") ? "building.columns" : systemSymbol
    }
}

enum LedgerAccountIconResolver {
    private static let bankAssetByName = Dictionary(
        BankOption.allBanks.map { ($0.name, $0.brandAssetName) },
        uniquingKeysWith: { first, _ in first }
    )
    private static let typeOptionByName = Dictionary(
        AccountTypeOption.all.map { ($0.name, $0.brandAssetName) },
        uniquingKeysWith: { first, _ in first }
    )
    private static let assetLock = NSLock()
    private static var assetAvailability: [String: Bool] = [:]

    static func assetName(for account: Account) -> String? {
        assetName(
            name: account.name,
            typeName: account.typeName,
            systemSymbol: account.systemSymbol,
            colorHex: account.colorHex,
            group: account.group
        )
    }

    static func assetName(
        name: String,
        typeName: String,
        systemSymbol: String,
        colorHex: String = "",
        group: AccountGroup? = nil
    ) -> String? {
        if systemSymbol.hasPrefix("bank-logo-") || systemSymbol.hasPrefix("account-type-") {
            return systemSymbol
        }
        if let asset = bankAssetByName[name] { return asset }
        if let asset = typeOptionByName[typeName] { return asset }
        if let asset = bankAssetByName[typeName] { return asset }
        if AccountBrandMatcher.isLegacyImportPlaceholder(systemSymbol: systemSymbol, colorHex: colorHex, typeName: typeName) {
            let resolvedGroup = group ?? AccountGroup.recommended(name: name, typeName: typeName)
            return AccountBrandMatcher.match(name: name, group: resolvedGroup, typeName: typeName).assetName
        }
        return nil
    }

    static func hasAsset(named name: String) -> Bool {
        if name.hasPrefix("bank-logo-") { return true }
        return assetLock.withLock {
            if let cached = assetAvailability[name] { return cached }
            let exists = UIImage(named: name) != nil
            assetAvailability[name] = exists
            return exists
        }
    }
}

struct BankSelectionView: View {
    let option: AccountTypeOption
    var selectedBankName: String? = nil
    let onSelect: (BankOption) -> Void

    var body: some View {
        List {
            Section("常用银行") {
                ForEach(BankOption.common) { bank in
                    Button { onSelect(bank) } label: {
                        HStack(spacing: 14) {
                            AccountIconView(systemSymbol: "building.columns", colorHex: bank.colorHex, brandAssetName: bank.brandAssetName, size: 38)
                            Text(bank.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            if let selectedBankName, selectedBankName == bank.name {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(AppTheme.blue)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
            ForEach(BankOption.groupedByLetter, id: \.letter) { group in
                Section(group.letter) {
                    ForEach(group.banks) { bank in
                        Button { onSelect(bank) } label: {
                            HStack(spacing: 14) {
                                AccountIconView(systemSymbol: "building.columns", colorHex: bank.colorHex, brandAssetName: bank.brandAssetName, size: 38)
                                Text(bank.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if let selectedBankName, selectedBankName == bank.name {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(AppTheme.blue)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(option.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AccountTypePickerView: View {
    var selectedTypeName: String? = nil
    var navigationValueProvider: ((AccountTypeOption) -> AccountCreationRoute)? = nil
    var onSelect: ((AccountTypeOption) -> Void)? = nil
    @State private var searchText = ""

    private var filteredOptions: [AccountTypeOption] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return AccountTypeOption.all }
        return AccountTypeOption.all.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.group.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            ForEach(AccountGroup.allCases) { group in
                let optionsInGroup = filteredOptions.filter { $0.group == group }
                if !optionsInGroup.isEmpty {
                    Section(group.title) {
                        ForEach(optionsInGroup) { option in
                            if let navValue = navigationValueProvider?(option) {
                                NavigationLink(value: navValue) {
                                    rowLabel(for: option)
                                }
                                .accessibilityIdentifier("account_type_option_\(option.id)")
                            } else {
                                Button {
                                    onSelect?(option)
                                } label: {
                                    rowLabel(for: option)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("account_type_option_\(option.id)")
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索账户类型")
        .navigationTitle("选择类型")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func rowLabel(for option: AccountTypeOption) -> some View {
        HStack(spacing: 14) {
            AccountIconView(systemSymbol: option.systemSymbol, colorHex: option.colorHex, brandAssetName: option.brandAssetName, size: 38)
            Text(option.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            if let selectedTypeName, selectedTypeName == option.name {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.blue)
            }
            if option.needsBankSelection {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

enum AccountTypeSelectionRoute: Hashable {
    case bankSelection(AccountTypeOption)
}

struct AccountTypeSelectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [AccountTypeSelectionRoute] = []
    var selectedTypeName: String? = nil
    let onSelect: (AccountTypeOption, BankOption?) -> Void

    var body: some View {
        NavigationStack(path: $path) {
            AccountTypePickerView(selectedTypeName: selectedTypeName, onSelect: { option in
                if option.needsBankSelection {
                    path.append(.bankSelection(option))
                } else {
                    onSelect(option, nil)
                    dismiss()
                }
            })
            .navigationDestination(for: AccountTypeSelectionRoute.self) { route in
                switch route {
                case .bankSelection(let option):
                    BankSelectionView(option: option, selectedBankName: selectedTypeName) { bank in
                        onSelect(option, bank)
                        dismiss()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

private struct AccountFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ActiveLedgerManager.self) private var ledgerManager
    @Query(sort: \Ledger.sortOrder) private var ledgers: [Ledger]

    let option: AccountTypeOption
    let bank: BankOption?
    let onSaved: () -> Void

    @State private var name = ""
    @State private var note = ""
    @State private var openingBalance = "0"
    @State private var currencyCode = "CNY"
    @State private var includesInNetWorth = true
    @State private var isSelectable = true
    @State private var validationMessage: String?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AccountIconView(systemSymbol: bank?.brandAssetName ?? option.systemSymbol, colorHex: bank?.colorHex ?? option.colorHex, brandAssetName: bank?.brandAssetName ?? option.brandAssetName, size: 42)
                    Text(bank?.name ?? option.name)
                        .font(.headline)
                }
            }

            Section {
                TextField("账户名称", text: $name)
                    .accessibilityIdentifier("account-name-field")
                TextField("账户备注（可不填）", text: $note, axis: .vertical)
            }

            Section {
                TextField("账户余额", text: $openingBalance)
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("account-balance-field")
                Picker("账户币种", selection: $currencyCode) {
                    Text("人民币 (CNY)").tag("CNY")
                    Text("美元 (USD)").tag("USD")
                    Text("港币 (HKD)").tag("HKD")
                }
                Toggle("计入总资产", isOn: $includesInNetWorth)
            }

            Section {
                Toggle("记账时可被选择", isOn: $isSelectable)
            }

            if let validationMessage {
                Section {
                    Text(validationMessage)
                        .foregroundStyle(AppTheme.expense)
                }
            }
        }
        .navigationTitle("添加账户")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: save)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("save-account-button")
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            validationMessage = "请输入账户名称"
            return
        }
        guard let balanceMinor = MoneyValue.minorUnits(from: openingBalance) else {
            validationMessage = "请输入正确的账户余额"
            return
        }

        let ledger: Ledger
        if let existing = ledgerManager.activeLedgerID.flatMap({ id in
            ledgers.first(where: { $0.id == id && !$0.isArchived })
        }) ?? ledgers.first(where: { !$0.isArchived }) {
            ledger = existing
        } else {
            ledger = Ledger(name: "默认账本", currencyCode: currencyCode)
            modelContext.insert(ledger)
        }

        let account = Account(
            name: trimmedName,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: option.kind,
            group: option.group,
            typeName: bank?.name ?? option.name,
            systemSymbol: bank?.brandAssetName ?? option.systemSymbol,
            colorHex: bank?.colorHex ?? option.colorHex,
            currencyCode: currencyCode,
            openingBalanceMinor: balanceMinor,
            includesInNetWorth: includesInNetWorth,
            isSelectable: isSelectable,
            sortOrder: ledgers.flatMap(\.accounts).count,
            ledger: ledger
        )
        modelContext.insert(account)

        do {
            try ChangeJournal.recordAccount(account, op: .upsert, in: modelContext)
            try modelContext.save()
            onSaved()
        } catch {
            validationMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}
